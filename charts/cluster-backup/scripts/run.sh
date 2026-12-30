#!/bin/sh
# Runs both backups, then sends the result to Discord.
set -u

saved=0
lines=""

backup() { # label, script
  for try in 1 2 3; do
    if result=$(sh "$SCRIPT_DIR/$2.sh"); then
      echo "$1: $result"
      saved=$((saved + 1))
      lines="$lines✅ **$1**: $result\\n"
      return
    fi
    echo "$1: attempt $try failed"
    [ "$try" = 3 ] || sleep "$RETRY_WAIT"
  done
  lines="$lines❌ **$1**: failed, see the log of the cluster-backup job\\n"
}

backup "etcd" etcd
backup "Sealed Secrets keys" keys

color=5763719
[ "$saved" = 2 ] || color=15548997
body="{\"embeds\":[{\"title\":\"Cluster backup: $saved of 2 saved\",\"description\":\"$lines\",\"color\":$color}]}"

if [ -z "${DISCORD_WEBHOOK_URL:-}" ]; then
  echo "No Discord webhook, message not sent"
else
  for try in 1 2 3; do
    wget -q -T 20 -O /dev/null -U "homelab-cluster-backup/1.0" \
      --header "Content-Type: application/json" --post-data "$body" "$DISCORD_WEBHOOK_URL" && break
    echo "Discord: attempt $try failed"
    sleep "$RETRY_WAIT"
  done
fi

[ "$saved" = 2 ]
