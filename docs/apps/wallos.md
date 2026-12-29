---
icon: lucide/credit-card
---

# Wallos

Subscription tracker at `wallos.k8s.harish2k01.xyz`, namespace `wallos`. The
SQLite database and uploaded logos are on the Longhorn claim `wallos`.

- The first visit registers the administrator account.
- Renewal reminders are set under Settings → Notifications and follow the
  `Asia/Kolkata` timezone.
- Wallos blocks webhooks to private addresses. To send reminders to
  [ntfy](ntfy.md), add `ntfy.k8s.harish2k01.xyz` to the allowlist on the Admin page.

## Useful commands

```sh
kubectl -n wallos logs deploy/wallos --tail=100
MSYS_NO_PATHCONV=1 kubectl -n wallos exec deploy/wallos -- ls -l /var/www/html/db
```

Configuration: [`charts/wallos`](https://github.com/harish2k01/homelab-ops/tree/main/charts/wallos), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/wallos.yaml).
