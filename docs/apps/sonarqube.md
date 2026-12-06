---
icon: lucide/scan-search
---

# SonarQube

Code analysis at `sonarqube.k8s.harish2k01.xyz`, namespace `sonarqube`.
StatefulSet `sonarqube-sonarqube` (port 9000, requests 2 GiB with a 4 GiB
limit), server volume `sonarqube-sonarqube`, and CloudNativePG cluster
`sonarqube-database` with the operator-created Secret `sonarqube-database-app`.
**No backups.**

Init containers set file permissions and sysctls; if they fail, the server never
starts and its own logs stay empty.

```sh
kubectl -n sonarqube describe pod sonarqube-sonarqube-0
kubectl -n sonarqube logs sonarqube-sonarqube-0 --all-containers --tail=120
kubectl -n sonarqube get cluster sonarqube-database
```

If a scan uploads but the quality gate never appears, open Background Tasks for
the project: queued means the server is busy, failed shows the error, and
completed without a gate points at the CI side (token, webhook or project
binding). Back up the database before upgrades that migrate the schema.

Configuration: [`charts/sonarqube`](https://github.com/harish2k01/homelab-ops/tree/main/charts/sonarqube), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/sonarqube.yaml).
