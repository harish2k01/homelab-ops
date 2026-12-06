---
icon: lucide/chart-pie
---

# Umami

Web analytics at `umami.harish2k01.xyz` (public, so sites can send events),
namespace `umami`. Data is in CloudNativePG cluster `umami-cnpg` (one instance,
database `umami`, credentials in `umami-postgresql-secret`). **No backups.** The
app's `APP_SECRET` comes from a sealed Secret.

```mermaid
flowchart LR
  Sites[Tracked websites] -->|tracking script and events| CF[Cloudflare Tunnel] --> GW[traefik-external-gateway] --> U[umami:3000]
  Admin[Dashboard] --> U
  U --> DB[(umami-cnpg-rw:5432)]
```

Configuration: [`charts/umami`](https://github.com/harish2k01/homelab-ops/tree/main/charts/umami), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/umami.yaml).
