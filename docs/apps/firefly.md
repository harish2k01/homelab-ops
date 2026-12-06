# Firefly III, firefly-mcp and Luma

Namespace `firefly-iii` holds the finance app and two companions.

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
  Agent[MCP client] --> MCP[firefly-mcp:80]
  MCP -->|API| FF
  MCP --> State[PVC: SQLite state]
  Luma --> FF
```

## Firefly III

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

## firefly-mcp

An [MCP server](https://github.com/harish2k01/firefly-mcp) that lets an AI
client work with Firefly: statement import without duplicates, bookkeeping,
reports and an audit log. It talks only to
`http://firefly-iii.firefly-iii.svc.cluster.local`.

- Chart: local, [`charts/firefly-mcp`](https://github.com/harish2k01/homelab-ops/tree/main/charts/firefly-mcp).
  Image `ghcr.io/harish2k01/firefly-mcp`, pulled with Secret `ghcr-pull`, updated
  by the firefly-mcp repository's release workflow.
- Scopes `read,write,destructive`; locale `en-IN`. OAuth and the Firefly token
  come from Secret `firefly-mcp-secrets`.
- State (a SQLite file: OAuth clients, import batches, audit log) is on a 1 GiB
  Longhorn claim at `/data`. The chart keeps that claim even if the Application
  is deleted.
- Runs as non-root with a read-only root filesystem. A NetworkPolicy lets in
  only Traefik and lets it reach only Firefly on 8080.
- It is public. Its own OAuth is what protects it.

```sh
kubectl -n firefly-iii get pods -l app.kubernetes.io/name=firefly-mcp
kubectl -n firefly-iii describe pod -l app.kubernetes.io/name=firefly-mcp | tail -20
kubectl -n firefly-iii logs deploy/firefly-mcp --tail=100
```

`ImagePullBackOff` means the tag in `values.yaml` was not published to GHCR,
or `ghcr-pull` no longer has access to the package. Connection errors to Firefly
point at the NetworkPolicy or Firefly itself.

## Luma

Luma is a separate frontend for Firefly, deployed with Helm outside Argo CD, so
nothing in this repository manages or updates it. If Luma fails while Firefly
works directly, look at Luma's own repository and
`kubectl -n firefly-iii logs deploy/luma`.

## Restoring

Restore the PostgreSQL data, the uploads and the original `firefly-iii-secret`
together, then check balances, an attachment, login and the cron job.
