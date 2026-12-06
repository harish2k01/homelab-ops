---
icon: lucide/vault
---

# Vaultwarden

Bitwarden-compatible password server at `vaultwarden.k8s.harish2k01.xyz`,
namespace `vaultwarden`. Everything (SQLite database, attachments, sends, keys)
is on the 128 MiB Longhorn claim `vaultwarden` at `/data`.

- `SIGNUPS_ALLOWED=false`: new users come by invitation only.
- `DOMAIN` must match the hostname, or links and redirects break.
- Mail: `smtp.mail.me.com:587` (STARTTLS), credentials in `vaultwarden-secret`.
  Missing mail credentials break invitations, not logins.

Clients show cached entries while the server is down, so test a real sync.

```sh
kubectl -n vaultwarden get deploy,pvc
kubectl -n vaultwarden logs deploy/vaultwarden --tail=120
kubectl -n vaultwarden port-forward svc/vaultwarden 8080:80   # then /alive
```

The web vault needs HTTPS (browser crypto), so test it through the real
hostname. "Database is locked", disk-full or read-only errors are storage
problems. **Never delete or recreate this claim.** Back it up with the app's
supported method or with the pod stopped; copying a live SQLite file is not a
consistent backup.

Configuration: [`charts/vaultwarden`](https://github.com/harish2k01/homelab-ops/tree/main/charts/vaultwarden), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/vaultwarden.yaml).
