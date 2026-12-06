---
icon: lucide/pen-line
---

# Ghost

The blog at `https://harish2k01.in` (and `www.`) through the external gateway,
and `ghost.k8s.harish2k01.xyz` on the LAN. Namespace `ghost`.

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
together.

## The blog is down

```sh
kubectl -n ghost get deploy,sts,pvc
kubectl -n ghost logs deploy/ghost --tail=100
kubectl -n ghost logs sts/ghost-mysql8 --tail=100
kubectl -n ghost port-forward svc/ghost 2368:2368   # a redirect to harish2k01.in is normal
```

Database errors in Ghost's log point at MySQL start-up, its credentials or its
volume. If Ghost answers through port-forward, check the `ghost-external` route
and the tunnel; see [Networking](../networking.md#trace-a-request).

## Mail or federation fails but posts work

Read Ghost's log around one test email: an auth error means `ghost-secret` or the
Gmail app password; a timeout means outbound network. For federation, read
`kubectl -n ghost logs deploy/ghost-activitypub` and check the social web setup
in Ghost's admin.
