---
icon: lucide/film
---

# Radarr and Radarr 4K

Two separate Radarr instances: one for the normal movie library and one for UHD.
Each searches through its indexers, sends releases to qBittorrent and imports the
finished files.

| | Radarr | Radarr 4K |
|---|---|---|
| Service | `radarr:7878` | `radarr4k:7878` |
| Browser | `radarr.k8s.harish2k01.xyz` | `radarr-4k.k8s.harish2k01.xyz` |
| Config volume | `radarr` (512 MiB) | `radarr4k` (512 MiB) |
| Databases | `radarr-main`, `radarr-log` | `radarr4k-main`, `radarr4k-log` |

Both mount the [shared library](index.md#shared-library-vault) at `/vault`, use
root folders under `/vault/Movies`, and have qBittorrent
(`http://qbittorrent.media.svc.cluster.local:8080`) as their download client.
Keep their profiles and root folders separate. Quality profiles come from
[Profilarr](profilarr.md).

## Useful commands

```sh
kubectl -n media logs deploy/radarr --tail=100
kubectl -n media exec deploy/radarr -- sh -c 'id; df -h /vault; ls -ld /vault/Movies'
```

Configuration: [radarr values](https://github.com/harish2k01/homelab-ops/blob/main/charts/radarr/values.yaml),
[radarr4k values](https://github.com/harish2k01/homelab-ops/blob/main/charts/radarr4k/values.yaml).
