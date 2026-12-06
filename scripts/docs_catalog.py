#!/usr/bin/env python3
"""Write docs/apps/catalog.md from argocd-apps/ and the chart folders they use.

The catalog is generated when the docs site is built, so it always matches the
repository: Applications, namespaces, chart versions and the hostnames found in
each app's configuration. Run from the repository root:

    python scripts/docs_catalog.py
"""

from __future__ import annotations

import os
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
    "bazarr": "media.md", "bazarr4k": "media.md", "flaresolverr": "media.md",
    "media": "media.md#shared-database", "profilarr": "media.md", "prowlarr": "media.md",
    "qbittorrent": "media.md", "radarr": "media.md", "radarr4k": "media.md",
    "seerr": "media.md", "sonarr": "media.md", "sonarranime": "media.md", "tor-proxy": "media.md",
    "bentopdf": "tools.md#bentopdf", "headlamp": "tools.md#headlamp", "homepage": "tools.md#homepage",
    "cert-manager": "../networking.md#certificates",
    "cloudflared": "../networking.md#cloudflare-tunnel",
    "cloudnative-pg": "../storage.md#postgresql-clusters",
    "csi-driver-nfs": "../storage.md#nfs-shared-libraries",
    "firefly-iii": "firefly.md", "firefly-mcp": "firefly.md#firefly-mcp",
    "gateway-api": "../networking.md#the-two-gateways",
    "ghost": "ghost.md",
    "immich": "immich.md",
    "kube-prometheus-stack": "../observability.md#metrics",
    "loki": "../observability.md#logs",
    "longhorn": "../storage.md#longhorn-app-configuration-and-databases",
    "metallb": "../networking.md#addresses",
    "metrics-server": "../observability.md#metrics",
    "olympus": "own-projects.md#olympus",
    "portfolio-next": "own-projects.md#portfolio", "portfolio-prod": "own-projects.md#portfolio",
    "pve-exporter": "../observability.md#metrics", "qbittorrent-exporter": "../observability.md#metrics",
    "railwatch": "own-projects.md#railwatch",
    "renovate": "../ci-and-runners.md#renovate",
    "robusta": "../observability.md#when-an-alert-fires-but-no-message-arrives",
    "scrutiny": "../observability.md#disk-health", "smartctl-exporter": "../observability.md#disk-health",
    "sealed-secrets": "../secrets.md",
    "sonarqube": "personal-services.md#sonarqube",
    "speedtest-tracker": "../observability.md#uptime-and-speed-checks",
    "syncthing": "personal-services.md#syncthing",
    "tailscale": "../networking.md#tailscale",
    "traefik": "../networking.md#the-two-gateways",
    "umami": "personal-services.md#umami",
    "uptime-kuma": "../observability.md#uptime-and-speed-checks",
    "vaultwarden": "personal-services.md#vaultwarden",
    "vector": "../observability.md#logs",
    "verdaccio": "../ci-and-runners.md#caches", "zot": "../ci-and-runners.md#caches",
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
        if repo.startswith("oci://"):
            return f"`{repo.removeprefix('oci://')}/{source['chart']}` {rev} (OCI)"
        host = re.sub(r"^https?://", "", repo).split("/")[0]
        return f"`{source['chart']}` {rev} ({host})"
    path = source.get("path")
    if path is None:
        return None  # a ref-only source that supplies $values
    if repo in THIS_REPO:
        if path in (".", ""):
            return None
        return f"[`{path}`]({REPO}/tree/main/{path})"
    if repo.startswith("oci://"):
        return f"`{repo.removeprefix('oci://')}` {rev} (OCI)"
    name = repo.rstrip("/").removesuffix(".git").split("github.com/")[-1]
    if path in (".", ""):
        return f"`{name}` {rev}".strip()
    return f"`{name}:{path}` {rev}".strip()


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
            hosts = "<br>".join(f"`{h}`" for h in hostnames(config_files(text))) or ""
            page = DOCS.get(name)
            if page is None and "gh-runner-scale-set" in name:
                page = "../ci-and-runners.md#runner-scale-sets"
            links = [f"[docs]({page})"] if page else []
            links.append(f"[{app_file.name}]({REPO}/blob/main/argocd-apps/{app_file.name})")
            lines.append(f"| **{name}** | `{namespace}` | {'<br>'.join(described)} | {hosts} | {' · '.join(links)} |")
    return lines


def main() -> int:
    table = rows()
    revision = os.environ.get("GITHUB_SHA", "")[:7]
    built = f" at commit [`{revision}`]({REPO}/commit/{revision})" if revision else ""
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(
        "# Application catalog\n\n"
        f"Generated from [`argocd-apps/`]({REPO}/tree/main/argocd-apps) when this site was built{built}. "
        f"There are {len(table)} Applications, plus the root `argocd-apps` "
        f"([`bootstrap/argocd-apps.yaml`]({REPO}/blob/main/bootstrap/argocd-apps.yaml)), "
        "which syncs them all, so this is also the list of what runs.\n\n"
        "Hostnames are the `harish2k01.xyz` and `harish2k01.in` names found in each app's "
        "configuration. Public names come first, then internal `*.k8s` names. Names on the "
        "external gateway are reachable from the internet.\n\n"
        "| Application | Namespace | Source | Hostnames | Links |\n"
        "|---|---|---|---|---|\n" + "\n".join(table) + "\n",
        encoding="utf-8",
    )
    print(f"wrote {OUT.relative_to(ROOT)} ({len(table)} Applications)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
