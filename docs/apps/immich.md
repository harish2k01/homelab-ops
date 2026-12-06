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
| Photo metadata, users, albums, library settings | CloudNativePG cluster `immich-database` (1 instance, VectorChord image with `vchord` and `earthdistance`), credentials in `immich-db-secret`. **No backups** |
| Uploaded originals and generated files | `immich-library-pvc` → `10.10.10.104:/mnt/Personal/Warehouse/ImmichMetaData`, at `/data` |
| External library (indexed, never written) | `immich-external-library-pvc` → `/mnt/Personal/Warehouse`, **read-only** at `/external-library` |
| Job queue | Valkey on `immich-valkey` (512 MiB) |
| ML models | `immich-machine-learning` (5 GiB), refills itself |

The server runs as UID/GID 1000, which the NAS export must allow.

## Login fails or the server errors

```sh
kubectl -n immich get deploy,cluster
kubectl -n immich get endpointslice -l kubernetes.io/service-name=immich-database-rw
kubectl -n immich logs deploy/immich-server --tail=120
kubectl -n immich logs immich-database-1 -c postgres --tail=100
```

No `-rw` endpoint means the database is down: check its volume before touching
credentials. Authentication errors mean `immich-db-secret` and the database do
not match.

## Uploads fail or files are missing

```sh
kubectl -n immich get pvc
kubectl -n immich describe pod -l app.kubernetes.io/name=server | tail -20
```

`FailedMount` is the NAS or NFS driver; `permission denied` is the export or
ownership for UID 1000. If the library looks empty, make sure the export is
actually mounted before running any scan: an empty directory from a missing
mount is not a new library. Check NAS free space on the NAS; the PV size means
nothing.

## Thumbnails, search or jobs stuck

Valkey down stalls background jobs while the page still works. ML errors break
search and face detection. Check both, fix them, then retry the jobs from
Immich's Jobs page.

```sh
kubectl -n immich logs deploy/immich-valkey --tail=50
kubectl -n immich logs deploy/immich-machine-learning --tail=50
```

## Restoring

The database and the library must come from matching points in time, on an image
with the same PostgreSQL major version and VectorChord. The external library is
your own files and is only read.
