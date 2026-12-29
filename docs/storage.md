---
icon: lucide/database
---

# Storage and databases

Storage does three jobs here: keeping each app's configuration, sharing media
and photo libraries, and holding database state. Each uses a different backend
and fails in a different way.

!!! warning "Databases are backed up. Other volumes are not"
    [Databasement](apps/databasement.md) copies every app's database to the NAS each
    night. It does the job of CloudNativePG's own backup feature (`spec.backup`), which
    is not used.

    Everything else on a Longhorn volume, such as uploads, settings and SQLite files, has
    no copy outside the cluster. Its two replicas protect against a lost disk or node, not
    against deletion, corruption or losing the cluster. See
    [Backups and recovery](backups.md).

## Longhorn: app configuration and databases

Longhorn provides the default StorageClass `longhorn`: ext4, **two replicas**,
best-effort data locality, immediate binding, volume expansion allowed and
reclaim policy **Retain**. The storage nodes are `hermes`, `apollo` and
`athena`; each keeps replica data under `/var/lib/longhorn` on XFS. `zeus` stores
no replicas. A second class, `longhorn-static`, exists for importing existing
Longhorn volumes and uses reclaim policy Delete.

A recurring job, `weekly-filesystem-trim`, trims filesystems on Sundays at 04:45.
That reclaims space; it is not a backup. It skips detached volumes
(`allowRecurringJobWhileVolumeDetached: false`): a detached volume has no mounted
filesystem to trim, and one such volume used to fail the whole job. Longhorn also upgrades volume engines
automatically, one volume per node at a time.

The UI is `longhorn.k8s.harish2k01.xyz`.

To follow one volume: the PVC names its PV, the PV's `csi.volumeHandle` is the
Longhorn Volume name, and that Volume shows its attached node and replicas.

```sh
kubectl -n <ns> get pvc <claim> -o wide
kubectl get pv <pv> -o jsonpath='{.spec.csi.volumeHandle}{"\n"}'
kubectl -n longhorn-system get volumes.longhorn.io <handle> -o wide
kubectl -n longhorn-system get replicas.longhorn.io | grep <handle>
kubectl -n longhorn-system get nodes.longhorn.io
```

## NFS: shared libraries

The NFS CSI driver (`csi-nfs-controller` Deployment and `csi-nfs-node` DaemonSet
in `kube-system`) mounts exports from the NAS at `10.10.10.104`. There is no NFS
StorageClass: each share is a static PV, bound to one claim by name, with an
empty storage class and reclaim policy Retain. The 1 TiB size on each PV is a
label for Kubernetes, not a quota or a measure of free space on the NAS.

| Claim | Export | Mounted at |
|---|---|---|
| `media/media-vault-pvc` | `/mnt/MasterPool/Vault` | `/vault` in qBittorrent, Radarr ×2, Sonarr ×2, Bazarr ×2 |
| `syncthing/syncthing-warehouse-pvc` | `/mnt/Personal/Warehouse` | `/data/warehouse` |
| `immich/immich-library-pvc` | `/mnt/Personal/Warehouse/ImmichMetaData` | `/data` |
| `immich/immich-external-library-pvc` | `/mnt/Personal/Warehouse` | `/external-library`, **read-only** |
| `navidrome/navidrome-music-pvc` | `/mnt/MasterPool/Vault/Music` | `/music`, **read-only** |
| `filebrowser-quantum/filebrowser-quantum-warehouse-pvc` | `/mnt/Personal/Warehouse` | `/srv/warehouse`, **read-only** |
| `filebrowser-quantum/filebrowser-quantum-vault-pvc` | `/mnt/MasterPool/Vault` | `/srv/vault`, **read-only** |
| `databasement/databasement-backups-pvc` | `/mnt/MasterPool/Vault/Backups` | `/backups` |

Syncthing and Immich's external library share the Warehouse export, and Immich's
own library sits inside it. Databasement's backups sit inside the Vault export. The
apps that write to these shares run as UID/GID 1000, so the NAS permissions must
allow that user. The NFS driver applies a pod's
`fsGroup` to every file in a share unless the pod's claim reference has
`readOnly: true`, so set it there, not only on the volume mount. Jellyfin, outside the cluster,
reads the same Vault export.

## PostgreSQL clusters

CloudNativePG (operator in namespace `cloudnative-pg`) runs these clusters, each
declared in its app's folder under `charts/`:

| Cluster | Namespace | Instances | Used by |
|---|---|---|---|
| `firefly-iii-cnpg` | `firefly-iii` | 1 | Firefly III |
| `immich-database` | `immich` | 1 | Immich (VectorChord image) |
| `media-postgres` | `media` | 2 | The media apps; see [Media stack](apps/media/index.md#shared-database) |
| `sonarqube-database` | `sonarqube` | 1 | SonarQube |
| `speedtest-tracker-cnpg` | `monitoring` | 1 | Speedtest Tracker |
| `umami-cnpg` | `umami` | 1 | Umami |
| `vaultwarden-postgres` | `vaultwarden` | 1 | Vaultwarden |

Apps connect to `<cluster>-rw.<namespace>.svc:5432`, which always points at the
writable primary. All data volumes are on Longhorn. Only `media-postgres` has a
standby. For the others, a lost pod means downtime until it comes back, even
though its volume has two replicas.

Size a small single-instance cluster by its WAL, not its data. CloudNativePG keeps
512 MB of WAL by default (`wal_keep_size`) for standbys; with no standby,
`vaultwarden-postgres` and `speedtest-tracker-cnpg` set `wal_keep_size: 64MB` and
`max_wal_size: 256MB` and fit in 1 GiB. A volume can grow later but cannot shrink in place, so start small.

A new cluster or `Database` resource revokes `CONNECT` from `PUBLIC`: only the
database owner (the app's role), `streaming_replica` and the metrics exporter can
connect. To let another role in, grant it with `.spec.permissions` on a `Database`
resource, as Vaultwarden, Speedtest Tracker and the media databases do for the
`backup` login. Existing databases keep their privileges.

Other databases that are not CloudNativePG:

| App | Database | Volume |
|---|---|---|
| Ghost | MySQL StatefulSet `ghost-mysql8` | `data-ghost-mysql8-0` |
| Uptime Kuma | MariaDB StatefulSet `uptime-kuma-db` | `data-uptime-kuma-db-0` |
| RailWatch | PostgreSQL StatefulSet `railwatch-postgres` | `railwatch-postgres-data` |
| Scrutiny | InfluxDB in the same pod | `scrutiny-influxdb` |

## Changing storage safely

- Changing a StatefulSet's `volumeClaimTemplates` is rejected by Kubernetes. The
  PR preview reports it as **Blocked**. Resize the existing PVC instead (Longhorn
  allows expansion), or plan a migration.
- Retain means deleting a claim leaves the volume behind. It does not mean you can
  reuse that volume blindly.
- Removing an Application file deletes its PVCs and databases. The preview
  flags this as **Deletes data**; see [Delivery](delivery.md#removing-an-application).
- Before a restore, find a real backup and its date, match the PostgreSQL major
  version and extensions (Immich needs VectorChord), restore the matching
  Secrets, and test on a copy before pointing the app at it. See
  [Restoring one app](backups.md#restoring-one-app).

## Useful commands

```sh
# All claims, their size and StorageClass
kubectl get pvc -A

# Longhorn volumes with state, robustness and attached node
kubectl -n longhorn-system get volumes.longhorn.io

# NFS volumes and the export each one points at
kubectl get pv -o custom-columns=NAME:.metadata.name,CLAIM:.spec.claimRef.name,SERVER:.spec.csi.volumeAttributes.server,SHARE:.spec.csi.volumeAttributes.share | grep -v '<none>'

# PostgreSQL clusters, instances and status
kubectl get clusters.postgresql.cnpg.io -A

# Which pod is the current primary of a cluster
kubectl -n media get cluster media-postgres -o jsonpath='{.status.currentPrimary}{"\n"}'

# Open psql on a cluster's primary (here Immich)
kubectl -n immich exec -it immich-database-1 -c postgres -- psql -U postgres immich

# Free space inside a pod's mounted volume
kubectl -n media exec deploy/radarr -- df -h /config /vault
```

Configuration: [Longhorn](https://github.com/harish2k01/homelab-ops/tree/main/charts/longhorn),
[NFS CSI](https://github.com/harish2k01/homelab-ops/blob/main/charts/csi-driver-nfs/values.yaml),
[CloudNativePG](https://github.com/harish2k01/homelab-ops/blob/main/charts/cloudnative-pg/values.yaml),
[media volume and database](https://github.com/harish2k01/homelab-ops/tree/main/charts/media).
