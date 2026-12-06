---
icon: lucide/database
---

# Storage and databases

Storage does three jobs here: keeping each app's configuration, sharing media
and photo libraries, and holding database state. Each uses a different backend
and fails in a different way.

!!! danger "Nothing is backed up off the cluster"
    Longhorn has no backup target, no CloudNativePG cluster has `spec.backup`,
    and RailWatch's dump CronJob is switched off. Two Longhorn replicas protect
    against a lost disk or node, not against deletion, corruption or losing the
    cluster. Treat every PVC as the only copy.

## Longhorn: app configuration and databases

Longhorn provides the default StorageClass `longhorn`: ext4, **two replicas**,
best-effort data locality, immediate binding, volume expansion allowed and
reclaim policy **Retain**. The storage nodes are `hermes`, `apollo` and
`athena`; each keeps replica data under `/var/lib/longhorn` on XFS. `zeus` stores
no replicas. A second class, `longhorn-static`, exists for importing existing
Longhorn volumes and uses reclaim policy Delete.

A recurring job, `weekly-filesystem-trim`, trims filesystems on Sundays at 04:45.
That reclaims space; it is not a backup. Longhorn also upgrades volume engines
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

Syncthing and Immich's external library share the Warehouse export, and Immich's
own library sits inside it. The apps that write to these shares run as UID/GID
1000, so the NAS permissions must allow that user. Jellyfin, outside the cluster,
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
| `umami-cnpg` | `umami` | 1 | Umami |

Apps connect to `<cluster>-rw.<namespace>.svc:5432`, which always points at the
writable primary. All data volumes are on Longhorn. Only `media-postgres` has a
standby. For the others, a lost pod means downtime until it comes back, even
though its volume has two replicas.

Other databases that are not CloudNativePG:

| App | Database | Volume |
|---|---|---|
| Ghost | MySQL StatefulSet `ghost-mysql` | `data-ghost-mysql-0` |
| Uptime Kuma | MariaDB StatefulSet `uptime-kuma-db` | `data-uptime-kuma-db-0` |
| RailWatch | PostgreSQL StatefulSet `railwatch-postgres` | `railwatch-postgres-data` |
| Vaultwarden, Speedtest Tracker | SQLite on the app's own volume | |
| Scrutiny | InfluxDB in the same pod | `scrutiny-influxdb` |

## When a pod cannot mount its volume

Check the PVC binding first, then the mount events, then the storage system.

```sh
kubectl -n <ns> get pods,pvc
kubectl -n <ns> describe pod <pod>        # Events at the bottom
kubectl -n <ns> get events --sort-by=.lastTimestamp
```

**NFS claims** (`FailedMount`, timeouts, permission denied):

```sh
kubectl get pv media-vault-pv -o yaml      # server and path
kubectl -n kube-system get ds csi-nfs-node -o wide
kubectl -n kube-system get pods -o wide | grep csi-nfs-node
```

- A timeout in every consumer points at the NAS, the export or the network.
  A timeout on one node points at that node's `csi-nfs-node` pod.
- `Permission denied` means the NAS export or directory ownership does not allow
  UID/GID 1000. Check the exact directory, not just the mount root.
- A read-only error under `/external-library` is expected: that mount is
  read-only on purpose.
- **Do not delete and recreate the claim.** That changes the binding and fixes
  nothing on the NAS.

**Longhorn claims** (attach errors, Pending, degraded):

- Compare the pod's node with the volume's attached node.
- `Degraded` means fewer healthy replicas than requested. Look at the node and
  disk that lost theirs, and let Longhorn rebuild.
- A multi-attach error after a node crash: make sure the old writer has really
  stopped before detaching anything.
- Force-detaching, deleting replicas or salvaging can corrupt data. Before doing
  any of them, write down the volume handle, which replicas exist and which copy
  is authoritative.

## When PostgreSQL is unhealthy

```sh
kubectl get clusters.postgresql.cnpg.io -A
kubectl -n <ns> describe cluster <cluster>
kubectl -n <ns> logs <cluster>-1 -c postgres --tail=100
kubectl -n <ns> get endpointslice -l kubernetes.io/service-name=<cluster>-rw
```

Start in the app's namespace, not the operator's. A healthy cluster reports
`Cluster in healthy state` and has a ready `-rw` endpoint.

- No `-rw` endpoint: the database pod is down. Check its volume before anything
  else.
- Ready endpoint but authentication fails: the app's Secret reference does not
  match the database role.
- A webhook error when applying a Cluster is an operator problem
  (`kubectl -n cloudnative-pg logs deploy/cloudnative-pg`), not a database
  problem.

**Never delete a database PVC to make a pod start.** That deletes the database.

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
  Secrets, and test on a copy before pointing the app at it.

Configuration: [Longhorn](https://github.com/harish2k01/homelab-ops/tree/main/charts/longhorn),
[NFS CSI](https://github.com/harish2k01/homelab-ops/blob/main/charts/csi-driver-nfs/values.yaml),
[CloudNativePG](https://github.com/harish2k01/homelab-ops/blob/main/charts/cloudnative-pg/values.yaml),
[media volume and database](https://github.com/harish2k01/homelab-ops/tree/main/charts/media).
