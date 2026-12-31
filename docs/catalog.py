#!/usr/bin/env python3
"""Write docs/apps/catalog.md from argocd-apps/ and the chart folders they use.

The catalog is generated when the docs site is built, so it always matches the
repository: Applications, namespaces, chart versions and the hostnames found in
each app's configuration. Run from the repository root:

    python docs/catalog.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
APPS = ROOT / "argocd-apps"
OUT = ROOT / "docs" / "apps" / "catalog.md"
REPO = "https://github.com/harish2k01/homelab-ops"
THIS_REPO = ("https://github.com/harish2k01/homelab-ops", "https://github.com/harish2k01/homelab-ops.git")

# Applications with their own page or section in the handbook.
DOCS = {
    "adguard-home": "../networking.md#adguard-home-and-its-backup",
    "adguardhome-sync": "../networking.md#adguard-home-and-its-backup",
    "alloy": "../observability.md#logs",
    "argocd": "../delivery.md",
    "bazarr": "media/bazarr.md", "bazarr4k": "media/bazarr.md", "byparr": "media/byparr.md", "flaresolverr": "media/flaresolverr.md",
    "media": "media/index.md#shared-database", "profilarr": "media/profilarr.md", "prowlarr": "media/prowlarr.md",
    "qbittorrent": "media/qbittorrent.md", "radarr": "media/radarr.md", "radarr4k": "media/radarr.md",
    "seerr": "media/seerr.md", "sonarr": "media/sonarr.md", "sonarranime": "media/sonarr.md", "tor-proxy": "media/tor-proxy.md",
    "bentopdf": "bentopdf.md", "headlamp": "headlamp.md", "homepage": "homepage.md",
    "cert-manager": "../networking.md#certificates",
    "cloudflared": "../networking.md#cloudflare-tunnel",
    "cloudnative-pg": "../storage.md#postgresql-clusters",
    "cluster-backup": "../backups.md#cluster-backup",
    "csi-driver-nfs": "../storage.md#nfs-shared-libraries",
    "databasement": "databasement.md",
    "filebrowser-quantum": "filebrowser-quantum.md",
    "firefly-iii": "firefly-iii.md", "firefly-mcp": "firefly-mcp.md",
    "freshrss": "freshrss.md",
    "gateway-api": "../networking.md#the-two-gateways",
    "ghost": "ghost.md",
    "immich": "immich.md",
    "karakeep": "karakeep.md",
    "kube-prometheus-stack": "../observability.md#metrics",
    "loki": "../observability.md#logs",
    "longhorn": "../storage.md#longhorn-app-configuration-and-databases",
    "metallb": "../networking.md#addresses",
    "metrics-server": "../observability.md#metrics",
    "navidrome": "navidrome.md",
    "ntfy": "ntfy.md",
    "iris": "iris.md",
    "portfolio-next": "portfolio.md", "portfolio-v3": "portfolio.md", "portfolio-prod": "portfolio.md",
    "pve-exporter": "../observability.md#metrics", "qbittorrent-exporter": "../observability.md#metrics",
    "railwatch": "railwatch.md",
    "renovate": "../ci-and-runners.md#renovate",
    "robusta": "../observability.md#metrics",
    "scrutiny": "../observability.md#disk-health", "smartctl-exporter": "../observability.md#disk-health",
    "sealed-secrets": "../secrets.md",
    "sonarqube": "sonarqube.md",
    "speedtest-tracker": "../observability.md#uptime-and-speed-checks",
    "syncthing": "syncthing.md",
    "tailscale": "../networking.md#tailscale",
    "traefik": "../networking.md#the-two-gateways",
    "umami": "umami.md",
    "uptime-kuma": "../observability.md#uptime-and-speed-checks",
    "vaultwarden": "vaultwarden.md",
    "vector": "../observability.md#logs",
    "wallos": "wallos.md",
    "verdaccio": "../ci-and-runners.md#caches", "zot": "../ci-and-runners.md#caches",
}


# One line on what each Application is and does.
WHAT = {
    "adguard-home": "LAN DNS server and ad blocker; rewrites `*.k8s` names to Traefik",
    "adguardhome-sync": "Copies AdGuard settings to the backup AdGuard on the Raspberry Pi",
    "alloy": "Collects pod logs on every node and ships them to Loki",
    "argocd": "GitOps controller that keeps the cluster in step with this repository",
    "bazarr": "Finds and downloads subtitles for the main movie and series libraries",
    "bazarr4k": "Subtitles for the 4K movie library",
    "bentopdf": "Browser-based PDF tools (merge, split, convert); files never leave the browser",
    "byparr": "Firefox-based challenge solver for Prowlarr indexers, beside FlareSolverr",
    "cert-manager": "Issues and renews the Let's Encrypt wildcard certificate",
    "cloudflared": "Cloudflare Tunnel connectors that bring public traffic into the cluster",
    "cloudnative-pg": "Operator that runs the PostgreSQL clusters",
    "cluster-backup": "Nightly backup of etcd and the Sealed Secrets keys to the NAS",
    "csi-driver-nfs": "Mounts NAS shares (media, Warehouse, Immich) into pods",
    "databasement": "Scheduled database backups to the NAS, with a web UI",
    "filebrowser-quantum": "Web file manager for the NAS shares, read-only",
    "firefly-iii": "Personal finance manager: accounts, budgets and transactions",
    "firefly-mcp": "MCP server that lets AI assistants import statements and manage Firefly III",
    "flaresolverr": "Headless browser that solves site challenges for Prowlarr indexers",
    "freshrss": "RSS reader with APIs for phone apps",
    "gateway-api": "Gateway API CRDs used for all HTTP routing",
    "gh-runner-scale-set-controller": "Actions Runner Controller: starts self-hosted GitHub runners on demand",
    "ghost": "The blog at harish2k01.in",
    "headlamp": "Web UI for browsing and managing Kubernetes",
    "homepage": "Dashboard with links and live widgets for every service",
    "immich": "Photo and video library with mobile backup, search and face recognition",
    "iris": "Backend for Iris, the always-on Android status display",
    "karakeep": "Bookmarks, notes and saved pages with full-text search",
    "kube-prometheus-stack": "Prometheus, Alertmanager and Grafana for metrics and alerts",
    "loki": "Stores logs from pods and Talos nodes for Grafana",
    "longhorn": "Replicated block storage for app volumes and databases",
    "media": "Shared media library volume and the media apps' PostgreSQL cluster",
    "metallb": "Gives LoadBalancer Services LAN addresses (.251 and .252)",
    "metrics-server": "CPU and memory readings for kubectl top and autoscaling",
    "navidrome": "Music server for the NAS library and Subsonic apps",
    "ntfy": "Push notifications to phones and browsers over HTTP",
    "portfolio-next": "The portfolio site at harish2k01.xyz",
    "portfolio-prod": "The previous portfolio, kept at v1.harish2k01.xyz",
    "portfolio-v3": "The next portfolio, internal at portfolio.k8s.harish2k01.xyz until launch",
    "profilarr": "Manages quality profiles and custom formats for Radarr and Sonarr",
    "prowlarr": "Indexer manager that feeds searches to Radarr and Sonarr",
    "pve-exporter": "Exports Proxmox host metrics to Prometheus",
    "qbittorrent": "Torrent download client for the media stack",
    "qbittorrent-exporter": "Exports qBittorrent metrics to Prometheus",
    "radarr": "Finds, downloads and organises movies",
    "radarr4k": "Separate Radarr for the 4K movie library",
    "railwatch": "RailWatch, a train travel planner for Indian Railways",
    "renovate": "Opens pull requests when charts and images have new versions",
    "robusta": "Enriches Kubernetes alerts and posts them to Discord",
    "scrutiny": "Disk health dashboard with SMART history",
    "sealed-secrets": "Decrypts SealedSecrets from Git into Kubernetes Secrets",
    "seerr": "Request portal for new movies and series",
    "smartctl-exporter": "Reads SMART data from physical disks for Prometheus",
    "sonarqube": "Code quality and security analysis for CI",
    "sonarr": "Finds, downloads and organises TV series",
    "sonarranime": "Separate Sonarr for anime",
    "speedtest-tracker": "Runs internet speed tests every 3 hours and keeps the history",
    "syncthing": "Peer-to-peer file sync with the NAS Warehouse share",
    "tailscale": "Subnet routers that give the tailnet access to the LAN",
    "tor-proxy": "SOCKS proxy into Tor for selected indexers",
    "traefik": "Ingress controller running the internal and external gateways",
    "umami": "Privacy-friendly website analytics",
    "uptime-kuma": "Uptime checks and status notifications",
    "vaultwarden": "Bitwarden-compatible password manager",
    "vector": "Ships Talos system and kernel logs to Loki",
    "verdaccio": "npm cache for the CI runners",
    "wallos": "Tracks subscriptions and recurring payments",
    "zot": "Container image cache for the CI runners",
}


CHART_PATH = re.compile(r"charts/[\w.\-/]+")
DOMAINS = (".harish2k01.xyz", ".harish2k01.in")


def config_files(app_text: str) -> list[Path]:
    """Files under charts/ that an Application reads: value files and source folders."""
    files: list[Path] = []
    for match in sorted(set(CHART_PATH.findall(app_text))):
        path = ROOT / match.rstrip("/")
        if path.is_file():
            files.append(path)
        elif path.is_dir():
            files.extend(p for p in sorted(path.rglob("*.y*ml")) if "tests" not in p.parts)
    return files


def collect_hostnames(node, found: set[str]) -> None:
    """Gather `hostnames:` lists, skipping any block switched off with `enabled: false`."""
    if isinstance(node, dict):
        if node.get("enabled") is False:
            return
        for key, value in node.items():
            if key == "hostnames" and isinstance(value, list):
                found.update(h for h in value if isinstance(h, str))
            else:
                collect_hostnames(value, found)
    elif isinstance(node, list):
        for item in node:
            collect_hostnames(item, found)


def hostnames(files: list[Path]) -> list[str]:
    found: set[str] = set()
    for path in files:
        try:
            for doc in yaml.safe_load_all(path.read_text(encoding="utf-8")):
                collect_hostnames(doc, found)
        except (yaml.YAMLError, UnicodeDecodeError):
            continue  # Helm templates are not plain YAML; their hostnames come from values
    names = {h for h in found if ("." + h).endswith(DOMAINS) and "*" not in h and "{" not in h}
    internal = sorted(h for h in names if ".k8s." in h)
    public = sorted(h for h in names if ".k8s." not in h)
    return public + internal


def describe_source(source: dict) -> str | None:
    repo = source.get("repoURL", "")
    rev = source.get("targetRevision", "")
    if source.get("chart"):
        return f"{source['chart']} {rev}"
    path = source.get("path")
    if path is None:
        return None  # a ref-only source that supplies $values
    if repo in THIS_REPO:
        return None if path in (".", "") else path
    if repo.startswith("oci://"):
        return f"{repo.rstrip('/').rsplit('/', 1)[-1]} {rev}"
    name = repo.rstrip("/").removesuffix(".git").split("/")[-1]
    return f"{name} {rev}" if path in (".", "") else f"{name}/{path} {rev}"


def rows() -> list[str]:
    lines = []
    for app_file in sorted(APPS.glob("*.yaml")):
        text = app_file.read_text(encoding="utf-8")
        for doc in yaml.safe_load_all(text):
            if not doc or doc.get("kind") != "Application":
                continue
            name = doc["metadata"]["name"]
            spec = doc.get("spec", {})
            namespace = spec.get("destination", {}).get("namespace", "")
            sources = spec.get("sources") or [spec.get("source", {})]
            described = [d for d in (describe_source(s) for s in sources) if d]
            hosts = "<br>".join(f"`{h}`" for h in hostnames(config_files(text)))
            page = DOCS.get(name)
            if page is None and "gh-runner-scale-set" in name:
                page = "../ci-and-runners.md#runner-scale-sets"
            what = WHAT.get(name)
            if what is None and name.endswith("gh-runner-scale-set"):
                what = f"Self-hosted GitHub Actions runners for {name.removesuffix('-gh-runner-scale-set')}"
            title = f"[**{name}**]({page})" if page else f"**{name}**"
            source = " · ".join(described)
            yaml_link = f'<a href="{REPO}/blob/main/argocd-apps/{app_file.name}">{app_file.name}</a>'
            meta = f'<span class="src">{source} · {yaml_link}</span>' if source else f'<span class="src">{yaml_link}</span>'
            lines.append(f"| {title}{meta} | {what or ''} | `{namespace}` | {hosts} |")
    return lines


def main() -> int:
    table = rows()
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(
        "---\nicon: lucide/list\nhide:\n  - toc\n---\n\n# Application catalog\n\n"
        f"Every Application in [`argocd-apps/`]({REPO}/tree/main/argocd-apps), synced by the root "
        f"Application [`argocd-apps`]({REPO}/blob/main/bootstrap/argocd-apps.yaml). Hostnames "
        "without `.k8s` are public.\n\n"
        '<div class="catalog" markdown>\n\n'
        "| Application | What it does | Namespace | Hostnames |\n"
        "|---|---|---|---|\n" + "\n".join(table) + "\n\n</div>\n",
        encoding="utf-8",
    )
    print(f"wrote {OUT.relative_to(ROOT)} ({len(table)} Applications)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
