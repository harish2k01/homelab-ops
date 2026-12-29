---
icon: lucide/workflow
---

# CI and runners

Most GitHub Actions jobs, including every image build, run on GitHub-hosted
`ubuntu-latest` runners. Only jobs that need the cluster or the home network run
on self-hosted runners here, where Actions Runner Controller (ARC) creates a
short-lived runner pod per job.

```mermaid
flowchart LR
    GH[Job needing the cluster] --> L[Repository's scale-set listener]
    L --> C[ARC controller]
    C --> W[Ephemeral runner pod]
    W -->|npm| V[Verdaccio npm cache]
    H[GitHub-hosted runner] --> Img[Published image]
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

| Repository | `runs-on` | Jobs |
|---|---|---|
| homelab-ops | `homelab-ops-runner` | GitOps PR preview (Argo CD) |
| helm-charts | `helm-charts-runner` | SonarQube scan, chart releases (GitHub-hosted runners get HTTP 403 from the chart site) |
| tech-bytes-playground | `tech-bytes-playground-runner` | SonarQube scan |
| Portfolio | `portfolio-runner` | SonarQube scan |
| portfolio-next | `portfolio-next-runner` | SonarQube scan, Ghost RSS refresh |
| portfolio-v3 | `portfolio-v3-runner` | SonarQube scan, Ghost RSS refresh |
| railwatch | `railwatch-runner` | Station list refresh (needs the home network) |

Each runner requests 500m CPU and 1 GiB, with limits of 1.5 CPU and 2.5 GiB.
Every set scales from **0 to 3** runners, so a queued job waits a moment for a
pod to start. All sets register with the GitHub App in Secret `arc-github-app`
and run without a Kubernetes ServiceAccount token.

**Runner image.** All sets use `ghcr.io/harish2k01/ci-runner:latest`, built from
[`images/ci-runner/Dockerfile`](https://github.com/harish2k01/homelab-ops/blob/main/images/ci-runner/Dockerfile)
by `runner-image.yaml` monthly and whenever the Dockerfile changes. It has the
GitHub CLI, Helm, several Node and Python versions in the tool cache (so
`setup-node` and `setup-python` find them), semantic-release and Playwright
Chromium. Add a tool there rather than installing it in every workflow.

**Docker.** No set has a Docker daemon: `docker://` actions, service containers
and image builds must use `ubuntu-latest`.

## Caches

| | zot | Verdaccio |
|---|---|---|
| Caches | Docker Hub (at the root) and `ghcr.io` (under `ghcr.io/`) | `registry.npmjs.org` |
| Address | `zot.zot.svc.cluster.local:5000` | `verdaccio.verdaccio.svc.cluster.local:4873` |
| Used by | Nothing at present | `NPM_CONFIG_REGISTRY` on every runner |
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

The portfolio and RailWatch repositories build and push their image, then call this repository's
reusable [`update-version.yaml`](https://github.com/harish2k01/homelab-ops/blob/main/.github/workflows/update-version.yaml)
workflow with the app name, tag and digest. It updates the app's `values.yaml`
(and `Chart.yaml` `appVersion` for local charts) and commits with the caller's
GitHub App, straight to `main` without a PR. Argo CD then rolls the new image out.

firefly-mcp is updated by a PR here instead, and Iris in its own repository, whose `deploy/`
folder Argo CD reads.

## Renovate

Renovate runs as CronJob `renovate/renovate` every 6 hours (Asia/Kolkata) and
opens dependency PRs on `harish2k01/helm-charts` and `harish2k01/homelab-ops`.
It mints a short-lived GitHub App token at start-up and does not mount a
Kubernetes API token. Its update rules are in `renovate.json` in each
repository. In homelab-ops it updates the versions in `argocd-apps/`, not the image tags in
`charts/`. A completed job with no PR is often deliberate (schedule,
minimum release age, ignored versions).

```sh
kubectl -n renovate get cronjob,jobs
kubectl -n renovate logs job/<latest-job> --tail=200
```

## Useful commands

```sh
# Scale sets and the runner pods running now
kubectl -n arc-systems get autoscalingrunnersets
kubectl -n arc-systems get pods -o wide

# Recent runs of a repository's workflows
gh run list -R harish2k01/<repo> --limit 10

# Rebuild the runner image now
gh workflow run runner-image.yaml -R harish2k01/homelab-ops

# Run Renovate now instead of waiting for the schedule
kubectl -n renovate create job --from=cronjob/renovate renovate-manual-$(date +%s)

# List what zot has cached (then open http://localhost:5000/v2/_catalog)
kubectl -n zot port-forward svc/zot 5000:5000
```
