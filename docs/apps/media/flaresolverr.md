---
icon: lucide/shield-half
---

# FlareSolverr

A headless browser that solves site challenges for the indexers set up to use it
in [Prowlarr](prowlarr.md) (as an indexer proxy, matched by tag). Internal only, at
`http://flaresolverr.media.svc.cluster.local:8191`; no volume, no route.

It runs with `CAPTCHA_SOLVER=none`, so it is not a general CAPTCHA bypass. It keeps
no sessions between restarts. Leave `LOG_HTML` off: pages can contain session
cookies.

If an indexer fails, compare the time of Prowlarr's test with FlareSolverr's log.
No matching request means the proxy or tag is wrong; a request that times out
means that site no longer works with it.

```sh
kubectl -n media logs deploy/flaresolverr --tail=150
```

Configuration: [values](https://github.com/harish2k01/homelab-ops/blob/main/charts/flaresolverr/values.yaml).
