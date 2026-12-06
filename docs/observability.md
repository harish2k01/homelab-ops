---
icon: lucide/chart-line
---

# Observability

Metrics and logs travel through separate pipelines. Start from the signal that
is missing and follow it from where it is produced to where you look at it.

```mermaid
flowchart LR
    Exp[Exporters and app metrics] --> Disc[ServiceMonitor / PodMonitor / ScrapeConfig]
    Disc --> Prom[Prometheus]
    Prom --> Graf[Grafana]
    Prom --> AM[Alertmanager] --> Discord
    Pods[Pod logs] --> Alloy --> Loki
    Talos[Talos services and kernel] --> Vector --> Loki
    Loki --> Graf
    K8s[Kubernetes events and alerts] --> Robusta --> Discord
```

| UI | Address |
|---|---|
| Grafana | `grafana.k8s.harish2k01.xyz` |
| Prometheus | `prometheus.k8s.harish2k01.xyz` |
| Alertmanager | `alertmanager.k8s.harish2k01.xyz` |
| Uptime Kuma | `uptimekuma.k8s.harish2k01.xyz` |
| Scrutiny | `scrutiny.k8s.harish2k01.xyz` |
| Speedtest Tracker | `speedtest.k8s.harish2k01.xyz` |

## Metrics

The `kube-prometheus-stack` Application in `monitoring` runs Prometheus
Operator, Prometheus, Alertmanager, Grafana, kube-state-metrics and
node-exporter.

- Prometheus keeps **30 days, capped at 20 GiB**, on a 25 GiB Longhorn volume.
- Alertmanager keeps 120 hours of state on 1 GiB; Grafana keeps its own state on
  2 GiB.
- Prometheus only picks up ServiceMonitors, PodMonitors, ScrapeConfigs and
  PrometheusRules labelled **`release: kube-prometheus-stack`**. A missing label
  is the usual reason a new monitor is ignored.
- ScrapeConfigs in `charts/kube-prometheus-stack/` cover targets outside normal
  Service discovery: etcd on the control plane and the Raspberry Pi.
- Custom alert rules are in `homelab-rules.yaml` in the same folder.
- `kubectl top` and Headlamp's usage columns come from **metrics-server**, not
  Prometheus. It runs with `--kubelet-insecure-tls` because Talos kubelets serve
  self-signed certificates. Do not repeat flags the chart already sets in
  `args`: a duplicated flag makes it crash at start-up.

Exporters that need their own credentials:

| Exporter | Scrapes | Credentials |
|---|---|---|
| `pve-exporter` | Proxmox API at `10.10.10.100`, via `/pve?target=10.10.10.100` | Secret `pve-exporter`, key `pve.yaml` |
| `qbittorrent-exporter` | `qbittorrent.media.svc:8080`, API-key mode (qBittorrent 5.2+) | Secret `qbittorrent-exporter-auth-secret`, key `api-key` |

MetalLB's controller and speakers are scraped through PodMonitors.

### When a panel says "No data"

```sh
kubectl -n monitoring get prometheus,alertmanager,pods
kubectl get servicemonitor,podmonitor,scrapeconfig -A | grep <name>
kubectl get --raw /api/v1/namespaces/monitoring/services/prometheus-operated:9090/proxy/api/v1/targets | grep -o '"health":"[a-z]*"' | sort | uniq -c
```

Find out whether the target is **absent** (selector or label problem), **down**
(endpoint, port, auth or network) or **up but the query is wrong** (labels,
data source, time range). Prometheus' Targets page shows the scrape error. For
an exporter, open its metrics directly with a port-forward: only process
metrics and no app series means the exporter cannot reach what it measures.

### When an alert fires but no message arrives

Alertmanager posts to Discord through the `AlertmanagerConfig` in
`alertmanager-discord-config.yaml` (webhook in a SealedSecret). Check that the
rule is firing, that Alertmanager received it, and whether a silence,
inhibition or grouping is holding it back.

```sh
kubectl -n monitoring get prometheusrule
kubectl -n monitoring logs sts/alertmanager-kube-prometheus-stack-alertmanager --tail=100
```

Robusta is a separate path to Discord (sink `homelab_discord`), for Kubernetes
events and enriched alerts. Its KRR resource recommendations look at 14 days of
history; an empty recommendation usually means not enough history yet, not
spare capacity.

## Logs

**Alloy** runs on every node and tails only the pods on its own node (it filters
discovery by `spec.nodeName`), so each pod is collected once. It skips its own
logs, adds namespace, app, container and pod labels, and pushes to
`http://loki.monitoring.svc.cluster.local:3100/loki/api/v1/push`.

**Vector** collects what Talos itself logs: machined, kubelet, etcd, containerd
and the kernel. These never appear as pod logs. Each node's Talos config sends
service logs to `tcp://127.0.0.1:6050` and kernel logs to `127.0.0.1:6051`, where
the Vector DaemonSet (host network, every node) listens. Those Talos settings
live in the `olympus-talos-k8s-cluster` repository.

**Loki** is a single-binary StatefulSet (`loki-0`) with filesystem storage,
replication factor 1, **30-day retention** and a 10 GiB Longhorn volume. Its own
authentication is off, so only cluster-internal clients reach it.

```logql
{namespace="immich", app="immich-server"}
{job="talos", node="zeus", service="etcd"}
{job="talos", service="kernel"} |= "error"
```

### When logs stop arriving

```sh
kubectl get --raw /api/v1/namespaces/monitoring/services/loki:3100/proxy/ready
kubectl -n monitoring logs loki-0 --tail=100
kubectl -n monitoring get pods -o wide | grep -E 'alloy|vector'
kubectl -n monitoring logs <alloy-pod-on-that-node> --tail=100
```

- Loki not `ready`, or disk-full or read-only errors: the problem is Loki's
  volume. Do not delete the claim to get the pod going; that deletes the logs.
- Loki ready but Alloy shows push errors (429/5xx): Loki is rejecting writes.
- Pod logs missing from one node only: look at that node's Alloy pod.
- Talos logs missing from one node: the Vector pod is not running there, or that
  node's Talos logging destination is wrong
  (`talosctl -n <ip> get kmsglogconfigs`).

## Dashboards

Two sources feed Grafana:

1. kube-prometheus-stack's built-in dashboards, loaded by Grafana's sidecar
   from ConfigMaps labelled `grafana_dashboard: "1"`. They are read-only in the
   UI.
2. **Grafana Git Sync** from the separate
   [grafana-dashboards repository](https://github.com/harish2k01/grafana-dashboards),
   which holds the homelab's own dashboards (for example
   `Infra/ssd-health.json`). The Git Sync connection is set in Grafana's UI, not
   in Helm values, so reinstalling Grafana does not restore it.

Edit a dashboard in its source repository, not by saving in the UI.

## Disk health

The local `smartctl-exporter` chart runs a privileged DaemonSet on **every
node**. At start-up each pod checks `/proc/cpuinfo` for the hypervisor flag. VMs
(`apollo`) log `Virtual machine detected` and skip collection, because a virtual
disk has no real SMART data. Check the Proxmox host's SSD on the host itself.

On physical nodes the exporter:

- scans `/dev/disk/by-id` every 5 minutes for ATA and NVMe disks (no partitions,
  no Longhorn iSCSI volumes, no USB bridges without IDs);
- caches a full `smartctl -x --json` report per disk every 5 minutes;
- runs a **short SMART self-test once a week**;
- serves metrics on port 9633 and, from the `extended` Python sidecar, extra
  metrics and per-disk JSON reports on 9634.

Prometheus scrapes every 60 s. The alert rules in
`charts/smartctl-exporter/files/prometheus-rule.yaml` cover missing exporters,
failed or stale reads, and disk health, including temperature above 60 °C for 15
minutes.

```sh
kubectl -n monitoring get pods -o wide | grep smartctl
kubectl -n monitoring logs <pod> -c exporter --tail=50
kubectl get --raw /api/v1/namespaces/monitoring/pods/<pod>:9634/proxy/reports/sda.json
```

A 404 for a report means the pod or device name is wrong, not that the disk is
healthy. A disk that stops reporting is missing data, not a healthy reading.
`python -B charts/smartctl-exporter/tests/test_extended.py` runs the sidecar's
parser tests.

**Scrutiny** is a separate web UI with its own history (Scrutiny state on
`scrutiny-scrutiny`, InfluxDB on `scrutiny-influxdb`). Its own notifications are
not configured; alerting goes through Prometheus.

## Uptime and speed checks

**Uptime Kuma** runs monitors and notifications configured in its UI. They are
stored in its MariaDB (`uptime-kuma-db`, volume `data-uptime-kuma-db-0`) and its
app volume `uptime-kuma`. It checks from inside the cluster, which can differ
from a LAN browser. If everything goes red at once, suspect DNS, the gateway or
the tunnel before the targets. Prometheus scrapes Kuma through a ScrapeConfig.

**Speedtest Tracker** runs an Ookla test every 3 hours (its own scheduler, not a
CronJob, times in Asia/Kolkata) and stores results in SQLite on its `/config`
volume. Results measure the cluster's uplink, not your Wi-Fi.

Configuration: [kube-prometheus-stack](https://github.com/harish2k01/homelab-ops/tree/main/charts/kube-prometheus-stack),
[Alloy](https://github.com/harish2k01/homelab-ops/blob/main/charts/alloy/values.yaml),
[Loki](https://github.com/harish2k01/homelab-ops/blob/main/charts/loki/values.yaml),
[Vector](https://github.com/harish2k01/homelab-ops/blob/main/charts/vector/values.yaml),
[Robusta](https://github.com/harish2k01/homelab-ops/blob/main/charts/robusta/values.yaml),
[smartctl-exporter](https://github.com/harish2k01/homelab-ops/tree/main/charts/smartctl-exporter),
[metrics-server](https://github.com/harish2k01/homelab-ops/blob/main/charts/metrics-server/values.yaml).
