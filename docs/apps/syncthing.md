---
icon: lucide/folder-sync
---

# Syncthing

File sync at `syncthing.k8s.harish2k01.xyz`, namespace `syncthing`. Peers
connect to the LoadBalancer on `10.10.10.252`: TCP/UDP 22000 for sync, UDP 21027
for local discovery. The web UI path says nothing about whether peers can reach
those ports.

```mermaid
flowchart LR
  B[Browser] --> GI[traefik-gateway] -->|8384| S[syncthing]
  P[Peers] -->|TCP/UDP 22000, UDP 21027| LB[LoadBalancer 10.10.10.252] --> S
  S --> ID[(PVC syncthing<br/>identity and config)]
  S --> W[(NFS Warehouse<br/>/data/warehouse)]
```

- Device identity and config: Longhorn claim `syncthing` at `/var/syncthing`.
- Data: `syncthing-warehouse-pvc` → `10.10.10.104:/mnt/Personal/Warehouse` at
  `/data/warehouse`. Runs as UID/GID 1000.
- Folder IDs, peers and ignores are set in the UI.

!!! warning "If a folder reports a missing marker"
    Syncthing stops a folder when its `.stfolder` marker is missing, for example when the NAS
    share is not mounted. Check the mount first. Do not create the marker by hand in an empty
    folder: Syncthing would then delete the files on every peer.

## Useful commands

```sh
kubectl -n syncthing logs deploy/syncthing --tail=100
MSYS_NO_PATHCONV=1 kubectl -n syncthing exec deploy/syncthing -- df -h /data/warehouse
kubectl -n syncthing port-forward svc/syncthing 8384:8384
```

Configuration: [`charts/syncthing`](https://github.com/harish2k01/homelab-ops/tree/main/charts/syncthing), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/syncthing.yaml).
