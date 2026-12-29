---
icon: lucide/database-backup
---

# Databasement

Database backups with a web UI at `databasement.k8s.harish2k01.xyz`, namespace
`databasement`. It dumps PostgreSQL, MySQL and MariaDB databases on a schedule
and keeps the dumps on the NAS.

```mermaid
flowchart LR
  B[Browser] --> GI[traefik-gateway] --> A[databasement:80]
  A --> S[(PVC databasement-storage<br/>app settings, SQLite)]
  A -->|pg_dump, mysqldump| D[(App databases)]
  A --> N[(NFS databasement-backups-pvc<br/>mounted at /backups)]
```

A database is backed up only after it is added in the web UI. Servers, schedules
and retention are stored in the app, not in Git.

- **First visit:** registers the administrator. Sign-up closes after that.
- **NAS folder:** `/mnt/MasterPool/Vault/Backups`, writable by UID/GID 1000.
  In the app it is a Local volume with the path `/backups`. It must exist before the
  pod starts. FileBrowser shows it, read-only, with the rest of Vault,
  and the media apps that mount Vault can write to it.
- **App key:** `app-key` in the Secret `databasement-app-key` encrypts the saved
  database passwords and any encrypted backups. Neither can be read without it, so
  keep a copy outside the cluster.
- **Schedules** follow the `Asia/Kolkata` timezone.
- **Every backup is a full dump.** Retention can keep a number of daily, weekly
  and monthly backups.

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
- **CloudNativePG** creates the login from a `DatabaseRole` with the built-in
  `pg_read_all_data` role. Vaultwarden and Speedtest Tracker also have a `Database`
  resource that lets it connect.
- **Ghost and RailWatch** create it with a Job after each sync.
- **Uptime Kuma** uses its own `uptime_kuma` login, with `--no-tablespaces` in **Extra
  Dump Flags**. Its root password was generated at random and not saved, so nothing can
  create another login.
- **RailWatch's** network policy lets Databasement's pods reach its database.

## Immich's dump flags

Set **Extra Dump Flags** on the Immich server to:

```text
--extension=pg_trgm --extension=unaccent --extension=uuid-ossp
```

Immich's search extensions belong to `postgres`, and Immich's own login cannot replace
them. These flags leave them out of the dump, so the `immich` login can restore it. The
operator adds them when it creates the cluster.

## Restoring

The `backup` login cannot restore. Use the app's own login, which owns the database,
and stop the app first. A restore replaces the tables in the target database.

**In Databasement:** add a server that logs in as the app's own user, then restore the
snapshot to it. Leave **Drop and recreate database before restore** off, because the
app's login cannot create databases.

**Without Databasement:** unpack the `.sql.gz` file from the Vault share, then load it.
`SET ROLE` makes the app's login the owner of the restored tables.

```sh
# CloudNativePG: use the cluster's primary pod
kubectl -n firefly-iii exec -i firefly-iii-cnpg-1 -c postgres -- \
  psql -U postgres -d firefly -v ON_ERROR_STOP=1 -c "SET ROLE firefly" -f - < firefly.sql

# Ghost (MySQL)
kubectl -n ghost exec -i ghost-mysql8-0 -- \
  sh -c 'MYSQL_PWD=$MYSQL_PASSWORD mysql -u ghost ghost' < ghost.sql
```

A dump holds one database: its tables, data, indexes and constraints. It does not hold
logins or passwords. Those come from Git, so on a new server Argo CD and the operator
create them before you restore. On a new cluster, restore the
[Sealed Secrets key](../secrets.md) first, or those passwords cannot be decrypted.

Files outside the databases, such as Ghost's images, are not in these backups.

## Useful commands

```sh
kubectl -n databasement logs deploy/databasement -c databasement-worker --tail=100
kubectl -n databasement exec deploy/databasement -c databasement -- ls -lh /backups

# Whether the operator created each backup login
kubectl get databaseroles.postgresql.cnpg.io -A
```

Configuration: [`charts/databasement`](https://github.com/harish2k01/homelab-ops/tree/main/charts/databasement), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/databasement.yaml).
