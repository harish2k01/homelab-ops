---
icon: lucide/vault
---

# Vaultwarden

Bitwarden-compatible password server at `vaultwarden.k8s.harish2k01.xyz`,
namespace `vaultwarden`. The vault (users, items, folders, devices) is in the
CloudNativePG cluster `vaultwarden-postgres`. Attachments, file sends, the icon cache
and `rsa_key.pem`, which signs login tokens, stay on the 128 MiB Longhorn claim
`vaultwarden` at `/data`.

```mermaid
flowchart LR
  C[Bitwarden clients and browser] --> GI[traefik-gateway] --> V[vaultwarden:80]
  V --> P[(vaultwarden-postgres-rw:5432<br/>vault data)]
  V --> D[(PVC vaultwarden /data<br/>attachments, sends, keys)]
  V --> M[smtp.mail.me.com:587]
```

- `SIGNUPS_ALLOWED=false`: new users come by invitation only.
- `DOMAIN` must match the hostname, or links and redirects break.
- Mail: `smtp.mail.me.com:587` (STARTTLS), credentials in `vaultwarden-secret`.
  Missing mail credentials break invitations, not logins.
- Push: Vaultwarden tells the phone apps about changes through Bitwarden's relay, `push.bitwarden.com`.
  The relay gets device and item IDs, never vault contents. The phone then fetches the change from this
  server, so it must be on the LAN or Tailscale. The installation ID and key come from
  <https://bitwarden.com/host/> (US region) and are in `vaultwarden-secret`. A phone that was signed in before
  push was turned on must sign out and in again, using the app from the App Store or Google Play.

## Database

- **Cluster:** `vaultwarden-postgres`, a primary and a standby with a 512 MiB volume each. The
  database is about 10 MB. `wal_keep_size` is 64 MB and `max_wal_size` 256 MB, so WAL
  stays well inside the volume.
- **Connection:** the chart builds `DATABASE_URL` from the operator's
  `vaultwarden-postgres-app` Secret.
- **Failover:** if the primary's node goes down, the standby
  [takes over](../storage.md#postgresql-clusters). Vaultwarden's own pod takes about five
  minutes to restart on another node if it was there too.
- **Protected:** the Cluster has `Prune=false,Delete=false`, so removing it from
  git or deleting the Application leaves it in place. Delete it by hand.
- **Keep `/data`:** losing `rsa_key.pem` signs every client out.
- **Backups:** nightly, the database by [Databasement](../backups.md#the-backup-login) and
  `/data` by [Longhorn](../backups.md#volume-backups).

## Useful commands

```sh
kubectl -n vaultwarden logs deploy/vaultwarden --tail=100
kubectl -n vaultwarden port-forward svc/vaultwarden 8080:80   # http://127.0.0.1:8080/alive
kubectl -n vaultwarden get cluster vaultwarden-postgres
kubectl -n vaultwarden exec -it svc/vaultwarden-postgres-rw -c postgres -- psql -U postgres vaultwarden
# Back up the vault to a local file
kubectl -n vaultwarden exec svc/vaultwarden-postgres-rw -c postgres -- pg_dump -U postgres -Fc vaultwarden > vw.dump
```

Configuration: [`charts/vaultwarden`](https://github.com/harish2k01/homelab-ops/tree/main/charts/vaultwarden), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/vaultwarden.yaml).
