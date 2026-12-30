---
icon: lucide/wallet
---

# Firefly III

The finance app, in namespace `firefly-iii`, which it shares with
[firefly-mcp](firefly-mcp.md) and the Luma frontend.

| Component | Managed by | Internal | Public |
|---|---|---|---|
| Firefly III | `firefly-iii` Application | `firefly.k8s.harish2k01.xyz` | `firefly.harish2k01.xyz` |
| firefly-mcp | `firefly-mcp` Application (local chart) | `firefly-mcp.k8s.harish2k01.xyz` | `firefly-mcp.harish2k01.xyz` |
| Luma (frontend) | Installed with Helm by hand, **not** in this repository | `luma.k8s.harish2k01.xyz` | none |

```mermaid
flowchart LR
  User --> FF[firefly-iii:80]
  FF --> DB[firefly-iii-cnpg-rw:5432]
  FF --> Up[PVC firefly-iii-upload]
  Cron[CronJob firefly-iii-cron] --> FF
  MCP[firefly-mcp] -->|API| FF
  Luma --> FF
```

Both public hostnames are behind [Cloudflare Access](../networking.md#cloudflare-access), apart
from the paths AI clients call on [firefly-mcp](firefly-mcp.md).

## Configuration and state

- **Database:** CloudNativePG cluster `firefly-iii-cnpg`, a primary and a standby, declared
  under `cnpg:` in the values. Backed up nightly by [Databasement](../backups.md#the-backup-login).
- **Attachments:** Longhorn claim `firefly-iii-upload` at
  `/var/www/html/storage/upload`, [backed up nightly](../backups.md#volume-backups).
- **Secret `firefly-iii-secret`:** app encryption key, database password and the
  cron token. Keep the original encryption key with any backup: data restored
  without it cannot be decrypted.
- **CronJob `firefly-iii-cron`:** calls the cron endpoint daily at 03:00, `Asia/Kolkata`. The
  chart uses the app's `TZ` when `cronjob.timeZone` is empty.
- Sessions and cache are file-based (the Redis host in the values is a
  placeholder, not a dependency). Mail goes through `smtp.mail.me.com:587`.

## Luma

Luma is a separate frontend for Firefly, deployed with Helm outside Argo CD, so
nothing in this repository manages or updates it.

## Upgrading

Firefly III migrates the database when the new pod starts and cannot go back to
an older version. Before changing the chart version or `image.tag`, dump the
database outside the cluster:

```sh
kubectl -n firefly-iii exec svc/firefly-iii-cnpg-rw -c postgres -- pg_dumpall > firefly-iii-cnpg.sql
```

Check that the file ends with `PostgreSQL database cluster dump complete`. To
roll back, restore the dump and pin the previous chart version. After an
upgrade, check firefly-mcp and Luma as well, since both use the Firefly API.

## Restoring

Restore the PostgreSQL data, the uploads and the original `firefly-iii-secret`
together, then check balances, an attachment, login and the cron job. Steps:
[Restoring one app](../backups.md#restoring-one-app).

## Useful commands

```sh
kubectl -n firefly-iii logs deploy/firefly-iii --tail=100
kubectl -n firefly-iii exec -it svc/firefly-iii-cnpg-rw -c postgres -- psql -U postgres
# Run the daily cron job now
kubectl -n firefly-iii create job --from=cronjob/firefly-iii-cron firefly-cron-manual-$(date +%s)
kubectl -n firefly-iii port-forward svc/firefly-iii 8080:80
```
