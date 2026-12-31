---
icon: lucide/venetian-mask
---

# tor-proxy

A SOCKS5 proxy into Tor for indexers that are explicitly set up to use it:
`socks5h://tor-proxy.media.svc.cluster.local:9150`. Internal only. Use `socks5h`
(with the `h`) so hostnames are resolved through Tor too.

In Prowlarr it is a **Socks5** indexer proxy with host `tor-proxy`, port `9150` and the tag
`torproxy`. Add that tag to an indexer to send its requests through Tor.

All apps share the same Tor exit address (`NoIsolateClientAddr`), so [Byparr](byparr.md) and
Prowlarr reach a site from the same one. Tor still changes it from time to time.

The image is `dockurr/tor`, pinned to a Tor version. Renovate does not watch it: to update, set
`image.tag` to a newer [tag](https://hub.docker.com/r/dockurr/tor/tags).

## Useful commands

```sh
kubectl -n media logs deploy/tor-proxy --tail=100
```

Configuration: [values](https://github.com/harish2k01/homelab-ops/blob/main/charts/tor-proxy/values.yaml).
