#!/bin/sh
# Let this machine push OTA updates: copy your SSH public key into the
# image (board/cheryls-iphone/ota/authorized_keys, not tracked in git).
# Rebuild and flash once afterwards; later builds keep the key.
set -e
TOP=$(cd "$(dirname "$0")/../.." && pwd)
DEST=$TOP/board/cheryls-iphone/ota/authorized_keys
KEY=${1:-}
if [ -z "$KEY" ]; then
	for k in ~/.ssh/id_ed25519.pub ~/.ssh/id_ecdsa.pub ~/.ssh/id_rsa.pub; do
		[ -f "$k" ] && KEY=$k && break
	done
fi
[ -n "$KEY" ] && [ -f "$KEY" ] || { echo "No SSH public key found; pass one: $0 ~/.ssh/key.pub" >&2; exit 1; }
mkdir -p "$(dirname "$DEST")"
touch "$DEST"
grep -qxF "$(cat "$KEY")" "$DEST" || cat "$KEY" >> "$DEST"
echo "Added $KEY to $DEST"
echo "Rebuild (make, or make qemu) so the image includes it."
