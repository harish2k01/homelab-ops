---
icon: lucide/smartphone
---

# Iris

[Iris](https://github.com/harish2k01/iris) (formerly Olympus) is an always-on Android display
that shows the homelab's state at a glance. The Application deploys `deploy/`
from the **iris** repository into namespace `olympus`, plus the backend's
SealedSecrets from [`charts/olympus`](https://github.com/harish2k01/homelab-ops/tree/main/charts/olympus)
in this one.

```mermaid
flowchart LR
  Prom[Prometheus] --> B[olympus-backend:8080]
  K8s[Kubernetes API] --> B
  Argo[Argo CD Applications] --> B
  Kuma[Uptime Kuma] --> B
  WH[Webhooks: Kuma, Robusta, *arr] --> B
  B --> H[(PVC olympus-history)]
  B -->|Server-Sent Events| Phone[Android phone]
  Phone -->|actions: restart, sync| B
```

| Resource | Purpose |
|---|---|
| `olympus-backend` (port 8080) | Collects state and streams it to connected phones over Server-Sent Events |
| `olympus-rack` (port 8081) | Read-only machine data for the [portfolio's live rack](portfolio.md). It needs no token and holds no addresses or app names |
| `olympus-history` | 128 MiB Longhorn claim with webhook and incident history |
| Secret `olympus-auth` | `API_TOKEN` for phones and `HOOK_TOKEN` for webhooks |
| Secret `olympus-integrations` | `INTEGRATIONS_JSON`, the backend's integration settings |
| Route | `olympus.k8s.harish2k01.xyz` |
| ClusterRole `olympus-readonly` | Reads nodes, pods and their logs, workloads, jobs, events, routes, Longhorn volumes and Argo CD Applications. It cannot read Secrets |
| ClusterRole `olympus-actions` | With `ACTIONS_ENABLED=true`, may restart workloads, delete pods and sync or refresh Argo CD Applications when a connected phone asks |

The backend samples Prometheus every 15 s, watches Kubernetes and Argo CD, reads
Uptime Kuma, and accepts webhooks. Uptime Kuma, Robusta and the \*arr apps have
to be pointed at its webhook by hand. Robusta sends its `authorization` header
from the SealedSecret `olympus-notifications` in `charts/robusta`.

## Useful commands

```sh
kubectl -n olympus logs deploy/olympus-backend --tail=100
kubectl -n olympus get pods,pvc,httproute
```
