---
icon: lucide/house
hide:
  - toc
---

# Olympus Handbook

How the **olympus** cluster is built and how everything in it is wired together:
four Talos nodes, GitOps with Argo CD, and about 70 applications from DNS to the
media stack.

<div class="hero-actions" markdown>

[:lucide-blocks: Architecture](architecture.md){ .md-button .md-button--primary }
[:lucide-list: Application catalog](apps/catalog.md){ .md-button }
[:fontawesome-brands-github: Source](https://github.com/harish2k01/homelab-ops){ .md-button }

</div>

<figure class="olympus-diagram" markdown>
[![Diagram of the olympus homelab: internet visitors reach the cluster through the Cloudflare tunnel and LAN or tailnet devices through AdGuard and 10.10.10.252; below are the four Talos nodes and the NAS; GitHub feeds Argo CD; and the cluster apps are grouped into ingress, GitOps, observability, media, storage and apps](assets/olympus-diagram.svg)](assets/olympus-diagram.svg)
<figcaption>The whole homelab at a glance. Select it to open full size; on a phone, swipe sideways.</figcaption>
</figure>

## Platform

<div class="grid cards" markdown>

-   :lucide-blocks:{ .lg .middle } **Architecture**

    ---

    Machines, how a request reaches an app, how Git becomes workloads, where
    data lives.

    [:octicons-arrow-right-24: Architecture](architecture.md)

-   :lucide-network:{ .lg .middle } **Networking**

    ---

    DNS, MetalLB, the internal and external Traefik gateways, certificates,
    Cloudflare Tunnel and Tailscale.

    [:octicons-arrow-right-24: Networking](networking.md)

-   :lucide-database:{ .lg .middle } **Storage**

    ---

    Longhorn, NFS libraries and PostgreSQL clusters.

    [:octicons-arrow-right-24: Storage](storage.md)

-   :lucide-archive-restore:{ .lg .middle } **Backups**

    ---

    What is backed up, restoring an app and rebuilding the cluster.

    [:octicons-arrow-right-24: Backups](backups.md)

-   :lucide-shield-check:{ .lg .middle } **Secrets**

    ---

    Sealed Secrets, sealing a new Secret, and which identity can do what.

    [:octicons-arrow-right-24: Secrets](secrets.md)

-   :lucide-chart-line:{ .lg .middle } **Observability**

    ---

    Metrics, pod and Talos logs, dashboards, alerts and disk health.

    [:octicons-arrow-right-24: Observability](observability.md)

-   :lucide-git-merge:{ .lg .middle } **Delivery and CI**

    ---

    How a merge deploys, the PR preview, and the self-hosted runners.

    [:octicons-arrow-right-24: Delivery](delivery.md) ·
    [CI and runners](ci-and-runners.md)

</div>

## Applications

<div class="grid cards" markdown>

-   :lucide-clapperboard: [**Media stack**](apps/media/index.md): requests to playback
-   :lucide-image: [**Immich**](apps/immich.md): photos and videos
-   :lucide-wallet: [**Firefly III**](apps/firefly-iii.md), [**firefly-mcp**](apps/firefly-mcp.md), [**Wallos**](apps/wallos.md): finances
-   :lucide-vault: [**Vaultwarden**](apps/vaultwarden.md): passwords
-   :lucide-folder-sync: [**Syncthing**](apps/syncthing.md) and [**FileBrowser Quantum**](apps/filebrowser-quantum.md): files
-   :lucide-music: [**Navidrome**](apps/navidrome.md): music
-   :lucide-bookmark: [**Karakeep**](apps/karakeep.md) and [**FreshRSS**](apps/freshrss.md): bookmarks and reading
-   :lucide-pen-line: [**Ghost**](apps/ghost.md), [**Portfolio**](apps/portfolio.md), [**Umami**](apps/umami.md): websites
-   :lucide-rocket: [**RailWatch**](apps/railwatch.md) and [**Iris**](apps/olympus.md): own projects
-   :lucide-wrench: [**Homepage**](apps/homepage.md), [**Headlamp**](apps/headlamp.md), [**BentoPDF**](apps/bentopdf.md), [**Databasement**](apps/databasement.md), [**ntfy**](apps/ntfy.md), [**SonarQube**](apps/sonarqube.md): tools

</div>

The full list, with sources and hostnames, is the [Application catalog](apps/catalog.md),
generated from `argocd-apps/` on every build.

!!! tip "Running the commands"
    Commands are written for Git Bash. Run this once in each window, so Git Bash does not turn
    a container path such as `/data` into a Windows path:

    ```sh
    export MSYS_NO_PATHCONV=1
    ```

    If a command with `-it` says the input device is not a TTY, put `winpty` in front of it.

This site is hosted on GitHub Pages, so it stays up when the cluster is down. The same pages
are in the [`docs/` folder](https://github.com/harish2k01/homelab-ops/tree/main/docs).

## Keeping these pages current

Docs change in the same pull request as the configuration they describe. Link to
files in `argocd-apps/` or `charts/` rather than copying chart versions or image
tags into the pages.
