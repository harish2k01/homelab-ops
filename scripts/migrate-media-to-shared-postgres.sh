#!/usr/bin/env bash
# Move the media applications from their own CloudNativePG clusters
# (<release>-cnpg) to the shared media-postgres cluster.
#
# Usage:
#   scripts/migrate-media-to-shared-postgres.sh copy   [release...] [--yes] [--replace]
#   scripts/migrate-media-to-shared-postgres.sh resume [release...]
#   release: sonarr sonarranime radarr radarr4k prowlarr bazarr bazarr4k seerr
#            (default: all of them)
#
# copy    Pauses ArgoCD auto-sync for each application, scales it to 0, dumps
#         each of its databases from <release>-cnpg (pg_dump -Fc), keeps the dump
#         under backups/, restores it into media-postgres as the application's
#         role, and compares the row count of every table. The applications stay
#         stopped. The old clusters are only read.
#         --replace  empty a target database that already has tables (a rerun
#                    after the applications ran on their old cluster again)
#
# resume  Restores each application's ArgoCD sync policy and waits for it to
#         start. Whatever charts/<release>/values.yaml says on main decides
#         which database it connects to:
#           - after the values switch to media-postgres is merged, the
#             applications start on the shared cluster and ArgoCD prunes the
#             old <release>-cnpg clusters (their volumes are retained);
#           - before it is merged, this is the rollback: the applications start
#             on their old clusters, unchanged.
set -euo pipefail
export MSYS_NO_PATHCONV=1  # Git Bash on Windows: keep container paths intact

NAMESPACE=media
ARGOCD_NAMESPACE=argocd
TARGET=media-postgres
SYNC_ANNOTATION=homelab.harish2k01.in/paused-sync-policy
COPIED_ANNOTATION=homelab.harish2k01.in/copied-to-media-postgres
ALL=(sonarr sonarranime radarr radarr4k prowlarr bazarr bazarr4k seerr)
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BACKUP_DIR="$REPO_ROOT/../backups/media-postgres-$(date +%Y%m%d)"

# source-database:target-database pairs for each release; the owner is the release.
databases() {
  case "$1" in
    sonarr)      echo "sonarr-main:sonarr-main sonarr-log:sonarr-log" ;;
    sonarranime) echo "sonarr-main:sonarranime-main sonarr-log:sonarranime-log" ;;
    radarr)      echo "radarr-main:radarr-main radarr-log:radarr-log" ;;
    radarr4k)    echo "radarr-main:radarr4k-main radarr-log:radarr4k-log" ;;
    prowlarr)    echo "prowlarr-main:prowlarr-main prowlarr-log:prowlarr-log" ;;
    bazarr)      echo "bazarr:bazarr" ;;
    bazarr4k)    echo "bazarr:bazarr4k" ;;
    seerr)       echo "seerr:seerr" ;;
    *) return 1 ;;
  esac
}

COMMAND=${1:-}; shift || true
RELEASES=()
ASSUME_YES=false
REPLACE=false
while [ $# -gt 0 ]; do
  case "$1" in
    --yes) ASSUME_YES=true ;;
    --replace) REPLACE=true ;;
    -h|--help) sed -n '2,29p' "$0"; exit 0 ;;
    *) databases "$1" >/dev/null || { echo "Unknown release '$1'" >&2; exit 2; }; RELEASES+=("$1") ;;
  esac
  shift
done
[ ${#RELEASES[@]} -gt 0 ] || RELEASES=("${ALL[@]}")
case "$COMMAND" in copy|resume) ;; *) sed -n '4,8p' "$0"; exit 2 ;; esac

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
k() { kubectl -n "$NAMESPACE" "$@"; }
argo_app() { kubectl -n "$ARGOCD_NAMESPACE" "$@"; }
primary_of() { k get clusters.postgresql.cnpg.io "$1" -o jsonpath='{.status.currentPrimary}'; }
psql_on() { local pod=$1 db=$2; shift 2; k exec -i "$pod" -c postgres -- psql -v ON_ERROR_STOP=1 -tA -d "$db" "$@"; }

# One "table|rows" line per table in the public schema, sorted.
ROW_COUNTS_SQL="SELECT table_name || '|' || (xpath('/row/c/text()', query_to_xml(format('SELECT count(*) AS c FROM public.%I', table_name), false, true, '')))[1]::text FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE' ORDER BY table_name"

# --- resume -----------------------------------------------------------------
if [ "$COMMAND" = resume ]; then
  # Run git from the checkout: with MSYS_NO_PATHCONV set, Git for Windows
  # cannot resolve an MSYS path passed to -C.
  (cd "$REPO_ROOT" && git fetch -q origin main) || true
  for r in "${RELEASES[@]}"; do
    policy=$(argo_app get application "$r" -o jsonpath="{.metadata.annotations.homelab\.harish2k01\.in/paused-sync-policy}")
    if [ -z "$policy" ]; then echo "$r: auto-sync was not paused by this script; skipping"; continue; fi
    if (cd "$REPO_ROOT" && git show "origin/main:charts/$r/values.yaml" 2>/dev/null) | grep -q "${TARGET}-rw"; then
      say "$r: starting on $TARGET (values on main point at ${TARGET}-rw)"
    else
      say "$r: starting on its old cluster ${r}-cnpg (values on main are unchanged)"
    fi
    argo_app patch application "$r" --type merge -p "{\"spec\":{\"syncPolicy\":$policy}}" >/dev/null
    argo_app annotate application "$r" "$SYNC_ANNOTATION-" argocd.argoproj.io/refresh=normal --overwrite >/dev/null
  done
  for r in "${RELEASES[@]}"; do
    printf '%s: ' "$r"
    if k rollout status deploy "$r" --timeout=600s >/dev/null 2>&1; then
      host=$(k get deploy "$r" -o yaml | grep -o "[a-z0-9-]*-rw[a-z0-9.-]*" | head -1)
      echo "running (${host:-database host not found in the spec})"
    else
      echo "not available after 10 minutes; check kubectl -n $NAMESPACE get pods"
    fi
  done
  exit 0
fi

# --- copy: preflight (no changes yet) ---------------------------------------
say "Checking $TARGET"
[ "$(k get clusters.postgresql.cnpg.io "$TARGET" -o jsonpath='{.status.phase}')" = "Cluster in healthy state" ] \
  || die "$TARGET is not healthy (kubectl -n $NAMESPACE get cluster $TARGET)"
TARGET_PRIMARY=$(primary_of "$TARGET")
for r in "${RELEASES[@]}"; do
  [ "$(psql_on "$TARGET_PRIMARY" postgres -c "SELECT count(*) FROM pg_roles WHERE rolname = '$r' AND rolcanlogin")" = 1 ] \
    || die "Role $r does not exist in $TARGET yet (are the media-postgres-$r secrets applied?)"
  for pair in $(databases "$r"); do
    dst=${pair#*:}
    [ "$(psql_on "$TARGET_PRIMARY" postgres -c "SELECT count(*) FROM pg_database d JOIN pg_roles o ON o.oid = d.datdba WHERE d.datname = '$dst' AND o.rolname = '$r'")" = 1 ] \
      || die "Database $dst owned by $r does not exist in $TARGET yet"
    tables=$(psql_on "$TARGET_PRIMARY" "$dst" -c "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public'")
    if [ "$tables" != 0 ] && ! $REPLACE; then
      die "$TARGET/$dst already has $tables tables. Rerun with --replace to empty it first."
    fi
  done
  argo_app get application "$r" >/dev/null || die "ArgoCD Application $r not found"
  [ "$(k get clusters.postgresql.cnpg.io "${r}-cnpg" -o jsonpath='{.status.readyInstances}')" -ge 1 ] 2>/dev/null \
    || die "Source cluster ${r}-cnpg has no ready instance"
done

cat <<EOF

  Applications: ${RELEASES[*]}
  From:         <release>-cnpg (read only)
  To:           $TARGET (primary $TARGET_PRIMARY)$($REPLACE && echo ", emptying databases that have tables")
  Dumps kept:   $BACKUP_DIR
  Downtime:     the applications stay stopped until you run "resume".
EOF
if ! $ASSUME_YES; then
  read -r -p "Type 'copy' to continue: " answer
  [ "$answer" = copy ] || die "Aborted; nothing changed."
fi
mkdir -p "$BACKUP_DIR"

trap 'printf "\nThe copy did not finish. Stopped applications stay stopped; run \"%s resume\" to start them on their old clusters.\n" "$0" >&2' ERR

# --- copy: stop the applications --------------------------------------------
for r in "${RELEASES[@]}"; do
  if [ -z "$(argo_app get application "$r" -o jsonpath="{.metadata.annotations.homelab\.harish2k01\.in/paused-sync-policy}")" ]; then
    policy=$(argo_app get application "$r" -o jsonpath='{.spec.syncPolicy}')
    argo_app annotate application "$r" "$SYNC_ANNOTATION=$policy" --overwrite >/dev/null
    argo_app patch application "$r" --type json -p '[{"op":"remove","path":"/spec/syncPolicy/automated"}]' >/dev/null 2>&1 || true
  fi
  k scale deploy "$r" --replicas=0 >/dev/null
  echo "Stopped $r (auto-sync paused)"
done
for r in "${RELEASES[@]}"; do
  selector=$(k get deploy "$r" -o go-template='{{range $k, $v := .spec.selector.matchLabels}}{{$k}}={{$v}},{{end}}')
  k wait --for=delete pod -l "${selector%,}" --timeout=300s >/dev/null 2>&1 || true
  [ -z "$(k get pods -l "${selector%,}" -o name)" ] || die "$r pods are still running"
done

# --- copy: dump, restore, compare -------------------------------------------
failed=()
for r in "${RELEASES[@]}"; do
  source_primary=$(primary_of "${r}-cnpg")
  for pair in $(databases "$r"); do
    src=${pair%%:*} dst=${pair#*:}
    file="${dst}.dump"
    remote="/var/lib/postgresql/data/migrate-${file}"
    say "$r: ${r}-cnpg/$src -> $TARGET/$dst"

    k exec "$source_primary" -c postgres -- pg_dump -Fc --no-owner --no-acl -d "$src" -f "$remote"
    # kubectl cp needs a relative local path: it misreads drive letters and MSYS paths.
    (cd "$BACKUP_DIR" && k cp -c postgres "$source_primary:$remote" "$file" >/dev/null)
    k exec "$source_primary" -c postgres -- rm -f "$remote"

    if $REPLACE; then
      psql_on "$TARGET_PRIMARY" "$dst" -c "DROP SCHEMA public CASCADE; CREATE SCHEMA public AUTHORIZATION pg_database_owner;" >/dev/null
    fi
    (cd "$BACKUP_DIR" && k cp -c postgres "$file" "$TARGET_PRIMARY:$remote" >/dev/null)
    k exec "$TARGET_PRIMARY" -c postgres -- pg_restore --no-owner --no-acl --role="$r" --exit-on-error --single-transaction -d "$dst" "$remote"
    k exec "$TARGET_PRIMARY" -c postgres -- rm -f "$remote"

    before=$(psql_on "$source_primary" "$src" -c "$ROW_COUNTS_SQL")
    after=$(psql_on "$TARGET_PRIMARY" "$dst" -c "$ROW_COUNTS_SQL")
    if [ "$before" = "$after" ]; then
      echo "Row counts match ($(echo "$before" | wc -l | tr -d ' ') tables)"
    else
      echo "Row counts differ:"; diff <(echo "$before") <(echo "$after") || true
      failed+=("$r/$dst")
    fi
  done
  [[ " ${failed[*]} " == *" $r/"* ]] || k annotate clusters.postgresql.cnpg.io "${r}-cnpg" "$COPIED_ANNOTATION=$(date -u +%Y-%m-%dT%H:%M:%SZ)" --overwrite >/dev/null
done
trap - ERR

[ ${#failed[@]} -eq 0 ] || die "Row counts differ for: ${failed[*]}. Run \"$0 resume\" to start the applications on their old clusters."
cat <<EOF

Copied ${RELEASES[*]} into $TARGET; every table's row count matches.
The applications are stopped. Next:
  1. Merge the values change that points them at ${TARGET}-rw.
  2. Run: $0 resume ${RELEASES[*]}
To roll back instead, run step 2 without merging: they start on their old clusters.
EOF
