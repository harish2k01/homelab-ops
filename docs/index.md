# Homelab handbook

How the **olympus** cluster is built, how its services fit together, and what to
check when something breaks. These pages describe the design and how to debug it.
Exact versions and the list of what runs come from the repository itself: see
the [Application catalog](apps/catalog.md), which is generated from
`argocd-apps/` every time the site is built.

!!! tip "Reading this when the cluster is down"
    These pages are plain Markdown in the
    [`docs/` folder](https://github.com/harish2k01/homelab-ops/tree/main/docs)
    of the repository, so GitHub shows them even when this site or the cluster
    is unreachable.

## Something is broken

| Symptom | Start here |
|---|---|
| A website will not load, TLS fails, or a route returns 404/502 | [Networking: trace a request](networking.md#trace-a-request) |
| A pod stays Pending, a volume will not mount, or files disappear | [Storage](storage.md#when-a-pod-cannot-mount-its-volume) |
| A database connection fails or data must be restored | [Storage: databases](storage.md#postgresql-clusters) |
| A download finishes but import, subtitles or playback fail | [Media stack](apps/media.md) |
| A GitHub job stays queued or a PR preview fails | [CI and runners](ci-and-runners.md) · [Delivery](delivery.md#when-a-preview-fails) |
| A dashboard has no data or logs stop arriving | [Observability](observability.md) |
| An app cannot find a Secret or rejects a credential | [Secrets](secrets.md#when-a-secret-is-missing) |
| One app fails while everything else works | Its page under **Applications** |

The general method is in [Troubleshooting](troubleshooting.md): find the
smallest boundary that fails, keep the first error, and only then change things.

## Learn the platform

1. [Architecture](architecture.md): machines, request paths, how Git becomes workloads, where data lives.
2. [Networking](networking.md): DNS, MetalLB, the two Traefik gateways, certificates, Cloudflare Tunnel, Tailscale.
3. [Storage](storage.md): Longhorn, NFS, PostgreSQL clusters, and what is (not) backed up.
4. [Secrets](secrets.md): Sealed Secrets and the identities each system uses.
5. [Observability](observability.md): metrics, logs, dashboards, alerts, disk health.
6. [Delivery](delivery.md): how a merge deploys, and how the PR preview works.
7. [CI and runners](ci-and-runners.md): self-hosted GitHub Actions runners and their caches.

## Keeping these pages current

Docs change in the same pull request as the configuration they describe. When a
PR changes how something works (a new route, a new volume, a different data
path), update the matching page here. Do not copy chart versions, image tags or
live status into the pages: link to the file in `argocd-apps/` or `charts/`
instead, so the page cannot go out of date when Renovate bumps a version.
