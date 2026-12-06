---
icon: lucide/network
---

# Networking

`*.k8s.harish2k01.xyz` is the internal zone and is not meant to be public.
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
route:** the tunnel's wildcard would then publish it.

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
at the tunnel. Public resolvers may also return Cloudflare addresses for
internal names because of the wildcard record. There is no external route for
them, so those requests end in a 404 rather than reaching an app.

## Certificates

cert-manager's ClusterIssuer `letsencrypt-cloudflare` uses Let's Encrypt
production with Cloudflare DNS-01 challenges, and checks propagation against
`1.1.1.1` and `8.8.8.8` so the LAN's split DNS does not confuse it. Certificate
`traefik/wildcard-k8s` writes Secret `wildcard-k8s-tls` and covers
`harish2k01.xyz`, `*.harish2k01.xyz`, `*.k8s.harish2k01.xyz`, `harish2k01.in`,
`*.harish2k01.in` and `*.k8s.harish2k01.in`. The Cloudflare API token comes from
`cloudflare-api-token-secret`.

Traefik runs with `strictTLSOptions` enabled. An HTTP listener exists, but there
is no general HTTP→HTTPS redirect.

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

The origin keeps TLS verification on, with Origin Server Name `harish2k01.xyz`
(a name on the certificate) and the original Host header. A new public subdomain
needs no tunnel change: add an `httpRoutes.external` entry to the app.

The wildcard is not authentication. Cloudflare Access policies (managed in the
Cloudflare dashboard) and each app's own login are what protect public apps.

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

AdGuard keeps its whole configuration (filters, rewrites, clients) on a 512 MiB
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

## Trace a request

Work from the outside in and stop at the first layer that fails.

```sh
# 1. DNS: should return 10.10.10.252
nslookup grafana.k8s.harish2k01.xyz 10.10.10.251

# 2. Gateway and certificate, keeping the hostname (SNI) intact
curl -I --resolve grafana.k8s.harish2k01.xyz:443:10.10.10.252 https://grafana.k8s.harish2k01.xyz/
kubectl -n traefik get gateway
kubectl -n traefik get certificate wildcard-k8s

# 3. Route: Accepted and ResolvedRefs should both be True
kubectl -n <namespace> get httproute
kubectl -n <namespace> describe httproute <route>

# 4. Backend: the Service must have ready endpoints
kubectl -n <namespace> get endpointslice -l kubernetes.io/service-name=<service>

# 5. Bypass everything above
kubectl -n <namespace> port-forward svc/<service> 8080:<port>
```

How to read the results:

- **404 from Traefik** means no route matched that host, path and listener. Check
  the hostname on the route and which gateway it attaches to. A 404 *from the app*
  means the request already got through.
- **502/503** means the route resolved but no ready endpoint answered. Look at the
  pod's readiness and the Service's selector and port.
- **TLS error before any HTTP response:** compare the SNI name with the
  certificate's names, then check that the Certificate is Ready and not expired.
  Never use `curl -k` as proof that TLS works.
- **Works through port-forward but not the hostname:** the problem is DNS, the
  gateway or the route, not the app.
- **Works on the LAN but not publicly:** check that the app has an
  `-external` route, then the cloudflared logs and Cloudflare Access. Test the
  external gateway from inside the cluster with
  `curl --resolve <host>:443:<traefik-external ClusterIP> https://<host>/`.
- A failed public request with **healthy connectors** is still possible: connector
  health says nothing about the origin or Access policy.

```sh
kubectl -n cloudflare get pods -o wide
kubectl -n cloudflare logs deploy/cloudflared-deployment --tail=100
kubectl get httproute -A | grep external
```

## When a LoadBalancer address stops answering

```sh
kubectl -n metallb-system get ipaddresspool,l2advertisement
kubectl -n metallb-system get pods -o wide
kubectl get svc -A --field-selector spec.type=LoadBalancer
```

An EXTERNAL-IP on the Service only proves the address was allocated. If Traefik
answers on `.252` but one host returns 404, the address is fine: go back to the
route. If only DNS fails, remember `.251` is announced only from the node
running AdGuard.

Configuration: [Traefik](https://github.com/harish2k01/homelab-ops/tree/main/charts/traefik),
[cert-manager](https://github.com/harish2k01/homelab-ops/tree/main/charts/cert-manager),
[MetalLB](https://github.com/harish2k01/homelab-ops/tree/main/charts/metallb),
[cloudflared](https://github.com/harish2k01/homelab-ops/blob/main/charts/cloudflared/values.yaml),
[Tailscale](https://github.com/harish2k01/homelab-ops/tree/main/charts/tailscale),
[AdGuard Home](https://github.com/harish2k01/homelab-ops/tree/main/charts/adguard-home),
[adguardhome-sync](https://github.com/harish2k01/homelab-ops/blob/main/charts/adguardhome-sync/values.yaml),
[Gateway API CRDs](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/gateway-api.yaml).
