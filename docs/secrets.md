---
icon: lucide/shield-check
---

# Secrets and identities

Apps get credentials from Kubernetes Secrets. Sealed Secrets is the only way
those Secrets reach the cluster from Git: the encrypted SealedSecret is
committed, and the controller decrypts it inside the cluster. A missing Secret,
a Secret that would not decrypt, and a credential the outside service rejects
are three different problems.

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
    The encrypted files in Git are useless without the controller's private
    keys. Keep an encrypted, access-controlled copy of them outside the cluster:

    ```sh
    kubectl -n kube-system get secret -l sealedsecrets.bitnami.com/sealed-secrets-key -o yaml > sealed-secrets-keys.yaml
    ```

    Store that file somewhere safe and never commit it. A new cluster with new
    keys cannot decrypt the existing SealedSecrets.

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

`scripts/seal-media-postgres-secrets.sh` seals the per-app login Secrets for the
media database.

## When a Secret is missing

```sh
kubectl -n <ns> describe pod <pod>                  # which Secret/key is missing
kubectl get sealedsecrets.bitnami.com -A
kubectl -n <ns> describe sealedsecret <name>        # Synced condition and errors
kubectl -n <ns> get secret <name> -o name           # exists? (does not print data)
kubectl -n kube-system logs deploy/sealed-secrets-controller --tail=100
```

- No SealedSecret at all: it is missing from Git or from the `kustomization.yaml`.
- SealedSecret present but not synced: it was sealed for another name, namespace
  or key. Seal it again.
- Secret present, but the app gets an authentication error: the value itself is
  wrong or expired in the outside service.

Never print Secret values while debugging, and never put them in these docs.

## Who is allowed to do what

| Identity | Used by | Can do |
|---|---|---|
| Argo CD application controller | Normal syncs | Deploy everything in `argocd-apps/` |
| Argo CD account `gitops-preview` (repo secret `ARGOCD_AUTH_TOKEN`) | PR preview | Read Applications, managed resources and cluster info. Cannot create, sync or delete |
| `argocd-server` ServiceAccount | Server-side dry-run in the preview | Has `bind` and `escalate` on Roles and ClusterRoles (`argocd-server-native-diff-rbac`) so dry-runs of RBAC objects pass. This is powerful access |
| GitHub App in Secret `arc-github-app` | ARC | Registers runners on each repository |
| GitHub App `friday-pa` (`FRIDAY_PA_APP_ID`, `FRIDAY_PA_PRIVATE_KEY`) | PR preview | Posts the preview comment |
| Renovate's GitHub App | Renovate CronJob | Opens dependency PRs on homelab-ops and helm-charts |

Deployment needs no GitHub credential at all: Argo CD pulls from `main`.

A route and a valid certificate do not log anyone in. Argo CD, Grafana,
Headlamp, Vaultwarden and the other apps keep their own logins. Cloudflare
Access and Tailscale ACLs add more checks, but they are managed outside this
repository.

Configuration: [Sealed Secrets](https://github.com/harish2k01/homelab-ops/blob/main/charts/sealed-secrets/values.yaml),
[Argo CD accounts and RBAC](https://github.com/harish2k01/homelab-ops/blob/main/charts/argocd/values.yaml).
