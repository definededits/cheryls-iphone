#!/bin/sh
# Boot the QEMU test image. Console on this terminal (Ctrl-A X to quit).
#
#   Web page  http://localhost:8088
#   SSH       ssh -p 2222 root@localhost  (after adding a key to
#             /data/ssh/authorized_keys from the console)
#
# Env: O (build dir, default output-qemu), DISK (disk image to use, default
# a copy at $O/images/disk-run.img so the pristine image stays clean),
# APPEND (extra kernel arguments), NOGRAPHIC_ARGS.
set -e
TOP=$(cd "$(dirname "$0")/../.." && pwd)
O=${O:-$TOP/output-qemu}
IMG=$O/images
QEMU=$O/host/bin/qemu-system-arm
[ -x "$QEMU" ] || QEMU=$(command -v qemu-system-arm)
[ -f "$IMG/zImage" ] || { echo "No QEMU build in $O. Run: make qemu" >&2; exit 1; }

DISK=${DISK:-$IMG/disk-run.img}
[ -f "$DISK" ] || cp "$IMG/disk.img" "$DISK"
WEB_PORT=${WEB_PORT:-8088}
SSH_PORT=${SSH_PORT:-2222}

# A/B (OTA) image: let the firmware stand-in pick the slot and kernel
if [ -f "$IMG/ota-layout" ]; then
	once=''
	case "${QEMU_EXTRA:-}" in *-no-reboot*) once=--once ;; esac
	exec python3 "$TOP/scripts/qemu/pi-firmware.py" --disk "$DISK" --host-bin "$O/host/bin" \
		--append "${APPEND:-}" --web-port "$WEB_PORT" --ssh-port "$SSH_PORT" $once
fi

exec "$QEMU" -M virt -cpu max -smp 2 -m 512 -nographic \
	-kernel "$IMG/zImage" \
	-append "root=/dev/vda1 rootfstype=ext4 rootwait ro console=ttyAMA0 cheryl.data=/dev/vda2 ${APPEND:-}" \
	-drive file="$DISK",if=none,format=raw,id=hd0 -device virtio-blk-device,drive=hd0 \
	-netdev user,id=mgmt,hostfwd=tcp:127.0.0.1:$WEB_PORT-:80,hostfwd=tcp:127.0.0.1:$SSH_PORT-:22 \
	-device virtio-net-device,netdev=mgmt \
	-device virtio-rng-device \
	${QEMU_EXTRA:-}
