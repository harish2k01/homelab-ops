---
icon: lucide/life-buoy
---

# Troubleshooting

Find the smallest boundary that fails. Save the first useful error and its time
before retrying: restarting a pod throws away the previous container's logs
while the broken route, volume or credential stays broken.

## Where to start

| What you see | The question to answer | Go to |
|---|---|---|
| One URL fails | Does the request reach the right gateway and a ready backend? | [Networking](networking.md#trace-a-request) |
| Many URLs fail at once | Is DNS, the tunnel, Traefik or shared storage down? | [Networking](networking.md), [Storage](storage.md) |
| Pod Pending or ContainerCreating | Scheduling, image pull, claim binding or mount? | [Storage](storage.md#when-a-pod-cannot-mount-its-volume) |
| Pod Running but not Ready | Which probe fails, and is what it depends on up? | The app's page |
| App lost its data after a restart | Was the right claim mounted at the path the app writes to? | [Storage](storage.md) |
| Pods healthy, database errors | Is the `-rw` endpoint ready, and do the app's Secret and database match? | [Storage](storage.md#when-postgresql-is-unhealthy) |
| Synced in Argo CD but the app misbehaves | Is the problem in UI settings, data, an outside API or routing? | The app's page |
| PR preview stuck or failing | Is a runner available, and can the preview reach Argo CD? | [CI](ci-and-runners.md), [Delivery](delivery.md#when-a-preview-fails) |
| Metrics fine, logs missing | Is Alloy collecting, and is Loki accepting writes? | [Observability](observability.md#when-logs-stop-arriving) |
| Secret not found or credential rejected | Does the SealedSecret decrypt, and is the value still valid? | [Secrets](secrets.md#when-a-secret-is-missing) |

## First look at any app

```sh
kubectl config current-context                      # expect admin@olympus
kubectl -n <ns> get pods,svc,pvc,httproute -o wide
kubectl -n <ns> get events --sort-by=.lastTimestamp
kubectl -n argocd get application <app>
kubectl -n <ns> logs deploy/<name> --tail=100       # add --previous after a crash
```

- **Pending:** read the scheduling or mount event.
- **CrashLoopBackOff:** read the current *and* previous logs of the failing
  container.
- **Running but no endpoints:** check readiness and the Service selector.
- **All of that looks fine:** port-forward the Service. If it works directly, the
  problem is routing, not the app.

## Things to keep apart

- **Synced** means the cluster matches Git. **Healthy** means the workloads pass
  their checks. Neither means the app actually works: a database login, an
  indexer connection or a public request can still fail.
- Much app configuration lives in the app's own database or UI, not in Helm
  values: \*arr connections, Homepage tiles, Uptime Kuma monitors, Grafana Git
  Sync. Reinstalling the chart does not bring it back.
- A manual `kubectl edit` is reverted by Argo CD self-heal. Fix it in Git.
- If Argo CD stays OutOfSync after a successful sync, find which fields keep
  differing and who changes them before adding an `ignoreDifferences` rule. A
  broad ignore hides real changes later.

## Before any recovery action

Name the state you are protecting: a database, an app config volume, an NFS
dataset, the Sealed Secrets keys, or settings held outside the cluster. There
are no off-cluster backups today (see [Storage](storage.md)), so:

- do not delete a PVC to make a pod start;
- do not reinstall an app whose settings live on its volume;
- when an app suddenly shows its setup wizard, keep the original claim and look
  at it before entering anything;
- do not delete `wildcard-k8s-tls`, the Gateway API CRDs or the Sealed Secrets
  keys as a shortcut.
