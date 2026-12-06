---
icon: lucide/bot
---

# firefly-mcp

| | |
|---|---|
| Namespace | `firefly-iii` |
| Internal | `firefly-mcp.k8s.harish2k01.xyz` |
| Public | `firefly-mcp.harish2k01.xyz` |
| Talks to | [Firefly III](firefly-iii.md) only |

An [MCP server](https://github.com/harish2k01/firefly-mcp) that lets an AI
client work with Firefly: statement import without duplicates, bookkeeping,
reports and an audit log. It talks only to
`http://firefly-iii.firefly-iii.svc.cluster.local`.

- Chart: local, [`charts/firefly-mcp`](https://github.com/harish2k01/homelab-ops/tree/main/charts/firefly-mcp).
  Image `ghcr.io/harish2k01/firefly-mcp`, pulled with Secret `ghcr-pull`, updated
  by the firefly-mcp repository's release workflow.
- Scopes `read,write,destructive`; locale `en-IN`. OAuth and the Firefly token
  come from Secret `firefly-mcp-secrets`.
- State (a SQLite file: OAuth clients, import batches, audit log) is on a 1 GiB
  Longhorn claim at `/data`. The chart keeps that claim even if the Application
  is deleted.
- Runs as non-root with a read-only root filesystem. A NetworkPolicy lets in
  only Traefik and lets it reach only Firefly on 8080.
- It is public. Its own OAuth is what protects it.

```sh
kubectl -n firefly-iii get pods -l app.kubernetes.io/name=firefly-mcp
kubectl -n firefly-iii describe pod -l app.kubernetes.io/name=firefly-mcp | tail -20
kubectl -n firefly-iii logs deploy/firefly-mcp --tail=100
```

`ImagePullBackOff` means the tag in `values.yaml` was not published to GHCR,
or `ghcr-pull` no longer has access to the package. Connection errors to Firefly
point at the NetworkPolicy or Firefly itself.
