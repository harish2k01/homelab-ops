---
icon: lucide/bookmark
---

# Karakeep

Bookmarks, notes and saved pages at `karakeep.k8s.harish2k01.xyz`, namespace
`karakeep`. It uses the official Karakeep chart.

```mermaid
flowchart LR
  C[Browser, extension and phone app] --> GI[traefik-gateway] --> K[karakeep:3000]
  K --> D[(PVC data-karakeep-0<br/>SQLite and saved assets)]
  K --> M[karakeep-meilisearch:7700<br/>search index]
  K --> B[karakeep-chrome:9222<br/>page previews]
```

- **Accounts:** sign-ups are off (`DISABLE_SIGNUPS`). To add an account, set it to
  `"false"` in the values, sign up, then set it back to `"true"`.
- **Keys:** `NEXTAUTH_SECRET` (Secret `karakeep`) signs logins, and
  `MEILI_MASTER_KEY` (Secret `karakeep-meilesearch`, spelled as the chart
  expects) protects search. The chart's own generated Secrets are off, because
  they change on every render.
- **Search index:** it can be rebuilt from the admin page. The data claim cannot.
- **Chrome image:** pinned to a version. The chart's default tag, `release`,
  moves on its own.
- **Data claim size:** it is set in a StatefulSet template, so grow the existing
  claim instead of changing the values. See
  [Storage](../storage.md#changing-storage-safely).

## Useful commands

```sh
kubectl -n karakeep get pods,pvc
kubectl -n karakeep logs karakeep-0 --tail=100
MSYS_NO_PATHCONV=1 kubectl -n karakeep exec karakeep-0 -- df -h /data
```

Configuration: [`charts/karakeep`](https://github.com/harish2k01/homelab-ops/tree/main/charts/karakeep), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/karakeep.yaml).
