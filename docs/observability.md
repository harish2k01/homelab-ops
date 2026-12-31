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
    Prom --> AM[Alertmanager] --> Robusta
    Pods[Pod logs] --> Alloy --> Loki
    Talos[Talos services and kernel] --> Vector --> Loki
    Loki --> Graf
    K8s[Kubernetes events] --> Robusta --> Discord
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

- Prometheus keeps **20 days, capped at 20 GiB**, on a 25 GiB Longhorn volume.
- Alertmanager keeps 120 hours of state on 1 GiB; Grafana keeps its own state on
  256 MiB.
- Prometheus picks up **every** ServiceMonitor, PodMonitor, Probe, ScrapeConfig
  and PrometheusRule in the cluster, whatever its labels: the
  `*SelectorNilUsesHelmValues` settings are `false` in the values, so the
  selectors are empty. A `release: kube-prometheus-stack` label is not needed.
  If a new monitor is ignored, check that its selector matches the Service or
  pod labels and the port name.
- ScrapeConfigs in `charts/kube-prometheus-stack/` cover targets outside normal
  Service discovery: etcd on the control plane and the Raspberry Pi.
- Custom alert rules are in `homelab-rules.yaml` in the same folder, and in
  `component-rules.yaml` and `talos-logs.yaml` under `monitors/`.
- Alerts reach Discord through Robusta, which also sends them to [Iris](apps/iris.md).
  Alerts about the notification path itself also go straight from Alertmanager to Discord, and so
  does the nightly [Longhorn backup message](backups.md#volume-backups).
- **Deployment messages** come from Argo CD's notifications controller, not Alertmanager. It posts to
  Discord when an app's image versions change and the app is synced and healthy. The trigger and message
  are under `notifications` in `charts/argocd/values.yaml`, and the webhook is in the Secret
  `argocd/argocd-notifications-secret`, key `discord-deployments-webhook`.
- `kubectl top` and Headlamp's usage columns come from **metrics-server**, not
  Prometheus. It runs with `--kubelet-insecure-tls` because Talos kubelets serve
  self-signed certificates. Do not repeat flags the chart already sets in
  `args`: a duplicated flag makes it crash at start-up.

Exporters that need their own credentials:

| Exporter | Scrapes | Credentials |
|---|---|---|
| `pve-exporter` | Proxmox API at `10.10.10.100`, via `/pve?target=10.10.10.100` | Secret `pve-exporter`, key `pve.yaml` |
| `qbittorrent-exporter` | `qbittorrent.media.svc:8080`, API-key mode (qBittorrent 5.2+) | Secret `qbittorrent-exporter-auth-secret`, key `api-key` |

PodMonitors scrape MetalLB, Alloy, Loki, Vector, Traefik, cloudflared, and the
CloudNativePG operator and its databases. Most are in `charts/kube-prometheus-stack/monitors/`.

## Logs

**Alloy** runs on every node and tails only the pods on its own node (it filters
discovery by `spec.nodeName`), so each pod is collected once. It skips its own
logs, adds namespace, app, container and pod labels, and pushes to
`http://loki.monitoring.svc.cluster.local:3100/loki/api/v1/push`. It drops
the request bodies Argo CD logs for the PR preview check, which are larger than
Loki's 256 KB line limit. It also masks the token in any Discord webhook URL.

**Vector** collects what Talos itself logs: machined, kubelet, etcd, containerd
and the kernel. These never appear as pod logs. Each node's Talos config sends
service logs to `tcp://127.0.0.1:6050` and kernel logs to `127.0.0.1:6051`, where
the Vector DaemonSet (host network, every node) listens. Those Talos settings
live in the `olympus-talos-k8s-cluster` repository.

**Loki** is a single-binary StatefulSet (`loki-0`) with filesystem storage,
replication factor 1, **30-day retention** and a 10 GiB Longhorn volume. It has no
login and no route, so it is reachable only from inside the cluster. Grafana's
**Loki** datasource (uid `loki`) is provisioned from `additionalDataSources` in
the kube-prometheus-stack values.

```logql
{namespace="immich", app="immich-server"}
{job="talos", node="zeus", service="etcd"}
{job="talos", service="kernel"} |= "error"
```

## Dashboards

Two sources feed Grafana:

1. kube-prometheus-stack's built-in dashboards, loaded by Grafana's sidecar
   from ConfigMaps labelled `grafana_dashboard: "1"`. They are read-only in the
   UI.
2. **Grafana Git Sync** from the separate
   [grafana-dashboards repository](https://github.com/harish2k01/grafana-dashboards),
   which holds the homelab's own dashboards (for example
   `Hardware/ssd-health.json`). The Git Sync connection is set in Grafana's UI, not
   in Helm values, so reinstalling Grafana does not restore it.

Edit a dashboard in its source repository, not by saving in the UI. Its README lists the
dashboards that a script generates; for those, edit the script.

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

**Scrutiny** watches the NAS's hard disks. A collector on TrueNAS sends their SMART data
to it; the nodes' disks are not in it. It keeps its own history (Scrutiny state on
`scrutiny-scrutiny`, InfluxDB on `scrutiny-influxdb`). It sends no
notifications, and Prometheus does not read it, so check the NAS disks in its UI. The alerts
above cover the nodes' disks.

## Uptime and speed checks

**Uptime Kuma** runs monitors and notifications configured in its UI. They are
stored in its MariaDB (`uptime-kuma-db`, volume `data-uptime-kuma-db-0`) and its
app volume `uptime-kuma`. It checks from inside the cluster, which can differ
from a LAN browser. If everything goes red at once, suspect DNS, the gateway or
the tunnel before the targets. Prometheus scrapes Kuma through a ScrapeConfig.

**Speedtest Tracker** runs an Ookla test every 3 hours (its own scheduler, not a
CronJob, times in Asia/Kolkata) and stores results in the
CloudNativePG cluster `speedtest-tracker-cnpg` (a primary and a standby, 512 MiB each). Its `/config` volume keeps
the app keys, logs and web server config. Results measure the cluster's uplink,
not your Wi-Fi.

Prometheus reads the latest result from `/prometheus` every 2 minutes. The endpoint is turned on
in the app's UI, under **Data Integration > Prometheus**, and is stored in its database, not in Git.
The **Internet Speed** dashboard in Grafana shows the history. Alerts in `component-rules.yaml` fire when:

- download or upload is below 80 Mbit/s in two tests in a row;
- two tests in a row fail;
- there is no new result for 7 hours.

## Useful commands

```sh
# Prometheus scrape targets and their health
kubectl get --raw /api/v1/namespaces/monitoring/services/prometheus-operated:9090/proxy/api/v1/targets?state=active | grep -o '"health":"[a-z]*"' | sort | uniq -c

# Run a PromQL query through the API proxy
kubectl get --raw '/api/v1/namespaces/monitoring/services/prometheus-operated:9090/proxy/api/v1/query?query=up%3D%3D0'

# Alerts currently firing in Alertmanager
kubectl get --raw /api/v1/namespaces/monitoring/services/alertmanager-operated:9093/proxy/api/v2/alerts

# Loki readiness
kubectl get --raw /api/v1/namespaces/monitoring/services/loki:3100/proxy/ready

# CPU and memory per node and per pod (metrics-server)
kubectl top nodes
kubectl top pods -A --sort-by=memory | head -20

# A Talos service's own log on one node
talosctl -n 10.10.10.220 logs etcd --tail 50
```

Configuration: [kube-prometheus-stack](https://github.com/harish2k01/homelab-ops/tree/main/charts/kube-prometheus-stack),
[Alloy](https://github.com/harish2k01/homelab-ops/blob/main/charts/alloy/values.yaml),
[Loki](https://github.com/harish2k01/homelab-ops/blob/main/charts/loki/values.yaml),
[Vector](https://github.com/harish2k01/homelab-ops/blob/main/charts/vector/values.yaml),
[Robusta](https://github.com/harish2k01/homelab-ops/blob/main/charts/robusta/values.yaml),
[smartctl-exporter](https://github.com/harish2k01/homelab-ops/tree/main/charts/smartctl-exporter),
[metrics-server](https://github.com/harish2k01/homelab-ops/blob/main/charts/metrics-server/values.yaml).
