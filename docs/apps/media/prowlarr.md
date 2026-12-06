---
icon: lucide/search
---

# Prowlarr

Holds the indexers and syncs them into each Radarr and Sonarr instance.
Service `prowlarr:9696`, browser `prowlarr.k8s.harish2k01.xyz`.

| | |
|---|---|
| Config volume | `prowlarr` (256 MiB) at `/config` |
| Database | `prowlarr-main`, `prowlarr-log` on [`media-postgres`](index.md#shared-database) |
| Library | not mounted |

Each \*arr instance is added separately under Settings → Apps, with its own URL
and API key (Radarr on 7878, Sonarr on 8989). Tags and sync settings decide which
indexers each one gets.

## No search results

1. Search the title in Prowlarr. If it finds nothing, check the indexer's test
   result and history.
2. If Prowlarr finds it but the \*arr app does not, check Settings → Apps for
   that instance and its tags.
3. In the \*arr app, read the rejection reasons: a category or profile can reject
   valid results.

Indexers that need a challenge solver or Tor use [FlareSolverr](flaresolverr.md)
or [tor-proxy](tor-proxy.md), only when the indexer is set up with that proxy and
tag.

```sh
kubectl -n media logs deploy/prowlarr --tail=150
```

Timeouts and DNS errors are connectivity, 401/403 is credentials. Don't paste
URLs that contain API keys.

Configuration: [values](https://github.com/harish2k01/homelab-ops/blob/main/charts/prowlarr/values.yaml).
