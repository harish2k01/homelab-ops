---
icon: lucide/folder-search
---

# FileBrowser Quantum

Web access to the NAS at `files.k8s.harish2k01.xyz`, namespace
`filebrowser-quantum`, with search, previews and downloads.

```mermaid
flowchart LR
  B[Browser] --> GI[traefik-gateway] --> F[filebrowser-quantum:8080]
  F -->|read-only| W[(NFS Warehouse<br/>/srv/warehouse)]
  F -->|read-only| V[(NFS Vault<br/>/srv/vault)]
  F --> D[(PVC filebrowser-quantum<br/>users and shares)]
```

- **Admin login:** user `admin`, password in `filebrowser-quantum-secret`
  (key `admin-password`). It is applied again at every start, so change it by
  sealing a new value, not in the UI.
- **Read-only:** both shares are blocked from changes in the app config and at the
  mount. To allow uploads, change `readOnly` for the source, the volume and the
  volume mount in the values.
- **Search:** `ImmichMetaData` can be browsed but is not indexed. The index and
  previews are on temporary storage and are rebuilt after a restart.

!!! warning
    Warehouse holds personal documents. Do not add an external route without
    Cloudflare Access in front of it.

## Useful commands

```sh
kubectl -n filebrowser-quantum logs deploy/filebrowser-quantum --tail=100
MSYS_NO_PATHCONV=1 kubectl -n filebrowser-quantum exec deploy/filebrowser-quantum -- ls /srv/warehouse /srv/vault
```

Configuration: [`charts/filebrowser-quantum`](https://github.com/harish2k01/homelab-ops/tree/main/charts/filebrowser-quantum), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/filebrowser-quantum.yaml).
