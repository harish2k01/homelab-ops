---
icon: lucide/music
---

# Navidrome

Music server at `navidrome.k8s.harish2k01.xyz`, namespace `navidrome`.
Subsonic apps such as Amperfy use the same address and can download music for
offline listening.

```mermaid
flowchart LR
  C[Browser and Subsonic apps] --> GI[traefik-gateway] --> N[navidrome:4533]
  N --> D[(PVC navidrome-config<br/>/data)]
  N -->|read-only| M[(NFS Vault/Music<br/>/music)]
```

- The first visit creates the administrator account.
- The library is `10.10.10.104:/mnt/MasterPool/Vault/Music`, mounted read-only
  and scanned every hour. New files appear after the next scan.
- Users, playlists, ratings and play counts are in the Longhorn claim
  `navidrome-config`.
- Runs as UID/GID 1000, which owns the files on the NAS.

## Useful commands

```sh
kubectl -n navidrome logs deploy/navidrome --tail=100
MSYS_NO_PATHCONV=1 kubectl -n navidrome exec deploy/navidrome -- ls /music
```

Configuration: [`charts/navidrome`](https://github.com/harish2k01/homelab-ops/tree/main/charts/navidrome), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/navidrome.yaml).
