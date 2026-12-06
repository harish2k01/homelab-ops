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
| Used by | Each Radarr and Sonarr instance at `http://qbittorrent.media.svc.cluster.local:8080` |
| Metrics | `qbittorrent-exporter` in `monitoring`, API-key auth; see [Observability](../../observability.md#metrics) |

Save paths and categories are set in its UI and must line up with each importer's
root folder.

## Peer connections

qBittorrent listens for peers on 6881, but there is no Service or router port
forward for it, so incoming peer connections never arrive. Fixing that needs its
own TCP/UDP Service and forwarding; an HTTPRoute cannot carry BitTorrent.

## Useful commands

```sh
kubectl -n media logs deploy/qbittorrent --tail=100
kubectl -n media exec deploy/qbittorrent -- sh -c 'id; df -h /vault /config'
```

Configuration: [values](https://github.com/harish2k01/homelab-ops/blob/main/charts/qbittorrent/values.yaml).
