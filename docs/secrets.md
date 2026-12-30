---
icon: lucide/shield-check
---

# Secrets and identities

Apps get credentials from Kubernetes Secrets. Sealed Secrets is the only way
those Secrets reach the cluster from Git: the encrypted SealedSecret is
committed, and the controller decrypts it inside the cluster.

## Sealed Secrets

The controller is `kube-system/sealed-secrets-controller`. Its private keys are
Secrets whose names start with `sealed-secrets-key` (rotation adds more).
Most SealedSecrets live as files next to the app's `values.yaml` and are listed
in its `kustomization.yaml`. A few charts take the encrypted values directly in
their values instead (cloudflared, for example).

```mermaid
flowchart LR
  Git[SealedSecret in Git] --> Argo[Argo CD]
  Argo --> SS[SealedSecret resource]
  Key[Controller private key] --> C[sealed-secrets-controller]
  SS --> C
  C --> S[Secret]
  S --> App[Pod or operator]
```

!!! warning "The controller keys are what make recovery possible"
    The encrypted files in Git are useless without the controller's private keys, and a new cluster
    makes new ones. The controller adds a key every 30 days. The nightly [cluster
    backup](backups.md#cluster-backup) saves all of them, encrypted, to the NAS. To put them back,
    see [Restoring the Sealed Secrets keys](backups.md#restoring-the-sealed-secrets-keys).

CloudNativePG creates some credentials itself (for example
`sonarqube-database-app`). Those belong to their database cluster and are not
sealed.

## Sealing a new Secret

Seal against the live controller and commit only the output:

```sh
kubectl -n <namespace> create secret generic <name> \
  --from-literal=<key>=<value> --dry-run=client -o yaml \
  | kubeseal -o yaml > charts/<app>/sealedsecret.yaml
```

Then list the file in that folder's `kustomization.yaml`. A SealedSecret only
decrypts under the namespace and name it was sealed for: renaming it or moving
it to another namespace means sealing it again from the original value.

### Bringing an existing Secret into Git

The controller will not overwrite a Secret it did not create. Seal the live
values, then mark the Secret as managed **before** the SealedSecret is synced:

```sh
kubectl -n <namespace> annotate secret <name> sealedsecrets.bitnami.com/managed=true
```

The SealedSecret then owns the Secret, so deleting it deletes the Secret too.

## If something leaks

Change the leaked value first. Removing it from Git is not enough, because a public repository may
already have been copied.

| What leaked | What it opens | What to do |
|---|---|---|
| One password, token or webhook | That one service | [Replace one secret](#replace-one-secret) |
| `talosconfig` or `kubeconfig` | The whole cluster, including every password in it | [Replace the cluster CAs](backups.md#replacing-the-cluster-cas), because one login cannot be cancelled on its own. If someone may have used it, also [replace the sealing key and passwords](#replace-the-sealing-key-and-passwords) |
| `secrets.yaml` | New admin logins for the cluster, and the etcd and key backups on the NAS | [Replace everything in `secrets.yaml`](#replace-everything-in-secretsyaml), then [the sealing key and passwords](#replace-the-sealing-key-and-passwords) |
| An opened Sealed Secrets key file | Every password in Git, including old versions | [Replace the sealing key and passwords](#replace-the-sealing-key-and-passwords) |
| The backup folder on the NAS | The apps' data and any passwords stored in it. Passwords in etcd and the key files stay encrypted | Change the passwords and tokens saved inside the apps |

### Replace one secret

1. Cancel the old value where it was made: change the password, revoke the token, or delete the webhook
   in Discord. Make a new one.
2. [Seal the new value](#sealing-a-new-secret) over the old file and merge it.
3. Restart the app if it still uses the old value:
   `kubectl -n <namespace> rollout restart deploy/<app>`.

### Replace the sealing key and passwords

The new key comes first. Otherwise the new passwords could be opened with the leaked one.

1. **Make a new sealing key.** Print the current time, set it as `keycutofftime` in
   `charts/sealed-secrets/values.yaml`, and merge it:

    ```sh
    date -R
    ```

2. **Check that a new key was made** just now:

    ```sh
    kubectl -n kube-system get secret -l sealedsecrets.bitnami.com/sealed-secrets-key \
      --sort-by=.metadata.creationTimestamp
    ```

3. **List the secrets to change:**

    ```sh
    kubectl get sealedsecrets.bitnami.com -A
    ```

4. **Replace each one** as in [Replace one secret](#replace-one-secret). Start with the ones that can
   be used from the internet: Cloudflare, Tailscale, GitHub and Discord. For a database password, change
   it in the database as well.
5. **Run the [cluster backup](backups.md#cluster-backup) by hand** to save the new key.

The old keys can stay in the cluster. After this they only open values that no longer work.

### Replace everything in secrets.yaml

1. Follow [Replacing the cluster CAs](backups.md#replacing-the-cluster-cas) up to step 3.
2. Instead of step 4, replace **everything** in `secrets.yaml` except the cluster ID, the etcd
   encryption key and the two CAs that were just replaced:

    ```sh
    talosctl gen secrets -o fresh.yaml
    awk 'NR==FNR {if (/^    [a-z]/) b=$1; old[b $1]=$0; next}
         /^    [a-z]/ {b=$1}
         /^ / && (b=="id:" || b=="secretboxencryptionsecret:" || b=="k8s:" || b=="os:") {$0=old[b $1]}
         1' secrets.yaml fresh.yaml > secrets.new
    mv secrets.new secrets.yaml
    rm fresh.yaml
    ```

3. Apply it to all the nodes instead of only zeus:

    ```sh
    ./talos.sh diff
    for node in zeus hermes apollo athena; do ./talos.sh apply $node; done
    ```

4. Continue from step 5 there. After the restarts, delete the two long-lived tokens signed with the old
   key. Argo CD makes them again:

    ```sh
    kubectl -n metallb-system delete secret metallb-metrics-token
    kubectl -n monitoring delete secret kube-prometheus-stack-prometheus-token
    ```

The key that encrypts Secrets inside etcd stays the same, so etcd snapshots can still be opened with the
leaked file. Changing the passwords makes the old ones useless. To replace that key too, [rebuild the
cluster](backups.md#rebuilding-the-cluster) with a new `secrets.yaml`.

## Who is allowed to do what

| Identity | Used by | Can do |
|---|---|---|
| Argo CD application controller | Normal syncs | Deploy everything in `argocd-apps/` |
| Argo CD account `gitops-preview` (repo secret `ARGOCD_AUTH_TOKEN`) | PR preview | Read Applications, managed resources and cluster info. Cannot create, sync or delete |
| `argocd-server` ServiceAccount | Server-side dry-run in the preview | Has `bind` and `escalate` on Roles and ClusterRoles (`argocd-server-native-diff-rbac`) so dry-runs of RBAC objects pass. This is powerful access |
| GitHub App in Secret `arc-github-app` | ARC | Registers runners on each repository |
| GitHub App `friday-pa` (`FRIDAY_PA_APP_ID`, `FRIDAY_PA_PRIVATE_KEY`) | PR preview | Posts the preview comment |
| Renovate's GitHub App | Renovate CronJob | Opens dependency PRs on homelab-ops and helm-charts |

Argo CD needs no GitHub credential, because the repositories it reads are public.

Argo CD, Grafana, Headlamp, Vaultwarden and most other apps have their own logins. Some
internal tools, such as Prometheus and RailWatch, have none: anyone on the LAN or the tailnet
can open them. [Cloudflare Access](networking.md#cloudflare-access) protects the public
hostnames.

## Useful commands

```sh
# Every SealedSecret and whether it decrypted
kubectl get sealedsecrets.bitnami.com -A

# Save the controller's public certificate, for sealing without cluster access
kubeseal --fetch-cert > sealed-secrets-cert.pem
kubeseal --cert sealed-secrets-cert.pem -o yaml < secret.yaml > sealedsecret.yaml

# The key names inside a Secret, without printing any values
kubectl -n <ns> get secret <name> -o go-template='{{range $k, $v := .data}}{{$k}}{{"\n"}}{{end}}'

# Copy one value to the clipboard
kubectl -n <ns> get secret <name> -o jsonpath='{.data.<key>}' | base64 -d | clip

# What a given account may do
kubectl auth can-i --list --as=system:serviceaccount:argocd:argocd-server
```

Configuration: [Sealed Secrets](https://github.com/harish2k01/homelab-ops/blob/main/charts/sealed-secrets/values.yaml),
[Argo CD accounts and RBAC](https://github.com/harish2k01/homelab-ops/blob/main/charts/argocd/values.yaml).
