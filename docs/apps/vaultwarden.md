---
icon: lucide/vault
---

# Vaultwarden

Bitwarden-compatible password server at `vaultwarden.k8s.harish2k01.xyz`,
namespace `vaultwarden`. The vault (users, items, folders, devices) is in the
CloudNativePG cluster `vaultwarden-postgres`. Attachments, sends, the icon cache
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

## Database

- **Cluster:** `vaultwarden-postgres`, one instance with a 1 GiB volume. The
  database is about 10 MB. With no standby, `wal_keep_size` is 64 MB and
  `max_wal_size` 256 MB, so WAL stays well inside the volume.
- **Connection:** the chart builds `DATABASE_URL` from the operator's
  `vaultwarden-postgres-app` Secret.
- **No failover:** with one instance, Vaultwarden is down until the pod comes
  back on another node.
- **Protected:** the Cluster has `Prune=false,Delete=false`, so removing it from
  git or deleting the Application leaves it in place. Delete it by hand.
- **Keep `/data`:** losing `rsa_key.pem` signs every client out.
- **Backups:** by [Databasement](../backups.md#the-backup-login), once added there.
  Nothing backs up `/data`.

The vault moved from SQLite on 17 December 2026, following the upstream
[PostgreSQL migration](https://github.com/dani-garcia/vaultwarden/wiki/Using-the-PostgreSQL-Backend).

## Useful commands

```sh
kubectl -n vaultwarden logs deploy/vaultwarden --tail=100
kubectl -n vaultwarden port-forward svc/vaultwarden 8080:80   # http://127.0.0.1:8080/alive
kubectl -n vaultwarden get cluster vaultwarden-postgres
kubectl -n vaultwarden exec -it vaultwarden-postgres-1 -c postgres -- psql -U postgres vaultwarden
# Back up the vault to a local file
kubectl -n vaultwarden exec vaultwarden-postgres-1 -c postgres -- pg_dump -U postgres -Fc vaultwarden -f /var/lib/postgresql/data/vw.dump
kubectl -n vaultwarden cp -c postgres vaultwarden-postgres-1:/var/lib/postgresql/data/vw.dump vw.dump
kubectl -n vaultwarden exec vaultwarden-postgres-1 -c postgres -- rm /var/lib/postgresql/data/vw.dump
```

Configuration: [`charts/vaultwarden`](https://github.com/harish2k01/homelab-ops/tree/main/charts/vaultwarden), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/vaultwarden.yaml).
