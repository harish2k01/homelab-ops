---
icon: lucide/archive-restore
---

# Backups and recovery

Databases are backed up to the NAS every night. The volumes in the cluster are not.

| What | Where the copy is | Covers |
|---|---|---|
| Configuration and encrypted secrets | GitHub | Every app Argo CD manages |
| Databases | `/mnt/MasterPool/Vault/Backups` on the NAS | All ten database servers, and [Databasement](apps/databasement.md)'s own settings |
| Immich database | `ImmichMetaData/backups` on the NAS | Immich's own nightly dump |
| Longhorn volumes | None | Two replicas protect against a lost disk or node, not against deletion or losing the cluster |
| Sealed Secrets keys | None, unless you [export them](secrets.md#sealed-secrets) | Every password in Git |

The database backups and the media and photo libraries share one NAS. Losing it loses them all.

Databasement runs at 02:00 and keeps 7 daily, 4 weekly and 12 monthly backups of each
database. This is set in its web UI, so a new database is not backed up until you add it
there.

## Is the database enough?

| App | Database enough? | Also needed |
|---|---|---|
| RailWatch, SonarQube, Speedtest Tracker, Umami | Yes | |
| Firefly III | Only without attachments | Volume `firefly-iii-upload` |
| Vaultwarden | Only without attachments and file sends | Volume `vaultwarden`. Losing its `rsa_key.pem` signs every client out |
| Uptime Kuma | Yes | |
| Ghost | No | Volume `ghost-content-migrated-20261106`: images and themes |
| Immich | No | The photo library on the NAS |
| Bazarr, Prowlarr, Radarr, Seerr, Sonarr | No | Each app's config volume: settings and API keys |

These apps keep everything in a volume, so nothing backs them up: AdGuard Home (the Raspberry
Pi has a copy of its settings), FileBrowser Quantum, firefly-mcp, FreshRSS, Grafana, Homepage,
Iris, Karakeep, Navidrome (settings and playlists), ntfy, Profilarr, qBittorrent, Scrutiny,
Syncthing (identity and settings) and Wallos.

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
  Dump Flags**. Its root password was generated at random and not saved, so nothing can
  create another login.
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
2. **Stop the app:** `kubectl -n <namespace> scale deploy/<app> --replicas=0`. Leave its
   database running.
3. **Restore the database** in one of the two ways below.
4. **Restore the volume's files** from the same point in time, if the app needs them.
5. **Turn auto-sync back on** for `argocd-apps`. It restores the app's setting, and the
   app starts again.

### With Databasement

Add a server that logs in as the app's own user, then restore the snapshot to it. Leave
**Drop and recreate database before restore** off, because the app's login cannot create
databases.

### Without Databasement

Unpack the `.sql.gz` file from the Vault share, then load it. `SET ROLE` makes the
app's login the owner of the restored tables.

```sh
# CloudNativePG: use the cluster's primary pod
kubectl -n firefly-iii exec -i firefly-iii-cnpg-1 -c postgres -- \
  psql -U postgres -d firefly -v ON_ERROR_STOP=1 -c "SET ROLE firefly" -f - < firefly.sql

# Ghost (MySQL)
kubectl -n ghost exec -i ghost-mysql8-0 -- \
  sh -c 'MYSQL_PWD=$MYSQL_PASSWORD mysql -u ghost ghost' < ghost.sql
```

Immich's PostgreSQL is too old to understand the `\restrict` and `\unrestrict` lines in the
dump, so remove them. Its dump is large, so copy it into the pod first:

```sh
kubectl -n immich cp -c postgres immich.sql immich-database-1:/var/lib/postgresql/data/restore.sql
kubectl -n immich exec immich-database-1 -c postgres -- sh -c \
  'sed -E "/^.(un)?restrict [A-Za-z0-9]+$/d" /var/lib/postgresql/data/restore.sql | psql -U postgres -d immich -v ON_ERROR_STOP=1 -c "SET ROLE immich" -f -'
kubectl -n immich exec immich-database-1 -c postgres -- rm /var/lib/postgresql/data/restore.sql
```

PowerShell has no `<`, so wrap the command in `cmd /c`:

```powershell
cmd /c "kubectl -n firefly-iii exec -i firefly-iii-cnpg-1 -c postgres -- psql -U postgres -d firefly -v ON_ERROR_STOP=1 -c ""SET ROLE firefly"" -f - < firefly.sql"
```

A dump holds one database: its tables, data, indexes and constraints. It does not hold
logins or passwords, which Argo CD and the operator create on a new server.

## Rebuilding the cluster

1. Restore the [Sealed Secrets keys](secrets.md#sealed-secrets). Without them, no
   password in Git can be decrypted.
2. Install Argo CD and apply `bootstrap/argocd-apps.yaml`. It creates the apps, the
   logins and empty databases.
3. Restore Databasement's own file, add the servers to it again, or restore the dumps by
   hand.
4. Restore each app as above. The apps start with empty databases, and a restore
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

Copy a `backup` password to the clipboard in PowerShell:

```powershell
[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String((kubectl -n firefly-iii get secret firefly-iii-cnpg-backup -o jsonpath='{.data.password}'))) | Set-Clipboard
```
