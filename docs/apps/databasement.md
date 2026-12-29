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

## Adding a CloudNativePG database

Use host `<cluster>-rw.<namespace>.svc`, port 5432 and the app's own database user.
Set **Connection database** to the app's database: newer clusters do not let that
user connect to the default `postgres` database.

That user can read everything in its database, but it is not a superuser and cannot
create databases. Restore as a superuser when the target database does not exist yet
or the dump contains extensions the user does not own, as Immich's does.

RailWatch's network policy only lets its own pods reach its database, so Databasement
cannot back it up without a new rule.

## Useful commands

```sh
kubectl -n databasement logs deploy/databasement -c databasement-worker --tail=100
kubectl -n databasement exec deploy/databasement -c databasement -- ls -lh /backups
```

Configuration: [`charts/databasement`](https://github.com/harish2k01/homelab-ops/tree/main/charts/databasement), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/databasement.yaml).
