---
icon: lucide/smartphone
---

# Iris

[Iris](https://github.com/harish2k01/iris) is an always-on Android display
that shows the homelab's state at a glance. The Application deploys `deploy/iris/`
from the **iris** repository into namespace `iris`, plus the backend's
SealedSecrets from [`charts/iris`](https://github.com/harish2k01/homelab-ops/tree/main/charts/iris)
in this one.

```mermaid
flowchart LR
  Prom[Prometheus] --> B[iris-backend:8080]
  K8s[Kubernetes API] --> B
  Argo[Argo CD Applications] --> B
  Kuma[Uptime Kuma] --> B
  WH[Webhooks: Kuma, Robusta, *arr] --> B
  B --> H[(PVC iris-history)]
  B -->|Server-Sent Events| Phone[Android phone]
  Phone -->|actions: restart, sync| B
```

| Resource | Purpose |
|---|---|
| `iris-backend` (port 8080) | Collects state and streams it to connected phones over Server-Sent Events |
| `iris-rack` (port 8081) | Read-only machine data for the [portfolio's live rack](portfolio.md). It needs no token and holds no addresses or app names |
| `iris-history` | 128 MiB Longhorn claim with webhook and incident history |
| Secret `iris-auth` | `API_TOKEN` for phones and `HOOK_TOKEN` for webhooks |
| Secret `iris-integrations` | `INTEGRATIONS_JSON`, the backend's integration settings |
| Route | `iris.k8s.harish2k01.xyz` |
| ClusterRole `iris-readonly` | Reads nodes, pods and their logs, workloads, jobs, events, routes, Longhorn volumes and Argo CD Applications. It cannot read Secrets |
| ClusterRole `iris-actions` | With `ACTIONS_ENABLED=true`, may restart workloads, delete pods and sync or refresh Argo CD Applications when a connected phone asks |

The backend samples Prometheus every 15 s, watches Kubernetes and Argo CD, reads
Uptime Kuma, and accepts webhooks. Uptime Kuma, Robusta and the \*arr apps have
to be pointed at its webhook by hand. Robusta sends its `authorization` header
from the SealedSecret `iris-notifications` in `charts/robusta`.

## Useful commands

```sh
kubectl -n iris logs deploy/iris-backend --tail=100
kubectl -n iris get pods,pvc,httproute
```
