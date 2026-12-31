---
icon: lucide/archive-restore
---

# Backups and recovery

Three jobs copy data to the NAS each night. The [cluster backup](#cluster-backup) saves etcd and
the Sealed Secrets keys. [Databasement](apps/databasement.md) dumps every
PostgreSQL, MySQL and MariaDB database. Longhorn backs up the volumes [chosen for
it](#choosing-what-to-back-up), which hold settings, uploads and SQLite databases.

| What | Where the copy is | Covers |
|---|---|---|
| Configuration and encrypted secrets | GitHub | Every app Argo CD manages |
| Databases | `/mnt/MasterPool/Vault/Backups/Databases` on the NAS | All ten database servers, and [Databasement](apps/databasement.md)'s own settings |
| Immich database | `ImmichMetaData/backups` on the NAS | Immich's own nightly dump |
| Longhorn volumes | `/mnt/MasterPool/Vault/Backups/Volumes` on the NAS | Volumes with the [backup labels](#choosing-what-to-back-up) |
| etcd | `/mnt/MasterPool/Vault/Backups/etcd` on the NAS | Everything Kubernetes knows: apps, settings, passwords and which volume belongs to which app |
| Sealed Secrets keys | `/mnt/MasterPool/Vault/Backups/Sealed Secrets` on the NAS, encrypted | Every password in Git |
| Node configuration and cluster keys | The private `olympus-talos-k8s-cluster` repository | Talos, the cluster's certificates and `secrets.yaml` |

These backups are on the same NAS as the media and photo libraries.

Databasement runs at 02:00 and keeps 7 daily, 4 weekly and 12 monthly backups of each
database. This is set in its web UI, so a new database is not backed up until you add it
there.

## What to restore

| What happened | What to do |
|---|---|
| An app has bad or missing data | [Restoring one app](#restoring-one-app) |
| An app was deleted | [Restoring a deleted app](#restoring-a-deleted-app) |
| zeus is lost, the other nodes are fine | [Restoring etcd after losing zeus](#restoring-etcd-after-losing-zeus) |
| Sealed Secrets lost its keys | [Restoring the Sealed Secrets keys](#restoring-the-sealed-secrets-keys) |
| The whole cluster is lost | [Rebuilding the cluster](#rebuilding-the-cluster) |
| `talosctl` or `kubectl` says the certificate has expired | [Renewing the talosctl and kubectl logins](#renewing-the-talosctl-and-kubectl-logins) |

## Cluster backup

The CronJob `cluster-backup` runs at 01:30 IST and saves two things:

| What | File in `Vault/Backups` | Keeps |
|---|---|---|
| etcd | `etcd/etcd-<date>.db.gz` | The last 14 copies |
| Sealed Secrets keys | `Sealed Secrets/sealed-secrets-keys-<date>-<id>.yaml.enc` | The last 14 files |

- **Each key file holds all the keys.** A new file is saved only when the keys or the cluster's CA
  change, about once a month, so the newest one is the one to restore.
- **An old copy is deleted only after a new one is saved,** so failed runs never use up the good
  copies.
- **The key file is encrypted** with the public certificate of the cluster's CA. Only the CA's
  private key opens it, which is in `secrets.yaml` in the `olympus-talos-k8s-cluster` repository.
- **The passwords inside etcd are encrypted** by Talos, also with a key from `secrets.yaml`.
- **Access:** the job can take etcd snapshots through the Talos API and nothing else there. In
  Kubernetes it can read the Secrets in `kube-system`.
- **A message** goes to Discord after every run, with ✅ or ❌ for each backup. Its webhook is in the
  Secret `cluster-backup/discord-webhook`. An alert goes out when
  there has been no successful run for 26 hours.

Run it now and read the result:

```sh
kubectl -n cluster-backup create job --from=cronjob/cluster-backup cluster-backup-manual
kubectl -n cluster-backup wait job/cluster-backup-manual --for=condition=Complete --timeout=5m
kubectl -n cluster-backup logs job/cluster-backup-manual
kubectl -n cluster-backup delete job cluster-backup-manual
```

## Volume backups

Longhorn backs up only the volumes in its `backup` group. A new app is not backed up until you
[add it](#choosing-what-to-back-up). The schedules are in `charts/longhorn/values.yaml`, in UTC:

| Job | Runs (IST) | Keeps |
|---|---|---|
| `daily-backup` | Every night at 02:15 | 7 |
| `weekly-backup` | Sundays at 03:00 | 4 |
| `monthly-backup` | The 1st at 06:00 | 12 |

- **Only changes are sent.** Each backup can still be restored in full. Every fourth weekly
  run uploads everything again, to replace any block damaged on the NAS.
- **Apps keep running.** A backup is a snapshot from one moment.
- **The files are Longhorn's own format,** so restore them through Longhorn, not by copying
  them from the NAS.
- **To restore one,** see [Restoring files from a Longhorn
  backup](#restoring-files-from-a-longhorn-backup), or [Restoring a deleted
  app](#restoring-a-deleted-app) if the app is gone.
- **NAS access:** Longhorn mounts the folder over NFS and writes as root. The NAS turns root into
  user 1000, set with **Maproot User** and **Maproot Group** on the Vault NFS share.
- **A nightly message** goes to Discord at 02:45 IST, through the webhook in the Secret
  `monitoring/discord-backup-webhook`. It lists every chosen volume with ✅ or ❌, the
  size of its backup and how much of it was new. No message means the monitoring needs a look.
- **Alerts** go to Discord when a backup fails, when a chosen volume has had none for 26 hours, and when
  Longhorn cannot reach the NAS.

### Choosing what to back up

Two labels on a volume's claim turn its backup on:

```yaml
recurring-job.longhorn.io/source: enabled
recurring-job-group.longhorn.io/backup: enabled
```

Set them in the app's `values.yaml`, for example for Radarr:

```yaml
persistence:
  config:
    labels:
      recurring-job.longhorn.io/source: enabled
      recurring-job-group.longhorn.io/backup: enabled
```

| App | Where the labels go |
|---|---|
| Apps from [charts.harish2k01.in](https://charts.harish2k01.in) | `labels` next to the volume's `size` |
| Grafana | `grafana.persistence.extraPvcLabels` |
| Databasement, Ghost, Karakeep | The claim in `charts/databasement/storage-pvc.yaml`, `charts/ghost/mysql8.yaml` and `charts/karakeep/data-pvc.yaml` |
| Iris | The claim in the [iris](https://github.com/harish2k01/iris) repository's `deploy/iris` folder |

- **Database servers don't need the labels,** because Databasement dumps them. Neither does data an
  app can build again, such as caches and search indexes.
- **To stop a backup,** change `recurring-job-group.longhorn.io/backup` to
  `recurring-job-group.longhorn.io/default` and keep the other label. Longhorn ignores a claim with no
  labels, so removing both leaves the backup on. Backups already on the NAS stay until you
  delete them in the Longhorn UI.

### Checking backups

The **Volume backups** section of the [Storage & Backups
dashboard](https://grafana.k8s.harish2k01.xyz/d/storage-backups) shows each volume's last backup,
how many are kept, and failures.

```sh
# Volumes that are backed up
kubectl get pvc -A -l recurring-job-group.longhorn.io/backup=enabled

# Backups on the NAS, newest last
kubectl -n longhorn-system get backups.longhorn.io --sort-by=.status.backupCreatedAt

# Back up every chosen volume now
kubectl -n longhorn-system create job --from=cronjob/daily-backup daily-backup-manual
kubectl -n longhorn-system delete job daily-backup-manual   # when it has finished
```

## The backup login

Each server has a login named `backup` that can read all the data but cannot change
it. Databasement uses it everywhere except Uptime Kuma. It is declared in each app's
`backup-user.yaml`, with its password in a SealedSecret.

| Server | Host | Databases | Password Secret |
|---|---|---|---|
| Firefly III | `firefly-iii-cnpg-rw.firefly-iii.svc` | `firefly` | `firefly-iii/firefly-iii-cnpg-backup` |
| Immich | `immich-database-rw.immich.svc` | `immich` | `immich/immich-database-backup` |
| Media apps | `media-postgres-rw.media.svc` | all except `app` and `postgres` | `media/media-postgres-backup` |
| RailWatch | `railwatch-postgres.railwatch.svc` | `railwatch` | `railwatch/railwatch-postgres-backup` |
| SonarQube | `sonarqube-database-rw.sonarqube.svc` | `sonarqube` | `sonarqube/sonarqube-database-backup` |
| Speedtest Tracker | `speedtest-tracker-cnpg-rw.monitoring.svc` | `speedtest_tracker` | `monitoring/speedtest-tracker-cnpg-backup` |
| Umami | `umami-cnpg-rw.umami.svc` | `umami` | `umami/umami-cnpg-backup` |
| Vaultwarden | `vaultwarden-postgres-rw.vaultwarden.svc` | `vaultwarden` | `vaultwarden/vaultwarden-postgres-backup` |
| Ghost (MySQL) | `ghost-mysql8.ghost.svc` | `ghost` | `ghost/ghost-mysql8-backup` |
| Uptime Kuma (MariaDB) | `uptime-kuma-db.monitoring.svc` | `uptime_kuma` | `monitoring/uptime-kuma-secret`, key `db-password` |

- **PostgreSQL:** port 5432. Set **Connection database** to one of the server's
  databases, because some servers refuse this login on the default `postgres` database.
- **No hyphens:** Databasement accepts only letters, numbers and underscores in the
  connection database and in the name of a database it restores to. Name new databases with
  underscores.
- **CloudNativePG** creates the login from a `DatabaseRole` with the built-in
  `pg_read_all_data` role. Vaultwarden and Speedtest Tracker also have a `Database`
  resource that lets it connect.
- **Ghost and RailWatch** create it with a Job after each sync.
- **Uptime Kuma** uses its own `uptime_kuma` login, with `--no-tablespaces` in **Extra
  Dump Flags**.
- **RailWatch's** network policy lets Databasement's pods reach its database.
- **Databasement** backs up its own SQLite file, `/data/database.sqlite`, without a login.
  The passwords saved in it need the original [app key](apps/databasement.md).

## Immich's dump flags

Set **Extra Dump Flags** on the Immich server to:

```text
--extension=pg_trgm --extension=unaccent --extension=uuid-ossp
```

Immich's search extensions belong to `postgres`, and Immich's own login cannot replace
them. These flags leave them out of the dump, so the `immich` login can restore it. The
operator adds them when it creates the cluster.

## Restoring one app

The `backup` login cannot restore. Use the app's own login, which owns the database. A
restore replaces the tables in the target database, so test on a copy first if you can.

1. **Pause Argo CD,** which restarts anything you stop. Turn off auto-sync on
   `argocd-apps` first, then on the app. The root turns the app's auto-sync back on
   if it is still running.
2. **Stop the app:** `kubectl -n <namespace> scale deploy/<app> --replicas=0`, or
   `statefulset/sonarqube-sonarqube` for SonarQube. Leave its database running.
3. **Restore the database** in one of the two ways below.
4. **Restore the app's files** if they are damaged or lost, with
   [Restoring files from a Longhorn
   backup](#restoring-files-from-a-longhorn-backup). Use a backup from the same night, so they match
   the database. They stay in place when you restore only the database.
5. **Turn auto-sync back on** for `argocd-apps`. It restores the app's setting, and the
   app starts again.

| App | Files outside the database |
|---|---|
| Bazarr, Prowlarr, Radarr, Seerr, Sonarr | Each app's config volume: settings and API keys |
| Firefly III | Volume `firefly-iii-upload`: attachments |
| Ghost | Volume `ghost-content-migrated-20261106`: images and themes |
| Immich | The photo library on the NAS |
| Vaultwarden | Volume `vaultwarden`: attachments, file sends and `rsa_key.pem`, which keeps clients signed in |

### With Databasement

Add a server that logs in as the app's own user, then restore the snapshot to it. Leave
**Drop and recreate database before restore** off, because the app's login cannot create
databases.

### Without Databasement

Unpack the `.sql.gz` file from the Vault share, then load it. `SET ROLE` makes the
app's login the owner of the restored tables.

```sh
# CloudNativePG: the -rw Service points at the primary
kubectl -n firefly-iii exec -i svc/firefly-iii-cnpg-rw -c postgres -- \
  psql -U postgres -d firefly -v ON_ERROR_STOP=1 -c "SET ROLE firefly" -f - < firefly.sql

# Ghost (MySQL)
kubectl -n ghost exec -i ghost-mysql8-0 -- \
  sh -c 'MYSQL_PWD=$MYSQL_PASSWORD mysql -u ghost ghost' < ghost.sql
```

Immich's PostgreSQL is too old to understand the `\restrict` and `\unrestrict` lines in the
dump, so remove them. Its dump is large, so copy it into the pod first:

```sh
kubectl -n immich exec -i svc/immich-database-rw -c postgres -- \
  sh -c 'cat > /var/lib/postgresql/data/restore.sql' < immich.sql
kubectl -n immich exec svc/immich-database-rw -c postgres -- sh -c \
  'sed -E "/^.(un)?restrict [A-Za-z0-9]+$/d" /var/lib/postgresql/data/restore.sql | psql -U postgres -d immich -v ON_ERROR_STOP=1 -c "SET ROLE immich" -f -'
kubectl -n immich exec svc/immich-database-rw -c postgres -- rm /var/lib/postgresql/data/restore.sql
```

A dump holds one database: its tables, data, indexes and constraints. It does not hold
logins or passwords, which Argo CD and the operator create on a new server.

## Restoring files from a Longhorn backup

This is for an app that still exists. If the app is gone, start with
[Restoring a deleted app](#restoring-a-deleted-app).

Longhorn restores a backup to a new volume. Copy the files from it into the app's own volume,
so the app's claim stays as it is in Git. An app without a database needs only
steps 1, 2 and 5 of [Restoring one app](#restoring-one-app) around this.

1. **Stop the app** as above, with auto-sync off.
2. **Snapshot the current volume** in the Longhorn UI, so you can go back.
3. **Restore the backup:** in the Longhorn UI, open **Backup**, find the volume by its
   claim name, pick a backup and restore it under the name `<claim>-restored`.
4. **Give it a claim:** when the new volume is detached, choose **Create PV/PVC** on it. Set
   the app's namespace and the claim name `<claim>-restored`.
5. **Copy the files.** Set the namespace and claim, then run:

    ```sh
    NS=vaultwarden CLAIM=vaultwarden

    kubectl -n $NS apply -f - <<EOF
    apiVersion: v1
    kind: Pod
    metadata:
      name: volume-restore
    spec:
      restartPolicy: Never
      containers:
        - name: copy
          image: busybox:1.38
          command:
            - sh
            - -ec
            - |
              [ -n "\$(ls -A /from | grep -v lost+found)" ]
              find /to -mindepth 1 -maxdepth 1 ! -name lost+found -exec rm -rf {} +
              cp -a /from/. /to/
              ls -la /to
          volumeMounts:
            - {name: from, mountPath: /from, readOnly: true}
            - {name: to, mountPath: /to}
      volumes:
        - name: from
          persistentVolumeClaim: {claimName: $CLAIM-restored}
        - name: to
          persistentVolumeClaim: {claimName: $CLAIM}
    EOF

    kubectl -n $NS wait pod/volume-restore --for=jsonpath='{.status.phase}'=Succeeded --timeout=10m
    kubectl -n $NS logs volume-restore
    ```

6. **Clean up:** `kubectl -n $NS delete pod/volume-restore pvc/$CLAIM-restored`, then delete
   the `-restored` volume in the Longhorn UI.
7. **Start the app** by turning auto-sync back on.

## Restoring a deleted app

Argo CD creates the app again from Git, with empty volumes and an empty database. Its passwords
come back from the SealedSecrets. Then put the data back:

1. **Bring the app back.** Revert the PR that removed its file from `argocd-apps/`, or sync
   `argocd-apps` if it was deleted only from the cluster. Wait until it is Healthy.
2. **Pause Argo CD and stop the app,** as in steps 1 and 2 of [Restoring one
   app](#restoring-one-app).
3. **Restore the database,** if it has one, [with Databasement](#with-databasement) or
   [without it](#without-databasement). Read the app's database password from its Secret again,
   because the operator makes a new one for a new cluster.
4. **Restore each volume** with [Restoring files from a Longhorn
   backup](#restoring-files-from-a-longhorn-backup). Skip its snapshot step, because the new
   volume is empty.
5. **Turn auto-sync back on** for `argocd-apps`, and check the app.

- **Finding the right backup:** a deleted volume's backups stay on the NAS until you delete them in
  the Longhorn UI. The new volume has a different name, so after the next nightly run the
  **Backup** page lists the claim twice. Pick the entry with the older dates.
- **If the old volume is still in Longhorn,** its files are newer than the backup. Deleting a claim
  keeps its volume, except Prometheus's. Give the old volume the claim `<claim>-restored`, as in
  step 6 of [Making a volume smaller](storage.md#making-a-volume-smaller), and copy from it.

## Restoring etcd after losing zeus

This is for a new disk or a reinstall of zeus while the other three nodes still have their data. The
cluster returns to the state of the snapshot, and the apps find their volumes again.

Run the commands from a clone of `olympus-talos-k8s-cluster`. If its `talosconfig` has expired, [make a
new one](#renewing-the-talosctl-and-kubectl-logins) first.

1. **Get the snapshot.** Copy the newest file from `Vault/Backups/etcd` on the NAS into the
   folder and unpack it:

    ```sh
    gunzip etcd-<date>.db.gz
    ```

2. **Reinstall zeus.** Boot it from the Talos install media, then send it its configuration:

    ```sh
    export TALOSCONFIG="$PWD/talosconfig" KUBECONFIG="$PWD/kubeconfig"
    ./talos.sh render zeus
    talosctl apply-config --insecure -n 10.10.10.220 --file out/zeus.yaml
    ```

3. **Wait until etcd is ready for the snapshot.** The state must be `Preparing`:

    ```sh
    talosctl -n 10.10.10.220 -e 10.10.10.220 service etcd
    ```

4. **Restore the snapshot:**

    ```sh
    talosctl -n 10.10.10.220 -e 10.10.10.220 bootstrap --recover-from=./etcd-<date>.db
    ```

5. **Check the cluster.** The nodes become `Ready` after a few minutes:

    ```sh
    kubectl get nodes
    kubectl -n longhorn-system get volumes.longhorn.io
    kubectl -n argocd get applications
    ```

6. **Delete the snapshot** from the folder: `rm etcd-<date>.db out/zeus.yaml`.

Argo CD brings the apps up to date with Git. Anything made by hand after the snapshot has to be made
again.

## Restoring the Sealed Secrets keys

Use this on a new cluster before Argo CD is installed, or when the controller has lost its keys. Run the
commands from a clone of `olympus-talos-k8s-cluster`.

1. **Get the key file.** Copy the newest file from `Vault/Backups/Sealed Secrets` on the NAS into
   the folder.
2. **Open it** with the CA key from `secrets.yaml`:

    ```sh
    awk '$1=="k8s:"{f=1} f && $1=="key:"{print $2; exit}' secrets.yaml | base64 -d > k8s-ca.key

    openssl cms -decrypt -binary -inform PEM -inkey k8s-ca.key \
      -in sealed-secrets-keys-<date>-<id>.yaml.enc -out sealed-secrets-keys.yaml
    ```

3. **Load the keys:**

    ```sh
    kubectl apply -f sealed-secrets-keys.yaml
    ```

4. **Restart the controller** if it is already running, so it reads them:

    ```sh
    kubectl -n kube-system rollout restart deploy/sealed-secrets-controller
    ```

5. **Delete the opened files.** They can decrypt every password in Git:

    ```sh
    rm k8s-ca.key sealed-secrets-keys.yaml sealed-secrets-keys-*.yaml.enc
    ```

6. **Check that every SealedSecret opens.** `SYNCED` should be `True` for all of them:

    ```sh
    kubectl get sealedsecrets.bitnami.com -A
    ```

If the cluster's CA was replaced after the file was saved, open it with the [older
`secrets.yaml`](#opening-an-older-key-backup).

## Rebuilding the cluster

This is for losing every node. It builds a new cluster from Git and puts the data back from the NAS. Do
not restore etcd here: it would bring back records of volumes that no longer exist.

1. **Clone the repositories** and work from the Talos one:

    ```sh
    gh repo clone harish2k01/homelab-ops
    gh repo clone harish2k01/olympus-talos-k8s-cluster
    cd olympus-talos-k8s-cluster
    export TALOSCONFIG="$PWD/talosconfig" KUBECONFIG="$PWD/kubeconfig"
    ```

    If they have expired, make a new `talosconfig` now and a new `kubeconfig` after step 3, as in
    [Renewing the talosctl and kubectl logins](#renewing-the-talosctl-and-kubectl-logins).

2. **Install the nodes.** Boot each one from the Talos install media, then send it its
   configuration:

    ```sh
    ./talos.sh render
    talosctl apply-config --insecure -n 10.10.10.220 --file out/zeus.yaml
    talosctl apply-config --insecure -n 10.10.10.221 --file out/hermes.yaml
    talosctl apply-config --insecure -n 10.10.10.222 --file out/apollo.yaml
    talosctl apply-config --insecure -n 10.10.10.223 --file out/athena.yaml
    ```

3. **Start the new cluster** on zeus, once, and wait for the four nodes to be `Ready`:

    ```sh
    talosctl -n 10.10.10.220 -e 10.10.10.220 bootstrap
    kubectl get nodes --watch
    ```

4. **Restore the keys** with [Restoring the Sealed Secrets
   keys](#restoring-the-sealed-secrets-keys), before Argo CD installs the controller.
5. **Install Argo CD** at the version in Git, then give it the apps:

    ```sh
    cd ../homelab-ops
    VERSION=$(awk '/targetRevision:/{print $2; exit}' argocd-apps/argocd.yaml)
    helm install argocd argo-cd --repo https://argoproj.github.io/argo-helm --version "$VERSION" \
      --namespace argocd --create-namespace -f charts/argocd/values.yaml
    kubectl apply -f bootstrap/argocd-apps.yaml
    ```

6. **Wait for the apps.** They start with empty volumes and empty databases:

    ```sh
    kubectl -n argocd get applications --watch
    ```

7. **Check that Longhorn sees the backups.** `AVAILABLE` should be `true`, and the old volumes are
   listed:

    ```sh
    kubectl -n longhorn-system get backuptargets.longhorn.io
    kubectl -n longhorn-system get backupvolumes.longhorn.io
    ```

8. **Restore Databasement first,** with its
   [volume](#restoring-files-from-a-longhorn-backup). It then has its servers and the list of dumps
   again. The `backup` logins keep their passwords, because those come from the SealedSecrets.
9. **Restore each app** as in [Restoring a deleted app](#restoring-a-deleted-app), from step 2: its
   database, then its volumes.

Photos, media and the backups themselves are on the NAS and need no restore.

## Renewing the talosctl and kubectl logins

`talosconfig` and `kubeconfig` are the admin logins for `talosctl` and `kubectl`. Each holds a
certificate that lasts one year. When one expires, only that command stops working: the cluster, the
apps and the backups carry on.

| Certificate | Lasts | Renewed by |
|---|---|---|
| `talosconfig` | 1 year | You |
| `kubeconfig` | 1 year | You |
| The nodes' own certificates | 1 year | Talos. Restart each node at least once a year, which upgrades already do |
| The cluster's CAs in `secrets.yaml` | Until 6 September 2035 | You, by [replacing them](#replacing-the-cluster-cas) before then |

Opening the Sealed Secrets key backup uses the CA's key and works whatever these dates are.

Run the commands from a clone of `olympus-talos-k8s-cluster`.

1. **See when they expire:**

    ```sh
    export TALOSCONFIG="$PWD/talosconfig" KUBECONFIG="$PWD/kubeconfig"
    talosctl config info
    kubectl config view --raw -o jsonpath='{.users[0].user.client-certificate-data}' \
      | base64 -d | openssl x509 -noout -enddate
    ```

2. **Make a new `talosconfig`.** This uses `secrets.yaml`, so it also works after the old one has
   expired:

    ```sh
    talosctl gen config olympus https://10.10.10.220:6443 --with-secrets secrets.yaml \
      --output-types talosconfig --output talosconfig --force
    talosctl config endpoint 10.10.10.220
    talosctl config node 10.10.10.220
    ```

3. **Make a new `kubeconfig`.** The cluster must be running:

    ```sh
    talosctl kubeconfig kubeconfig --merge=false --force
    ```

4. **Check that both work:**

    ```sh
    talosctl version
    kubectl get nodes
    ```

5. **Use them on this computer,** then save them in the private repository:

    ```sh
    cp talosconfig ~/.talos/config
    cp kubeconfig ~/.kube/config
    git commit -m "Renew the admin logins" talosconfig kubeconfig
    git push
    ```

## Replacing the cluster CAs

The CAs sign every other certificate in the cluster. Replace them before they expire on 6 September
2035, or sooner [if they have leaked](secrets.md#if-something-leaks). Connections inside the cluster can
drop while this runs.

Run the commands from a clone of `olympus-talos-k8s-cluster`, with `TALOSCONFIG` and `KUBECONFIG`
set as in [Renewing the talosctl and kubectl logins](#renewing-the-talosctl-and-kubectl-logins).

1. **Save etcd first:**

    ```sh
    talosctl -n 10.10.10.220 etcd snapshot etcd-before-rotation.db
    ```

2. **Try it without changing anything,** then replace the Talos and Kubernetes CAs:

    ```sh
    talosctl -n 10.10.10.220 rotate-ca --dry-run=true --output talosconfig.new
    talosctl -n 10.10.10.220 rotate-ca --dry-run=false --output talosconfig.new
    mv talosconfig.new talosconfig
    talosctl config endpoint 10.10.10.220
    talosctl config node 10.10.10.220
    ```

3. **Rebuild `secrets.yaml`** from zeus, so it holds the new Talos and Kubernetes CAs:

    ```sh
    talosctl -n 10.10.10.220 get machineconfig v1alpha1 -o jsonpath='{.spec}' > zeus-live.yaml
    talosctl gen secrets --from-controlplane-config zeus-live.yaml -o secrets.yaml --force
    rm zeus-live.yaml
    ```

4. **Replace the etcd and aggregator CAs,** which `rotate-ca` leaves alone. This makes a file of new
   values and copies only those two into `secrets.yaml`:

    ```sh
    talosctl gen secrets -o fresh.yaml
    awk 'NR==FNR {if (/^    [a-z]/) b=$1; new[b $1]=$0; next}
         /^    [a-z]/ {b=$1}
         (b=="etcd:" || b=="k8saggregator:") && /^        / {$0=new[b $1]}
         1' fresh.yaml secrets.yaml > secrets.new
    mv secrets.new secrets.yaml
    rm fresh.yaml
    ```

    Check that `git diff --stat secrets.yaml` shows the file changed, then apply it to zeus:

    ```sh
    ./talos.sh diff zeus
    ./talos.sh apply zeus
    ```

5. **Get a new `kubeconfig`** and check that the repository matches the nodes. Each node should say
   `No changes`:

    ```sh
    talosctl kubeconfig kubeconfig --merge=false --force
    ./talos.sh diff
    ```

6. **Restart the nodes one at a time,** zeus first, so every app picks up the new CAs. Wait for each
   node to be `Ready` and for Longhorn's volumes to be healthy before the next one:

    ```sh
    talosctl -n 10.10.10.220 reboot --wait
    kubectl get nodes
    kubectl -n longhorn-system get volumes.longhorn.io
    ```

7. **Save the new files** in the private repository:

    ```sh
    git commit -m "Replace the cluster CAs" secrets.yaml talosconfig kubeconfig
    git push
    ```

8. **Run the [cluster backup](#cluster-backup) by hand.** It saves a key file that the new
   `secrets.yaml` opens.
9. **Delete the snapshot:** `rm etcd-before-rotation.db`.

!!! danger "Never change `secretboxencryptionsecret`"
    It encrypts every Secret inside etcd. With a different value the cluster can no longer read any of
    them.

Talos describes `rotate-ca` on its [CA rotation
page](https://docs.siderolabs.com/talos/v1.14/security/ca-rotation).

### What happens to the existing backups

| Backup | After replacing the CAs |
|---|---|
| Databases, volumes | No change. They are not encrypted with the CA |
| etcd | Still restores. Its passwords use a different key in `secrets.yaml`, which stays the same |
| Sealed Secrets keys saved before | Open with the older `secrets.yaml` |
| Sealed Secrets keys saved after | Open with the new `secrets.yaml` |

### Opening an older key backup

The repository's history keeps every version of `secrets.yaml`. Find the last one from before the CA
was replaced, and use it in place of `secrets.yaml` when [opening the
file](#restoring-the-sealed-secrets-keys):

```sh
git log --format='%h %ad %s' --date=short -- secrets.yaml
git show <commit>:secrets.yaml > old-secrets.yaml
```

Delete `old-secrets.yaml` afterwards.

## Useful commands

```sh
# Backup files on the NAS
kubectl -n databasement exec deploy/databasement -c databasement -- find /backups -type f

# Which volumes are backed up
kubectl get pvc -A -l recurring-job-group.longhorn.io/backup=enabled

# When each volume was last backed up to the NAS
kubectl -n longhorn-system get volumes.longhorn.io -o custom-columns=NAMESPACE:.status.kubernetesStatus.namespace,CLAIM:.status.kubernetesStatus.pvcName,LAST_BACKUP:.status.lastBackupAt

# Last successful cluster backup
kubectl -n cluster-backup get cronjob cluster-backup

# Whether Longhorn can reach the backup folder
kubectl -n longhorn-system get backuptargets.longhorn.io

# Whether the operator created each backup login
kubectl get databaseroles.postgresql.cnpg.io -A

# Which pod is the current primary of a cluster
kubectl -n media get cluster media-postgres -o jsonpath='{.status.currentPrimary}{"\n"}'
```

Copy a `backup` password to the clipboard:

```sh
kubectl -n firefly-iii get secret firefly-iii-cnpg-backup -o jsonpath='{.data.password}' | base64 -d | clip
```
