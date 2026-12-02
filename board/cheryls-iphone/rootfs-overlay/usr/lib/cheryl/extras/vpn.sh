# shellcheck shell=sh
# extras/vpn.sh: VPN home (WireGuard).
#
# Sends all LAN traffic through a WireGuard tunnel (config pasted on the
# page, saved in /data/cheryl/wg0.conf). Only while online, so a captive
# portal can still be reached directly.
#
# Switched on by VPN_ENABLE. Sourced by /usr/sbin/cheryl-extras.
#
# Functions:
#   vpn_up / vpn_down   build or tear down wg0, routes, rules and DNS
#   vpn_status          state line for `cheryl status`
#   vpn_tick            bring the tunnel up or down to match the setting
#   vpn_field, vpn_is_up   small helpers

VPN_CONF=$CONF_DIR/wg0.conf
VPN_TABLE=51820

vpn_field() { # vpn_field KEY -> value from the [Interface] section
	awk -v k="$1" -F '=' '
		/^\[/ { sec = $0; next }
		sec == "[Interface]" { key = $1; gsub(/[ \t]/, "", key); if (key == k) { sub(/^[^=]*=[ \t]*/, ""); print; exit } }' "$VPN_CONF"
}

vpn_is_up() { ip link show wg0 > /dev/null 2>&1; }

vpn_up() {
	[ -s "$VPN_CONF" ] || { echo "no VPN configuration"; return 1; }
	vpn_is_up && vpn_down quiet
	addr=$(vpn_field Address | cut -d, -f1 | tr -d ' ')
	dns=$(vpn_field DNS | cut -d, -f1 | tr -d ' ')
	mtu=$(vpn_field MTU)
	[ -n "$addr" ] || { echo "VPN configuration has no Address"; return 1; }
	modprobe -q wireguard
	ip link add wg0 type wireguard || return 1
	# wg setconf takes only WireGuard's own keys: drop Address, DNS, MTU...
	grep -viE '^[[:space:]]*(Address|DNS|MTU|Table|PreUp|PostUp|PreDown|PostDown|SaveConfig)[[:space:]]*=' \
		"$VPN_CONF" > "$RUN/wg0.setconf"
	if ! wg setconf wg0 "$RUN/wg0.setconf"; then
		rm -f "$RUN/wg0.setconf"
		ip link del wg0
		echo "VPN configuration rejected by wg"
		return 1
	fi
	rm -f "$RUN/wg0.setconf"
	ip addr add "$addr" dev wg0
	# Replies come back on wg0 from addresses the main table routes via the
	# uplink; strict reverse-path filtering (the Pi kernel's default)
	# would drop them. Loose mode still drops spoofed, unroutable sources.
	echo 2 > /proc/sys/net/ipv4/conf/all/rp_filter
	echo 2 > /proc/sys/net/ipv4/conf/wg0/rp_filter
	# Ship and hotel links often have a smaller MTU than a home line
	ip link set wg0 mtu "${mtu:-1380}" up
	# Only traffic from the router's Wi-Fi goes through the tunnel; the
	# router's own traffic (portal checks, the tunnel itself) stays direct
	ip route replace default dev wg0 table $VPN_TABLE
	ip rule del pref 100 2>/dev/null
	ip rule add from "$(lan_prefix "$LAN_IP").0/24" lookup $VPN_TABLE pref 100
	# dnsmasq asks the VPN's DNS server on behalf of the LAN: send that
	# through the tunnel too, so lookups don't leak to the hotel
	# (Never when the DNS server is the VPN server itself: its address must
	# stay on the uplink, or the tunnel's own packets would loop into wg0.)
	ep=$(wg show wg0 endpoints 2>/dev/null | awk '{ sub(/:[0-9]+$/, "", $2); print $2; exit }')
	if [ -n "$dns" ] && [ "$dns" != "$ep" ]; then
		ip route replace "$dns/32" dev wg0
	fi
	echo "VPN_UP='1' VPN_DNS='$dns' VPN_SINCE='$(now)'" > "$RUN/vpn.state"
	/usr/sbin/cheryl firewall
	/usr/sbin/cheryl dns
	log "vpn: tunnel up"
}

vpn_down() {
	dns=$(sed -n "s/.*VPN_DNS='\([0-9.]*\)'.*/\1/p" "$RUN/vpn.state" 2>/dev/null)
	[ -n "$dns" ] && ip route del "$dns/32" dev wg0 2>/dev/null
	ip rule del pref 100 2>/dev/null
	ip route flush table $VPN_TABLE 2>/dev/null
	ip link del wg0 2>/dev/null
	rm -f "$RUN/vpn.state"
	if [ "$1" != quiet ]; then
		/usr/sbin/cheryl firewall
		/usr/sbin/cheryl dns
		log "vpn: tunnel down"
	fi
}

vpn_status() {
	if vpn_is_up; then
		hs=$(wg show wg0 latest-handshakes 2>/dev/null | awk '{ print $2; exit }')
		ep=$(wg show wg0 endpoints 2>/dev/null | awk '{ print $2; exit }')
		age=-1
		[ -n "$hs" ] && [ "$hs" != 0 ] && age=$(( $(now) - hs ))
		echo "VPN_STATE='up' VPN_HANDSHAKE_AGE='$age' VPN_ENDPOINT='$ep'"
	elif [ "$VPN_ENABLE" = 1 ]; then
		if [ -s "$VPN_CONF" ]; then
			echo "VPN_STATE='waiting' VPN_HANDSHAKE_AGE='-1' VPN_ENDPOINT=''"
		else
			echo "VPN_STATE='no-config' VPN_HANDSHAKE_AGE='-1' VPN_ENDPOINT=''"
		fi
	else
		echo "VPN_STATE='off' VPN_HANDSHAKE_AGE='-1' VPN_ENDPOINT=''"
	fi
}

vpn_tick() {
	if [ "$VPN_ENABLE" != 1 ] || [ ! -s "$VPN_CONF" ]; then
		vpn_is_up && vpn_down
		return 0
	fi
	# Behind a captive portal the tunnel can't connect, and your phone has
	# to reach the login page directly: keep it down until we're online
	if online; then
		vpn_is_up || vpn_up > /dev/null
	else
		vpn_is_up && vpn_down
	fi
}
