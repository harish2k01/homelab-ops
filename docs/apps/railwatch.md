---
icon: lucide/train-front
---

# RailWatch

[RailWatch](https://github.com/harish2k01/railwatch), a train travel planner for
Indian Railways, at `railwatch.k8s.harish2k01.xyz`. It is made for one person
and has no login. Local chart
[`charts/railwatch`](https://github.com/harish2k01/homelab-ops/tree/main/charts/railwatch)
(its README has the full detail), namespace `railwatch`.

```mermaid
flowchart LR
  B[Browser] --> GI[traefik-gateway] --> F[railwatch-frontend<br/>pages and /api gateway]
  F --> BE[railwatch-backend:3001<br/>API and scheduler]
  BE --> DB[(railwatch-postgres:5432)]
  BE --> P[Rail data providers]
  J[railwatch-migrate Job<br/>sync wave -1] --> DB
```

| Resource | Purpose |
|---|---|
| `railwatch-frontend` | Next.js pages and the same-origin `/api/*` gateway; holds no credentials |
| `railwatch-backend` (port 3001) | Fastify API and the once-a-minute scheduler. An advisory lock keeps one scheduler active across replicas |
| `railwatch-postgres` | PostgreSQL StatefulSet on the 1 GiB claim `railwatch-postgres-data` |
| `railwatch-migrate` Job | Argo CD sync hook running `prisma migrate deploy` |
| ServiceMonitor and alert rules | Prometheus reads the scheduler and reminder queue from the backend |
| NetworkPolicies | Default deny; gateway → frontend → backend → PostgreSQL, Databasement → PostgreSQL, plus outbound provider ports |

Sync waves order a rollout: credentials (`-3`), PostgreSQL (`-2`), migrations (`-1`), then the app.
One image serves both roles, chosen by `RAILWATCH_SERVICE`. Credentials come from
the SealedSecret `railwatch-secrets` in the chart (`POSTGRES_*`, `DATABASE_URL`,
`APP_ENCRYPTION_KEY`, `CRON_SECRET`, `RATE_LIMIT_SALT`).

**Backups:** [Databasement](../backups.md#the-backup-login) dumps the database
nightly, with a read-only login created by the `railwatch-backup-user` Job after each sync.

Its image is built in its own repository, whose release calls the [update-version workflow](../ci-and-runners.md#image-releases) to commit the new tag or digest here; Argo CD then rolls it out.

## Useful commands

```sh
kubectl -n railwatch logs deploy/railwatch-backend --tail=100
kubectl -n railwatch get jobs --sort-by=.metadata.creationTimestamp
kubectl -n railwatch exec -it railwatch-postgres-0 -- sh -c 'psql -U "$POSTGRES_USER" "$POSTGRES_DB"'
```
