# Homelab Ops

GitOps configuration for a self-hosted Kubernetes homelab, using Argo CD, Helm,
and Kustomize to manage infrastructure, platform services, and applications.

The stack includes Traefik and Gateway API, MetalLB, Longhorn and NFS storage,
CloudNativePG, cert-manager, Sealed Secrets, Prometheus, Grafana, Loki, Alloy,
Vector (Talos system logs), and repository-scoped GitHub Actions runners.

## Repository layout

| Path | Contents |
|---|---|
| [`argocd-apps/`](argocd-apps/) | Argo CD Application definitions, synced by the root Application |
| [`bootstrap/`](bootstrap/) | The root Application (applied once by hand) |
| [`charts/`](charts/) | One folder per application: Helm values, local charts, and the application's extra resources |
| [`.github/`](.github/) | PR previews, validation, and image-version updates |

Resources that an upstream chart does not create, such as sealed secrets, routes and
volumes, live next to the application's `values.yaml` and are listed in a
`kustomization.yaml`. An Application reads `values.yaml` for the chart and the same
folder as a Kustomize source; Kustomize applies only the files that
`kustomization.yaml` lists. [`charts/media/`](charts/media/) holds resources shared by
the media applications.

## Deploying

[`bootstrap/argocd-apps.yaml`](bootstrap/argocd-apps.yaml) is the root ("app of
apps") Application. It syncs every file in `argocd-apps/` with pruning, so merging to
`main` is the deploy:

| Change in `argocd-apps/` | Result after merge |
|---|---|
| Add a file | Argo CD registers the Application and syncs it |
| Change a file | The Application is updated (chart version, sources, sync policy) |
| Remove a file | The Application is deleted, and its `resources-finalizer.argocd.argoproj.io` finalizer deletes every resource it manages, including PersistentVolumeClaims. Namespaces created with `CreateNamespace=true` stay. |

Apply the root once on a new cluster: `kubectl apply -f bootstrap/argocd-apps.yaml`.
The root has no finalizer itself, so deleting the root leaves every Application and
workload running.

PRs show the resources that would be added, removed, or modified in the live
cluster. The preview only reads the cluster: GitHub Actions does not apply
manifests, register Applications, or request Argo CD syncs.

Removing an Application file deletes the Application and everything it manages, so
its preview lists every live resource that would go, and a **Deletes data** warning
names any PersistentVolumeClaims, databases, namespaces or CRDs among them. Every
Application must carry the `resources-finalizer.argocd.argoproj.io` finalizer; the
preview fails without it.

## Documentation

The [gateway configuration](charts/traefik/README.md)
describes the Cloudflare Tunnel origin, internal/public route split, and initial
migration sequence.

The [repository wiki](https://github.com/harish2k01/homelab-ops/wiki) contains the
architecture, application configuration, integrations, deployment model, and
troubleshooting reference.

- [Architecture](https://github.com/harish2k01/homelab-ops/wiki/Architecture)
- [Application catalog](https://github.com/harish2k01/homelab-ops/wiki/Application-catalog)
- [Getting started](https://github.com/harish2k01/homelab-ops/wiki/Getting-started)
- [Networking and access](https://github.com/harish2k01/homelab-ops/wiki/Networking-and-access)
- [Storage and databases](https://github.com/harish2k01/homelab-ops/wiki/Storage-and-databases)
- [Observability](https://github.com/harish2k01/homelab-ops/wiki/Observability)
- [CI and runners](https://github.com/harish2k01/homelab-ops/wiki/CI-and-runners)
- [Troubleshooting](https://github.com/harish2k01/homelab-ops/wiki/Troubleshooting)

This repository describes the homelab's own environment. The wiki explains the
configuration and dependencies involved in adapting it to another cluster.

## Personal application charts

`charts/portfolio-next`, `charts/railwatch` and `charts/firefly-mcp` are local
charts for the personal portfolio, train travel planner and Firefly III MCP server. Their Argo CD
Applications read these paths directly. `charts/portfolio-tracker` holds the hobby
tracker's chart, which has no Argo CD Application and is not deployed. These charts
are not published through the public chart catalog or Helm OCI repository. The app
container images remain in their existing GHCR repositories.

`.github/workflows/local-charts.yaml` checks these charts and their app-specific
tests. The reusable image updater already commits both `values.yaml` and local
`Chart.yaml` image metadata when called by application release workflows.
