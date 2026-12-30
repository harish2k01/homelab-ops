---
icon: lucide/database
---

# Storage and databases

Storage does three jobs here: keeping each app's configuration, sharing media
and photo libraries, and holding database state. Each uses a different backend.

[Databasement](apps/databasement.md) copies the PostgreSQL, MySQL and MariaDB databases to the
NAS each night, and Longhorn backs up the volumes chosen for it there. See
[Backups and recovery](backups.md).

## Longhorn: app configuration and databases

The storage nodes are `hermes`, `apollo` and `athena`; each keeps replica data
under `/var/lib/longhorn` on XFS. `zeus` stores no replicas. There are three
StorageClasses:

| Class | Replicas | Reclaim policy | Use it for |
|---|---|---|---|
| `longhorn` (default) | 2 | Retain | App configuration, and databases without a standby |
| `longhorn-single` | 1 | Retain | PostgreSQL clusters with a standby, and data that can be rebuilt or lost, such as caches |
| `longhorn-static` | Set on the volume | Retain, when attached in the Longhorn UI | Attaching a volume that already exists in Longhorn |

`longhorn` and `longhorn-single` both use ext4, best-effort data locality,
immediate binding and allow expansion. A `longhorn-single` volume is unavailable
while the node holding its replica is down, and lost if that disk fails.

Longhorn creates `longhorn-static` itself and uses it as the class name when you
choose **Create PV/PVC** on an existing volume in its UI. Do not use it for new
volumes: the class itself has reclaim policy Delete, so deleting the claim would
delete the data.

When a node goes down, Kubernetes marks its pods for deletion after about five
minutes. Longhorn then removes stuck Deployment and StatefulSet pods
(`nodeDownPodDeletionPolicy`), so an app on a `longhorn` volume restarts on another
node from the second replica. This does not cover CloudNativePG pods: those clusters fail
over to [their standby](#postgresql-clusters) instead.

A recurring job, `weekly-filesystem-trim`, trims filesystems on Sundays at 10:15 IST
(04:45 UTC). Three more [back up chosen volumes](backups.md#volume-backups) to the NAS.
The trim skips detached volumes (`allowRecurringJobWhileVolumeDetached: false`). Longhorn upgrades
volume engines automatically, one volume per node at a time.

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
| `databasement/databasement-backups-pvc` | `/mnt/MasterPool/Vault/Backups` | `/backups`, from its `Databases` folder |

Syncthing and Immich's external library share the Warehouse export, and Immich's
own library sits inside it. The database and volume backups sit inside the Vault export. The
apps that write to these shares run as UID/GID 1000, so the NAS permissions must
allow that user. The NFS driver applies a pod's
`fsGroup` to every file in a share unless the pod's claim reference has
`readOnly: true`, so set it there, not only on the volume mount. For a share an app writes to, set
`fsGroupChangePolicy: OnRootMismatch`, or each start walks through every file first. Jellyfin, outside the cluster,
reads the same Vault export.

## PostgreSQL clusters

CloudNativePG (operator in namespace `cloudnative-pg`) runs these clusters, each
declared in its app's folder under `charts/`:

| Cluster | Namespace | Instances | Used by |
|---|---|---|---|
| `firefly-iii-cnpg` | `firefly-iii` | 2 | Firefly III |
| `immich-database` | `immich` | 2 | Immich (VectorChord image) |
| `media-postgres` | `media` | 2 | The media apps; see [Media stack](apps/media/index.md#shared-database) |
| `sonarqube-database` | `sonarqube` | 2 | SonarQube |
| `speedtest-tracker-cnpg` | `monitoring` | 2 | Speedtest Tracker |
| `umami-cnpg` | `umami` | 2 | Umami |
| `vaultwarden-postgres` | `vaultwarden` | 2 | Vaultwarden |

Apps connect to `<cluster>-rw.<namespace>.svc:5432`, which always points at the
writable primary. Each cluster has a primary and a standby on different nodes. When the
primary's node goes down, the operator promotes the standby, usually within a minute. The
operator runs two pods on different nodes: one is active, and the other takes over if that
node goes down.

A write is confirmed once the standby has it, so a failover loses nothing. While the
standby is down, the primary carries on alone.

The clusters use `longhorn-single`, because the standby is already the second copy.

A primary keeps WAL for a standby that is offline. `max_slot_wal_keep_size` limits this
so the volume cannot fill up. A standby that misses
more than the limit cannot catch up. The same applies when its disk is lost. Check that it
is not the current primary, then delete its claim and pod, and the operator builds a new one:

```sh
kubectl -n <ns> get cluster <cluster> -o jsonpath='{.status.currentPrimary}{"\n"}'
kubectl -n <ns> delete pvc/<standby> pod/<standby>
```

Each instance has its own volume:

| Cluster | Volume | WAL settings |
|---|---|---|
| `immich-database`, `media-postgres` | 2 GiB | Default: keeps 512 MB |
| `firefly-iii-cnpg`, `sonarqube-database`, `umami-cnpg` | 1 GiB | `wal_keep_size: 64MB`, `max_wal_size: 256MB` |
| `speedtest-tracker-cnpg`, `vaultwarden-postgres` | 512 MiB | `wal_keep_size: 64MB`, `max_wal_size: 256MB` |

To make a volume bigger, raise `storage.size`. To make it smaller, see
[Making a database cluster smaller](#making-a-database-cluster-smaller).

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
| Scrutiny | InfluxDB in the same pod, backed up [with its volume](backups.md#volume-backups) | `scrutiny-influxdb` |

## Changing storage safely

- Changing a StatefulSet's `volumeClaimTemplates` is rejected by Kubernetes. The
  PR preview reports it as **Blocked**. Resize the existing PVC instead (Longhorn
  allows expansion), or plan a migration.
- Deleting a claim keeps its volume (reclaim policy Retain). Prometheus's volume is the
  exception: it is deleted with its claim.
- Removing an Application file deletes its claims and database clusters, except those marked
  `Delete=false`. The preview flags this as **Deletes data**; see
  [Delivery](delivery.md#removing-an-application).
- Before a restore, find a real backup and its date, match the PostgreSQL major
  version and extensions (Immich needs VectorChord), restore the matching
  Secrets, and test on a copy before pointing the app at it. See
  [Restoring one app](backups.md#restoring-one-app).

## Making a volume smaller

Kubernetes can grow a claim but not shrink it, so a smaller volume means a new claim and
copying the files across. Part of each volume goes to the filesystem: 128Mi leaves about
104 MB for files and 256Mi about 224 MB.

1. Turn off auto-sync on `argocd-apps`, then on the app, and scale the app to 0.
2. Back up the volume in the Longhorn UI, and copy its files to another machine.
3. Note the volume name (`kubectl -n <namespace> get pvc <claim>`) and delete the claim. The
   volume is kept, because its reclaim policy is Retain.
4. Set the new size in the app's values file and open the PR. The preview passes only when
   the old claim is gone. For a size in `volumeClaimTemplates` (Ghost's and Uptime Kuma's
   databases), delete the StatefulSet too, and sync it in the next step so that it creates the
   claim.
5. Merge, then sync only the `PersistentVolumeClaim` in Argo CD. The chart creates the claim
   and Longhorn a new volume for it.
6. Point the old volume at a temporary claim: remove `spec.claimRef` from its
   PersistentVolume, and create a claim with `volumeName` set to it.
7. Mount both claims in a temporary pod, copy with `cp -a /old/. /new/` and compare
   checksums.
8. Delete the pod and the temporary claim, scale the app up and turn auto-sync back on.
9. After a few days, delete the old PersistentVolume, and the old volume and its backups in
   the Longhorn UI.

### Making a database cluster smaller

The operator rejects a smaller `storage.size`, so each instance is rebuilt on a new volume.
The cluster keeps its name, and the app loses its connection for a few seconds in step 5.

1. Dump the database, and turn off auto-sync on `argocd-apps`, then on the app.
2. Set the new size and add a third instance, with the operator's check off for that one
   change:

    ```sh
    kubectl -n <ns> patch cluster <cluster> --type=merge -p '{"metadata":{"annotations":{"cnpg.io/validation":"disabled"}},"spec":{"instances":3,"storage":{"size":"<size>"}}}'
    kubectl -n <ns> annotate cluster <cluster> cnpg.io/validation-
    ```

3. Wait until `kubectl -n <ns> get cluster <cluster>` shows 3 ready instances.
4. Rebuild the old standby, and wait for 3 ready instances again:

    ```sh
    kubectl -n <ns> delete pvc/<standby> pod/<standby>
    ```

5. Make that standby the primary with the
   [cnpg plugin](https://cloudnative-pg.io/documentation/current/kubectl-plugin/):

    ```sh
    kubectl cnpg promote <cluster> <standby> -n <ns>
    ```

6. Rebuild the old primary the same way as in step 4.
7. Set `instances` back to 2, merge the PR with the new size, and turn auto-sync back on.
8. Delete the old PersistentVolumes, and their volumes in the Longhorn UI.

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
kubectl -n immich exec -it svc/immich-database-rw -c postgres -- psql -U postgres immich

# Free space inside a pod's mounted volume
kubectl -n media exec deploy/radarr -- df -h /config /vault
```

Configuration: [Longhorn](https://github.com/harish2k01/homelab-ops/tree/main/charts/longhorn),
[NFS CSI](https://github.com/harish2k01/homelab-ops/blob/main/charts/csi-driver-nfs/values.yaml),
[CloudNativePG](https://github.com/harish2k01/homelab-ops/blob/main/charts/cloudnative-pg/values.yaml),
[media volume and database](https://github.com/harish2k01/homelab-ops/tree/main/charts/media).
