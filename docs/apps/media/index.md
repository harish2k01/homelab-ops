---
icon: lucide/clapperboard
---

# Media stack

Everything runs in namespace `media` except Jellyfin, which runs in an LXC
container on the Proxmox host and reads the same NAS library. To debug the stack, find
where a title stops moving: request, search, download, import, subtitles or playback.

```mermaid
flowchart LR
  User[Request] --> Seerr
  Seerr --> Arr[Radarr / Radarr 4K / Sonarr / Sonarr Anime]
  Prowlarr -->|indexers| Arr
  FlareSolverr -. optional proxy .-> Prowlarr
  Byparr -. optional proxy .-> Prowlarr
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
-   :lucide-shield-half: [**FlareSolverr**](flaresolverr.md), [**Byparr**](byparr.md) and [**tor-proxy**](tor-proxy.md): indexer helpers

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
| Byparr | `byparr:8191` | none |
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

Prowlarr, Seerr, Profilarr, FlareSolverr and Byparr do not mount the library.

## Shared database

The `media` Application (folder [`charts/media`](https://github.com/harish2k01/homelab-ops/tree/main/charts/media))
holds the library volume and the CloudNativePG cluster **`media-postgres`**: a
[primary and a standby](../../storage.md#postgresql-clusters), 2 GiB Longhorn volume each,
reached at
`media-postgres-rw.media.svc.cluster.local`. Each app logs in with its own role,
from SealedSecret `media-postgres-<app>` in `media-postgres-secrets.yaml`. Each has type
`kubernetes.io/basic-auth`, the keys `username` and `password`, and the label
`cnpg.io/reload: "true"`.

| Apps | Databases |
|---|---|
| Sonarr, Sonarr Anime, Radarr, Radarr 4K, Prowlarr | `<app>_main` and `<app>_log` |
| Bazarr, Bazarr 4K, Seerr | `<app>` |

Library state, history, indexers and download-client settings live in
PostgreSQL. Each app's small Longhorn volume keeps `config.xml`, logs and the
app's own backup zips. The databases are backed
up nightly by [Databasement](../../backups.md#the-backup-login), and the volumes by
[Longhorn](../../backups.md#volume-backups).

Removing `argocd-apps/media.yaml` deletes the library claim that the media apps mount. The
`media-postgres` cluster stays, because it is marked `Prune=false,Delete=false`, and the files
on the NAS are not touched.

## Useful commands

```sh
kubectl -n media get pods,pvc -o wide
kubectl -n media get cluster media-postgres
kubectl -n media exec -it $(kubectl -n media get cluster media-postgres -o jsonpath='{.status.currentPrimary}') -c postgres -- psql -U postgres -l
# Port-forward any app's UI, for example Radarr
kubectl -n media port-forward svc/radarr 7878:7878
```
