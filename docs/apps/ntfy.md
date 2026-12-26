---
icon: lucide/bell-ring
---

# ntfy

Push notifications at `ntfy.k8s.harish2k01.xyz`, namespace `ntfy`. Anything
that can send an HTTP request can send a notification to a phone or browser.

```mermaid
flowchart LR
  S[Scripts and apps] -->|HTTP POST| N[ntfy:80]
  N --> P[Phone and browser]
  N -->|wake-up without the message| U[ntfy.sh] --> A[Apple push] --> P
  N --> D[(PVC ntfy<br/>users and message cache)]
```

- **Private:** anonymous users can neither read nor publish
  (`NTFY_AUTH_DEFAULT_ACCESS: deny-all`).
- **Admin login:** user `admin`, defined in the sealed Secret `ntfy-secret`.
  `auth-users` holds the password hash that ntfy reads, and `admin-password`
  the password itself. ntfy applies the Secret at every start, so change the
  password by sealing both keys again.
- **iPhone:** instant delivery goes through `ntfy.sh` to Apple. Only a hash of
  the topic address and a message ID leave the network. The phone fetches the text
  from this server, so it must be on the LAN or Tailscale.
- Messages are kept for 12 hours for devices that were offline.

## Useful commands

```sh
kubectl -n ntfy logs deploy/ntfy --tail=100
kubectl -n ntfy exec deploy/ntfy -- ntfy user list
# Create a token for a script or app
kubectl -n ntfy exec deploy/ntfy -- ntfy token add --label=scripts admin
# Send a test message
curl -H "Authorization: Bearer <token>" -d "Hello" https://ntfy.k8s.harish2k01.xyz/homelab
```

Configuration: [`charts/ntfy`](https://github.com/harish2k01/homelab-ops/tree/main/charts/ntfy), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/ntfy.yaml).
