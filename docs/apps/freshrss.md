---
icon: lucide/rss
---

# FreshRSS

RSS reader at `freshrss.k8s.harish2k01.xyz`, namespace `freshrss`. Settings,
users, articles (SQLite) and extensions are on the Longhorn claim `freshrss`.

- The first visit opens the setup page. Choose SQLite.
- Feeds refresh at minutes 13 and 43 of every hour (`CRON_MIN`).
- **Phone apps:** turn on API access under Settings → Authentication, set an API
  password on the profile page, and use
  `https://freshrss.k8s.harish2k01.xyz/api/greader.php` as the server.
- Feeds hosted on the LAN are blocked until their host is listed in
  `INTERNAL_HOST_ALLOWLIST`.

## Useful commands

```sh
kubectl -n freshrss logs deploy/freshrss --tail=100
# Refresh all feeds now
kubectl -n freshrss exec deploy/freshrss -- su www-data -s /bin/sh -c 'php /var/www/FreshRSS/app/actualize_script.php'
```

Configuration: [`charts/freshrss`](https://github.com/harish2k01/homelab-ops/tree/main/charts/freshrss), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/freshrss.yaml).
