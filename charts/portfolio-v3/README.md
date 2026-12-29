# portfolio-v3 local Helm chart

This chart is maintained inside `homelab-ops` for the personal
[portfolio-v3](https://github.com/harish2k01/portfolio-v3) application, the next
version of the portfolio. Argo CD reads `charts/portfolio-v3` directly from this
repository, and `values.yaml` holds both the defaults and this homelab's settings.

It is internal for now: only `httpRoutes.internal` exists, on
`portfolio.k8s.harish2k01.xyz`. At launch, add an `external` entry with the public
hostnames, as in `charts/portfolio-next/values.yaml`.

```sh
helm lint charts/portfolio-v3
helm template portfolio-v3 charts/portfolio-v3 --namespace portfolio
```

The site's NGINX reads the live rack from `olympus-rack.olympus.svc.cluster.local:8081`
inside the cluster and serves it as `/api/rack.json`. Without it the site still works
and shows the last known hardware.

The contact form goes from the site's NGINX to `portfolio-v3-contact`, which emails it to
`contact.to` through iCloud, signed in as `contact.user` and sent as `contact.from`. It
uses the same image, but only this pod mounts the mail password. To set or replace the
password, create an Apple app-specific password for `contact.user`, seal it as key
`password` in `secrets/contact-password.yaml` ([steps](../../docs/secrets.md#sealing-a-new-secret)). Argo CD
syncs `secrets/` as a second source, through its `kustomization.yaml`. A new password is
picked up without a restart. Without one, the site hides the form.

The repository's release workflow calls `.github/workflows/update-version.yaml`, which
updates `image.tag`, `image.digest` and the chart's `appVersion` on `main`.

While the GHCR package is private, pods pull with Secret `ghcr-pull`, sealed in
`templates/ghcr-pull.yaml`. Once the package is public, remove that file and
`imagePullSecrets`.
