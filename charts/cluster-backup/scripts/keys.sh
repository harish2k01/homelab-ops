#!/bin/sh
# Saves the Sealed Secrets keys to the NAS, encrypted, when they have changed, and
# keeps the newest $KEEP_KEYS files. Each file holds all the keys.
set -eu

dir="$BACKUP_DIR/Sealed Secrets"
plain="$SECRET_DIR/keys.yaml"
mkdir -p "$dir"

kubectl -n kube-system get secret -l sealedsecrets.bitnami.com/sealed-secrets-key \
  --sort-by=.metadata.name -o yaml > "$plain"
count=$(grep -c '^    tls.key: .' "$plain")
[ "$count" -gt 0 ]

# The same keys and CA always give the same id, so an unchanged set is not saved
# twice. A new CA gives a new file, which the new secrets.yaml can open.
id=$({ grep -E '^    (tls.key|name): ' "$plain"; cat "$CLUSTER_CA"; } | sha256sum | cut -c1-8)
for saved in "$dir"/sealed-secrets-keys-*-"$id".yaml.enc; do
  if [ -s "$saved" ]; then
    rm -f "$plain"
    echo "$count keys, no change"
    exit 0
  fi
done

# Encrypted with the public certificate of the cluster's CA. Only the CA's private
# key, in secrets.yaml of the Talos repository, can open the file.
openssl cms -encrypt -binary -aes-256-cbc -outform PEM \
  -in "$plain" -out "$dir/.keys.tmp" -recip "$CLUSTER_CA"
rm -f "$plain"
openssl cms -cmsout -inform PEM -in "$dir/.keys.tmp" -noout
mv "$dir/.keys.tmp" "$dir/sealed-secrets-keys-$(date +%F)-$id.yaml.enc"

# By time saved, because two files can have the same date.
ls -1t "$dir" | grep -E '^sealed-secrets-keys-.*\.yaml\.enc$' | tail -n +$((KEEP_KEYS + 1)) |
  while read -r old; do rm -f "$dir/$old"; done

echo "$count keys, saved a new file"
