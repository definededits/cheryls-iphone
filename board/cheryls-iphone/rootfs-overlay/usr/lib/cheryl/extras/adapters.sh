# shellcheck shell=sh
# extras/adapters.sh: put things back after a USB adapter drops out.
#
# A USB Wi-Fi adapter can fall off the bus and come back (a power dip
# does it: the Pi logs "Undervoltage detected" and the mt76x2u driver
# logs "MAC error detected"). The kernel then makes a new interface under
# the same name, and everything set on the old one is gone:
#
#   uplink   the cloned MAC (UPLINK_MAC), CAKE and the download IFB
#            redirect. wpa_supplicant rejoins by itself, so it looks
#            online, but with the adapter's own MAC and no fair sharing.
#   AP       hostapd stops serving, so the network disappears.
#
# Always on (not a setting): it only acts when something is missing for
# two ticks in a row, then restarts just that part, at most once a minute.
#
# Sourced by /usr/sbin/cheryl-extras, after autoreconnect.sh (it uses
# wd_strike / wd_clear from there).
#
# Functions:
#   adapters_tick       check the AP and the uplink, restart what's broken
#   adapters_uplink_ok  uplink still has its MAC and CAKE
#   adapters_ap_ok      hostapd running and the interface still an AP
#   adapters_fix ROLE   restart ROLE, unless it was restarted < 1 min ago

adapters_uplink_ok() {
	iface_exists "$UP_IF" || return 0 # gone for now; check when it's back
	tc qdisc show dev "$UP_IF" root 2>/dev/null | grep -q cake || return 1
	if [ -n "$UPLINK_MAC" ]; then
		want=$(echo "$UPLINK_MAC" | tr 'A-F' 'a-f')
		[ "$(iface_mac "$UP_IF")" = "$want" ] || return 1
	fi
	return 0
}

adapters_ap_ok() {
	iface_exists "$AP_IF" || return 0
	pid_alive "$RUN/hostapd.pid" || return 1
	iw dev "$AP_IF" info 2>/dev/null | grep -q 'type AP'
}

adapters_fix() { # adapters_fix ap|uplink
	up=$(cut -d. -f1 /proc/uptime)
	if [ -f "$RUN/adapters.$1" ]; then
		[ $((up - $(cat "$RUN/adapters.$1"))) -ge 60 ] || return 0
	fi
	echo "$up" > "$RUN/adapters.$1"
	log "adapter check: the $1 adapter lost its setup (USB reset?), restarting the $1"
	/usr/sbin/cheryl "$1" restart > /dev/null 2>&1
}

adapters_tick() {
	if [ -n "$AP_IF" ] && grep -q "AP_STATE='up'" "$RUN/ap.state" 2>/dev/null; then
		if adapters_ap_ok; then
			wd_clear ap-lost
		elif [ "$(wd_strike ap-lost)" -ge 2 ]; then
			wd_clear ap-lost
			adapters_fix ap
		fi
	fi
	if [ -n "$UP_IF" ]; then
		if adapters_uplink_ok; then
			wd_clear uplink-lost
		elif [ "$(wd_strike uplink-lost)" -ge 2 ]; then
			wd_clear uplink-lost
			adapters_fix uplink
		fi
	fi
}
