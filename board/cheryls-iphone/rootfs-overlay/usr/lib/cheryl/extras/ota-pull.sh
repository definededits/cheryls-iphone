# shellcheck shell=sh
# extras/ota-pull.sh: updates from GitHub releases.
#
# Every OTA_CHECK_HOURS, asks /usr/sbin/cheryl-ota (OTA package) whether a
# newer signed release exists, and installs it when OTA_PULL=auto.
#
# Switched on by OTA_PULL (off | check | auto). Sourced by /usr/sbin/cheryl-extras.
#
# Functions:
#   ota_tick            check if due; install if set to auto

ota_tick() {
	[ -x /usr/sbin/cheryl-ota ] || return 0
	case "$OTA_PULL" in check|auto) ;; *) return 0 ;; esac
	online || return 0
	last=$(cat "$RUN/ota-pull.checked" 2>/dev/null || echo 0)
	[ $(( $(now) - last )) -ge $(( ${OTA_CHECK_HOURS:-24} * 3600 )) ] || return 0
	now > "$RUN/ota-pull.checked"
	if /usr/sbin/cheryl-ota pull-check > /dev/null 2>&1 && [ "$OTA_PULL" = auto ]; then
		log "ota: installing the update found on $OTA_PULL_URL"
		/usr/sbin/cheryl-ota pull-install > /dev/null 2>&1
	fi
}
