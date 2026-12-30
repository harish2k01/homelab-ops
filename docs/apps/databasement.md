---
icon: lucide/database-backup
---

# Databasement

Database backups with a web UI at `databasement.k8s.harish2k01.xyz`, namespace
`databasement`. It dumps every app's PostgreSQL, MySQL or MariaDB database, and its own
SQLite file, every night and keeps the dumps on the NAS.

```mermaid
flowchart LR
  B[Browser] --> GI[traefik-gateway] --> A[databasement:80]
  A --> S[(PVC databasement-storage<br/>app settings, SQLite)]
  A -->|pg_dump, mysqldump| D[(App databases)]
  A --> N[(NFS databasement-backups-pvc<br/>mounted at /backups)]
```

A new database is backed up only after it is added in the web UI. Servers, schedules
and retention are stored in the app, not in Git.

- **First visit:** registers the administrator. Sign-up closes after that.
- **NAS folder:** `/mnt/MasterPool/Vault/Backups/Databases`, writable by UID/GID 1000.
  In the app it is a Local volume with the path `/backups`. It must exist before the
  pod starts. FileBrowser shows it, read-only, with the rest of Vault,
  and the media apps that mount Vault can write to it.
- **App key:** `app-key` in the Secret `databasement-app-key` encrypts the saved
  database passwords and any encrypted backups. Neither can be read without it, so
  keep a copy outside the cluster.
- **Its own settings** are on a 128 MiB Longhorn volume, `charts/databasement/storage-pvc.yaml`,
  which is [backed up to the NAS](../backups.md#volume-backups) too.
- **Schedules** follow the `Asia/Kolkata` timezone.
- **Every backup is a full dump.** Retention keeps 7 daily, 4 weekly and
  12 monthly backups.

The logins it uses, Immich's dump flags and the restore steps are in
[Backups and recovery](../backups.md).

## Useful commands

```sh
kubectl -n databasement logs deploy/databasement -c databasement-worker --tail=100
kubectl -n databasement exec deploy/databasement -c databasement -- ls -lh /backups
```

Configuration: [`charts/databasement`](https://github.com/harish2k01/homelab-ops/tree/main/charts/databasement), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/databasement.yaml).
