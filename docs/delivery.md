---
icon: lucide/git-merge
---

# Delivery: from pull request to cluster

**Merging to `main` is the deploy.** GitHub Actions shows what a pull request
would change in the live cluster, but it never applies, syncs or deletes
anything. Argo CD pulls `main` and does the rest.

```mermaid
flowchart TD
    PR[Pull request] --> Preview[GitOps PR Preview]
    Preview --> Comment[Comment: added / removed / modified / blocked]
    PR --> Merge[Merge to main]
    Merge --> Root[Root Application argocd-apps]
    Root -->|add / update / prune| Apps[Child Applications]
    Merge --> Src[Charts and values each Application tracks]
    Apps --> Sync[Each Application auto-syncs]
    Src --> Sync
    Sync --> K8s[Kubernetes and operators]
```

## Repository layout

| Path | Contents |
|---|---|
| `bootstrap/argocd-apps.yaml` | The root Application. Applied once by hand; nothing syncs it |
| `argocd-apps/` | One Application per file: chart, version, sources, namespace, sync policy |
| `charts/<app>/values.yaml` | Helm values for that app |
| `charts/<app>/*.yaml` + `kustomization.yaml` | Extra resources the chart does not make: SealedSecrets, routes, database clusters, static volumes, monitors |
| `charts/<app>/templates/` | Charts maintained in this repository (portfolio-next, portfolio-v3, railwatch, firefly-mcp, smartctl-exporter, ...) |
| `charts/media/` | The shared media library volume and media database |
| `.github/` | PR preview, validation and the image-version updater |
| `docs/` | This handbook |

When reading an app, open its Application first: it says which chart and version
are used, and whether values come from `$values`, a local chart or another repo.
Large `values.yaml` files often contain the full upstream defaults; commented
lines are not active settings.

## What happens after merge

| Change | Result |
|---|---|
| Values, templates or manifests an Application tracks | That Application syncs them (prune and self-heal are on) |
| An Application file's chart version, sources or destination | The root updates the Application, which then syncs |
| New file in `argocd-apps/` | The root creates the Application, which deploys |
| Removed file in `argocd-apps/` | The root deletes the Application and its finalizer deletes everything it manages, including PVCs and database clusters, except resources marked `Delete=false`. Namespaces created with `CreateNamespace=true` stay |
| `bootstrap/argocd-apps.yaml` | Nothing happens until you run `kubectl apply -f bootstrap/argocd-apps.yaml` |

Every file in `argocd-apps/` must carry the resources finalizer, or the preview
fails:

```yaml
metadata:
  name: example
  namespace: argocd
  finalizers:
    - resources-finalizer.argocd.argoproj.io
```

The root itself has no finalizer, so `kubectl delete application argocd-apps`
leaves every child and workload running. It ignores live `metadata.finalizers`
on its children, because Argo CD adds `pre-delete`/`post-delete` finalizers to
Applications whose charts have delete hooks (Longhorn, for example). Without
that, the root would strip them and skip the cleanup hooks.

There is no approval step after merge, so read the preview comment before merging. New image
versions of the portfolio sites and RailWatch skip the PR: the
[image updater](ci-and-runners.md#image-releases) commits them straight to `main`.

## Adding an application

1. Create `charts/<app>/values.yaml`, plus any SealedSecrets and extra manifests
   with a `kustomization.yaml` listing them.
2. Add `argocd-apps/<app>.yaml` with the finalizer, destination namespace,
   automated sync (prune and self-heal) and `CreateNamespace=true` if needed.
3. For a web UI, add an `httpRoutes.internal` entry with a
   `*.k8s.harish2k01.xyz` name. Add `httpRoutes.external` only if it should be
   public. [Cloudflare Access](networking.md#cloudflare-access) covers it by default.
4. Add a page or a section under `docs/apps/` if the app has state, a non-obvious
   data path, or a way of failing worth writing down.
5. To keep the app's data, [turn on its backup](backups.md#choosing-what-to-back-up). Nothing is backed
   up by default.
6. Open the PR, read the preview, merge.

## Removing an application

Removing a file deletes the Application and everything it manages, so the
preview treats it as destructive:

- Every managed resource is listed as **removed**, with a notice explaining the
  cascade.
- PVCs, PVs, Namespaces, CRDs, StatefulSets and CNPG Clusters raise a
  **⚠️ Deletes data** banner.
- A **rename** (one file removed, another added that renders the same resources)
  hands the resources over instead of deleting them.

These resources are marked `Delete=false` and stay until you delete them by hand: the database
clusters `media-postgres`, `speedtest-tracker-cnpg` and `vaultwarden-postgres`, Ghost's MySQL
and content volume, and the claims `firefly-mcp-data` and `data-karakeep-0`. For any other claim, the Longhorn volume
itself is kept (reclaim policy Retain), except Prometheus's.

Before retiring an app with data, copy the data, merge the removal, and watch
the deletion finish:

```sh
kubectl -n argocd get application <name>     # gone once the finalizer is done
kubectl get all,pvc -n <namespace>
```

To retire an Application but **keep** its workloads, remove the finalizer from
the live object first, then merge the file removal:

```sh
kubectl -n argocd patch application <name> --type json \
  -p '[{"op":"remove","path":"/metadata/finalizers"}]'
```

Retired apps keep their chart folders in `charts/` for reference (for example
`external-secrets-operator`, `hashicorp-vault`, `ingress-nginx`, `jellyfin`,
`grafana-dashboards`, `portfolio-dev`, `portfolio-tracker`). Adding their file
back to `argocd-apps/` deploys them again, with new empty volumes.

## The PR preview

`GitOps PR Preview` runs on every PR from a branch in this repository, on
`homelab-ops-runner`. Fork PRs get a GitHub-hosted check without cluster access.

1. It checks the PR head is current, then builds a temporary merge with the base.
2. A local plan finds which Applications the change affects. With none (docs,
   workflows, scripts), it says so and stops without touching the cluster.
   Changes under `argocd-apps/`, `charts/`, `infra/` or `manifests/` that map to
   no Application fail instead of passing as "no change".
3. For affected Applications it renders the **proposed** chart and values,
   then asks Argo CD for a server-side dry-run against the live resources.
   API defaults therefore do not show up as removals, and pruning is included.
4. The comment lists, per Application, resources **added**, **removed**,
   **modified** (a compact field diff) and **blocked**. Secret values are
   redacted, but a changed Secret still counts as a change.

New resources, including every resource of a new Application, are shown as
rendered YAML. They are not checked by admission, so they can still fail after
merge. The **Full diff** artifact (kept 7 days) has the redacted rendered
resources and resolved source versions.

The comparison is against the cluster at that moment, drift included. If Argo
CD already applied the same state, the preview can show no change.

Supported sources: Helm repository and OCI charts, local charts (dependencies
from `Chart.lock`), multi-source Applications with `$values`, Git sources,
plain directories and Kustomize. Plugins and Jsonnet fail on purpose. Changing
an Application's destination, project or `ignoreDifferences` cannot be predicted
under the old live policy, so the preview reports it explicitly.

### Credentials

| Name | Kind | Purpose |
|---|---|---|
| `ARGOCD_SERVER` | Repo secret | Argo CD endpoint |
| `ARGOCD_AUTH_TOKEN` | Repo secret | Read-only `gitops-preview` account |
| `FRIDAY_PA_APP_ID`, `FRIDAY_PA_PRIVATE_KEY` | Repo secrets | Posting the comment |
| `ARGOCD_CORE`, `ARGOCD_GRPC_WEB`, `ARGOCD_INSECURE`, `ARGOCD_PLAINTEXT` | Optional repo variables | Argo CD client options |
| `GITOPS_KUBE_VERSION`, `GITOPS_API_VERSIONS` | Optional repo variables | Override capability discovery |

## Useful commands

```sh
# Every Application with sync and health
kubectl -n argocd get applications

# Conditions and last sync result of one Application
kubectl -n argocd describe application <name>

# Ask Argo CD to re-read Git and the chart now
kubectl -n argocd annotate application <name> argocd.argoproj.io/refresh=hard --overwrite

# Apply the root Application (only after changing bootstrap/argocd-apps.yaml)
kubectl apply -f bootstrap/argocd-apps.yaml

# Render a Kustomize folder locally, as Argo CD would
kubectl kustomize charts/media

# Run the preview's tests locally
python -m pip install -r .github/scripts/requirements-gitops.txt
python -m unittest discover -s .github/scripts -p 'test_gitops*.py'
```

Configuration: [root Application](https://github.com/harish2k01/homelab-ops/blob/main/bootstrap/argocd-apps.yaml),
[Argo CD values](https://github.com/harish2k01/homelab-ops/blob/main/charts/argocd/values.yaml),
[preview workflow](https://github.com/harish2k01/homelab-ops/blob/main/.github/workflows/gitops-pr-preview.yaml),
[preview scripts](https://github.com/harish2k01/homelab-ops/tree/main/.github/scripts).
