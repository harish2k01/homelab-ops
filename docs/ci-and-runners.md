---
icon: lucide/workflow
---

# CI and runners

Every homelab repository runs its GitHub Actions jobs on self-hosted runners in
this cluster. Actions Runner Controller (ARC) creates a short-lived runner pod
per job, and two caches in the cluster keep repeated builds fast.

```mermaid
flowchart LR
    GH[Queued job] --> L[Repository's scale-set listener]
    L --> C[ARC controller]
    C --> W[Ephemeral runner pod]
    W -->|npm| V[Verdaccio npm cache]
    W -->|docker pull| Z[zot image cache]
    W --> Img[Published image]
    Img --> U[update-version workflow]
    U --> Git[homelab-ops values.yaml]
    Git --> Argo[Argo CD sync]
```

## Runner scale sets

The controller `arc-gha-rs-controller` runs in `arc-systems`. Each repository has
its own scale set, Argo CD Application and values file in
[`charts/actions-runner-controller/gha-runner-scale-set/`](https://github.com/harish2k01/homelab-ops/tree/main/charts/actions-runner-controller/gha-runner-scale-set).
A workflow picks its runner with `runs-on: <name>`, and a set only registers
with its own repository.

| Repository | `runs-on` | Docker | Requests / limits |
|---|---|---|---|
| homelab-ops | `homelab-ops-runner` | no | 500m, 1 GiB / 1.5 CPU, 2.5 GiB |
| helm-charts | `helm-charts-runner` | no | 500m, 1 GiB / 1.5 CPU, 2.5 GiB |
| tech-bytes-playground | `tech-bytes-playground-runner` | no | 500m, 1 GiB / 1.5 CPU, 2.5 GiB |
| Portfolio | `portfolio-runner` | DinD | 1.5 CPU, 2 GiB / 3 CPU, 4 GiB |
| portfolio-next | `portfolio-next-runner` | DinD | same |
| portfolio-tracker | `portfolio-tracker-runner` | DinD | same |
| papervault | `papervault-runner` | DinD | same |
| railwatch | `railwatch-runner` | DinD | same |

Every set scales from **0 to 3** runners, so a queued job waits a moment for a
pod to start. All sets register with the GitHub App in Secret `arc-github-app`
and run without a Kubernetes ServiceAccount token.

**Runner image.** All sets use `ghcr.io/harish2k01/ci-runner:latest`, built from
[`images/ci-runner/Dockerfile`](https://github.com/harish2k01/homelab-ops/blob/main/images/ci-runner/Dockerfile)
by `runner-image.yaml` monthly and whenever the Dockerfile changes. It has the
GitHub CLI, Helm, several Node and Python versions in the tool cache (so
`setup-node` and `setup-python` find them), semantic-release and Playwright
Chromium. Add a tool there rather than installing it in every workflow.

**Docker.** The DinD sets run `docker:dind` as a privileged native sidecar that
starts before the runner. It uses zot as its registry mirror. The runner waits
up to 120 s for `docker info` to succeed. The other sets have no Docker daemon:
`docker://` actions and image builds will not work there.

## Caches

| | zot | Verdaccio |
|---|---|---|
| Caches | Docker Hub (at the root) and `ghcr.io` (under `ghcr.io/`) | `registry.npmjs.org` |
| Address | `zot.zot.svc.cluster.local:5000` | `verdaccio.verdaccio.svc.cluster.local:4873` |
| Used by | DinD `--registry-mirror` | `NPM_CONFIG_REGISTRY` on every runner |
| UI | `zot.k8s.harish2k01.xyz` (GET/HEAD only) | `verdaccio.k8s.harish2k01.xyz` |
| Volume | 8 GiB Longhorn | 8 GiB Longhorn |
| Expiry | Daily GC; images not pulled for 2 weeks are dropped | Metadata reused for 10 minutes |
| Allowed clients | `arc-systems` and `traefik` (NetworkPolicy) | same |

Both are only caches: losing the volume means the next jobs download from the
internet again. Verdaccio refuses logins, publish and unpublish; `npm audit` is
passed through to npmjs. It needs a large heap (3 GiB within a 4 GiB limit) for
big package documents. If it is OOM-killed, raise the memory limit and
`--max-old-space-size` together.

## Image releases

App repositories build and push their image, then call this repository's
reusable [`update-version.yaml`](https://github.com/harish2k01/homelab-ops/blob/main/.github/workflows/update-version.yaml)
workflow with the app name, tag and digest. It updates the app's `values.yaml`
(and `Chart.yaml` `appVersion` for local charts) and commits with the caller's
GitHub App. Argo CD then rolls the new image out. Pushing an image alone changes
nothing in the cluster.

## Renovate

Renovate runs as CronJob `renovate/renovate` every 6 hours (Asia/Kolkata) and
opens dependency PRs on `harish2k01/helm-charts` and `harish2k01/homelab-ops`.
It mints a short-lived GitHub App token at start-up and does not mount a
Kubernetes API token. Its update rules are in `renovate.json` in each
repository. A completed job with no PR is often deliberate (schedule,
minimum release age, ignored versions).

```sh
kubectl -n renovate get cronjob,jobs
kubectl -n renovate logs job/<latest-job> --tail=200
```

## When a job stays queued

First make sure GitHub is waiting for a runner, not for an environment
approval, a concurrency group or another job.

```sh
gh run list -R harish2k01/<repo> --limit 5
kubectl -n arc-systems get autoscalingrunnersets
kubectl -n arc-systems get pods -o wide
kubectl -n arc-systems logs deploy/arc-gha-rs-controller --since=15m --tail=150
```

- No scale set for that repo: check its Argo CD Application.
- Scale set but no listener pod: describe the listener and read the controller
  logs. GitHub App errors there mean the app lost access to that repository.
- Every repo stuck: the controller itself is down.
- `runs-on` must match `runnerScaleSetName` exactly.

## When a runner pod starts but the job fails

```sh
kubectl -n arc-systems describe pod <runner-pod>
kubectl -n arc-systems logs <runner-pod> -c dind --tail=100
kubectl -n arc-systems exec <runner-pod> -c runner -- docker info
```

- `FailedScheduling`: not enough free CPU or memory on any node. The DinD sets
  reserve 1.5 CPU each.
- `ImagePullBackOff` on the runner image: check the GHCR package and
  `runner-image.yaml`.
- Docker errors: is the `dind` sidecar running? Only DinD sets have one.
- Image pulls failing inside the job: check zot's log
  (`kubectl -n zot logs sts/zot --tail=100`) for upstream rate limits, DNS or
  TLS errors, and its volume for space.
- `npm ci` failing with `ETIMEDOUT`, `EAI_AGAIN` or 5xx: Verdaccio could not
  reach npmjs (`kubectl -n verdaccio logs deploy/verdaccio --tail=100`).
- A GHCR `403` is an access problem with that package, not a network or MTU
  problem.

The homelab-ops runner also runs the PR preview; for preview failures see
[Delivery](delivery.md#when-a-preview-fails).
