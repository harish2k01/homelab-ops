---
icon: lucide/house
hide:
  - toc
---

# Homelab handbook

How the **olympus** cluster is built, how its services fit together, and what to
check when something breaks. Four Talos nodes, GitOps with Argo CD, and about
65 applications, from DNS to the media stack.

[:lucide-list: Application catalog](apps/catalog.md){ .md-button .md-button--primary }
[:lucide-life-buoy: Troubleshooting](troubleshooting.md){ .md-button }
[:fontawesome-brands-github: Source](https://github.com/harish2k01/homelab-ops){ .md-button }

## Something is broken

<div class="grid cards" markdown>

-   :lucide-globe:{ .lg .middle } **A website won't load**

    ---

    404, 502, TLS errors, or it works on the LAN but not publicly.

    [:octicons-arrow-right-24: Trace a request](networking.md#trace-a-request)

-   :lucide-hard-drive:{ .lg .middle } **A pod is stuck or data is missing**

    ---

    Pending pods, volumes that won't mount, database connection errors.

    [:octicons-arrow-right-24: Storage](storage.md#when-a-pod-cannot-mount-its-volume)

-   :lucide-clapperboard:{ .lg .middle } **A download never shows up**

    ---

    Requests, indexers, imports, subtitles and playback.

    [:octicons-arrow-right-24: Media stack](apps/media/index.md)

-   :lucide-git-pull-request:{ .lg .middle } **A job is queued or a preview fails**

    ---

    Runners, caches, blocked resources in the PR preview.

    [:octicons-arrow-right-24: CI and runners](ci-and-runners.md) ·
    [Delivery](delivery.md#when-a-preview-fails)

-   :lucide-activity:{ .lg .middle } **A dashboard shows "No data"**

    ---

    Missing targets, logs that stopped arriving, alerts that never fire.

    [:octicons-arrow-right-24: Observability](observability.md)

-   :lucide-key-round:{ .lg .middle } **A Secret is missing or rejected**

    ---

    SealedSecrets that won't decrypt and credentials that expired.

    [:octicons-arrow-right-24: Secrets](secrets.md#when-a-secret-is-missing)

</div>

The general method is in [Troubleshooting](troubleshooting.md): find the
smallest boundary that fails, keep the first error, and only then change things.

## Learn the platform

<div class="grid cards" markdown>

-   :lucide-blocks: [**Architecture**](architecture.md): machines, request paths, how Git becomes workloads
-   :lucide-network: [**Networking**](networking.md): DNS, MetalLB, the two Traefik gateways, Cloudflare Tunnel, Tailscale
-   :lucide-database: [**Storage**](storage.md): Longhorn, NFS, PostgreSQL, and what is (not) backed up
-   :lucide-shield-check: [**Secrets**](secrets.md): Sealed Secrets and who is allowed to do what
-   :lucide-chart-line: [**Observability**](observability.md): metrics, logs, dashboards, alerts, disk health
-   :lucide-git-merge: [**Delivery**](delivery.md): how a merge deploys, and the PR preview
-   :lucide-workflow: [**CI and runners**](ci-and-runners.md): self-hosted runners and their caches

</div>

!!! tip "Reading this when the cluster is down"
    These pages are plain Markdown in the
    [`docs/` folder](https://github.com/harish2k01/homelab-ops/tree/main/docs)
    of the repository, so GitHub shows them even when this site or the cluster
    is unreachable.

## Keeping these pages current

Docs change in the same pull request as the configuration they describe. When a
PR changes how something works (a new route, a new volume, a different data
path), update the matching page here. Do not copy chart versions, image tags or
live status into the pages: link to the file in `argocd-apps/` or `charts/`
instead. The [catalog](apps/catalog.md) is generated from `argocd-apps/` on every
build.
