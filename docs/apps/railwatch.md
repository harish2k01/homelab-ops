---
icon: lucide/train-front
---

# RailWatch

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

Its image is built in its own repository, whose release calls the [update-version workflow](../ci-and-runners.md#image-releases) to commit the new tag or digest here; Argo CD then rolls it out.
