---
icon: lucide/smartphone
---

# Olympus

[Olympus](https://github.com/harish2k01/olympus) is an always-on Android display
that shows the homelab's state at a glance. The Application deploys `deploy/`
from the **olympus** repository (not this one) into namespace `olympus`.

| Resource | Purpose |
|---|---|
| `olympus-backend` (port 8080) | Collects state and streams it to paired phones over Server-Sent Events |
| `olympus-history` | 1 GiB Longhorn claim with webhook and incident history |
| Route | `olympus.k8s.harish2k01.xyz` |
| ClusterRole `olympus-readonly` | Reads nodes, workloads, events and Argo CD Applications. Secrets only as metadata |
| ClusterRole `olympus-actions` | With `ACTIONS_ENABLED=true`, may restart workloads, delete pods and sync or refresh Argo CD Applications when a paired phone asks |

The backend samples Prometheus every 15 s, watches Kubernetes and Argo CD, reads
Uptime Kuma, and accepts webhooks. Uptime Kuma, Robusta and the \*arr apps have
to be pointed at its webhook by hand.

The phone showing **Unknown** means the backend could not confirm a source, not
that all is well. The backend log names the failing collector:
`kubectl -n olympus logs deploy/olympus-backend --tail=100`.
