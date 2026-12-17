# shellcheck shell=sh
# extras/autoreconnect.sh: uplink watchdog.
#
# Every 20 s tick it checks the Wi-Fi uplink step by step (associated?
# got an address? online?) and counts "strikes". Enough strikes in a row
# and it rescans, renews the DHCP lease or restarts the uplink.
#
# Switched on by AUTORECONNECT_ENABLE. Sourced by /usr/sbin/cheryl-extras.
#
# Functions:
#   watchdog_tick       one check; acts when a problem has lasted long enough
#   wd_strike / wd_clear   count / reset consecutive bad ticks

# Strikes: consecutive 20 s ticks something has been wrong
wd_strike() { # wd_strike NAME -> prints the new count
	n=$(( $(cat "$RUN/wd.$1" 2>/dev/null || echo 0) + 1 ))
	echo $n > "$RUN/wd.$1"
	echo $n
}
wd_clear() { rm -f "$RUN/wd.$1"; }

watchdog_tick() {
	[ "$AUTORECONNECT_ENABLE" = 1 ] || return 0
	[ "$UP_TYPE" = wifi ] && [ -n "$UP_IF" ] || return 0
	grep -q '^network=' "$WPA_CONF" 2>/dev/null || return 0
	if ! pid_alive "$RUN/wpa_supplicant.pid"; then
		log "auto-reconnect: wpa_supplicant isn't running, restarting the uplink"
		/usr/sbin/cheryl uplink restart
		return 0
	fi
	st=$(wpa_cli -p "$WPA_CTRL" -i "$UP_IF" status 2>/dev/null | sed -n 's/^wpa_state=//p')
	if [ "$st" != COMPLETED ]; then
		n=$(wd_strike assoc)
		# wpa_supplicant can be wrong about it (see etc/modprobe.d/
		# brcmfmac.conf). Never cut a link that still works.
		if [ "$n" -ge 3 ] && [ "$(/usr/sbin/cheryl portal check)" = online ]; then
			wd_clear assoc
			return 0
		fi
		if [ "$n" = 3 ]; then
			log "auto-reconnect: not associated for 1 min ($st), rescanning"
			wpa_cli -p "$WPA_CTRL" -i "$UP_IF" reassociate > /dev/null
		elif [ "$n" -ge 6 ]; then
			log "auto-reconnect: still not associated after 2 min, restarting the uplink"
			wd_clear assoc
			/usr/sbin/cheryl uplink restart
		fi
		return 0
	fi
	wd_clear assoc
	if [ ! -s "$RUN/uplink.state" ]; then
		n=$(wd_strike addr)
		if [ "$n" -ge 3 ]; then
			log "auto-reconnect: associated but no address for 1 min, asking for a new lease"
			wd_clear addr
			pid=$(cat "$RUN/udhcpc.pid" 2>/dev/null)
			[ -n "$pid" ] && kill -USR2 "$pid" 2>/dev/null && usleep 200000 && kill -USR1 "$pid" 2>/dev/null
		fi
		return 0
	fi
	wd_clear addr
	state=$(sed -n "s/^STATE='\(.*\)'/\1/p" "$RUN/portal.state" 2>/dev/null)
	if [ "$state" = offline ]; then
		n=$(wd_strike offline)
		if [ "$n" -ge 9 ]; then
			log "auto-reconnect: connected but no internet for 3 min, reconnecting"
			wd_clear offline
			wpa_cli -p "$WPA_CTRL" -i "$UP_IF" reassociate > /dev/null
		fi
	else
		wd_clear offline
	fi
}
