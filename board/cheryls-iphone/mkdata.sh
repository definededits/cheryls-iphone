#!/bin/sh
# Create the empty settings partition image. The router fills it in on
# first boot (and reformats it itself if it ever gets corrupted).
set -e
OUT="$1"
SIZE="${2:-32M}"
rm -f "$OUT"
"${HOST_DIR}/sbin/mkfs.ext4" -q -F -L chdata -E root_owner=0:0 "$OUT" "$SIZE"
