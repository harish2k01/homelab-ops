# Homepage, Headlamp and BentoPDF

## Homepage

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

## Headlamp

A Kubernetes web UI at `headlamp.k8s.harish2k01.xyz`, namespace `headlamp`, using
the in-cluster context `olympus`. Its ServiceAccount has a cluster-admin binding,
and `unsafeUseServiceAccountToken` stays `false`: users still sign in with their
own token. If resources show as Forbidden, check the identity you signed in with.
Do not switch on token reuse to hide an RBAC problem. Usage columns need
metrics-server.

## BentoPDF

Browser-based PDF tools at `bentopdf.k8s.harish2k01.xyz` and
`bentopdf.harish2k01.xyz` (public). The pod only serves the static app; PDFs
are processed in the browser, so there is no volume, database or server-side
queue. If an action fails, try a small PDF and read the browser console. After
an upgrade, stale cached assets can break one browser only.

Configuration: [Homepage](https://github.com/harish2k01/homelab-ops/blob/main/charts/homepage/values.yaml),
[Headlamp](https://github.com/harish2k01/homelab-ops/tree/main/charts/headlamp),
[BentoPDF](https://github.com/harish2k01/homelab-ops/blob/main/charts/bentopdf/values.yaml).
