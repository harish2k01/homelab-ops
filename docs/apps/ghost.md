---
icon: lucide/pen-line
---

# Ghost

The blog at `https://harish2k01.in` (and `www.`) through the external gateway,
and `ghost.k8s.harish2k01.xyz` on the LAN. Namespace `ghost`.

```mermaid
flowchart LR
  V[Visitor] --> CF[Cloudflare Tunnel] --> GW[traefik-external-gateway]
  LAN[LAN] --> GI[traefik-gateway]
  GW --> R{HTTPRoute}
  GI --> R
  R -->|/.ghost/activitypub, /.well-known/*| AP[ghost-activitypub:8080] --> H[ap.ghost.org]
  R -->|everything else| G[ghost:2368]
  G --> DB[(ghost-mysql8:3306)]
  G --> C[(content volume)]
  G --> M[smtp.gmail.com:587]
```

| Component | Purpose |
|---|---|
| Deployment `ghost` (port 2368) | The site. One replica, `Recreate` rollout, so a short outage on every update is expected |
| StatefulSet `ghost-mysql8` (port 3306) | Posts, members, settings. Volume `data-ghost-mysql8-0` |
| Deployment `ghost-activitypub` (port 8080) | Proxy to Ghost's hosted `ap.ghost.org` for federation |
| Claim `ghost-content-migrated-20261106` | Images and themes, `/var/lib/ghost/content` |

The route sends `/.ghost/activitypub/`, `/.well-known/webfinger` and
`/.well-known/nodeinfo` to the ActivityPub proxy and everything else to Ghost.
Ghost's canonical `url` is `https://harish2k01.in`: changing a route hostname
does not change the links Ghost generates. It runs as UID/GID 1000. Mail goes
through `smtp.gmail.com:587` with the password in `ghost-secret`; MySQL
credentials are in `ghost-mysql-secret`.

The database and the content volume are two halves of one site: restore them
together. [Databasement](../backups.md#the-backup-login) backs up the database nightly, but
nothing backs up the content volume.

## Useful commands

```sh
kubectl -n ghost logs deploy/ghost --tail=100
kubectl -n ghost exec -it ghost-mysql8-0 -- mysql -u root -p
kubectl -n ghost port-forward svc/ghost 2368:2368
```
