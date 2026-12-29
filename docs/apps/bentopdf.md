---
icon: lucide/file-text
---

# BentoPDF

Browser-based PDF tools at `bentopdf.k8s.harish2k01.xyz` and
`bentopdf.harish2k01.xyz` (public, behind
[Cloudflare Access](../networking.md#cloudflare-access)). The pod only serves the static
app. PDFs are processed in the browser, so there is no volume, database or server-side queue.

## Useful commands

```sh
kubectl -n bentopdf port-forward svc/bentopdf 8080:80
```

Configuration: [values](https://github.com/harish2k01/homelab-ops/blob/main/charts/bentopdf/values.yaml).
