---
icon: lucide/image
---

# Immich

Photo and video library in namespace `immich`: `immich.k8s.harish2k01.xyz`
internally and `immich.harish2k01.xyz` publicly. The page opening does not mean
uploads, thumbnails or search work: each uses a different path.

```mermaid
flowchart LR
  User --> Server[immich-server:2283]
  Server --> DB[immich-database-rw:5432]
  Server --> Valkey[immich-valkey:6379]
  Server --> ML[immich-machine-learning:3003]
  Server --> Lib[NFS library /data]
  Server --> Ext[NFS external library, read-only]
  ML --> Cache[Longhorn model cache]
```

The upstream chart comes from `oci://ghcr.io/immich-app/immich-charts`; the
database, static volumes and the two HTTPRoutes are extra manifests in
[`charts/immich`](https://github.com/harish2k01/homelab-ops/tree/main/charts/immich).

| State | Where |
|---|---|
| Photo metadata, users, albums, library settings | CloudNativePG cluster `immich-database` (1 instance, VectorChord image with `vchord` and `earthdistance`), credentials in `immich-db-secret`. Immich dumps it nightly to `backups` in its library. [Databasement](../backups.md#immichs-dump-flags) also backs it up nightly |
| Uploaded originals and generated files | `immich-library-pvc` → `10.10.10.104:/mnt/Personal/Warehouse/ImmichMetaData`, at `/data` |
| External library (indexed, never written) | `immich-external-library-pvc` → `/mnt/Personal/Warehouse`, **read-only** at `/external-library` |
| Job queue | Valkey on `immich-valkey` (512 MiB) |
| ML models | `immich-machine-learning` (5 GiB), refills itself |
| Server cache | `/cache` in the server pod (`emptyDir`), refills itself |

The server runs as UID/GID 1000, which the NAS export must allow.

## Restoring

The database and the library must come from matching points in time, on an image
with the same PostgreSQL major version and VectorChord. The external library is
your own files and is only read. Steps: [Restoring one app](../backups.md#restoring-one-app).

## Useful commands

```sh
kubectl -n immich logs deploy/immich-server --tail=100
kubectl -n immich exec -it immich-database-1 -c postgres -- psql -U postgres immich
kubectl -n immich exec deploy/immich-server -- df -h /data /external-library
kubectl -n immich port-forward svc/immich-server 2283:2283
```
