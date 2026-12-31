---
icon: lucide/search
---

# Prowlarr

Holds the indexers and syncs them into each Radarr and Sonarr instance.
Service `prowlarr:9696`, browser `prowlarr.k8s.harish2k01.xyz`.

| | |
|---|---|
| Config volume | `prowlarr` (128 MiB) at `/config` |
| Database | `prowlarr_main`, `prowlarr_log` on [`media-postgres`](index.md#shared-database) |
| Library | not mounted |

Each \*arr instance is added separately under Settings → Apps, with its own URL
and API key (Radarr on 7878, Sonarr on 8989). Tags and sync settings decide which
indexers each one gets.

Indexers that need a challenge solver or Tor use [FlareSolverr](flaresolverr.md),
[Byparr](byparr.md) or [tor-proxy](tor-proxy.md), but only when the indexer is set up with that proxy
and tag in Prowlarr.

## Useful commands

```sh
kubectl -n media logs deploy/prowlarr --tail=100
```

Configuration: [values](https://github.com/harish2k01/homelab-ops/blob/main/charts/prowlarr/values.yaml).
