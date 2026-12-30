---
icon: lucide/chart-pie
---

# Umami

Web analytics. The dashboard is at `umami.k8s.harish2k01.xyz` (internal only).
The public `umami.harish2k01.xyz` serves only `/script.js` and `/api/send`, so
sites can load the tracker and send events. It runs in
namespace `umami`. Data is in CloudNativePG cluster `umami-cnpg` (a primary and a standby,
database `umami`, credentials in `umami-postgresql-secret`). Backed
up nightly by [Databasement](../backups.md#the-backup-login). The
app's `APP_SECRET` comes from a sealed Secret.

```mermaid
flowchart LR
  Sites[Tracked websites] -->|tracking script and events| CF[Cloudflare Tunnel] --> GW[traefik-external-gateway] --> U[umami:3000]
  Admin[Dashboard] --> U
  U --> DB[(umami-cnpg-rw:5432)]
```

## Useful commands

```sh
kubectl -n umami logs deploy/umami --tail=100
kubectl -n umami exec -it svc/umami-cnpg-rw -c postgres -- psql -U postgres umami
```

Configuration: [`charts/umami`](https://github.com/harish2k01/homelab-ops/tree/main/charts/umami), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/umami.yaml).
