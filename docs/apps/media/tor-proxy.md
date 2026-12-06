---
icon: lucide/venetian-mask
---

# tor-proxy

A SOCKS5 proxy into Tor for indexers that are explicitly set up to use it:
`socks5h://tor-proxy.media.svc.cluster.local:9150`. Internal only. Use `socks5h`
(with the `h`) so hostnames are resolved through Tor too.

It runs the `latest` image with `Always` pull policy, so a restart can change its
version. If behaviour changes after a restart, note the image ID.

A listening port doesn't mean Tor has connected: check the log for bootstrap
progress. If only one indexer fails while others work through the proxy, that site
is blocking Tor exits.

```sh
kubectl -n media logs deploy/tor-proxy --tail=100
```

Configuration: [values](https://github.com/harish2k01/homelab-ops/blob/main/charts/tor-proxy/values.yaml).
