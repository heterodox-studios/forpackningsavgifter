#!/bin/bash
# Mirrors a document store folder to its bucket with `aws s3 sync`.
#
#   scripts/sync_store.sh <folder> <bucket>           # dry run: shows what would change
#   scripts/sync_store.sh --apply <folder> <bucket>   # writes
#
# Objects are permanent, so this never deletes: there is no --delete and the
# script refuses one. The folder and bucket must be a pair listed in
# scripts/store.conf, and a private folder is never sent to a public bucket.
# Sidecars (*.meta.yml), README.txt and dotfiles stay local.

set -euo pipefail

apply=""
args=()
for a in "$@"; do
  case "$a" in
    --apply) apply=1 ;;
    --delete) echo "sync_store: refusing --delete; objects in the store are permanent." >&2; exit 2 ;;
    -*) echo "sync_store: unknown option $a" >&2; exit 2 ;;
    *) args+=("$a") ;;
  esac
done
if [ "${#args[@]}" -ne 2 ]; then
  echo "usage: sync_store.sh [--apply] <folder> <bucket>" >&2
  exit 2
fi

conf="${STORE_CONF:-$(dirname "$0")/store.conf}"
folder="${args[0]%/}"
bucket="${args[1]%/}"
case "$folder" in "~"/*) folder="$HOME/${folder#\~/}" ;; esac

folder_vis=""
bucket_vis=""
pair_ok=""
while read -r name f b vis; do
  case "$name" in ''|'#'*) continue ;; esac
  case "$f" in "~"/*) f="$HOME/${f#\~/}" ;; esac
  f="${f%/}"; b="${b%/}"
  [ "$f" = "$folder" ] && folder_vis="$vis"
  [ "$b" = "$bucket" ] && bucket_vis="$vis"
  [ "$f" = "$folder" ] && [ "$b" = "$bucket" ] && pair_ok=1
done < "$conf"

if [ "$folder_vis" = "private" ] && [ "$bucket_vis" != "private" ]; then
  echo "sync_store: refusing to sync the private folder $folder to $bucket, which is not a private bucket." >&2
  exit 3
fi
if [ -z "$pair_ok" ]; then
  echo "sync_store: $folder -> $bucket is not a pair in $conf." >&2
  exit 3
fi
[ -d "$folder" ] || { echo "sync_store: no such folder $folder" >&2; exit 2; }

opts=(--exclude "*.meta.yml" --exclude "README.txt" --exclude ".*" --exclude "*/.*")
if [ -z "$apply" ]; then
  opts+=(--dryrun)
  echo "sync_store: dry run; add --apply to write." >&2
fi
exec aws s3 sync "$folder" "$bucket" "${opts[@]}"
