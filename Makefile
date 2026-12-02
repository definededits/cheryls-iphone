# Thin wrapper around Buildroot so the build lives in output/ and
# downloads in dl/, both outside the buildroot submodule.
#
# Pi image
#   make                configure (first time) and build sdcard.img
#   make menuconfig     any Buildroot target is passed through
#   make savedefconfig  write config changes back to configs/
#
# Testing without a Pi (QEMU)
#   make qemu           build the QEMU test image into output-qemu/
#   make qemu-run       boot it (web page on http://localhost:8088)
#   make qemu-test      boot it three times and run the on-device self-test
#   make qemu-ota-test  push updates to it and check commit and rollback
#
# Updating a running router: scripts/ota/push.sh (see docs/ota.md)

# ---------------------------------------------------------------------------
# Where things go
# ---------------------------------------------------------------------------

TOP     := $(CURDIR)
BR_DIR  := $(TOP)/buildroot
O       ?= $(TOP)/output
DEFCONFIG ?= cheryls_iphone_defconfig
QEMU_O  ?= $(TOP)/output-qemu

export BR2_DL_DIR ?= $(TOP)/dl

BR_MAKE = $(MAKE) -C $(BR_DIR) BR2_EXTERNAL=$(TOP) O=$(O)

.DEFAULT_GOAL := all

# ---------------------------------------------------------------------------
# Pi image (and anything else Buildroot understands)
# ---------------------------------------------------------------------------

$(BR_DIR)/Makefile:
	git -C $(TOP) submodule update --init buildroot

$(O)/.config: $(BR_DIR)/Makefile
	$(BR_MAKE) $(DEFCONFIG)

all: $(O)/.config
	$(BR_MAKE)

defconfig: $(BR_DIR)/Makefile
	$(BR_MAKE) $(DEFCONFIG)

savedefconfig: $(O)/.config
	$(BR_MAKE) savedefconfig BR2_DEFCONFIG=$(TOP)/configs/$(DEFCONFIG)

%: $(BR_DIR)/Makefile
	$(BR_MAKE) $@

# ---------------------------------------------------------------------------
# QEMU test image and tests
# ---------------------------------------------------------------------------

qemu:
	$(MAKE) O=$(QEMU_O) DEFCONFIG=cheryls_iphone_qemu_defconfig all

qemu-run:
	O=$(QEMU_O) $(TOP)/scripts/qemu/run.sh

qemu-test:
	O=$(QEMU_O) $(TOP)/scripts/qemu/test.sh

qemu-ota-test:
	O=$(QEMU_O) python3 $(TOP)/scripts/qemu/ota-test.py

.PHONY: all defconfig savedefconfig qemu qemu-run qemu-test qemu-ota-test
