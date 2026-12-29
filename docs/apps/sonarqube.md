---
icon: lucide/scan-search
---

# SonarQube

Code analysis at `sonarqube.k8s.harish2k01.xyz`, namespace `sonarqube`.
StatefulSet `sonarqube-sonarqube` (port 9000, requests 2 GiB with a 4 GiB
limit), server volume `sonarqube-sonarqube`, and CloudNativePG cluster
`sonarqube-database` with the operator-created Secret `sonarqube-database-app`.
Backed up once added to [Databasement](databasement.md#the-backup-login).

```mermaid
flowchart LR
  CI[CI scanners] --> GI[traefik-gateway] --> S[sonarqube-sonarqube:9000]
  S --> DB[(sonarqube-database-rw:5432)]
  S --> V[(PVC sonarqube-sonarqube)]
```

Init containers set file permissions and sysctls; if they fail, the server never
starts and its own logs stay empty.

## Useful commands

```sh
kubectl -n sonarqube logs sonarqube-sonarqube-0 --tail=100
kubectl -n sonarqube exec -it sonarqube-database-1 -c postgres -- psql -U postgres sonarqube
kubectl -n sonarqube port-forward svc/sonarqube-sonarqube 9000:9000
```

Configuration: [`charts/sonarqube`](https://github.com/harish2k01/homelab-ops/tree/main/charts/sonarqube), [Application](https://github.com/harish2k01/homelab-ops/blob/main/argocd-apps/sonarqube.yaml).
