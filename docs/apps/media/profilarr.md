---
icon: lucide/sliders-horizontal
---

# Profilarr

Manages quality profiles and custom formats in one place and pushes them to
Radarr, Radarr 4K, Sonarr and Sonarr Anime. Browser
`profilarr.k8s.harish2k01.xyz`. Its own database and profile repository are on
the 512 MiB claim `profilarr`; it does not mount the library.

The connection to each \*arr instance (in-cluster URL and API key) is set in
Profilarr's UI, not in Helm values.

- **Auth error on sync:** that instance's API key changed (it changes if the app
  is reset).
- **Profile synced but not used:** the title is still assigned another profile in
  the \*arr app. Profilarr changes profiles, not assignments.

```sh
kubectl -n media logs deploy/profilarr --tail=100
```

Configuration: [values](https://github.com/harish2k01/homelab-ops/blob/main/charts/profilarr/values.yaml).
