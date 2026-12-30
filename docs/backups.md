---
icon: lucide/archive-restore
---

# Backups and recovery

Two jobs copy data to the NAS each night. [Databasement](apps/databasement.md) dumps every
PostgreSQL, MySQL and MariaDB database. Longhorn backs up the volumes [chosen for
it](#choosing-what-to-back-up), which hold settings, uploads and SQLite databases.

| What | Where the copy is | Covers |
|---|---|---|
| Configuration and encrypted secrets | GitHub | Every app Argo CD manages |
| Databases | `/mnt/MasterPool/Vault/Backups/Databases` on the NAS | All ten database servers, and [Databasement](apps/databasement.md)'s own settings |
| Immich database | `ImmichMetaData/backups` on the NAS | Immich's own nightly dump |
| Longhorn volumes | `/mnt/MasterPool/Vault/Backups/Volumes` on the NAS | Volumes with the [backup labels](#choosing-what-to-back-up) |
| Sealed Secrets keys | None, unless you [export them](secrets.md#sealed-secrets) | Every password in Git |

These backups are on the same NAS as the media and photo libraries.

Databasement runs at 02:00 and keeps 7 daily, 4 weekly and 12 monthly backups of each
database. This is set in its web UI, so a new database is not backed up until you add it
there.

## Volume backups

Longhorn backs up only the volumes in its `backup` group. A new app is not backed up until you
[add it](#choosing-what-to-back-up). The schedules are in `charts/longhorn/values.yaml`, in UTC:

| Job | Runs (IST) | Keeps |
|---|---|---|
| `daily-backup` | Every night at 02:15 | 7 |
| `weekly-backup` | Sundays at 03:00 | 4 |
| `monthly-backup` | The 1st at 06:00 | 12 |

- **Only changes are sent.** Each backup can still be restored in full. Every fourth weekly
  run uploads everything again, to replace any block damaged on the NAS.
- **Apps keep running.** A backup is a snapshot from one moment.
- **The files are Longhorn's own format,** so restore them through Longhorn, not by copying
  them from the NAS.
- **To restore one,** see [Restoring files from a Longhorn
  backup](#restoring-files-from-a-longhorn-backup), or [Restoring a deleted
  app](#restoring-a-deleted-app) if the app is gone.
- **NAS access:** Longhorn mounts the folder over NFS and writes as root. The NAS turns root into
  user 1000, set with **Maproot User** and **Maproot Group** on the Vault NFS share.
- **A nightly message** goes to Discord at 02:45 IST. It lists every chosen volume with ✅ or ❌, the
  size of its backup and how much of it was new. No message means the monitoring needs a look.
- **Alerts** go to Discord when a backup fails, when a chosen volume has had none for 26 hours, and when
  Longhorn cannot reach the NAS.

### Choosing what to back up

Two labels on a volume's claim turn its backup on:

```yaml
recurring-job.longhorn.io/source: enabled
recurring-job-group.longhorn.io/backup: enabled
```

Set them in the app's `values.yaml`, for example for Radarr:

```yaml
persistence:
  config:
    labels:
      recurring-job.longhorn.io/source: enabled
      recurring-job-group.longhorn.io/backup: enabled
```

| App | Where the labels go |
|---|---|
| Apps from [charts.harish2k01.in](https://charts.harish2k01.in) | `labels` next to the volume's `size` |
| Grafana | `grafana.persistence.extraPvcLabels` |
| Databasement, Ghost, Karakeep | The claim in `charts/databasement/storage-pvc.yaml`, `charts/ghost/mysql8.yaml` and `charts/karakeep/data-pvc.yaml` |
| Olympus | The claim in the [iris](https://github.com/harish2k01/iris) repository's `deploy` folder |

- **Database servers don't need the labels,** because Databasement dumps them. Neither does data an
  app can build again, such as caches and search indexes.
- **To stop a backup,** change `recurring-job-group.longhorn.io/backup` to
  `recurring-job-group.longhorn.io/default` and keep the other label. Longhorn ignores a claim with no
  labels, so removing both leaves the backup on. Backups already on the NAS stay until you
  delete them in the Longhorn UI.

### Checking backups

The **Volume backups** section of the [Storage & Backups
dashboard](https://grafana.k8s.harish2k01.xyz/d/storage-backups) shows each volume's last backup,
how many are kept, and failures.

```sh
# Volumes that are backed up
kubectl get pvc -A -l recurring-job-group.longhorn.io/backup=enabled

# Backups on the NAS, newest last
kubectl -n longhorn-system get backups.longhorn.io --sort-by=.status.backupCreatedAt

# Back up every chosen volume now
kubectl -n longhorn-system create job --from=cronjob/daily-backup daily-backup-manual
kubectl -n longhorn-system delete job daily-backup-manual   # when it has finished
```

## The backup login

Each server has a login named `backup` that can read all the data but cannot change
it. Databasement uses it everywhere except Uptime Kuma. It is declared in each app's
`backup-user.yaml`, with its password in a SealedSecret.

| Server | Host | Databases | Password Secret |
|---|---|---|---|
| Firefly III | `firefly-iii-cnpg-rw.firefly-iii.svc` | `firefly` | `firefly-iii/firefly-iii-cnpg-backup` |
| Immich | `immich-database-rw.immich.svc` | `immich` | `immich/immich-database-backup` |
| Media apps | `media-postgres-rw.media.svc` | all except `app` and `postgres` | `media/media-postgres-backup` |
| RailWatch | `railwatch-postgres.railwatch.svc` | `railwatch` | `railwatch/railwatch-postgres-backup` |
| SonarQube | `sonarqube-database-rw.sonarqube.svc` | `sonarqube` | `sonarqube/sonarqube-database-backup` |
| Speedtest Tracker | `speedtest-tracker-cnpg-rw.monitoring.svc` | `speedtest_tracker` | `monitoring/speedtest-tracker-cnpg-backup` |
| Umami | `umami-cnpg-rw.umami.svc` | `umami` | `umami/umami-cnpg-backup` |
| Vaultwarden | `vaultwarden-postgres-rw.vaultwarden.svc` | `vaultwarden` | `vaultwarden/vaultwarden-postgres-backup` |
| Ghost (MySQL) | `ghost-mysql8.ghost.svc` | `ghost` | `ghost/ghost-mysql8-backup` |
| Uptime Kuma (MariaDB) | `uptime-kuma-db.monitoring.svc` | `uptime_kuma` | `monitoring/uptime-kuma-secret`, key `db-password` |

- **PostgreSQL:** port 5432. Set **Connection database** to one of the server's
  databases, because some servers refuse this login on the default `postgres` database.
- **No hyphens:** Databasement accepts only letters, numbers and underscores in the
  connection database and in the name of a database it restores to. Name new databases with
  underscores.
- **CloudNativePG** creates the login from a `DatabaseRole` with the built-in
  `pg_read_all_data` role. Vaultwarden and Speedtest Tracker also have a `Database`
  resource that lets it connect.
- **Ghost and RailWatch** create it with a Job after each sync.
- **Uptime Kuma** uses its own `uptime_kuma` login, with `--no-tablespaces` in **Extra
  Dump Flags**.
- **RailWatch's** network policy lets Databasement's pods reach its database.
- **Databasement** backs up its own SQLite file, `/data/database.sqlite`, without a login.
  The passwords saved in it need the original [app key](apps/databasement.md).

## Immich's dump flags

Set **Extra Dump Flags** on the Immich server to:

```text
--extension=pg_trgm --extension=unaccent --extension=uuid-ossp
```

Immich's search extensions belong to `postgres`, and Immich's own login cannot replace
them. These flags leave them out of the dump, so the `immich` login can restore it. The
operator adds them when it creates the cluster.

## Restoring one app

The `backup` login cannot restore. Use the app's own login, which owns the database. A
restore replaces the tables in the target database, so test on a copy first if you can.

1. **Pause Argo CD,** which restarts anything you stop. Turn off auto-sync on
   `argocd-apps` first, then on the app. The root turns the app's auto-sync back on
   if it is still running.
2. **Stop the app:** `kubectl -n <namespace> scale deploy/<app> --replicas=0`, or
   `statefulset/sonarqube-sonarqube` for SonarQube. Leave its database running.
3. **Restore the database** in one of the two ways below.
4. **Restore the app's files** if they are damaged or lost, with
   [Restoring files from a Longhorn
   backup](#restoring-files-from-a-longhorn-backup). Use a backup from the same night, so they match
   the database. They stay in place when you restore only the database.
5. **Turn auto-sync back on** for `argocd-apps`. It restores the app's setting, and the
   app starts again.

| App | Files outside the database |
|---|---|
| Bazarr, Prowlarr, Radarr, Seerr, Sonarr | Each app's config volume: settings and API keys |
| Firefly III | Volume `firefly-iii-upload`: attachments |
| Ghost | Volume `ghost-content-migrated-20261106`: images and themes |
| Immich | The photo library on the NAS |
| Vaultwarden | Volume `vaultwarden`: attachments, file sends and `rsa_key.pem`, which keeps clients signed in |

### With Databasement

Add a server that logs in as the app's own user, then restore the snapshot to it. Leave
**Drop and recreate database before restore** off, because the app's login cannot create
databases.

### Without Databasement

Unpack the `.sql.gz` file from the Vault share, then load it. `SET ROLE` makes the
app's login the owner of the restored tables.

```sh
# CloudNativePG: the -rw Service points at the primary
kubectl -n firefly-iii exec -i svc/firefly-iii-cnpg-rw -c postgres -- \
  psql -U postgres -d firefly -v ON_ERROR_STOP=1 -c "SET ROLE firefly" -f - < firefly.sql

# Ghost (MySQL)
kubectl -n ghost exec -i ghost-mysql8-0 -- \
  sh -c 'MYSQL_PWD=$MYSQL_PASSWORD mysql -u ghost ghost' < ghost.sql
```

Immich's PostgreSQL is too old to understand the `\restrict` and `\unrestrict` lines in the
dump, so remove them. Its dump is large, so copy it into the pod first:

```sh
kubectl -n immich exec -i svc/immich-database-rw -c postgres -- \
  sh -c 'cat > /var/lib/postgresql/data/restore.sql' < immich.sql
kubectl -n immich exec svc/immich-database-rw -c postgres -- sh -c \
  'sed -E "/^.(un)?restrict [A-Za-z0-9]+$/d" /var/lib/postgresql/data/restore.sql | psql -U postgres -d immich -v ON_ERROR_STOP=1 -c "SET ROLE immich" -f -'
kubectl -n immich exec svc/immich-database-rw -c postgres -- rm /var/lib/postgresql/data/restore.sql
```

A dump holds one database: its tables, data, indexes and constraints. It does not hold
logins or passwords, which Argo CD and the operator create on a new server.

## Restoring files from a Longhorn backup

This is for an app that still exists. If the app is gone, start with
[Restoring a deleted app](#restoring-a-deleted-app).

Longhorn restores a backup to a new volume. Copy the files from it into the app's own volume,
so the app's claim stays as it is in Git. An app without a database needs only
steps 1, 2 and 5 of [Restoring one app](#restoring-one-app) around this.

1. **Stop the app** as above, with auto-sync off.
2. **Snapshot the current volume** in the Longhorn UI, so you can go back.
3. **Restore the backup:** in the Longhorn UI, open **Backup**, find the volume by its
   claim name, pick a backup and restore it under the name `<claim>-restored`.
4. **Give it a claim:** when the new volume is detached, choose **Create PV/PVC** on it. Set
   the app's namespace and the claim name `<claim>-restored`.
5. **Copy the files.** Set the namespace and claim, then run:

    ```sh
    NS=vaultwarden CLAIM=vaultwarden

    kubectl -n $NS apply -f - <<EOF
    apiVersion: v1
    kind: Pod
    metadata:
      name: volume-restore
    spec:
      restartPolicy: Never
      containers:
        - name: copy
          image: busybox:1.38
          command:
            - sh
            - -ec
            - |
              [ -n "\$(ls -A /from | grep -v lost+found)" ]
              find /to -mindepth 1 -maxdepth 1 ! -name lost+found -exec rm -rf {} +
              cp -a /from/. /to/
              ls -la /to
          volumeMounts:
            - {name: from, mountPath: /from, readOnly: true}
            - {name: to, mountPath: /to}
      volumes:
        - name: from
          persistentVolumeClaim: {claimName: $CLAIM-restored}
        - name: to
          persistentVolumeClaim: {claimName: $CLAIM}
    EOF

    kubectl -n $NS wait pod/volume-restore --for=jsonpath='{.status.phase}'=Succeeded --timeout=10m
    kubectl -n $NS logs volume-restore
    ```

6. **Clean up:** `kubectl -n $NS delete pod/volume-restore pvc/$CLAIM-restored`, then delete
   the `-restored` volume in the Longhorn UI.
7. **Start the app** by turning auto-sync back on.

## Restoring a deleted app

Argo CD creates the app again from Git, with empty volumes and an empty database. Its passwords
come back from the SealedSecrets. Then put the data back:

1. **Bring the app back.** Revert the PR that removed its file from `argocd-apps/`, or sync
   `argocd-apps` if it was deleted only from the cluster. Wait until it is Healthy.
2. **Pause Argo CD and stop the app,** as in steps 1 and 2 of [Restoring one
   app](#restoring-one-app).
3. **Restore the database,** if it has one, [with Databasement](#with-databasement) or
   [without it](#without-databasement). Read the app's database password from its Secret again,
   because the operator makes a new one for a new cluster.
4. **Restore each volume** with [Restoring files from a Longhorn
   backup](#restoring-files-from-a-longhorn-backup). Skip its snapshot step, because the new
   volume is empty.
5. **Turn auto-sync back on** for `argocd-apps`, and check the app.

- **Finding the right backup:** a deleted volume's backups stay on the NAS until you delete them in
  the Longhorn UI. The new volume has a different name, so after the next nightly run the
  **Backup** page lists the claim twice. Pick the entry with the older dates.
- **If the old volume is still in Longhorn,** its files are newer than the backup. Deleting a claim
  keeps its volume, except Prometheus's. Give the old volume the claim `<claim>-restored`, as in
  step 6 of [Making a volume smaller](storage.md#making-a-volume-smaller), and copy from it.

## Rebuilding the cluster

1. Install the nodes from the `olympus-talos-k8s-cluster` repository. Its README covers
   reinstalling a node and restoring etcd.
2. Restore the [Sealed Secrets keys](secrets.md#sealed-secrets). Without them, no
   password in Git can be decrypted.
3. Install Argo CD and apply `bootstrap/argocd-apps.yaml`. It creates the apps, the
   logins and empty databases.
4. Restore Databasement's [volume](#restoring-files-from-a-longhorn-backup), add the servers to it again, or
   restore the dumps by hand.
5. Restore each app as above, its [volume](#restoring-files-from-a-longhorn-backup) first and then its database.
   Longhorn lists the old backups once it is running. The apps start with empty volumes and
   databases, and a restore replaces what is in them.

## Useful commands

```sh
# Backup files on the NAS
kubectl -n databasement exec deploy/databasement -c databasement -- find /backups -type f

# Which volumes are backed up
kubectl get pvc -A -l recurring-job-group.longhorn.io/backup=enabled

# When each volume was last backed up to the NAS
kubectl -n longhorn-system get volumes.longhorn.io -o custom-columns=NAMESPACE:.status.kubernetesStatus.namespace,CLAIM:.status.kubernetesStatus.pvcName,LAST_BACKUP:.status.lastBackupAt

# Whether Longhorn can reach the backup folder
kubectl -n longhorn-system get backuptargets.longhorn.io

# Whether the operator created each backup login
kubectl get databaseroles.postgresql.cnpg.io -A

# Which pod is the current primary of a cluster
kubectl -n media get cluster media-postgres -o jsonpath='{.status.currentPrimary}{"\n"}'
```

Copy a `backup` password to the clipboard:

```sh
kubectl -n firefly-iii get secret firefly-iii-cnpg-backup -o jsonpath='{.data.password}' | base64 -d | clip
```
