---
icon: lucide/vault
---

# Vaultwarden

Bitwarden-compatible password server at `vaultwarden.k8s.harish2k01.xyz`,
namespace `vaultwarden`. Everything (SQLite database, attachments, sends, keys)
is on the 128 MiB Longhorn claim `vaultwarden` at `/data`.

```mermaid
flowchart LR
  C[Bitwarden clients and browser] --> GI[traefik-gateway] --> V[vaultwarden:80]
  V --> D[(PVC vaultwarden /data<br/>SQLite, attachments, keys)]
  V --> M[smtp.mail.me.com:587]
```

- `SIGNUPS_ALLOWED=false`: new users come by invitation only.
- `DOMAIN` must match the hostname, or links and redirects break.
- Mail: `smtp.mail.me.com:587` (STARTTLS), credentials in `vaultwarden-secret`.
  Missing mail credentials break invitations, not logins.

## Useful commands

```sh
kubectl -n vaultwarden logs deploy/vaultwarden --tail=100
kubectl -n vaultwarden port-forward svc/vaultwarden 8080:80   # http://127.0.0.1:8080/alive
```

Configuration: [`charts/vaultwarden`](https://github.com/harish2k01/homelab-ops/tree/main/charts/vaultwarden), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/vaultwarden.yaml).
