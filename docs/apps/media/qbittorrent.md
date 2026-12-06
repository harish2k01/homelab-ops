---
icon: lucide/download
---

# qBittorrent

The download client. Service `qbittorrent:8080` (Web UI only), browser
`qbittorrent.k8s.harish2k01.xyz`.

| | |
|---|---|
| Config and queue | `qbittorrent` (128 MiB) at `/config` |
| Downloads | [shared library](index.md#shared-library-vault) at `/vault`, UID/GID 1000 |
| Memory | 512 MiB request, 1 GiB limit |
| Metrics | `qbittorrent-exporter` in `monitoring`, API-key auth; see [Observability](../../observability.md#metrics) |

Save paths and categories are set in its UI and must line up with each importer's
root folder.

## The \*arr apps cannot connect

Use `http://qbittorrent.media.svc.cluster.local:8080` in each app. A timeout is
reachability; "unauthorized" is the account set in qBittorrent.

## Stalled torrents and peers

qBittorrent listens for peers on 6881, but there is no Service or router port
forward for it, so incoming peer connections never arrive. Fixing that needs its
own TCP/UDP Service and forwarding; an HTTPRoute cannot carry BitTorrent.

## Restarts

```sh
kubectl -n media describe pod -l app.kubernetes.io/instance=qbittorrent | grep -A3 'Last State'
```

`OOMKilled` means too many active torrents or too much cache for the 1 GiB limit.

Configuration: [values](https://github.com/harish2k01/homelab-ops/blob/main/charts/qbittorrent/values.yaml).
