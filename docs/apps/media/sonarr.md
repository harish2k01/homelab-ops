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

## Useful commands

```sh
kubectl -n media logs deploy/sonarr --tail=100
kubectl -n media exec deploy/sonarranime -- sh -c 'id; ls -ld /vault/Shows'
```

Configuration: [sonarr values](https://github.com/harish2k01/homelab-ops/blob/main/charts/sonarr/values.yaml),
[sonarranime values](https://github.com/harish2k01/homelab-ops/blob/main/charts/sonarranime/values.yaml).
