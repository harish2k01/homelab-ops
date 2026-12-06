# Vaultwarden, Syncthing, Umami and SonarQube

## Vaultwarden

Bitwarden-compatible password server at `vaultwarden.k8s.harish2k01.xyz`,
namespace `vaultwarden`. Everything (SQLite database, attachments, sends, keys)
is on the 128 MiB Longhorn claim `vaultwarden` at `/data`.

- `SIGNUPS_ALLOWED=false`: new users come by invitation only.
- `DOMAIN` must match the hostname, or links and redirects break.
- Mail: `smtp.mail.me.com:587` (STARTTLS), credentials in `vaultwarden-secret`.
  Missing mail credentials break invitations, not logins.

Clients show cached entries while the server is down, so test a real sync.

```sh
kubectl -n vaultwarden get deploy,pvc
kubectl -n vaultwarden logs deploy/vaultwarden --tail=120
kubectl -n vaultwarden port-forward svc/vaultwarden 8080:80   # then /alive
```

The web vault needs HTTPS (browser crypto), so test it through the real
hostname. "Database is locked", disk-full or read-only errors are storage
problems. **Never delete or recreate this claim.** Back it up with the app's
supported method or with the pod stopped; copying a live SQLite file is not a
consistent backup.

## Syncthing

File sync at `syncthing.k8s.harish2k01.xyz`, namespace `syncthing`. Peers
connect to the LoadBalancer on `10.10.10.252`: TCP/UDP 22000 for sync, UDP 21027
for local discovery. The web UI path says nothing about whether peers can reach
those ports.

- Device identity and config: Longhorn claim `syncthing` at `/var/syncthing`.
- Data: `syncthing-warehouse-pvc` → `10.10.10.104:/mnt/Personal/Warehouse` at
  `/data/warehouse`. Runs as UID/GID 1000.
- Folder IDs, peers and ignores are set in the UI.

If devices disconnect, check the peer's address and error in the UI, then
whether that peer can reach `tcp://10.10.10.252:22000`. If a folder errors,
check the NFS mount first.

!!! warning
    An empty directory from a failed NFS mount can sync as a mass deletion to
    every peer. Confirm the mount before resuming or rescanning, and decide which
    peer holds the good copy. Sync is not a backup.

## Umami

Web analytics at `umami.harish2k01.xyz` (public, so sites can send events),
namespace `umami`. Data is in CloudNativePG cluster `umami-cnpg` (one instance,
database `umami`, credentials in `umami-postgresql-secret`). **No backups.** The
app's `APP_SECRET` comes from a sealed Secret.

If the dashboard works but no events arrive, open the tracked site's browser
dev tools and look at the requests to `umami.harish2k01.xyz`: ad blockers,
consent banners, a wrong website ID or a Cloudflare Access redirect all stop
events before they reach the cluster.

```sh
kubectl -n umami logs deploy/umami --tail=150
kubectl -n umami get cluster umami-cnpg
```

## SonarQube

Code analysis at `sonarqube.k8s.harish2k01.xyz`, namespace `sonarqube`.
StatefulSet `sonarqube-sonarqube` (port 9000, requests 2 GiB with a 4 GiB
limit), server volume `sonarqube-sonarqube`, and CloudNativePG cluster
`sonarqube-database` with the operator-created Secret `sonarqube-database-app`.
**No backups.**

Init containers set file permissions and sysctls; if they fail, the server never
starts and its own logs stay empty.

```sh
kubectl -n sonarqube describe pod sonarqube-sonarqube-0
kubectl -n sonarqube logs sonarqube-sonarqube-0 --all-containers --tail=120
kubectl -n sonarqube get cluster sonarqube-database
```

If a scan uploads but the quality gate never appears, open Background Tasks for
the project: queued means the server is busy, failed shows the error, and
completed without a gate points at the CI side (token, webhook or project
binding). Back up the database before upgrades that migrate the schema.
