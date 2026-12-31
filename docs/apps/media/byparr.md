---
icon: lucide/shield-check
---

# Byparr

A Firefox-based browser that solves site challenges for [Prowlarr](prowlarr.md) indexers,
running beside [FlareSolverr](flaresolverr.md) and answering on the same API. Internal only, at
`http://byparr.media.svc.cluster.local:8191`; no volume, no route.

## Using it in Prowlarr

1. Settings → Indexers → add a **FlareSolverr** indexer proxy named `Byparr`, with host
   `http://byparr:8191`, a request timeout of 180 seconds and the tag `byparr`.
2. On the indexer, replace the `flaresolverr` tag with `byparr`.

Prowlarr repeats each request itself with the cookies Byparr returns, and the site accepts
them only from the same public IP. Prowlarr's global proxy is [tor-proxy](tor-proxy.md), so
Byparr uses it too (`PROXY_SERVER`). Do not add these indexers' domains to the ignored
addresses in Prowlarr's proxy settings. If Tor changes its exit IP during a request, Byparr
stops that request; test the indexer again.

Each new pod downloads a GeoIP database before its port opens, so it can take a minute or
more to become ready.

## Useful commands

```sh
kubectl -n media logs deploy/byparr --tail=100
```

Configuration: [values](https://github.com/harish2k01/homelab-ops/blob/main/charts/byparr/values.yaml).
