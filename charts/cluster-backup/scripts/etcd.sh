#!/bin/sh
# Saves an etcd snapshot to the NAS and keeps the newest $KEEP_ETCD.
set -eu

dir="$BACKUP_DIR/etcd"
file="$dir/etcd-$(date +%F).db.gz"
mkdir -p "$dir"

rm -f "$WORK_DIR"/etcd.db*
talosctl --endpoints "$CONTROL_PLANE" --nodes "$CONTROL_PLANE" etcd snapshot "$WORK_DIR/etcd.db" >&2

# Check the copy on the NAS before it gets its final name.
gzip -c "$WORK_DIR/etcd.db" > "$dir/.etcd.tmp"
[ "$(gzip -dc "$dir/.etcd.tmp" | sha256sum)" = "$(sha256sum < "$WORK_DIR/etcd.db")" ]
mv "$dir/.etcd.tmp" "$file"

list() { ls -1 "$dir" | grep -E '^etcd-[0-9]{4}-[0-9]{2}-[0-9]{2}\.db\.gz$' | sort -r; }
list | tail -n +$((KEEP_ETCD + 1)) | while read -r old; do rm -f "$dir/$old"; done

echo "$(($(wc -c < "$file") / 1000000))MB, $(list | wc -l | tr -d ' ') of $KEEP_ETCD copies kept"
