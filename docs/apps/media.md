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

| App | Service and port | Browser | Config volume | Database on `media-postgres` |
|---|---|---|---|---|
| Seerr | `seerr:5055` | `jellyseerr.k8s.harish2k01.xyz` | `seerr` at **`/app/config`** | `seerr` |
| Prowlarr | `prowlarr:9696` | `prowlarr.k8s.harish2k01.xyz` | `prowlarr` | `prowlarr-main`, `prowlarr-log` |
| Radarr | `radarr:7878` | `radarr.k8s.harish2k01.xyz` | `radarr` | `radarr-main`, `radarr-log` |
| Radarr 4K | `radarr4k:7878` | `radarr-4k.k8s.harish2k01.xyz` | `radarr4k` | `radarr4k-main`, `radarr4k-log` |
| Sonarr | `sonarr:8989` | `sonarr.k8s.harish2k01.xyz` | `sonarr` | `sonarr-main`, `sonarr-log` |
| Sonarr Anime | `sonarranime:8989` | `sonarr-anime.k8s.harish2k01.xyz` | `sonarranime` | `sonarranime-main`, `sonarranime-log` |
| Bazarr | `bazarr:6767` | `bazarr.k8s.harish2k01.xyz` | `bazarr` | `bazarr` |
| Bazarr 4K | `bazarr4k:6767` | `bazarr-4k.k8s.harish2k01.xyz` | `bazarr4k` | `bazarr4k` |
| qBittorrent | `qbittorrent:8080` (Web UI only) | `qbittorrent.k8s.harish2k01.xyz` | `qbittorrent` | none |
| Profilarr | `profilarr` | `profilarr.k8s.harish2k01.xyz` | `profilarr` (its own database) | none |
| FlareSolverr | `flaresolverr:8191` | none | none | none |
| tor-proxy | `tor-proxy:9150` (SOCKS5) | none | none | none |

Service names are reached as `<service>.media.svc.cluster.local`. Use those
in-cluster URLs when connecting apps to each other, not the browser hostnames.
Note the hostnames that differ from the Service: `jellyseerr` → `seerr`,
`radarr-4k` → `radarr4k`, `sonarr-anime` → `sonarranime`.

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

Library state, history, indexers and download-client settings live in
PostgreSQL. The apps' small Longhorn volumes keep `config.xml`, logs and the
apps' own backup zips. **The database has no backups configured.** Removing
`argocd-apps/media.yaml` would delete the database and the library binding; the
preview flags that as **Deletes data**.

## A request never shows up

1. Open the request in Seerr and see which instance it went to.
2. Look for the title in that instance. If it is missing, check Seerr's server
   settings for that instance: URL, API key, default profile and root folder.
3. If the title is there, check it is monitored and run an interactive search.
   A rejected quality or language profile is the app's decision, not a fault.
4. If the search finds nothing, search the same title in Prowlarr. If Prowlarr
   finds it, check Settings → Apps for that instance (sync settings and tags).
   If Prowlarr finds nothing, check the indexer's test result.

FlareSolverr and tor-proxy are only used by indexers that are explicitly
configured with them (proxy and tags in Prowlarr). FlareSolverr runs with
`CAPTCHA_SOLVER=none` and keeps no sessions between restarts. Use
`socks5h://` for Tor so hostnames resolve through Tor. tor-proxy runs a
`latest` image with `Always` pull policy, so a restart can change its version.

Seerr must reach Jellyfin at the Proxmox LXC's address; there is no Jellyfin
Service in the cluster.

## Downloaded but not imported

1. Read the exact path and warning in the importer's Activity → Queue.
2. Find the same torrent in qBittorrent and compare its save path and category.
3. Look at the directory from both pods:

```sh
kubectl -n media exec deploy/qbittorrent -- sh -c 'id; df -h /vault; ls -ld /vault /vault/Movies /vault/Shows'
kubectl -n media exec deploy/radarr -- sh -c 'id; ls -ld /vault/Movies; test -w /vault && echo writable'
kubectl -n media logs deploy/radarr --tail=150
```

(Use `radarr4k`, `sonarr` or `sonarranime` as needed.)

- Path does not exist: save path or root folder is wrong.
- `Permission denied` on rename: NFS ownership of that directory. Check the
  actual parent directory, not just `/vault`.
- `FailedMount` in several apps: the NAS or the NFS CSI driver; see
  [Storage](../storage.md#when-a-pod-cannot-mount-its-volume).
- Do not delete the torrent to clear the warning while it is still seeding.

Anime imports often fail on episode numbering: check the series type and use
Manual Import before renaming files.

## Subtitles are missing

Bazarr writes subtitle files next to the media, which is why it mounts `/vault`
read/write. Check Settings → Sonarr/Radarr points at the right instance (Bazarr
→ `radarr`, Bazarr 4K → `radarr4k`), sync the library, then check the title has
a language profile. Provider errors (bad login, rate limit, no match) show in
Settings → Providers.

## Quality profiles do not apply

Profilarr pushes profiles and custom formats to the four \*arr instances, using
URLs and API keys stored in its own UI. An auth error means that instance's API
key changed. A synced profile that is "not used" means the title is still
assigned another profile in the \*arr app: Profilarr changes profiles, not
assignments.

## qBittorrent peers

The Service exposes only the Web UI on TCP 8080. qBittorrent listens for peers
on 6881, but there is no Service or port forward for it, so incoming peer
connections do not reach it. That needs its own TCP/UDP Service and router
forwarding; an HTTPRoute cannot carry BitTorrent. qBittorrent requests 512 MiB
of memory with a 1 GiB limit; check for `OOMKilled` on unexplained restarts.
Its metrics come from `qbittorrent-exporter` (see
[Observability](../observability.md#metrics)).

## UI down or settings gone

```sh
kubectl -n media get pods,pvc
kubectl -n media get endpointslice -l kubernetes.io/service-name=<app>
kubectl -n media describe pod -l app.kubernetes.io/instance=<app>
kubectl -n media port-forward svc/<app> 18080:<port>
```

If port-forward works and the hostname does not, follow
[Networking](../networking.md#trace-a-request). If an app shows its setup
wizard, **keep the original claim** and check `/config` (Seerr: `/app/config`)
and the database before setting anything up again. A full 128 MiB config volume
stops logging and the app's own backups: check `df -h /config`.

Configuration: each app's `values.yaml` under
[`charts/`](https://github.com/harish2k01/homelab-ops/tree/main/charts) and its
file in [`argocd-apps/`](https://github.com/harish2k01/homelab-ops/tree/main/argocd-apps).
