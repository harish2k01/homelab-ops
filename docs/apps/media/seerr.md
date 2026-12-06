---
icon: lucide/ticket
---

# Seerr

The request front end, at the historical hostname `jellyseerr.k8s.harish2k01.xyz`
(Service `seerr:5055`). It hands approved requests to the Radarr and Sonarr
instances; it does not download anything itself.

| | |
|---|---|
| Config volume | `seerr` (128 MiB) at **`/app/config`**, not `/config` |
| Database | `seerr` on [`media-postgres`](index.md#shared-database) |

Each target server is set in Seerr's settings with its own default profile and
root folder:

| Server | Internal URL |
|---|---|
| Movies | `http://radarr.media.svc.cluster.local:7878` |
| UHD movies | `http://radarr4k.media.svc.cluster.local:7878` |
| Series | `http://sonarr.media.svc.cluster.local:8989` |
| Anime | `http://sonarranime.media.svc.cluster.local:8989` |

Jellyfin is outside the cluster, so Seerr must reach it at the Proxmox LXC's
address; there is no Jellyfin Service.

## Useful commands

```sh
kubectl -n media logs deploy/seerr --tail=100
kubectl -n media port-forward svc/seerr 5055:5055
```

Configuration: [values](https://github.com/harish2k01/homelab-ops/blob/main/charts/seerr/values.yaml).
