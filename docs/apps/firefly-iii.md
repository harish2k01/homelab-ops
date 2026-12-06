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

## Configuration and state

- **Database:** CloudNativePG cluster `firefly-iii-cnpg`, one instance, declared
  under `cnpg:` in the values. **No backups.**
- **Attachments:** Longhorn claim `firefly-iii-upload` at
  `/var/www/html/storage/upload`.
- **Secret `firefly-iii-secret`:** app encryption key, database password and the
  cron token. Keep the original encryption key with any backup: data restored
  without it cannot be decrypted.
- **CronJob `firefly-iii-cron`:** calls the cron endpoint daily at 03:00. The
  CronJob has no `timeZone` set, so it runs in the cluster's time zone, not the
  app's `TZ=Asia/Kolkata`.
- Sessions and cache are file-based (the Redis host in the values is a
  placeholder, not a dependency). Mail goes through `smtp.mail.me.com:587`.

```sh
kubectl -n firefly-iii get deploy,cluster,pvc
kubectl -n firefly-iii logs deploy/firefly-iii --tail=120
kubectl -n firefly-iii logs firefly-iii-cnpg-1 -c postgres --tail=100
kubectl -n firefly-iii port-forward svc/firefly-iii 8080:80   # then /health
```

Fix database start-up or login errors before retrying a failed migration. If
recurring jobs did not run, check `kubectl -n firefly-iii get jobs` and that
job's logs before running it by hand, so financial actions do not run twice.

## Luma

Luma is a separate frontend for Firefly, deployed with Helm outside Argo CD, so
nothing in this repository manages or updates it. If Luma fails while Firefly
works directly, look at Luma's own repository and
`kubectl -n firefly-iii logs deploy/luma`.

## Restoring

Restore the PostgreSQL data, the uploads and the original `firefly-iii-secret`
together, then check balances, an attachment, login and the cron job.
