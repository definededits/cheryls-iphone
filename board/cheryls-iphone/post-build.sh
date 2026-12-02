#!/bin/sh
# Buildroot post-build hook: final touches to the root filesystem before it
# is packed into rootfs.ext4. Runs after Buildroot's own
# board/raspberrypi3/post-build.sh (Pi build only). $1 is the target dir.
#
# The QEMU build runs this same script, so both images get the same fixups.
#
#   1. USB Wi-Fi adapters    mdev rule for the MT7612U mode switch
#   2. Read-only root        point writable paths at /data and /run
#   3. Services              drop init scripts the router replaces
#   4. Passwords             default admin hash, your local.conf
#   5. Version stamp         shown on the web page, used by OTA pulls
set -eu

TARGET="$1"

# ---------------------------------------------------------------------------
# 1. USB Wi-Fi adapters
# ---------------------------------------------------------------------------

# Hot-plugged MT7612U adapters start in CD-ROM mode (0e8d:2870).
# mdev runs the switch script when one appears. Buildroot installs its
# own mdev.conf, so append our rule instead of replacing the file.
RULE='$PRODUCT=e8d/2870/.* root:root 0660 @/usr/sbin/mt7612u-modeswitch'
if [ -f "$TARGET/etc/mdev.conf" ] && ! grep -qF 'mt7612u-modeswitch' "$TARGET/etc/mdev.conf"; then
	# Must come before any catch-all rule, so put it first.
	{ echo "# MT7612U: switch from CD-ROM to Wi-Fi mode"; echo "$RULE"; cat "$TARGET/etc/mdev.conf"; } \
		> "$TARGET/etc/mdev.conf.new"
	mv "$TARGET/etc/mdev.conf.new" "$TARGET/etc/mdev.conf"
fi

# Warn early if the adapter firmware did not make it into the image.
for fw in mt7662.bin mt7662_rom_patch.bin; do
	if [ ! -e "$TARGET/lib/firmware/$fw" ] && [ ! -e "$TARGET/lib/firmware/mediatek/$fw" ]; then
		echo "WARNING: $fw missing from /lib/firmware; mt76x2u will not load" >&2
	fi
done

# ---------------------------------------------------------------------------
# 2. Read-only root filesystem
# ---------------------------------------------------------------------------

# Settings partition mount point (see /etc/init.d/S00data)
mkdir -p "$TARGET/data"

# Things that want to write under / are pointed at /data or /run instead.
mkdir -p "$TARGET/var/lib" "$TARGET/root"
rm -rf "$TARGET/var/lib/seedrng" "$TARGET/root/.ssh"
ln -sfn /data/seedrng "$TARGET/var/lib/seedrng"
ln -sfn /data/ssh "$TARGET/root/.ssh"
# SSH host keys survive reboots (Buildroot points this at /var/run)
if [ -L "$TARGET/etc/dropbear" ]; then
	ln -sfn /data/dropbear "$TARGET/etc/dropbear"
fi

# Init script options live in /run (written by S00data, debug mode)
mkdir -p "$TARGET/etc/default"
ln -sfn /run/cheryl/dropbear.default "$TARGET/etc/default/dropbear"
ln -sfn /run/cheryl/syslogd.default "$TARGET/etc/default/syslogd"

# ---------------------------------------------------------------------------
# 3. Services the router runs itself
# ---------------------------------------------------------------------------

# The router starts dnsmasq itself with a generated config (S41cheryl)
rm -f "$TARGET/etc/init.d/S80dnsmasq"

# No ifupdown DHCP on eth0: cheryl decides whether eth0 is LAN or uplink
if [ -f "$TARGET/etc/network/interfaces" ]; then
	printf 'auto lo\niface lo inet loopback\n' > "$TARGET/etc/network/interfaces"
fi

# ---------------------------------------------------------------------------
# 4. Passwords
# ---------------------------------------------------------------------------

# Admin password: the repo default, then your own from local.conf (not in
# git). Only hashes go into the image.
hash_pw() { printf 'cruise-wifi:%s' "$1" | sha256sum | cut -d' ' -f1; }
sed -i "s/@DEFAULT_ADMIN_SHA@/$(hash_pw cheryl-admin)/" "$TARGET/etc/cheryl/defaults.conf"
LOCAL_CONF="$(dirname "$0")/local.conf"
rm -f "$TARGET/etc/cheryl/local.conf"
if [ -f "$LOCAL_CONF" ]; then
	{
		echo "# Built in from board/cheryls-iphone/local.conf"
		grep -v '^ADMIN_PASSWORD=' "$LOCAL_CONF"
		pw=$(sh -c '. "$1"; printf %s "${ADMIN_PASSWORD:-}"' sh "$LOCAL_CONF")
		[ -n "$pw" ] && echo "ADMIN_PASS_SHA='$(hash_pw "$pw")'"
	} > "$TARGET/etc/cheryl/local.conf"
	chmod 600 "$TARGET/etc/cheryl/local.conf"
fi

# ---------------------------------------------------------------------------
# 5. Version stamp
# ---------------------------------------------------------------------------

# Version shown on the web page
EXT_DIR="$(dirname "$0")/../.."
VERSION="$(git -C "$EXT_DIR" describe --always --dirty 2>/dev/null || echo unknown)"
echo "$VERSION" > "$TARGET/etc/cheryl/version"
# OTA pulls only install releases built after this one
date +%s > "$TARGET/etc/cheryl/build-epoch"
