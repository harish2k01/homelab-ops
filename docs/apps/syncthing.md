---
icon: lucide/folder-sync
---

# Syncthing

File sync at `syncthing.k8s.harish2k01.xyz`, namespace `syncthing`. Peers
connect to the LoadBalancer on `10.10.10.252`: TCP/UDP 22000 for sync, UDP 21027
for local discovery. The web UI path says nothing about whether peers can reach
those ports.

- Device identity and config: Longhorn claim `syncthing` at `/var/syncthing`.
- Data: `syncthing-warehouse-pvc` → `10.10.10.104:/mnt/Personal/Warehouse` at
  `/data/warehouse`. Runs as UID/GID 1000.
- Folder IDs, peers and ignores are set in the UI.

If devices disconnect, check the peer's address and error in the UI, then
whether that peer can reach `tcp://10.10.10.252:22000`. If a folder errors,
check the NFS mount first.

!!! warning
    An empty directory from a failed NFS mount can sync as a mass deletion to
    every peer. Confirm the mount before resuming or rescanning, and decide which
    peer holds the good copy. Sync is not a backup.

Configuration: [`charts/syncthing`](https://github.com/harish2k01/homelab-ops/tree/main/charts/syncthing), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/syncthing.yaml).
