# Own projects: RailWatch, Olympus and the portfolio

These apps are built in their own repositories. Their image releases call the
[update-version workflow](../ci-and-runners.md#image-releases), which commits the
new tag or digest here, and Argo CD rolls it out.

## RailWatch

[RailWatch](https://github.com/harish2k01/railwatch), a commute planner for
Indian Railways, at `railwatch.k8s.harish2k01.xyz`. Local chart
[`charts/railwatch`](https://github.com/harish2k01/homelab-ops/tree/main/charts/railwatch)
(its README has the full detail), namespace `railwatch`.

| Resource | Purpose |
|---|---|
| `railwatch-frontend` | Next.js pages and the same-origin `/api/*` gateway; holds no credentials |
| `railwatch-backend` (port 3001) | Fastify API and the once-a-minute scheduler. An advisory lock keeps one scheduler active across replicas |
| `railwatch-postgres` | PostgreSQL StatefulSet on the 2 GiB claim `railwatch-postgres-data` |
| `railwatch-migrate` Job | Argo CD sync hook running `prisma migrate deploy` |
| NetworkPolicies | Default deny; gateway → frontend → backend → PostgreSQL, plus outbound provider ports |

Sync waves order a rollout: PostgreSQL (`-2`), migrations (`-1`), then the app.
One image serves both roles, chosen by `RAILWATCH_SERVICE`. Credentials come from
a Secret created outside the chart (`POSTGRES_*`, `DATABASE_URL`,
`APP_ENCRYPTION_KEY`, `CRON_SECRET`, `RATE_LIMIT_SALT`).

**No backups:** the nightly `pg_dump` CronJob is off (`backup.enabled: false`)
until a backup target exists.

```sh
kubectl -n railwatch get pods,jobs
kubectl -n railwatch logs deploy/railwatch-backend --tail=100
```

A failed `railwatch-migrate` Job blocks the sync before the app updates: read its
logs first. Stale train data with a healthy backend points at the scheduler or
the upstream data provider.

## Olympus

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

## Portfolio

Both sites run in namespace `portfolio` from local charts in this repository,
without volumes or databases.

| Application | Hostnames | Notes |
|---|---|---|
| `portfolio-next` | `harish2k01.xyz`, `www.harish2k01.xyz`, `portfolio.k8s.harish2k01.xyz` | Current site, 2 replicas, image pinned by digest |
| `portfolio-prod` | `v1.harish2k01.xyz`, `portfolio-v1.k8s.harish2k01.xyz` | Previous version, kept online |

For `portfolio-next`, the digest overrides the tag. Changing only the tag while
an old digest is set does not change the image.

```sh
kubectl -n portfolio get deploy -o wide
kubectl -n portfolio get httproute
kubectl -n portfolio port-forward svc/portfolio-next 8080:80
```

The right image with old content points at the build or at browser or
Cloudflare caching, not the cluster. To roll back, put a known-good digest in
`values.yaml`; a manual edit is reverted by self-heal.
