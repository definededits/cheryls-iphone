#!/bin/bash
# Buildroot post-image hook: assemble output/images/sdcard.img from the
# kernel, Pi firmware and root filesystem. Based on Buildroot's
# board/raspberrypi/post-image.sh.
#
# Without OTA (BR2_PACKAGE_CHERYL_OTA off):
#   p1 boot (FAT), p2 root (ext4, read-only), p3 data (ext4)
# With OTA:
#   p1 boot (FAT, kernel files per slot in a/ and b/), p2 root A, p3 root B,
#   p4 data. config.txt's os_prefix picks the slot; see docs/ota.md.
set -e

BOARD_DIR="$(dirname "$0")"
GENIMAGE_CFG="${BINARIES_DIR}/genimage.cfg"
GENIMAGE_TMP="${BUILD_DIR}/genimage.tmp"
FW="${BINARIES_DIR}/rpi-firmware"
KERNEL=$(sed -n 's/^kernel=//p' "${FW}/config.txt")

# --- Settings partition (empty; filled in on first boot) -------------------
"${BOARD_DIR}/image/mkdata.sh" "${BINARIES_DIR}/data.ext4"

# --- Boot partition and layout ----------------------------------------------
if grep -q '^BR2_PACKAGE_CHERYL_OTA=y' "${BR2_CONFIG}"; then
	# Kernel files for one slot, used for the initial image (a/ and b/)
	# and shipped by scripts/ota/push.sh in updates (ota-boot/)
	stage_slot() { # stage_slot DIR
		rm -rf "$1"
		mkdir -p "$1"
		cp "${BINARIES_DIR}/${KERNEL}" "${BINARIES_DIR}"/*.dtb "$1/"
		cp -r "${FW}/overlays" "$1/"
	}
	OTA_BOOT="${BINARIES_DIR}/ota-boot"
	stage_slot "${OTA_BOOT}"
	cp "${BOARD_DIR}/boot/cmdline-ota.txt.in" "${OTA_BOOT}/cmdline.txt.in"

	BOOTFS="${BINARIES_DIR}/bootfs"
	rm -rf "${BOOTFS}"
	mkdir -p "${BOOTFS}"
	cp "${FW}/bootcode.bin" "${FW}"/start*.elf "${FW}"/fixup*.dat "${BOOTFS}/"
	{
		cat "${FW}/config.txt"
		echo
		echo "# OTA: hardware watchdog, and the committed system slot."
		echo "# tryboot.txt (same, other slot) is used for one boot after an update."
		echo "dtparam=watchdog=on"
		echo "os_prefix=a/"
	} > "${BOOTFS}/config.txt"
	for s in a b; do
		stage_slot "${BOOTFS}/$s"
		[ $s = a ] && dev=/dev/mmcblk0p2 || dev=/dev/mmcblk0p3
		sed -e "s:@ROOT@:$dev:" -e "s:@SLOT@:$s:" "${BOARD_DIR}/boot/cmdline-ota.txt.in" \
			> "${BOOTFS}/$s/cmdline.txt"
	done
	cp "${BOARD_DIR}/image/genimage-ota.cfg" "${GENIMAGE_CFG}"
else
	# Plain layout: every firmware file plus the kernel in the FAT root
	FILES=()
	for i in "${BINARIES_DIR}"/*.dtb "${FW}"/*; do
		FILES+=( "${i#${BINARIES_DIR}/}" )
	done
	FILES+=( "${KERNEL}" )
	BOOT_FILES=$(printf '\\t\\t\\t"%s",\\n' "${FILES[@]}")
	sed "s|#BOOT_FILES#|${BOOT_FILES}|" "${BOARD_DIR}/image/genimage.cfg.in" > "${GENIMAGE_CFG}"
fi

# --- Write the image ---------------------------------------------------------
trap 'rm -rf "${ROOTPATH_TMP}"' EXIT
ROOTPATH_TMP="$(mktemp -d)"
rm -rf "${GENIMAGE_TMP}"

genimage \
	--rootpath "${ROOTPATH_TMP}" \
	--tmppath "${GENIMAGE_TMP}" \
	--inputpath "${BINARIES_DIR}" \
	--outputpath "${BINARIES_DIR}" \
	--config "${GENIMAGE_CFG}"
