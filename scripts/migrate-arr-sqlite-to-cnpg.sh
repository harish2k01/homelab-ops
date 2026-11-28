#!/usr/bin/env bash
# Copy one media app's SQLite data into its CloudNativePG database.
#
# Usage: scripts/migrate-arr-sqlite-to-cnpg.sh <release> [--namespace media] [--yes]
#        [--no-argocd] [--no-start]   (rehearsals outside ArgoCD; leave the app stopped)
#   release: sonarr, sonarranime, radarr, radarr4k, prowlarr, bazarr, bazarr4k or seerr
#
# Preconditions (checked): the app already runs with `database.cnpg.enabled`
# from this repo, its <release>-cnpg Cluster is healthy and the app has started
# once on PostgreSQL, so the schema exists.
#
# What it does, following each application's official PostgreSQL guide:
#   1. pauses ArgoCD auto-sync for the Application and scales the app to 0
#   2. empties the rows the app seeded on first start. The official guides list
#      a few tables, but current releases seed more (Prowlarr AppSyncProfiles,
#      VersionInfo and ScheduledTasks; Seerr discover_slider), so every table is
#      emptied except the app's own PostgreSQL migration history (Bazarr
#      alembic_version, Seerr migrations), which must keep describing the
#      PostgreSQL schema rather than the SQLite one
#   3. runs a pgloader Job ("quote identifiers", "data only") reading a copy of
#      the SQLite file from the app's config PVC (mounted read-only). The kept
#      migration tables report expected duplicate-key errors and keep their rows
#   4. resets every sequence to MAX(id) + 1
#   5. marks the Cluster as migrated, restores auto-sync and waits for the app
#
# The SQLite file in /config is never modified. On failure the app stays
# scaled to 0 with auto-sync paused; the script prints how to retry or roll back.
set -euo pipefail
export MSYS_NO_PATHCONV=1  # Git Bash on Windows: keep container paths intact

RELEASE=""
NAMESPACE=media
ASSUME_YES=false
USE_ARGOCD=true
START_APP=true
while [ $# -gt 0 ]; do
  case "$1" in
    --namespace) NAMESPACE=$2; shift 2 ;;
    --yes) ASSUME_YES=true; shift ;;
    --no-argocd) USE_ARGOCD=false; shift ;;
    --no-start) START_APP=false; shift ;;
    -h|--help) sed -n '2,22p' "$0"; exit 0 ;;
    *) RELEASE=$1; shift ;;
  esac
done
[ -n "$RELEASE" ] || { sed -n '2,7p' "$0"; exit 2; }

ARGOCD_NAMESPACE=argocd
CLUSTER="${RELEASE}-cnpg"
JOB="${RELEASE}-sqlite-to-cnpg"
MARKER=homelab.harish2k01.in/sqlite-migrated
PGLOADER_COMMAND=""
EXTRA_ARGS=()
GUARD_TABLE=""
KEEP_TABLES=""

case "$RELEASE" in
  sonarr*)
    SQLITE=sonarr.db
    PGLOADER_IMAGE=ghcr.io/roxedus/pgloader
    GUARD_TABLE=Indexers
    ;;
  radarr*)
    SQLITE=radarr.db
    PGLOADER_IMAGE=ghcr.io/roxedus/pgloader
    GUARD_TABLE=Indexers
    ;;
  prowlarr*)
    SQLITE=prowlarr.db
    PGLOADER_IMAGE=ghcr.io/roxedus/pgloader
    GUARD_TABLE=Indexers
    ;;
  bazarr*)
    SQLITE=db/bazarr.db
    PGLOADER_IMAGE=ghcr.io/roxedus/pgloader
    GUARD_TABLE=table_shows
    KEEP_TABLES=alembic_version
    for t in table_blacklist table_blacklist_movie table_history table_history_movie; do
      EXTRA_ARGS+=(--cast "column ${t}.timestamp to timestamp")
    done
    ;;
  seerr*)
    SQLITE=db/db.sqlite3
    PGLOADER_IMAGE=ghcr.io/ralgar/pgloader:pr-1531
    PGLOADER_COMMAND=pgloader
    GUARD_TABLE=media
    KEEP_TABLES=migrations
    ;;
  *) echo "Unsupported release '$RELEASE'" >&2; exit 2 ;;
esac

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
k() { kubectl -n "$NAMESPACE" "$@"; }

# --- Preflight (no changes yet) ---------------------------------------------
say "Checking $RELEASE in namespace $NAMESPACE"
k get deploy "$RELEASE" >/dev/null || die "Deployment $RELEASE not found"
k get deploy "$RELEASE" -o yaml | grep -q "${CLUSTER}-rw" \
  || die "$RELEASE is not configured for ${CLUSTER}-rw yet. Sync database.cnpg first."
[ "$(k get deploy "$RELEASE" -o jsonpath='{.status.availableReplicas}')" = "1" ] \
  || die "$RELEASE is not running. It must start once on PostgreSQL to create the schema."
[ -z "$(k get clusters.postgresql.cnpg.io "$CLUSTER" -o jsonpath="{.metadata.annotations.homelab\.harish2k01\.in/sqlite-migrated}")" ] \
  || die "$CLUSTER is already marked as migrated ($MARKER). Refusing to load the data twice."
[ "$(k get clusters.postgresql.cnpg.io "$CLUSTER" -o jsonpath='{.status.readyInstances}')" -ge 1 ] 2>/dev/null \
  || die "Cluster $CLUSTER has no ready instance"
PRIMARY=$(k get clusters.postgresql.cnpg.io "$CLUSTER" -o jsonpath='{.status.currentPrimary}')
DATABASE=$(k get clusters.postgresql.cnpg.io "$CLUSTER" -o jsonpath='{.spec.bootstrap.initdb.database}')
PVC=$(k get deploy "$RELEASE" -o jsonpath='{.spec.template.spec.volumes[?(@.name=="config")].persistentVolumeClaim.claimName}')
[ -n "$PVC" ] || die "Could not find the config PVC of $RELEASE"
SELECTOR=$(k get deploy "$RELEASE" -o go-template='{{range $k, $v := .spec.selector.matchLabels}}{{$k}}={{$v}},{{end}}')
SELECTOR=${SELECTOR%,}

psql_primary() { k exec -i "$PRIMARY" -c postgres -- psql -v ON_ERROR_STOP=1 -tA -d "$DATABASE" "$@"; }
TABLES=$(psql_primary -c "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public'")
[ "$TABLES" -gt 0 ] || die "$DATABASE has no tables yet; let $RELEASE start on PostgreSQL first"
EXISTING=$(psql_primary -c "SELECT count(*) FROM \"$GUARD_TABLE\"")
[ "$EXISTING" = "0" ] || die "\"$GUARD_TABLE\" already has $EXISTING rows in $DATABASE. Something wrote to the new database; loading would create duplicates."

cat <<EOF

  Release:      $RELEASE ($NAMESPACE)
  SQLite file:  $PVC:/$SQLITE  (read-only copy)
  Target:       $CLUSTER / database $DATABASE ($TABLES tables, primary $PRIMARY)
  pgloader:     $PGLOADER_IMAGE
  Downtime:     $RELEASE is stopped until the load finishes.
EOF
if ! $ASSUME_YES; then
  read -r -p "Type '$RELEASE' to continue: " answer
  [ "$answer" = "$RELEASE" ] || die "Aborted; nothing changed."
fi

# --- Stop the app -----------------------------------------------------------
SYNC_POLICY="{}"
$USE_ARGOCD && SYNC_POLICY=$(kubectl -n "$ARGOCD_NAMESPACE" get application "$RELEASE" -o jsonpath='{.spec.syncPolicy}')
restore_sync() {
  $USE_ARGOCD || return 0
  say "Restoring ArgoCD auto-sync for $RELEASE"
  kubectl -n "$ARGOCD_NAMESPACE" patch application "$RELEASE" --type merge -p "{\"spec\":{\"syncPolicy\":$SYNC_POLICY}}" >/dev/null
}
on_failure() {
  cat >&2 <<EOF

The migration of $RELEASE did not finish. $RELEASE is scaled to 0 and ArgoCD
auto-sync is paused. The SQLite file in /config is unchanged.
  Logs:      kubectl -n $NAMESPACE logs job/$JOB --all-containers
  Roll back: remove database.cnpg from charts/$RELEASE/values.yaml in git, then
             kubectl -n $ARGOCD_NAMESPACE patch application $RELEASE --type merge -p '{"spec":{"syncPolicy":$SYNC_POLICY}}'
  Retry:     delete the Cluster (kubectl -n $NAMESPACE delete cluster $CLUSTER), restore
             auto-sync as above so ArgoCD recreates it, wait for $RELEASE to start, then rerun.
EOF
}
STOPPED=false
FINISHED=false
trap 'if $STOPPED && ! $FINISHED; then on_failure; fi' EXIT

say "Pausing ArgoCD auto-sync and stopping $RELEASE"
$USE_ARGOCD && kubectl -n "$ARGOCD_NAMESPACE" patch application "$RELEASE" --type json -p '[{"op":"remove","path":"/spec/syncPolicy/automated"}]' >/dev/null
STOPPED=true
k scale deploy "$RELEASE" --replicas=0 >/dev/null
k wait --for=delete pod -l "$SELECTOR" --timeout=300s >/dev/null 2>&1 || true
[ -z "$(k get pods -l "$SELECTOR" -o name)" ] || die "$RELEASE pods are still running"

# --- Load -------------------------------------------------------------------
KEEP_SQL="ARRAY[]::text[]"
[ -z "$KEEP_TABLES" ] || KEEP_SQL="ARRAY['${KEEP_TABLES// /\',\'}']::text[]"
say "Emptying rows seeded by $RELEASE (keeping: ${KEEP_TABLES:-none})"
psql_primary <<SQL
DO \$\$
DECLARE stmt text;
BEGIN
  SELECT 'TRUNCATE ' || string_agg(format('%I.%I', schemaname, tablename), ', ')
    INTO stmt FROM pg_tables
    WHERE schemaname = 'public' AND tablename <> ALL ($KEEP_SQL);
  IF stmt IS NOT NULL THEN EXECUTE stmt; END IF;
END \$\$;
SQL

say "Running pgloader"
k delete job "$JOB" --ignore-not-found >/dev/null
ARGS=(--with "quote identifiers" --with "data only" --with "prefetch rows = 100" --with "batch size = 1MB" "${EXTRA_ARGS[@]}" "/work/$(basename "$SQLITE")" "postgresql://\$(PGUSER):\$(PGPASSWORD)@${CLUSTER}-rw:5432/${DATABASE}")
ARGS_YAML=""
for a in "${ARGS[@]}"; do ARGS_YAML+="            - '${a//\'/\'\'}'"$'\n'; done
COMMAND_YAML=""
[ -n "$PGLOADER_COMMAND" ] && COMMAND_YAML="          command: ['$PGLOADER_COMMAND']"
k apply -f - >/dev/null <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  name: $JOB
  labels:
    app.kubernetes.io/name: sqlite-to-cnpg
    app.kubernetes.io/instance: $RELEASE
spec:
  backoffLimit: 0
  ttlSecondsAfterFinished: 604800
  template:
    metadata:
      labels:
        app.kubernetes.io/name: sqlite-to-cnpg
        app.kubernetes.io/instance: $RELEASE
    spec:
      restartPolicy: Never
      initContainers:
        - name: copy-sqlite
          image: busybox:1.36
          command: ['sh', '-c', 'cp -v /source/$SQLITE* /work/ && ls -la /work']
          securityContext:
            allowPrivilegeEscalation: false
            capabilities: {drop: [ALL]}
            seccompProfile: {type: RuntimeDefault}
          volumeMounts:
            - {name: source, mountPath: /source, readOnly: true}
            - {name: work, mountPath: /work}
      containers:
        - name: pgloader
          image: $PGLOADER_IMAGE
          securityContext:
            allowPrivilegeEscalation: false
            capabilities: {drop: [ALL]}
            seccompProfile: {type: RuntimeDefault}
$COMMAND_YAML
          args:
$ARGS_YAML          env:
            - name: PGUSER
              valueFrom: {secretKeyRef: {name: ${CLUSTER}-app, key: username}}
            - name: PGPASSWORD
              valueFrom: {secretKeyRef: {name: ${CLUSTER}-app, key: password}}
          volumeMounts:
            - {name: work, mountPath: /work}
      volumes:
        - name: source
          persistentVolumeClaim: {claimName: $PVC, readOnly: true}
        - name: work
          emptyDir: {}
EOF
if ! k wait --for=condition=complete "job/$JOB" --timeout=1800s >/dev/null 2>&1; then
  k logs "job/$JOB" --all-containers --tail=200 || true
  die "pgloader Job failed or timed out"
fi
LOGS=$(k logs "job/$JOB" -c pgloader)
printf '%s\n' "$LOGS" | tail -60
if printf '%s\n' "$LOGS" | grep -Eq '^[^ ]+ FATAL '; then
  die "pgloader reported a fatal error (see above)"
fi
# Per-table summary lines look like:   "Series"   0   3   11.6 kB   0.268s
FAILED_TABLES=$(printf '%s\n' "$LOGS" | awk -v keep=" $KEEP_TABLES " '
  /^ *"[^"]+" +[0-9]+ / {
    name = $1; gsub(/"/, "", name)
    if ($2 > 0 && index(keep, " " name " ") == 0) print name
  }')
[ -z "$FAILED_TABLES" ] || die "pgloader reported errors for: $(echo $FAILED_TABLES)"
EXPECTED=$(printf '%s\n' "$LOGS" | awk '/^ *"[^"]+" +[1-9][0-9]* / { gsub(/"/, "", $1); print $1 }')
[ -z "$EXPECTED" ] || echo "Kept PostgreSQL migration history in: $(echo $EXPECTED) (expected duplicate-key errors)"
# The completed pod would otherwise keep a reference to the config PVC.
k delete job "$JOB" --wait=false >/dev/null

say "Resetting sequences to MAX(id) + 1"
psql_primary <<'SQL'
DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT n.nspname AS schema, s.relname AS seq, t.relname AS tbl, a.attname AS col
    FROM pg_class s
    JOIN pg_namespace n ON n.oid = s.relnamespace
    JOIN pg_depend d ON d.objid = s.oid AND d.classid = 'pg_class'::regclass AND d.refclassid = 'pg_class'::regclass
    JOIN pg_class t ON t.oid = d.refobjid
    JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum = d.refobjsubid
    WHERE s.relkind = 'S' AND n.nspname = 'public'
  LOOP
    EXECUTE format('SELECT setval(%L, COALESCE((SELECT MAX(%I) FROM %I.%I), 0) + 1, false)',
                   quote_ident(r.schema) || '.' || quote_ident(r.seq), r.col, r.schema, r.tbl);
  END LOOP;
END $$;
SQL

# --- Start the app ----------------------------------------------------------
FINISHED=true
k annotate clusters.postgresql.cnpg.io "$CLUSTER" "$MARKER=$(date -u +%Y-%m-%dT%H:%M:%SZ)" --overwrite >/dev/null
if ! $START_APP; then
  say "Data loaded; $RELEASE left scaled to 0 (--no-start)"
  exit 0
fi
restore_sync
k scale deploy "$RELEASE" --replicas=1 >/dev/null
k rollout status deploy "$RELEASE" --timeout=600s
say "$RELEASE now runs on $CLUSTER with the migrated data. Check the UI before migrating the next app."
