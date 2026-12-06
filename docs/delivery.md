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
| `charts/<app>/templates/` | Charts maintained in this repository (portfolio-next, portfolio-tracker, railwatch, firefly-mcp, smartctl-exporter, ...) |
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
| Removed file in `argocd-apps/` | The root deletes the Application and its finalizer deletes **everything it manages**, including PVCs and databases. Namespaces created with `CreateNamespace=true` stay |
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

There is no approval step after merge. The required `preview` check is the
review gate: read the comment before merging.

## Adding an application

1. Create `charts/<app>/values.yaml`, plus any SealedSecrets and extra manifests
   with a `kustomization.yaml` listing them.
2. Add `argocd-apps/<app>.yaml` with the finalizer, destination namespace,
   automated sync (prune and self-heal) and `CreateNamespace=true` if needed.
3. For a web UI, add an `httpRoutes.internal` entry with a
   `*.k8s.harish2k01.xyz` name. Add `httpRoutes.external` only if it should be
   public, and make sure Cloudflare Access or the app's own login protects it.
4. Add a page or a section under `docs/apps/` if the app has state, a non-obvious
   data path, or a way of failing worth writing down.
5. Open the PR, read the preview, merge.

## Removing an application

Removing a file deletes the Application and everything it manages, so the
preview treats it as destructive:

- Every managed resource is listed as **removed**, with a notice explaining the
  cascade.
- PVCs, PVs, Namespaces, CRDs, StatefulSets and CNPG Clusters raise a
  **⚠️ Deletes data** banner.
- A **rename** (one file removed, another added that renders the same resources)
  hands the resources over instead of deleting them.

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
back to `argocd-apps/` deploys them again.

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

## When a preview fails

**A resource is Blocked.** One resource was rejected by the dry-run (an immutable
StatefulSet field, a schema or admission error) while the others compared fine.
The check fails, but the verified changes stay visible. A separate **Rendered
intent** section shows what the field change would have been. A StatefulSet
`volumeClaimTemplates` change needs a PVC resize or migration; CI does neither.
Do not delete a claim to make the preview green.

**Connection drops or timeouts.** Check whether `argocd-server` was OOM-killed
during the comparison:

```sh
kubectl -n argocd get pod -l app.kubernetes.io/name=argocd-server \
  -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.status.containerStatuses[0].lastState}{"\n"}{end}'
kubectl -n argocd top pod -l app.kubernetes.io/name=argocd-server
```

Do not keep re-running previews while the same memory limit is still killing it.

**Kubernetes refuses an RBAC object in the dry-run.** The dry-run runs as the
`argocd-server` ServiceAccount, not the application controller, and Kubernetes'
escalation checks apply to dry-runs too. These should all print `yes`:

```sh
for v in escalate bind; do for r in clusterroles roles; do
  kubectl auth can-i $v $r --as=system:serviceaccount:argocd:argocd-server
done; done
```

**A change does not reach the cluster after merge.** Look at the Application,
not the workflow:

```sh
kubectl -n argocd get applications
kubectl -n argocd describe application <name>     # Conditions and last operation
kubectl -n argocd logs deploy/argocd-repo-server --tail=100
```

`ComparisonError` is about fetching or rendering the chart. `OutOfSync` with a
healthy app is about convergence: look at which fields stay different and who
owns them before adding an ignore rule. `Degraded` is about the workload itself.
A manual `kubectl edit` is reverted by self-heal; fix it in Git.

The Argo CD UI is `argocd.k8s.harish2k01.xyz`. Traefik terminates TLS and talks
plain HTTP to `argocd-server` (`server.insecure: true` is deliberate).

Configuration: [root Application](https://github.com/harish2k01/homelab-ops/blob/main/bootstrap/argocd-apps.yaml),
[Argo CD values](https://github.com/harish2k01/homelab-ops/blob/main/charts/argocd/values.yaml),
[preview workflow](https://github.com/harish2k01/homelab-ops/blob/main/.github/workflows/gitops-pr-preview.yaml),
[preview scripts](https://github.com/harish2k01/homelab-ops/tree/main/.github/scripts).
