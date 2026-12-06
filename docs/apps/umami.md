---
icon: lucide/chart-pie
---

# Umami

Web analytics at `umami.harish2k01.xyz` (public, so sites can send events),
namespace `umami`. Data is in CloudNativePG cluster `umami-cnpg` (one instance,
database `umami`, credentials in `umami-postgresql-secret`). **No backups.** The
app's `APP_SECRET` comes from a sealed Secret.

If the dashboard works but no events arrive, open the tracked site's browser
dev tools and look at the requests to `umami.harish2k01.xyz`: ad blockers,
consent banners, a wrong website ID or a Cloudflare Access redirect all stop
events before they reach the cluster.

```sh
kubectl -n umami logs deploy/umami --tail=150
kubectl -n umami get cluster umami-cnpg
```

Configuration: [`charts/umami`](https://github.com/harish2k01/homelab-ops/tree/main/charts/umami), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/umami.yaml).
