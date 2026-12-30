---
icon: lucide/layout-dashboard
---

# Homepage

The landing page at `skynet.k8s.harish2k01.xyz`, namespace `homepage`. The chart
does **not** supply the dashboard config (`config.enabled: false`). Tiles,
widgets and images live in files on the 128 MiB Longhorn claim `homepage`,
mounted at `/app/config` (its `images` folder is also served as
`/app/public/images`). Reinstalling the chart does not bring them back. The
volume is [backed up nightly](../backups.md#volume-backups).

```mermaid
flowchart LR
  B[Browser] --> GI[traefik-gateway] --> H[homepage:3000]
  H --> C[(PVC homepage<br/>config and images)]
  H -->|widgets| Apps[App APIs]
  H -->|discovery| K[Kubernetes API]
```

## Useful commands

```sh
kubectl -n homepage exec deploy/homepage -- ls /app/config
kubectl -n homepage logs deploy/homepage --tail=100
```

Configuration: [values](https://github.com/harish2k01/homelab-ops/blob/main/charts/homepage/values.yaml).
