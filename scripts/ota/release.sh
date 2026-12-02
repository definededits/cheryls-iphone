#!/bin/sh
# Package the current build as a signed release for "OTA from anywhere".
# See docs/ota.md.
#
#   scripts/ota/release.sh [-O output]
#
# Writes $O/ota-release/: rootfs.ext4.gz, ota-boot.tar, cheryl-ota.manifest
# and cheryl-ota.manifest.sig. Upload all four to a GitHub release, e.g.
#   gh release create v2026.12.02 output/ota-release/*
# Routers with "Updates from GitHub" on find the newest release at
#   https://github.com/definededits/cheryls-iphone/releases/latest/download/
#
# Signing key: ~/.config/cheryl-ota/signing.key (Ed25519), created on first
# use. Its public half goes into board/cheryls-iphone/ota/signing.pub, which
# the image needs to trust releases: build and flash (or push) once after
# creating it. Keep the private key safe; anyone with it can update routers.
set -eu
TOP=$(cd "$(dirname "$0")/../.." && pwd)
O=${O:-$TOP/output}
[ "${1:-}" = -O ] && O=$2
IMG=$O/images
OUT=$O/ota-release
KEYDIR=${CHERYL_OTA_KEYDIR:-$HOME/.config/cheryl-ota}
KEY=$KEYDIR/signing.key
PUB=$TOP/board/cheryls-iphone/ota/signing.pub

[ -d "$IMG/ota-boot" ] || { echo "$IMG has no ota-boot/: build with BR2_PACKAGE_CHERYL_OTA=y" >&2; exit 1; }
if [ ! -f "$KEY" ]; then
	mkdir -p "$KEYDIR"
	chmod 700 "$KEYDIR"
	openssl genpkey -algorithm ed25519 -out "$KEY"
	chmod 600 "$KEY"
	echo "Created signing key $KEY"
fi
mkdir -p "$(dirname "$PUB")"
openssl pkey -in "$KEY" -pubout -out "$PUB.new"
if ! cmp -s "$PUB.new" "$PUB" 2>/dev/null; then
	mv "$PUB.new" "$PUB"
	echo "Wrote $PUB: rebuild so the image trusts this key"
else
	rm -f "$PUB.new"
fi
cmp -s "$PUB" "$O/target/etc/cheryl/ota_signing.pub" 2>/dev/null ||
	echo "Warning: this build doesn't contain the signing key yet; routers running it won't trust pulls until they have an image that does" >&2

rm -rf "$OUT"
mkdir -p "$OUT"
ROOTFS=$IMG/rootfs.ext4
gzip -9 -c "$ROOTFS" > "$OUT/rootfs.ext4.gz"
tar -C "$IMG/ota-boot" -cf "$OUT/ota-boot.tar" .
VERSION="$(cat "$O/target/etc/cheryl/version")"
{
	echo "VERSION=$VERSION"
	echo "BUILD_EPOCH=$(cat "$O/target/etc/cheryl/build-epoch")"
	echo "ROOTFS_FILE=rootfs.ext4.gz"
	echo "ROOTFS_SIZE=$(stat -L -c %s "$ROOTFS")"
	echo "ROOTFS_SHA256=$(sha256sum "$ROOTFS" | cut -d' ' -f1)"
	echo "BOOT_FILE=ota-boot.tar"
	echo "BOOT_SHA256=$(sha256sum "$OUT/ota-boot.tar" | cut -d' ' -f1)"
} > "$OUT/cheryl-ota.manifest"
openssl pkeyutl -sign -inkey "$KEY" -rawin -in "$OUT/cheryl-ota.manifest" -out "$OUT/cheryl-ota.manifest.sig"
openssl pkeyutl -verify -pubin -inkey "$PUB" -rawin -in "$OUT/cheryl-ota.manifest" \
	-sigfile "$OUT/cheryl-ota.manifest.sig" > /dev/null
echo "Release $VERSION in $OUT ($(du -sh "$OUT" | cut -f1)):"
ls -1 "$OUT"
echo "Upload: gh release create v$(date +%Y.%m.%d-%H%M) $OUT/*"
