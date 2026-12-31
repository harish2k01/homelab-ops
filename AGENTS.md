# Agent guide for homelab-ops

This repository is the GitOps source of truth for **olympus**, a four-node Talos Kubernetes
cluster (`zeus` control plane; `hermes`, `athena`, `apollo` workers). Argo CD deploys everything
here. The human-facing handbook is in [`docs/`](docs/) and published at
<https://docs.harish2k01.in/>; read the relevant page before changing a part of the cluster.

## The one rule: merging to `main` deploys

- [`bootstrap/argocd-apps.yaml`](bootstrap/argocd-apps.yaml) is the root "app of apps". It syncs
  every file in `argocd-apps/` with prune and self-heal, and every child Application auto-syncs
  its own chart and values. There is no approval step after merge.
- GitHub Actions never writes to the cluster. The required **`preview`** check (GitOps PR Preview)
  renders the proposed change and asks Argo CD for a server-side dry-run against live resources.
  It runs on the self-hosted `homelab-ops-runner` and needs the branch up to date with `main`.
- Read the preview comment before asking for a merge: resources added, removed, modified and
  **Blocked**, plus a **⚠️ Deletes data** banner when PVCs, PVs, namespaces, CRDs, StatefulSets or
  CNPG Clusters would go.
- Do not merge, enable auto-merge, or bypass the required check unless the maintainer asked in
  the current conversation. Never force-push.
- Manual `kubectl` edits are reverted by self-heal. Fix things in Git. Only
  `bootstrap/argocd-apps.yaml` is applied by hand (`kubectl apply -f bootstrap/argocd-apps.yaml`).

## Repository layout

| Path | Contents |
|---|---|
| `bootstrap/argocd-apps.yaml` | Root Application; nothing syncs it |
| `argocd-apps/<app>.yaml` | One Argo CD Application per file: chart, `targetRevision`, sources, namespace, sync policy |
| `charts/<app>/values.yaml` | Helm values for that app (check the Application's `valueFiles`) |
| `charts/<app>/*.yaml` + `kustomization.yaml` | Extra resources the chart doesn't make: SealedSecrets, HTTPRoutes, CNPG Clusters, static PVs, monitors |
| `charts/<app>/templates/` | Charts maintained here: `portfolio-next`, `portfolio-v3`, `portfolio-prod`, `railwatch`, `firefly-mcp`, `iris`, `smartctl-exporter` (and the undeployed `portfolio-tracker`) |
| `charts/media/` | The shared NFS library volume and the `media-postgres` cluster |
| `.github/workflows/`, `.github/scripts/` | PR preview, validation, image-version updater, runner image, docs site |
| `docs/`, `mkdocs.yml` | The Olympus Handbook (Zensical site). `docs/templates/` holds its HTML template |
| `docs/catalog.py` | Generates the Application catalog page at build time |
| `images/ci-runner/` | The shared self-hosted runner image |

Chart folders for retired apps (`external-secrets-operator`, `hashicorp-vault`, `ingress-nginx`,
`jellyfin`, `grafana-dashboards`, `portfolio-dev`, `portfolio-tracker`) are kept for reference.
Adding their file back to `argocd-apps/` would deploy them.

## How a change goes in

1. Branch from `main` (use a worktree if the main checkout has someone's work in progress).
2. Make the change and validate it locally (commands below).
3. Update the matching page in `docs/` in the same PR when the change alters how something works.
4. Open a PR, wait for `preview` and the other checks, read the preview comment.
5. After merge, check the result: `kubectl -n argocd get applications`, then the app's pods and
   logs. Synced and Healthy does not prove the app works.

Commit and PR titles follow the existing style:

- `chore(<app>): upgrade <chart> chart <old> → <new>` for chart upgrades (one PR per third-party chart)
- `chore: bump <apps> charts` for batched harish2k01 chart bumps
- `feat(<app>): …`, `fix(<app>): …`, `ci(…): …`, `docs: …`

PR bodies list the version range with release-note links, customizations preserved, renamed keys
handled, features turned on (and why), the rendered-diff summary, any manual, backup or rollback
steps, and `Supersedes #N` for a bot PR it replaces (don't close bot PRs).

## Applications

- **Adding:** `argocd-apps/<app>.yaml` with the
  `resources-finalizer.argocd.argoproj.io` finalizer (the preview fails without it), destination
  namespace, `automated: {prune: true, selfHeal: true}` and `CreateNamespace=true` when needed,
  plus `charts/<app>/`. Add a one-line description to `WHAT` (and a page link to `DOCS`, if one
  exists) in `docs/catalog.py`.
- **Removing** a file deletes the Application and, through the finalizer, everything it manages,
  PVCs and databases included, except resources marked `Delete=false`. Copy data out first. To retire an app but keep its workloads,
  remove the finalizer from the live Application before merging the file removal.
- **Renaming** (one file removed, one added rendering the same resources) hands resources over;
  check the preview still flags any data it would drop.

## Charts and values

- **harish2k01 charts** come from <https://charts.harish2k01.in> (also
  `oci://ghcr.io/harish2k01/helm-charts`), built in the `harish2k01/helm-charts` repo. Bump
  `targetRevision` and any pinned `image.tag` together; a pinned tag silently overrides the chart's
  default. Render the published chart with our values before opening the PR:
  `helm template <app> oci://ghcr.io/harish2k01/helm-charts/<chart> --version X -n <ns> -f charts/<app>/values.yaml`.
- **Third-party charts** keep the **complete upstream `values.yaml` for the pinned version** (all
  comments), with our customizations applied on top. On upgrade: diff old vs new upstream values,
  apply that diff to our file, resolve conflicts by hand, follow upstream's new defaults unless we
  deliberately customized a value, read every intervening release note, and compare
  `helm template` output (old chart + current values vs new chart + new values), looking for
  image, RBAC, Service, StatefulSet, PVC, selector and CRD changes. Prefer the newest stable
  release, even over the version a Renovate PR names.
- **Local charts** (`portfolio-next`, `portfolio-v3`, `railwatch`, `firefly-mcp`, …) get image updates from the
  reusable `update-version.yaml` workflow, called by each app's release; it edits `values.yaml` and
  `Chart.yaml` `appVersion`. `local-charts.yaml` lints them and runs `.github/chart-tests/`.
- **Renovate** (CronJob in the cluster) only watches `argocd-apps/**` and ignores `charts/**`.

## Chart-specific rules

- **Longhorn:** one minor at a time, no downgrades. A new minor's `.0` can be older than our
  current patch release, so compare release dates and fixes before upgrading. Snapshot volumes
  first.
- **Gateway API CRDs:** `argocd-apps/gateway-api.yaml` reads `config/crd` from
  `kubernetes-sigs/gateway-api` at a release tag. Bump it before a Traefik version that needs
  newer CRDs, as a separate PR, after checking served and storage versions and
  `kubectl apply --server-side --dry-run=server` against live routes. Never delete these CRDs:
  that deletes every route.
- **Traefik:** one Deployment serves both gateways (`traefik-gateway` internal on `10.10.10.252`,
  `traefik-external-gateway` for the Cloudflare Tunnel). See `charts/traefik/README.md`.
- **ARC:** upgrade the controller first, then every scale set straight away. The new controller
  deletes scale sets still on the old chart version, including `homelab-ops-runner`, which the
  `preview` check itself needs. Check no jobs are running before you start.
- **kube-prometheus-stack:** Grafana has one RWO volume. Keep `deploymentStrategy: RollingUpdate`
  with `maxSurge: 0, maxUnavailable: 1`; Recreate can't be switched to under server-side apply.
- **CloudNativePG operator:** an upgrade restarts every Postgres instance. Wait for all clusters
  to be healthy, then check the apps on them.
- **SonarQube:** after an image upgrade the server waits in `DB_MIGRATION_NEEDED`; back up, then
  trigger the migration.
- **Renovate chart:** follow the chart's default image tag on each upgrade, and validate the
  embedded config with the matching `renovate-config-validator`.
- **Robusta:** upstream sometimes removes actions; a playbook that disappears may be intentional.

## Networking

- Internal names are `*.k8s.harish2k01.xyz` on `traefik-gateway` (`10.10.10.252`). Public names
  (`*.harish2k01.xyz`, `harish2k01.in`) go Cloudflare Tunnel → `traefik-external` →
  `traefik-external-gateway`.
- In harish2k01 charts, `httpRoutes.internal` creates the internal route and
  `httpRoutes.external` the public one. **Never put an internal hostname on an external route.**
  Cloudflare Access covers new public names by default; `docs/networking.md` lists the exceptions.
- MetalLB's pool has two addresses (`.251` AdGuard DNS, `.252` Traefik and Syncthing) and both are
  taken; a new LoadBalancer needs an address added to the pool first.

## Secrets

- Sealed Secrets is the only way Secrets reach the cluster. Never commit, print or log a secret
  value, and never paste one into a PR, issue or doc.
- Seal against the live controller and commit only the output, then list the file in that
  folder's `kustomization.yaml`:
  `kubectl -n <ns> create secret generic <name> --from-literal=<key>=<value> --dry-run=client -o yaml | kubeseal -o yaml > charts/<app>/sealedsecret.yaml`.
  A SealedSecret only decrypts under the namespace and name it was sealed for.
- Ask the maintainer before rotating any credential.

## Data and storage

- **Databases and chosen volumes are backed up to the NAS nightly.** Databasement dumps every
  PostgreSQL, MySQL and MariaDB database, so no CNPG cluster has `spec.backup`. Longhorn backs up only
  the volumes whose claims have the two backup labels, set in the app's values file
  (`docs/backups.md`): treat any other PVC as the only copy. Check for a recent backup before
  relying on one. For a new app, ask the maintainer whether to add the labels.
- **etcd and the Sealed Secrets keys** are saved nightly by `charts/cluster-backup/`: plain manifests, with
  the scripts in `scripts/`. The key file is encrypted with the cluster CA's public certificate. Keep the
  `talosctl` and `kubectl` image tags on the cluster's versions.
- **Longhorn backup jobs** (`daily-backup`, `weekly-backup`, `monthly-backup`) are in
  `charts/longhorn/values.yaml`. They run for the `backup` group, on attached volumes, and write to
  `Vault/Backups/Volumes` on the NAS, next to Databasement's `Databases` folder. Set the labels
  `recurring-job.longhorn.io/source: enabled` and `recurring-job-group.longhorn.io/backup: enabled` in
  Git, never on the live claim or with a job. A restore makes a new volume, and its files are copied into
  the app's own claim (`docs/backups.md`).
- A new database server needs a read-only `backup` login (`charts/<app>/backup-user.yaml`), a row in
  `docs/backups.md`, and adding in Databasement's web UI by the maintainer. Name databases with
  underscores, not hyphens, which Databasement cannot restore to.
- Never delete or recreate a PVC to make a pod start, and never test against production volumes
  or databases.
- A change to a StatefulSet's `volumeClaimTemplates` is rejected (the preview shows it as
  Blocked). Resize the existing PVC or plan a migration. A claim cannot shrink in place: follow
  "Making a volume smaller" in `docs/storage.md`, or "Making a database cluster smaller" for a
  CNPG cluster, with the maintainer's go-ahead. Before choosing a size, check the used space, not
  the space on disk, and for PostgreSQL its peak, because WAL builds up over days.
- Before an upgrade that migrates data, take a logical dump (`pg_dumpall`, `mysqldump`) and/or a
  Longhorn snapshot, keep it outside the cluster, and have a rollback plan.

## Validating locally

```sh
# Render a Kustomize folder as Argo CD would
kubectl kustomize charts/<app>

# Render a chart with our values
helm template <app> <repo>/<chart> --version <x> -n <ns> -f charts/<app>/values.yaml

# Preview scripts' tests (what gitops-check.yaml runs)
python -m pip install -r .github/scripts/requirements-gitops.txt
python -m unittest discover -s .github/scripts -p 'test_gitops*.py'

# Docs: catalog + strict build (what docs.yaml runs)
python -m pip install -r .github/scripts/requirements-docs.txt
python docs/catalog.py && zensical build --strict --clean
```

## Reading the cluster

The kubectl context is `admin@olympus`. Read-only inspection is fine; anything that changes live
state needs the maintainer's go-ahead. Useful starting points:

```sh
kubectl -n argocd get applications                     # sync and health of every app
kubectl -n argocd describe application <app>           # conditions and last sync result
kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded
kubectl get httproute -A                               # every route and hostname
kubectl get clusters.postgresql.cnpg.io -A             # PostgreSQL clusters
```

Each handbook page ends with a "Useful commands" section for that area.

## Docs

- The handbook states how things are set up and how to run them. Leave out analysis, history and
  lists of gaps. Write commands for Git Bash, without a `MSYS_NO_PATHCONV=1` prefix: the home page
  covers it.
- Keep `docs/` in step with the change in the same PR. Link to files in `argocd-apps/` or
  `charts/` instead of copying chart versions, image tags or live status into pages.
- The catalog page is generated (git-ignored) and the diagram is `docs/assets/olympus-diagram.svg`.
- Don't put process notes (merge order, review history) in user-facing docs, READMEs or
  changelogs.
