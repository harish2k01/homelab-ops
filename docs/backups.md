---
icon: lucide/archive-restore
---

# Backups and recovery

Every PostgreSQL, MySQL and MariaDB database is copied to the NAS each night. Other files on
Longhorn volumes, such as settings, uploads and SQLite databases, are kept only in the cluster.

| What | Where the copy is | Covers |
|---|---|---|
| Configuration and encrypted secrets | GitHub | Every app Argo CD manages |
| Databases | `/mnt/MasterPool/Vault/Backups` on the NAS | All ten database servers, and [Databasement](apps/databasement.md)'s own settings |
| Immich database | `ImmichMetaData/backups` on the NAS | Immich's own nightly dump |
| Longhorn volumes | None | Two copies on different nodes: two replicas, or a [primary and a standby](storage.md#postgresql-clusters) for the CloudNativePG clusters |
| Sealed Secrets keys | None, unless you [export them](secrets.md#sealed-secrets) | Every password in Git |

The database backups are on the same NAS as the media and photo libraries.

Databasement runs at 02:00 and keeps 7 daily, 4 weekly and 12 monthly backups of each
database. This is set in its web UI, so a new database is not backed up until you add it
there.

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
4. **Check the app's files.** Those in the table below must match the database. They stay in
   place when you restore only the database.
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

## Rebuilding the cluster

1. Install the nodes from the `olympus-talos-k8s-cluster` repository. Its README covers
   reinstalling a node and restoring etcd.
2. Restore the [Sealed Secrets keys](secrets.md#sealed-secrets). Without them, no
   password in Git can be decrypted.
3. Install Argo CD and apply `bootstrap/argocd-apps.yaml`. It creates the apps, the
   logins and empty databases.
4. Restore Databasement's own file, add the servers to it again, or restore the dumps by
   hand.
5. Restore each app as above. The apps start with empty databases, and a restore
   replaces those tables.

## Useful commands

```sh
# Backup files on the NAS
kubectl -n databasement exec deploy/databasement -c databasement -- find /backups -type f

# Whether the operator created each backup login
kubectl get databaseroles.postgresql.cnpg.io -A

# Which pod is the current primary of a cluster
kubectl -n media get cluster media-postgres -o jsonpath='{.status.currentPrimary}{"\n"}'
```

Copy a `backup` password to the clipboard:

```sh
kubectl -n firefly-iii get secret firefly-iii-cnpg-backup -o jsonpath='{.data.password}' | base64 -d | clip
```
