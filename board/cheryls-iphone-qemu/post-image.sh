#!/bin/sh
# Build images/disk.img for QEMU.
#   Without OTA: vda1 root (read-only), vda2 data.
#   With OTA:    vda1 boot (FAT: config.txt, a/ and b/ with zImage and
#                cmdline.txt), vda2 root A, vda3 root B, vda4 data.
#                scripts/qemu-fw.py plays the Pi firmware's part.
set -e
BOARD_DIR="$(dirname "$0")"
GENIMAGE_TMP="${BUILD_DIR}/genimage.tmp"

"${BOARD_DIR}/../cheryls-iphone/mkdata.sh" "${BINARIES_DIR}/data.ext4"

CFG="${BOARD_DIR}/genimage.cfg"
rm -f "${BINARIES_DIR}/ota-layout"
if grep -q '^BR2_PACKAGE_CHERYL_OTA=y' "${BR2_CONFIG}"; then
	OTA_BOOT="${BINARIES_DIR}/ota-boot"
	rm -rf "${OTA_BOOT}"
	mkdir -p "${OTA_BOOT}"
	cp "${BINARIES_DIR}/zImage" "${OTA_BOOT}/"
	cp "${BOARD_DIR}/cmdline-ota.txt.in" "${OTA_BOOT}/cmdline.txt.in"

	BOOTFS="${BINARIES_DIR}/bootfs"
	rm -rf "${BOOTFS}"
	mkdir -p "${BOOTFS}"
	printf '# Read by scripts/qemu-fw.py, standing in for the Pi firmware\nos_prefix=a/\n' \
		> "${BOOTFS}/config.txt"
	for s in a b; do
		mkdir -p "${BOOTFS}/$s"
		cp "${BINARIES_DIR}/zImage" "${BOOTFS}/$s/"
		[ $s = a ] && dev=/dev/vda2 || dev=/dev/vda3
		sed -e "s:@ROOT@:$dev:" -e "s:@SLOT@:$s:" "${BOARD_DIR}/cmdline-ota.txt.in" \
			> "${BOOTFS}/$s/cmdline.txt"
	done
	CFG="${BOARD_DIR}/genimage-ota.cfg"
	touch "${BINARIES_DIR}/ota-layout"
fi

ROOTPATH_TMP="$(mktemp -d)"
trap 'rm -rf "${ROOTPATH_TMP}"' EXIT
rm -rf "${GENIMAGE_TMP}"
genimage \
	--rootpath "${ROOTPATH_TMP}" \
	--tmppath "${GENIMAGE_TMP}" \
	--inputpath "${BINARIES_DIR}" \
	--outputpath "${BINARIES_DIR}" \
	--config "${CFG}"
