---
icon: lucide/layout-dashboard
---

# Homepage

The landing page at `skynet.k8s.harish2k01.xyz`, namespace `homepage`. The chart
does **not** supply the dashboard config (`config.enabled: false`). Tiles,
widgets and images live in files on the 128 MiB Longhorn claim `homepage`,
mounted at `/app/config` (its `images` folder is also served as
`/app/public/images`). Reinstalling the chart does not bring them back; back up
that folder before moving or rebuilding.

Homepage only answers its allowed host, so opening it by IP or another name
fails even when the pod is fine. A broken widget is usually the target app's API
or key, not Homepage. Kubernetes discovery uses its ServiceAccount and route
annotations.

```sh
kubectl -n homepage logs deploy/homepage --tail=100
```

Configuration: [values](https://github.com/harish2k01/homelab-ops/blob/main/charts/homepage/values.yaml).
