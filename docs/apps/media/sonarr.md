---
icon: lucide/tv
---

# Sonarr and Sonarr Anime

Two separate Sonarr instances: one for normal series and one for anime, which
names and numbers episodes differently.

| | Sonarr | Sonarr Anime |
|---|---|---|
| Service | `sonarr:8989` | `sonarranime:8989` |
| Browser | `sonarr.k8s.harish2k01.xyz` | `sonarr-anime.k8s.harish2k01.xyz` |
| Config volume | `sonarr` (512 MiB) | `sonarranime` (512 MiB) |
| Databases | `sonarr-main`, `sonarr-log` | `sonarranime-main`, `sonarranime-log` |

Both mount the [shared library](index.md#shared-library-vault) at `/vault`, use
root folders under `/vault/Shows`, and send downloads to
`http://qbittorrent.media.svc.cluster.local:8080`.

## An episode never downloads

Check the series is in the right instance and monitored, run an interactive
search, then test indexers under Settings → Indexers (see [Prowlarr](prowlarr.md)).

## Downloaded but not imported

The steps are the same as for [Radarr](radarr.md#downloaded-but-not-imported),
using `/vault/Shows` and `deploy/sonarr` or `deploy/sonarranime`.

For anime, a rejected release is usually episode numbering: check the series type
(anime, absolute numbering) and use Manual Import before renaming any files.

Configuration: [sonarr values](https://github.com/harish2k01/homelab-ops/blob/main/charts/sonarr/values.yaml),
[sonarranime values](https://github.com/harish2k01/homelab-ops/blob/main/charts/sonarranime/values.yaml).
