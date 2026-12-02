#!/bin/sh
# Push the current build to a running router over SSH and switch to it.
# See docs/ota.md.
#
#   scripts/ota/push.sh [options] HOST
#
#   -O DIR        build directory (default: output, or $O)
#   -p PORT       SSH port (default 22; QEMU uses 2222)
#   --no-activate write the update but don't reboot into it
#   --direct      for firmware without tryboot: switch slots for good
#                 before rebooting (rollback still happens if the health
#                 check fails, but not after a hang)
#   --test-fail   make the trial boot fail its health check (tests rollback)
#   --test-hang   make the trial boot never confirm (tests rollback)
#   --no-wait     don't wait for the result after rebooting
#
# The router must accept your SSH key (scripts/ota/setup-key.sh) and be
# reachable: over its own Wi-Fi, or from the uplink side in debug mode
# (a cheryl-debug file on the boot partition).
set -eu

TOP=$(cd "$(dirname "$0")/../.." && pwd)
O=${O:-$TOP/output}
PORT=22
ACTIVATE=1
WAIT=1
ACT_ARGS=''
while [ $# -gt 1 ]; do
	case "$1" in
		-O) O=$2; shift ;;
		-p) PORT=$2; shift ;;
		--no-activate) ACTIVATE=0 ;;
		--no-wait) WAIT=0 ;;
		--direct|--test-fail|--test-hang) ACT_ARGS="$ACT_ARGS $1" ;;
		*) echo "unknown option $1" >&2; exit 2 ;;
	esac
	shift
done
HOST=${1:?usage: $0 [options] HOST}
IMG=$O/images
ROOTFS=$IMG/rootfs.ext4
[ -d "$IMG/ota-boot" ] || { echo "$IMG has no ota-boot/: build with BR2_PACKAGE_CHERYL_OTA=y" >&2; exit 1; }

SSH_OPTS=${OTA_SSH_OPTS:--o StrictHostKeyChecking=accept-new}
# Keepalives: the router reboots mid-session, and without them ssh would
# wait forever on the dead connection
pi() { ssh -p "$PORT" $SSH_OPTS -o ConnectTimeout=10 -o ServerAliveInterval=5 \
	-o ServerAliveCountMax=3 "root@$HOST" "$@"; }

VERSION="$(git -C "$TOP" describe --always --dirty 2>/dev/null || echo unknown)-$(date +%Y%m%d%H%M)"
SIZE=$(stat -L -c %s "$ROOTFS")
SHA=$(sha256sum "$ROOTFS" | cut -d' ' -f1)

echo "== Router state"
pi cheryl-ota prepare
eval "$(pi cheryl-ota prepare)"
[ "$SIZE" -le "$TARGET_SIZE" ] || { echo "rootfs ($SIZE) is bigger than slot $TARGET ($TARGET_SIZE)" >&2; exit 1; }

echo "== Writing system to slot $TARGET ($((SIZE / 1048576)) MB, version $VERSION)"
gzip -1 -c "$ROOTFS" | pi cheryl-ota write-root "$SHA" "$SIZE" "$VERSION"

echo "== Writing kernel files for slot $TARGET"
tar -C "$IMG/ota-boot" -cf - . | pi cheryl-ota write-boot

[ $ACTIVATE = 1 ] || { echo "Written. Activate with: ssh root@$HOST cheryl-ota activate"; exit 0; }

echo "== Rebooting into slot $TARGET"
pi cheryl-ota activate $ACT_ARGS || true

[ $WAIT = 1 ] || exit 0
echo "== Waiting for the result (up to 5 minutes)"
sleep 20
end=$(( $(date +%s) + 300 ))
while [ "$(date +%s)" -lt "$end" ]; do
	st=$(pi cheryl-ota status 2>/dev/null) || { sleep 5; continue; }
	case "$st" in
		*state_RESULT=ok*)
			echo "$st" | grep -E '^(running|committed|running_version)='
			echo "UPDATED: slot $TARGET is running and committed"
			exit 0 ;;
		*state_RESULT=rolled-back*)
			echo "$st" | grep -E '^(running|committed|state_REASON)='
			echo "ROLLED BACK"
			exit 3 ;;
	esac
	sleep 5
done
echo "No result after 5 minutes. If the router hung, power-cycle it: it comes back on the old slot." >&2
exit 4
