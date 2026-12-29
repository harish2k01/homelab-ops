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

```mermaid
flowchart LR
  A[MCP client: Claude, ChatGPT] -->|OAuth| CF[Cloudflare Tunnel] --> GW[traefik-external-gateway] --> M[firefly-mcp:80]
  M -->|Firefly API, port 8080| F[firefly-iii]
  M --> S[(PVC /data<br/>SQLite: OAuth, imports, audit log)]
```

An [MCP server](https://github.com/harish2k01/firefly-mcp) that lets an AI
client work with Firefly: statement import without duplicates, bookkeeping,
reports and an audit log. It talks only to
`http://firefly-iii.firefly-iii.svc.cluster.local`.

- Chart: local, [`charts/firefly-mcp`](https://github.com/harish2k01/homelab-ops/tree/main/charts/firefly-mcp).
  Image `ghcr.io/harish2k01/firefly-mcp`, pulled with Secret `ghcr-pull`. A new
  version is deployed by a PR that changes the tag here.
- Scopes `read,write,destructive`; locale `en-IN`. OAuth and the Firefly token
  come from Secret `firefly-mcp-secrets`.
- Both Secrets are sealed in `charts/firefly-mcp/secrets/`, a second source of the
  Application. [`scripts/seal-firefly-mcp.ps1`](../secrets.md#scripts-for-existing-secrets)
  seals them again after a new Firefly token or sign-in password (`-TokenOnly` for just the token); restart the pod
  afterwards to use them.
- State (a SQLite file: OAuth clients, import batches, audit log) is on a 1 GiB
  Longhorn claim at `/data`. The chart keeps that claim even if the Application
  is deleted.
- Runs as non-root with a read-only root filesystem. A NetworkPolicy lets in
  only Traefik and lets it reach only Firefly on 8080.
- **Public access:** AI clients call `/mcp`, `/token`, `/register`, `/revoke` and
  `/.well-known/*` directly, and `/mcp` needs an OAuth token. Everything else, including the
  sign-in page, is behind [Cloudflare Access](../networking.md#cloudflare-access).

## Useful commands

```sh
kubectl -n firefly-iii logs deploy/firefly-mcp --tail=100
kubectl -n firefly-iii get deploy firefly-mcp -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
kubectl -n firefly-iii port-forward svc/firefly-mcp 8080:80
```
