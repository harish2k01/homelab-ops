---
icon: lucide/captions
---

# Bazarr and Bazarr 4K

Finds subtitles for what is already in the library and writes them next to the
media, which is why both mount `/vault` read/write.

| | Bazarr | Bazarr 4K |
|---|---|---|
| Service | `bazarr:6767` | `bazarr4k:6767` |
| Browser | `bazarr.k8s.harish2k01.xyz` | `bazarr-4k.k8s.harish2k01.xyz` |
| Config volume | `bazarr` (128 MiB) | `bazarr4k` (128 MiB) |
| Database | `bazarr` | `bazarr4k` |
| Movies from | `radarr` | `radarr4k` |

For series, each one is pointed at `sonarr` or `sonarranime` in its settings.

## Subtitles are missing

1. Settings → Sonarr/Radarr: test the connection and check it points at the right
   instance. A working link to the wrong instance shows the wrong library.
2. Sync the library, then check the title has a language profile and the
   language isn't already satisfied.
3. Settings → Providers: login failures, rate limits and "no match" each need a
   different fix.
4. Write errors: check permissions on the exact media directory.

```sh
kubectl -n media logs deploy/bazarr --tail=150
```

Configuration: [bazarr values](https://github.com/harish2k01/homelab-ops/blob/main/charts/bazarr/values.yaml),
[bazarr4k values](https://github.com/harish2k01/homelab-ops/blob/main/charts/bazarr4k/values.yaml).
