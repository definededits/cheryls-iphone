# Thin wrapper around Buildroot so the build lives in output/ and
# downloads in dl/, both outside the buildroot submodule.
#
#   make            configure (first time) and build sdcard.img
#   make menuconfig any Buildroot target is passed through
#   make savedefconfig  write config changes back to configs/

TOP     := $(CURDIR)
BR_DIR  := $(TOP)/buildroot
O       ?= $(TOP)/output
DEFCONFIG := cheryls_iphone_defconfig

export BR2_DL_DIR ?= $(TOP)/dl

BR_MAKE = $(MAKE) -C $(BR_DIR) BR2_EXTERNAL=$(TOP) O=$(O)

.DEFAULT_GOAL := all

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

.PHONY: all defconfig savedefconfig
