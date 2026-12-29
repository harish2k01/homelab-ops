---
icon: lucide/briefcase
---

# Portfolio

All three sites run in namespace `portfolio` from local charts in this repository,
without volumes or databases.

```mermaid
flowchart LR
  V[Visitor] --> CF[Cloudflare Tunnel] --> GW[traefik-external-gateway]
  GW -->|harish2k01.xyz, www| N[portfolio-next x2]
  GW -->|v1.harish2k01.xyz| P[portfolio-prod]
  LAN[LAN] --> GI[traefik-gateway] --> N
  GI --> P
  GI --> T[portfolio-v3]
  T -->|live rack| O[olympus-rack]
```

| Application | Hostnames | Notes |
|---|---|---|
| `portfolio-next` | `harish2k01.xyz`, `www.harish2k01.xyz`, `portfolio-v2.k8s.harish2k01.xyz` | Current site, 2 replicas, image pinned by digest |
| `portfolio-prod` | `v1.harish2k01.xyz`, `portfolio-v1.k8s.harish2k01.xyz` | Previous version, kept online |
| `portfolio-v3` | `portfolio.k8s.harish2k01.xyz` | Next version, internal only until launch, 2 replicas |

For `portfolio-next` and `portfolio-v3`, the digest overrides the tag. Changing only the tag while
an old digest is set does not change the image.

The right image with old content points at the build or at browser or
Cloudflare caching, not the cluster. To roll back, put a known-good digest in
`values.yaml`; a manual edit is reverted by self-heal.

Each image is built in its own repository, whose release calls the [update-version workflow](../ci-and-runners.md#image-releases) to commit the new tag or digest here; Argo CD then rolls it out.

`portfolio-v3` shows the live rack. Its NGINX asks `olympus-rack` in namespace
`olympus` over the cluster network and caches the answer for 15 seconds; visitors
never reach that service. Its repository and image are private for now, so pods pull
with the sealed Secret `ghcr-pull`.

Its contact form goes through the same NGINX to `portfolio-v3-contact`, a small
program that emails the message through iCloud, from `lab@harish2k01.xyz`. It runs the same image in its own pod,
so the web server's pods never hold the mail password. It writes to one fixed address
and accepts 20 messages an hour. The password is the sealed Secret
`portfolio-v3-contact`, key `password`, in `charts/portfolio-v3/secrets/contact-password.yaml`.
It is an Apple app-specific password; to change it, [replace the value](../secrets.md#replacing-one-value).
Without it, the site hides the form and shows the address only.

## Useful commands

```sh
kubectl -n portfolio get deploy -o custom-columns=NAME:.metadata.name,READY:.status.readyReplicas,IMAGE:.spec.template.spec.containers[0].image
kubectl -n portfolio port-forward svc/portfolio-next 8080:80
```
