---
icon: lucide/film
---

# Radarr and Radarr 4K

Two separate Radarr instances: one for the normal movie library and one for UHD.
Each searches through its indexers, sends releases to qBittorrent and imports the
finished files.

| | Radarr | Radarr 4K |
|---|---|---|
| Service | `radarr:7878` | `radarr4k:7878` |
| Browser | `radarr.k8s.harish2k01.xyz` | `radarr-4k.k8s.harish2k01.xyz` |
| Config volume | `radarr` (512 MiB) | `radarr4k` (512 MiB) |
| Databases | `radarr-main`, `radarr-log` | `radarr4k-main`, `radarr4k-log` |

Both mount the [shared library](index.md#shared-library-vault) at `/vault`, use
root folders under `/vault/Movies`, and have qBittorrent
(`http://qbittorrent.media.svc.cluster.local:8080`) as their download client.
Keep their profiles and root folders separate. Quality profiles come from
[Profilarr](profilarr.md).

## A movie never downloads

1. Is the title in this instance? If not, check Seerr's target for it.
2. Is it monitored? Run an interactive search. A rejected quality or language is
   the app's decision, not a fault.
3. Test the indexers under Settings → Indexers. If they are missing, see
   [Prowlarr](prowlarr.md).

## Downloaded but not imported

1. Read the path and warning in Activity → Queue.
2. Compare with the torrent's save path and category in qBittorrent.
3. Look at the directory from both pods:

```sh
kubectl -n media exec deploy/qbittorrent -- sh -c 'id; ls -ld /vault/Movies'
kubectl -n media exec deploy/radarr -- sh -c 'id; ls -ld /vault/Movies; test -w /vault && echo writable'
kubectl -n media logs deploy/radarr --tail=150
```

(Use `deploy/radarr4k` for the 4K instance.)

- Path does not exist: the save path or root folder is wrong.
- `Permission denied` on rename: NFS ownership of that directory. Check the real
  parent directory, not just `/vault`.
- Both apps share `/vault`, so no remote path mapping is needed.
- Do not delete a torrent that is still seeding to clear the warning.

Configuration: [radarr values](https://github.com/harish2k01/homelab-ops/blob/main/charts/radarr/values.yaml),
[radarr4k values](https://github.com/harish2k01/homelab-ops/blob/main/charts/radarr4k/values.yaml).
