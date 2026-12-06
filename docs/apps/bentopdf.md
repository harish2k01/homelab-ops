---
icon: lucide/file-text
---

# BentoPDF

Browser-based PDF tools at `bentopdf.k8s.harish2k01.xyz` and
`bentopdf.harish2k01.xyz` (public). The pod only serves the static app; PDFs
are processed in the browser, so there is no volume, database or server-side
queue. If an action fails, try a small PDF and read the browser console. After
an upgrade, stale cached assets can break one browser only.

Configuration: [values](https://github.com/harish2k01/homelab-ops/blob/main/charts/bentopdf/values.yaml).
