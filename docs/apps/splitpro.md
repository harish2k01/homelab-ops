---
icon: lucide/split
---

# SplitPro

| | |
|---|---|
| Namespace | `splitpro` |
| Public | `splitpro.harish2k01.xyz` |
| Internal | `splitpro.k8s.harish2k01.xyz`, for the REST API only |

```mermaid
flowchart LR
  P[Phones] --> CF[Cloudflare Tunnel] --> GW[traefik-external-gateway] --> N[proxy:8080<br/>rate limits]
  subgraph pod[splitpro pod]
    N --> A[splitpro on 127.0.0.1:3000]
  end
  A --> D[(splitpro-postgres<br/>expenses)]
  A --> R[(PVC splitpro-data<br/>receipts)]
  A --> M[smtp.mail.me.com:587]
```

[SplitPro](https://github.com/oss-apps/split-pro) splits household costs between
flatmates. It is a web app that installs to a phone's home screen.

- Chart: local, [`charts/splitpro`](https://github.com/harish2k01/homelab-ops/tree/main/charts/splitpro).
- The mail password and the signing key are in SealedSecret `splitpro-secret`.
  `scripts/seal-splitpro.ps1` seals them again; restart the pod afterwards to use them.

## Signing in

There are no passwords. SplitPro emails a link and a 5-character code; either one
signs you in, only on the public address.

- **Invited people only.** An address can sign in only after a member has added it
  in the app (Add expense or a group, then the email address). Everyone else is
  refused, and no email is sent. Any member can add someone.
- **Add addresses in lower case.** SplitPro saves an invited address as typed but signs
  in with the lower-case form, so a capital letter (phone keyboards add one) locks that
  person out.
- **Codes last 15 minutes.** A `pg_cron` job in the database, `expire-sign-in-codes`,
  removes older ones. SplitPro itself would accept them for 24 hours.
- **Guesses are limited.** SplitPro has no limit of its own, so a small nginx proxy in
  the pod allows 10 code attempts at once, then 2 a minute, and 10 sign-in emails
  at once, then 1 a minute. The limits are shared by everyone: if someone abuses the
  sign-in page, new sign-ins get error 429 until it stops. People already signed
  in are not affected.
- The app listens only on loopback inside the pod, so the proxy can't be bypassed.

### The first member

On a new database nobody is invited yet, so add yourself once the pod is ready:

```sh
kubectl -n splitpro exec -it splitpro-postgres-1 -c postgres -- psql -U postgres splitpro \
  -c "INSERT INTO \"User\" (name, email, currency, \"defaultCurrency\") VALUES ('<name>', '<email>', 'INR', 'INR')"
```

Use lower case for the email address.

## Currency

SplitPro has no server setting for a default currency: new members start with USD.
The app remembers the last currency each person picked, so choosing INR on the first
expense is enough. Groups have their own default currency too.

## Database

`splitpro-postgres` is a CloudNativePG cluster with one instance. It uses SplitPro's
own PostgreSQL image, because the app needs `pg_cron` to start and no CloudNativePG
image includes it. The postgres user in that image is `999`, set with `postgresUID`.

- `pg_cron` creates recurring expenses at midnight, `Asia/Kolkata`, and clears old
  exchange rates. Days missed while the database is down are not filled in.
- `initdb` SQL in the chart sets up the extension, its permissions and
  `expire-sign-in-codes` only when the cluster is created. A cluster restored from a
  dump needs them again.
- The cluster and the receipts volume have `Prune=false,Delete=false`, so
  deleting the Application leaves them in place. Delete them by hand.

There are no scheduled backups. The commands below copy the database and receipts
to the current folder; keep them private, because they hold names, emails and expenses.

## REST API

Create a key under Account → API keys; it is shown once. Send it as
`Authorization: Bearer spro_…` to `/api/v1/…`. The reference is at `/api/docs`.
A key can do what its owner can, except manage keys or delete the account.

## Useful commands

```sh
kubectl -n splitpro logs deploy/splitpro -c splitpro --tail=100
kubectl -n splitpro logs deploy/splitpro -c proxy --tail=50     # "limiting requests" means the limit was hit
kubectl -n splitpro get cluster splitpro-postgres
# Scheduled jobs, including the code expiry
kubectl -n splitpro exec splitpro-postgres-1 -c postgres -- psql -U postgres splitpro -c 'SELECT jobname, schedule, active FROM cron.job'
# Back up the database and receipts to local files
kubectl -n splitpro exec splitpro-postgres-1 -c postgres -- pg_dump -U postgres -Fc splitpro -f /var/lib/postgresql/data/splitpro.dump
kubectl -n splitpro cp -c postgres splitpro-postgres-1:/var/lib/postgresql/data/splitpro.dump splitpro.dump
kubectl -n splitpro exec splitpro-postgres-1 -c postgres -- rm /var/lib/postgresql/data/splitpro.dump
kubectl -n splitpro cp -c splitpro "$(kubectl -n splitpro get pod -l app.kubernetes.io/name=splitpro -o jsonpath='{.items[0].metadata.name}')":/data/uploads splitpro-uploads
```

Configuration: [`charts/splitpro`](https://github.com/harish2k01/homelab-ops/tree/main/charts/splitpro), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/splitpro.yaml).
