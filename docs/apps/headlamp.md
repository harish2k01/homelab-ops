---
icon: lucide/ship-wheel
---

# Headlamp

A Kubernetes web UI at `headlamp.k8s.harish2k01.xyz`, namespace `headlamp`, using
the in-cluster context `olympus`. Its ServiceAccount has a cluster-admin binding,
and `unsafeUseServiceAccountToken` stays `false`: users still sign in with their
own token. If resources show as Forbidden, check the identity you signed in with.
Do not switch on token reuse to hide an RBAC problem. Usage columns need
metrics-server.

## Useful commands

```sh
# A short-lived token for signing in to Headlamp
kubectl -n headlamp create token headlamp
```

Configuration: [values and route](https://github.com/harish2k01/homelab-ops/tree/main/charts/headlamp).
