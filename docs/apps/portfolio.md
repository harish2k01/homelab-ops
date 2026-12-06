---
icon: lucide/briefcase
---

# Portfolio

Both sites run in namespace `portfolio` from local charts in this repository,
without volumes or databases.

```mermaid
flowchart LR
  V[Visitor] --> CF[Cloudflare Tunnel] --> GW[traefik-external-gateway]
  GW -->|harish2k01.xyz, www| N[portfolio-next x2]
  GW -->|v1.harish2k01.xyz| P[portfolio-prod]
  LAN[LAN] --> GI[traefik-gateway] --> N
  GI --> P
```

| Application | Hostnames | Notes |
|---|---|---|
| `portfolio-next` | `harish2k01.xyz`, `www.harish2k01.xyz`, `portfolio.k8s.harish2k01.xyz` | Current site, 2 replicas, image pinned by digest |
| `portfolio-prod` | `v1.harish2k01.xyz`, `portfolio-v1.k8s.harish2k01.xyz` | Previous version, kept online |

For `portfolio-next`, the digest overrides the tag. Changing only the tag while
an old digest is set does not change the image.

The right image with old content points at the build or at browser or
Cloudflare caching, not the cluster. To roll back, put a known-good digest in
`values.yaml`; a manual edit is reverted by self-heal.

Its image is built in its own repository, whose release calls the [update-version workflow](../ci-and-runners.md#image-releases) to commit the new tag or digest here; Argo CD then rolls it out.

## Useful commands

```sh
kubectl -n portfolio get deploy -o custom-columns=NAME:.metadata.name,READY:.status.readyReplicas,IMAGE:.spec.template.spec.containers[0].image
kubectl -n portfolio port-forward svc/portfolio-next 8080:80
```
