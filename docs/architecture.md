---
icon: lucide/blocks
---

# Architecture

Kubernetes runs the applications, Argo CD keeps them in step with this
repository, Longhorn stores application volumes, and a separate NAS serves
shared files over NFS. Networking, secrets, databases and monitoring are
independent pieces. Knowing where one stops and the next starts makes a failure
much easier to place: a broken route needs a different fix from a missing NFS
export.

## Machines

| Machine | Address | Role | CPU | RAM | Storage |
|---|---|---|---|---|---|
| `zeus` | `10.10.10.220` | Control plane (only one, runs etcd); not a Longhorn storage node | Intel i5-6500T, 4 cores / 4 threads | 8 GB | 250 GB NVMe SSD |
| `hermes` | `10.10.10.221` | Worker, Longhorn storage | AMD Ryzen 5 2500U, 4 cores / 8 threads | 16 GB | 128 GB SATA SSD |
| `apollo` | `10.10.10.222` | Worker, Longhorn storage | VM on the Proxmox host: 8 vCPUs | 12 GB | 256 GB virtual disk |
| `athena` | `10.10.10.223` | Worker, Longhorn storage | Intel i5-6500T, 4 cores / 4 threads | 16 GB | 240 GB SATA SSD |
| Proxmox host | `10.10.10.100` | Runs the `apollo` VM, the TrueNAS VM and Jellyfin (LXC) | AMD Ryzen 5 5600G, 6 cores / 12 threads | 24 GB | 1 TB local storage |
| NAS (TrueNAS) | `10.10.10.104` | NFS exports: media library, files and photos, database backups | | | |
| Raspberry Pi 3 | `10.10.10.106` | Backup AdGuard Home DNS | 4 cores (ARM Cortex-A53) | 1 GB | 32 GB microSD |

All nodes run Talos Linux with flannel and kube-proxy. The Talos machine
configuration lives in the separate `olympus-talos-k8s-cluster` repository, not
here. The kubectl context is `admin@olympus`.

MetalLB hands out two LAN addresses, which are not node addresses:
`10.10.10.251` (AdGuard DNS) and `10.10.10.252` (Traefik, shared with
Syncthing's sync ports).

## How a request reaches an application

There are two ways in, and each lands on a different Traefik gateway. Both
gateways run in the same Traefik pods.

```mermaid
flowchart TD
    LAN[LAN client] --> DNS[AdGuard DNS 10.10.10.251]
    DNS -->|"*.k8s.harish2k01.xyz → .252"| GWI[traefik-gateway<br/>internal, 10.10.10.252]
    Internet[Public client] --> CF[Cloudflare edge and Access]
    CF --> T[cloudflared connectors]
    T -->|"harish2k01.xyz, *.harish2k01.xyz,<br/>harish2k01.in, *.harish2k01.in"| GWE[traefik-external-gateway<br/>ClusterIP Service traefik-external]
    GWI --> R[HTTPRoute]
    GWE --> R
    R --> S[Service]
    S --> P[Ready pod]
```

- **Internal** names are `*.k8s.harish2k01.xyz`. They resolve to `.252` on the
  LAN and are not meant to be public.
- **Public** names (`*.harish2k01.xyz`, `harish2k01.in`) go through the
  Cloudflare Tunnel straight to the `traefik-external` Service inside the
  cluster. Only apps that declare an external route are reachable this way.

Details and checks are in [Networking](networking.md).

## How configuration becomes a workload

```mermaid
flowchart TD
    Root["bootstrap/argocd-apps.yaml<br/>(root Application, applied once)"] -->|syncs every file| Apps[argocd-apps/*.yaml]
    Apps --> Argo[Argo CD]
    Charts[Helm charts: upstream, OCI,<br/>charts.harish2k01.in or local] --> Argo
    Values["charts/&lt;app&gt;/ values and extra manifests"] --> Argo
    Argo --> K[Kubernetes API]
    K --> W[Deployments, StatefulSets, Services, routes]
    K --> CR[Custom resources]
    CR --> OP[CloudNativePG, cert-manager, Sealed Secrets, Prometheus Operator]
```

Merging to `main` is the deploy. The root Application adds, updates and deletes
Applications as files in `argocd-apps/` change, and each Application syncs its
own chart and values with prune and self-heal. GitHub Actions only previews the
change; it never writes to the cluster. See [Delivery](delivery.md).

## Where data lives

```mermaid
flowchart LR
    App[App pod] -->|config / database PVC| LH[Longhorn volume]
    LH --> Rep[2 replicas on hermes, apollo, athena]
    Media[Media apps] -->|media-vault-pvc /vault| NFS[NAS 10.10.10.104]
    Immich -->|library claims| NFS
    Syncthing -->|Warehouse claim| NFS
    Immich --> DB[CloudNativePG]
    DB --> LH
```

Replication is not backup. Longhorn has no backup target, so volumes are not backed
up. Databases are: [Databasement](apps/databasement.md) dumps them to the NAS every
night.
Read [Storage](storage.md) before deleting a claim, and
[Backups and recovery](backups.md) before planning a restore.

## How the platform is observed

Prometheus scrapes metrics; Alloy ships pod logs and Vector ships Talos node
logs to Loki; Grafana reads both. Alertmanager and Robusta post to Discord.
Metrics can work while logs fail, so check each pipeline on its own. See
[Observability](observability.md).

## Useful commands

```sh
# Nodes, Talos and Kubernetes versions
kubectl get nodes -o wide

# Every Application and its sync and health
kubectl -n argocd get applications

# Pods that are not Running or Completed, cluster-wide
kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded

# Talos services on one node
talosctl -n 10.10.10.220 services
```
