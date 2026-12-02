################################################################################
#
# cheryl-ota
#
################################################################################

CHERYL_OTA_VERSION = 1.0
CHERYL_OTA_SITE = $(BR2_EXTERNAL_CHERYLS_IPHONE_PATH)/package/cheryl-ota/src
CHERYL_OTA_SITE_METHOD = local
CHERYL_OTA_LICENSE = MIT

define CHERYL_OTA_BUILD_CMDS
	$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_LDFLAGS) \
		-o $(@D)/cheryl-reboot $(@D)/cheryl-reboot.c
endef

# Public keys allowed to push updates: board/cheryls-iphone/ota/authorized_keys
# (not in git; scripts/ota-setup-key.sh creates it from your ~/.ssh key).
CHERYL_OTA_KEYS = $(BR2_EXTERNAL_CHERYLS_IPHONE_PATH)/board/cheryls-iphone/ota/authorized_keys
# Public half of the release signing key (scripts/ota-release.sh makes it)
CHERYL_OTA_SIGNING_PUB = $(BR2_EXTERNAL_CHERYLS_IPHONE_PATH)/board/cheryls-iphone/ota/signing.pub

define CHERYL_OTA_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/cheryl-reboot $(TARGET_DIR)/usr/sbin/cheryl-reboot
	$(INSTALL) -D -m 0755 $(@D)/cheryl-ota $(TARGET_DIR)/usr/sbin/cheryl-ota
	$(INSTALL) -D -m 0755 $(@D)/S03ota $(TARGET_DIR)/etc/init.d/S03ota
	$(INSTALL) -D -m 0755 $(@D)/S98ota $(TARGET_DIR)/etc/init.d/S98ota
	$(INSTALL) -D -m 0644 $(@D)/ota.conf $(TARGET_DIR)/etc/cheryl/ota.conf
	if [ -f $(CHERYL_OTA_SIGNING_PUB) ]; then \
		$(INSTALL) -D -m 0644 $(CHERYL_OTA_SIGNING_PUB) \
			$(TARGET_DIR)/etc/cheryl/ota_signing.pub; \
	fi
	if [ -f $(CHERYL_OTA_KEYS) ]; then \
		$(INSTALL) -D -m 0644 $(CHERYL_OTA_KEYS) \
			$(TARGET_DIR)/etc/cheryl/ota_authorized_keys; \
	fi
endef

$(eval $(generic-package))
