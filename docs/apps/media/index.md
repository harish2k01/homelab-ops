---
icon: lucide/clapperboard
---

# Media stack

Everything runs in namespace `media` except Jellyfin, which runs in an LXC
container on the Proxmox host and reads the same NAS library. The quickest way
to debug the stack is to find **where a title stops moving**: request, search,
download, import, subtitles or playback. A healthy pod further down the chain
cannot fix a handoff that failed earlier.

```mermaid
flowchart LR
  User[Request] --> Seerr
  Seerr --> Arr[Radarr / Radarr 4K / Sonarr / Sonarr Anime]
  Prowlarr -->|indexers| Arr
  FlareSolverr -. optional proxy .-> Prowlarr
  Tor[tor-proxy] -. optional SOCKS .-> Prowlarr
  Profilarr -. quality profiles .-> Arr
  Arr -->|send release| QB[qBittorrent]
  QB -->|download to /vault| NFS[(NAS Vault)]
  Arr -->|import within /vault| NFS
  Arr -. library .-> Bazarr[Bazarr / Bazarr 4K]
  Bazarr -->|subtitle files| NFS
  NFS --> Jellyfin[Jellyfin LXC on Proxmox]
```

The arrows are connections made **in each app's UI**. Helm deploys the apps,
their volumes and routes, but not the links between them.

## The apps

<div class="grid cards" markdown>

-   :lucide-ticket: [**Seerr**](seerr.md): requests
-   :lucide-search: [**Prowlarr**](prowlarr.md): indexers
-   :lucide-film: [**Radarr and Radarr 4K**](radarr.md): movies
-   :lucide-tv: [**Sonarr and Sonarr Anime**](sonarr.md): series
-   :lucide-download: [**qBittorrent**](qbittorrent.md): downloads
-   :lucide-captions: [**Bazarr and Bazarr 4K**](bazarr.md): subtitles
-   :lucide-sliders-horizontal: [**Profilarr**](profilarr.md): quality profiles
-   :lucide-shield-half: [**FlareSolverr**](flaresolverr.md) and [**tor-proxy**](tor-proxy.md): indexer helpers

</div>

| App | Service and port | Browser |
|---|---|---|
| Seerr | `seerr:5055` | `jellyseerr.k8s.harish2k01.xyz` |
| Prowlarr | `prowlarr:9696` | `prowlarr.k8s.harish2k01.xyz` |
| Radarr / Radarr 4K | `radarr:7878` / `radarr4k:7878` | `radarr` / `radarr-4k.k8s.harish2k01.xyz` |
| Sonarr / Sonarr Anime | `sonarr:8989` / `sonarranime:8989` | `sonarr` / `sonarr-anime.k8s.harish2k01.xyz` |
| Bazarr / Bazarr 4K | `bazarr:6767` / `bazarr4k:6767` | `bazarr` / `bazarr-4k.k8s.harish2k01.xyz` |
| qBittorrent | `qbittorrent:8080` | `qbittorrent.k8s.harish2k01.xyz` |
| Profilarr | `profilarr` | `profilarr.k8s.harish2k01.xyz` |
| FlareSolverr | `flaresolverr:8191` | none |
| tor-proxy | `tor-proxy:9150` (SOCKS5) | none |

Services are reached as `<service>.media.svc.cluster.local`. Use those in-cluster
URLs when connecting apps to each other, not the browser hostnames.

Each 4K or anime instance is a fully separate app with its own database, API key,
profiles and root folders. A request sent to the wrong instance uses that
instance's settings.

## Shared library: `/vault`

`media-vault-pv` is a static NFS volume for `10.10.10.104:/mnt/MasterPool/Vault`,
bound to `media/media-vault-pvc` (ReadWriteMany, Retain). qBittorrent, both
Radarrs, both Sonarrs and both Bazarrs mount it read/write at `/vault` and run
as UID/GID 1000 with `fsGroup: 1000`.

Because every app sees the same path, a file at `/vault/...` in qBittorrent is
the same file in Radarr. **No remote path mapping is needed.** What must agree
is qBittorrent's save path and category with each importer's root folder
(movies under `/vault/Movies`, series under `/vault/Shows`).

Prowlarr, Seerr, Profilarr and FlareSolverr do not mount the library.

## Shared database

The `media` Application (folder [`charts/media`](https://github.com/harish2k01/homelab-ops/tree/main/charts/media))
holds the library volume and the CloudNativePG cluster **`media-postgres`**: two
instances, 4 GiB Longhorn volume each, reached at
`media-postgres-rw.media.svc.cluster.local`. Each app logs in with its own role,
from SealedSecret `media-postgres-<app>`
(`scripts/seal-media-postgres-secrets.sh` creates them).

| Apps | Databases |
|---|---|
| Sonarr, Sonarr Anime, Radarr, Radarr 4K, Prowlarr | `<app>-main` and `<app>-log` |
| Bazarr, Bazarr 4K, Seerr | `<app>` |

Library state, history, indexers and download-client settings live in
PostgreSQL. Each app's small Longhorn volume keeps `config.xml`, logs and the
app's own backup zips. **The database has no backups configured.** Removing
`argocd-apps/media.yaml` would delete the database and the library binding; the
preview flags that as **Deletes data**.

## Several apps fail at once

```sh
kubectl -n media get pods -o wide
kubectl -n media get pvc media-vault-pvc
kubectl -n media get clusters.postgresql.cnpg.io media-postgres
kubectl -n media get events --sort-by=.lastTimestamp
```

Mount failures in every consumer point at the NAS or the NFS driver; see
[Storage](../../storage.md#when-a-pod-cannot-mount-its-volume). Database errors
in every consumer point at `media-postgres`. If only one app fails, start on its
page instead of changing the shared pieces.

## An app's UI is down or its settings are gone

```sh
kubectl -n media get endpointslice -l kubernetes.io/service-name=<app>
kubectl -n media describe pod -l app.kubernetes.io/instance=<app>
kubectl -n media port-forward svc/<app> 18080:<port>
```

If port-forward works and the hostname does not, follow
[Networking](../../networking.md#trace-a-request). If an app shows its setup
wizard, **keep the original claim** and check `/config` (Seerr: `/app/config`)
and the database before setting anything up again. A full 128 MiB config volume
stops logging and the app's own backups: check `df -h /config`.
