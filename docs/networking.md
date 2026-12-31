---
icon: lucide/network
---

# Networking

`*.k8s.harish2k01.xyz` is the internal zone, reachable on the LAN and over Tailscale.
Public hostnames come in through a Cloudflare Tunnel and land on a separate
gateway. Each layer below can fail on its own: DNS, the LAN address, the
gateway listener and certificate, the HTTPRoute, the Service, and a ready pod.

## Addresses

| Address | What answers there |
|---|---|
| `10.10.10.251:53` (TCP/UDP) | AdGuard Home DNS, Service `adguard-home/adguard-home` |
| `10.10.10.252:80/443` | Traefik internal gateway, Service `traefik/traefik` |
| `10.10.10.252:8384, 22000, 21027` | Syncthing UI, sync and discovery, Service `syncthing/syncthing` |
| `traefik-external.traefik.svc.cluster.local:443` | Traefik external gateway (ClusterIP, only the tunnel uses it) |

MetalLB's pool `ingress-pool` holds only `.251` and `.252`, advertised by L2
advertisement `ingress-l2adv`. Both are taken. Traefik and Syncthing share `.252`
through the annotation `metallb.io/allow-shared-ip: homelab-gateway`, on
different ports. A new LoadBalancer Service has no free address: reserve one
outside DHCP and add it to the pool in
[`charts/metallb/`](https://github.com/harish2k01/homelab-ops/tree/main/charts/metallb) first.

## The two gateways

One Traefik Deployment (two replicas) serves both gateways, so a Traefik
restart affects both paths. The full design is in
[`charts/traefik/README.md`](https://github.com/harish2k01/homelab-ops/blob/main/charts/traefik/README.md).

| Gateway | Reached through | Listeners | Hostnames |
|---|---|---|---|
| `traefik-gateway` | LoadBalancer `.252` | `web` :80, `websecure` :443 | Restricted to `*.k8s.harish2k01.xyz` |
| `traefik-external-gateway` | ClusterIP `traefik-external` | `web` :9080, `websecure` :9443 | Public names only |

Both use GatewayClass `traefik` and the certificate Secret `wildcard-k8s-tls`.
Both accept HTTPRoutes from every namespace.

Each app owns its own routes. In the harish2k01 charts, `httpRoutes.internal`
creates a route on `traefik-gateway` (name ends in `-internal`) and
`httpRoutes.external` creates one on `traefik-external-gateway` (name ends in
`-external`). Immich keeps two plain HTTPRoute manifests because its upstream
chart has no such option. **Never put an internal hostname on an external
route.**

Traefik copies the `.252` address into the status of *both* Gateways. That is
just how the controller reports status; the external gateway is not on `.252`.

The [Application catalog](apps/catalog.md) lists every app's hostnames.

The Gateway API CRDs come from the `gateway-api` Application, which reads
`config/crd` from the upstream
[kubernetes-sigs/gateway-api](https://github.com/kubernetes-sigs/gateway-api)
repository at a release tag: the standard-channel CRDs plus the safe-upgrades
ValidatingAdmissionPolicy (sync wave `-1`, server-side apply, pruning off).
Upgrading means changing `targetRevision` in
[`argocd-apps/gateway-api.yaml`](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/gateway-api.yaml). If Argo CD reports
an unknown `Gateway` or `HTTPRoute` kind, check
`kubectl api-resources --api-group=gateway.networking.k8s.io`. **Never delete
these CRDs to "fix" routing:** deleting a CRD deletes every route in the cluster.

## DNS

AdGuard Home at `.251` answers LAN queries and holds the rewrites that send
`*.k8s.harish2k01.xyz` to `.252`. The Raspberry Pi at `10.10.10.106` runs a
second AdGuard Home that [adguardhome-sync](#adguard-home-and-its-backup)
keeps identical, so clients that fall back to it still resolve internal names.

Public DNS for `harish2k01.xyz` and `harish2k01.in` is in Cloudflare and points
at the tunnel. Because of the wildcard record, public resolvers also return Cloudflare
addresses for internal names. Cloudflare has no certificate for those names, so the
connection fails there and never reaches the cluster.

## Certificates

cert-manager's ClusterIssuer `letsencrypt-cloudflare` uses Let's Encrypt
production with Cloudflare DNS-01 challenges, and checks propagation against
`1.1.1.1` and `8.8.8.8` so the LAN's split DNS does not confuse it. Certificate
`traefik/wildcard-k8s` writes Secret `wildcard-k8s-tls` and covers
`harish2k01.xyz`, `*.harish2k01.xyz`, `*.k8s.harish2k01.xyz`, `harish2k01.in`,
`*.harish2k01.in` and `*.k8s.harish2k01.in`. The Cloudflare API token comes from
`cloudflare-api-token-secret`.

Traefik runs with `strictTLSOptions` and `strictHTTPServersTransport` enabled: a
router with conflicting TLS options or an invalid `ServersTransport` goes into
error instead of falling back to the defaults. The internal `web` entrypoint
(port 80) redirects every request to HTTPS permanently: `301` for GET, `308` for other methods
(`ports.web.http.redirections` in the Traefik values). The external `extweb`
entrypoint has no redirect; the tunnel connects to `extsecure` only.

**Do not delete `wildcard-k8s-tls` to force a renewal.** Every route uses it,
and a replacement might not be issued straight away.

## Cloudflare Tunnel

Two `cloudflared-deployment` replicas in namespace `cloudflare` connect out to
Cloudflare using the token in Secret `cloudflare-tunnel-token`. Readiness and
metrics are on port 2000. The tunnel's routing rules are managed in the
Cloudflare dashboard, not in this repository:

| Tunnel hostname | Origin |
|---|---|
| `harish2k01.xyz`, `*.harish2k01.xyz` | `https://traefik-external.traefik.svc.cluster.local:443` |
| `harish2k01.in`, `*.harish2k01.in` | same |
| anything else | `http_status:404` |

The origin keeps TLS verification on and uses HTTP/2. **Match SNI to Host** is on, so
each request is checked against its own hostname, which the certificate must cover. The
original Host header is kept. A new public subdomain
needs no tunnel change: add an `httpRoutes.external` entry to the app.

### Cloudflare Access

Cloudflare Access asks for a login before a public request reaches the tunnel. It covers every
public hostname, including new ones, except:

- the websites: `harish2k01.xyz` and `harish2k01.in`, both with `www`, and the older portfolios on `v1.harish2k01.xyz` and `v2.harish2k01.xyz`
- `umami.harish2k01.xyz`, which serves the tracking script
- the paths AI clients call on `firefly-mcp.harish2k01.xyz`; see [firefly-mcp](apps/firefly-mcp.md)

The policies are managed in the Cloudflare dashboard, not in this repository.

## Tailscale

Two subnet-router pods, `tailscale/tailscale-0` and `tailscale-1`, advertise
`10.10.10.0/24` to the tailnet. They are not the Tailscale operator, and exit
node mode is off. Each keeps its node identity on a 128 MiB Longhorn volume
(`authOnce: true`, so a restart does not re-authenticate) and uses
`acceptDns: false`. The auth key is in Secret `tailscale-auth-secret`.

If the tailnet connects but `.252` is unreachable, check the subnet route
approval in the Tailscale admin console. If IPs work but `*.k8s` names do not
resolve, fix the remote client's DNS, not Traefik. Deleting a router's volume
throws away its identity and it will need approving again.

## AdGuard Home and its backup

AdGuard keeps its whole configuration (filters, rewrites, clients) on a 256 MiB
Longhorn volume mounted at `/opt/adguardhome/conf` and `/opt/adguardhome/work`.
The UI is `adguard.k8s.harish2k01.xyz`. The DNS Service uses
`externalTrafficPolicy: Local`, so MetalLB must announce `.251` from the node
running the pod.

adguardhome-sync copies the cluster AdGuard to the Pi every 10 minutes and at
start-up: everything except TLS and DHCP settings. Logins for both sides are in
SealedSecret `adguardhome-sync-credentials`. Its UI at
`adguard-sync.k8s.harish2k01.xyz` shows the last result and has a Synchronize
button. Its readiness probe logs in to both instances, so **the pod goes
not-ready and the UI disappears whenever the Pi is down**, even though cluster
DNS is fine. The metric `adguard_home_sync_sync_successful{hostname="10.10.10.106"}`
is 1 after a good sync. Keep the Pi on the same AdGuard version as the cluster.

Preserve AdGuard's volume before rebuilding it: DNS without the rewrites makes
every internal service look broken.

## Useful commands

```sh
# Every route, the gateway it attaches to, and its hostnames
kubectl get httproute -A -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name,GATEWAY:.spec.parentRefs[0].name,HOSTS:.spec.hostnames

# Request an internal name straight from Traefik, keeping the hostname (SNI)
curl -I --resolve grafana.k8s.harish2k01.xyz:443:10.10.10.252 https://grafana.k8s.harish2k01.xyz/

# Ask AdGuard what a name resolves to
nslookup grafana.k8s.harish2k01.xyz 10.10.10.251

# LoadBalancer Services and their LAN addresses
kubectl get svc -A --field-selector spec.type=LoadBalancer

# Certificate status, names and renewal time
kubectl -n traefik get certificate wildcard-k8s -o jsonpath='{.status.notAfter}{"  renews "}{.status.renewalTime}{"\n"}{.spec.dnsNames}{"\n"}'

# Tunnel rules the connectors last received
kubectl -n cloudflare logs deploy/cloudflared-deployment --tail=2000 | grep 'Updated to new configuration' | tail -1

# Tailscale router status
kubectl -n tailscale exec tailscale-0 -- tailscale status
```

Configuration: [Traefik](https://github.com/harish2k01/homelab-ops/tree/main/charts/traefik),
[cert-manager](https://github.com/harish2k01/homelab-ops/tree/main/charts/cert-manager),
[MetalLB](https://github.com/harish2k01/homelab-ops/tree/main/charts/metallb),
[cloudflared](https://github.com/harish2k01/homelab-ops/blob/main/charts/cloudflared/values.yaml),
[Tailscale](https://github.com/harish2k01/homelab-ops/tree/main/charts/tailscale),
[AdGuard Home](https://github.com/harish2k01/homelab-ops/tree/main/charts/adguard-home),
[adguardhome-sync](https://github.com/harish2k01/homelab-ops/blob/main/charts/adguardhome-sync/values.yaml),
[Gateway API CRDs](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/gateway-api.yaml).
