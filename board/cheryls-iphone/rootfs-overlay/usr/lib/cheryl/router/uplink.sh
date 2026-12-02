# shellcheck shell=sh
# router/uplink.sh: the connection out to the hotel or ship network.
#
# wpa_supplicant (Wi-Fi uplink) or a cable, udhcpc for an address, MAC
# cloning, and the Ethernet management port. The DHCP and Wi-Fi event
# hooks it starts are in /usr/lib/cheryl/hooks/.
#
# Functions:
#   wpa_conf_seed       create an empty wpa_supplicant.conf on first boot
#   mac_apply           set UPLINK_MAC (or the real MAC) on the uplink
#   uplink_start        MAC, wpa_supplicant, DHCP client, then shaping
#   uplink_stop / uplink_restart
#   mgmt_start          DHCP address on the management port (Ethernet)
#
# Sourced by /usr/sbin/cheryl (after common.sh). Not run on its own.

wpa_conf_seed() {
	[ -s "$WPA_CONF" ] && return 0
	mkdir -p "$CONF_DIR"
	cat > "$WPA_CONF" <<-EOF
	ctrl_interface=$WPA_CTRL
	update_config=1
	country=$COUNTRY
	ap_scan=1
	EOF
	sync
}

# Apply UPLINK_MAC (or the hardware address) to the uplink interface.
mac_apply() {
	perm=$(iface_perm_mac "$UP_IF")
	want=${UPLINK_MAC:-$perm}
	cur=$(iface_mac "$UP_IF")
	[ "$want" = "$cur" ] && return 0
	ip link set "$UP_IF" down
	if ip link set "$UP_IF" address "$want"; then
		log "uplink $UP_IF MAC set to $want"
	else
		log "could not set uplink MAC to $want"
	fi
	ip link set "$UP_IF" up
}

uplink_start() {
	[ -n "$UP_IF" ] || { log "no uplink interface"; return 0; }
	iface_perm_mac "$UP_IF" > /dev/null
	mac_apply
	ip link set "$UP_IF" up
	echo 1 > "/proc/sys/net/ipv6/conf/$UP_IF/disable_ipv6" 2>/dev/null
	if [ "$UP_TYPE" = wifi ]; then
		wpa_conf_seed
		wpa_supplicant -B -i "$UP_IF" -D nl80211 -c "$WPA_CONF" \
			-P "$RUN/wpa_supplicant.pid"
		n=0
		while [ ! -S "$WPA_CTRL/$UP_IF" ] && [ $n -lt 20 ]; do
			usleep 250000
			n=$((n + 1))
		done
		wpa_cli -p "$WPA_CTRL" -i "$UP_IF" -B -P "$RUN/wpa_cli.pid" \
			-a /usr/lib/cheryl/hooks/wpa-action
	fi
	# -f in the background: never hold up boot waiting for a lease
	setsid udhcpc -f -i "$UP_IF" -R -t 4 -T 3 -A 5 -p "$RUN/udhcpc.pid" \
		-s /usr/lib/cheryl/hooks/udhcpc-uplink -x "hostname:$UPLINK_HOSTNAME" \
		< /dev/null > /dev/null 2>&1 &
	shaping_apply
}

uplink_stop() {
	autorate_stop
	kill_pidfile "$RUN/wpa_cli.pid"
	kill_pidfile "$RUN/udhcpc.pid"
	kill_pidfile "$RUN/wpa_supplicant.pid"
	usleep 300000
	if [ -n "$UP_IF" ]; then
		ip addr flush dev "$UP_IF" 2>/dev/null
		tc qdisc del dev "$UP_IF" root 2>/dev/null
		tc qdisc del dev "$UP_IF" ingress 2>/dev/null
	fi
	: > "$RUN/resolv.upstream"
	rm -f "$RUN/uplink.state"
}

uplink_restart() {
	uplink_stop
	uplink_start
	portal_kick
}

# --- Management port --------------------------------------------------------

mgmt_start() {
	[ -n "$MGMT_IF" ] || return 0
	pid_alive "$RUN/udhcpc-mgmt.pid" && return 0
	ip link set "$MGMT_IF" up
	echo 1 > "/proc/sys/net/ipv6/conf/$MGMT_IF/disable_ipv6" 2>/dev/null
	setsid udhcpc -f -i "$MGMT_IF" -t 4 -T 3 -A 10 -p "$RUN/udhcpc-mgmt.pid" \
		-s /usr/lib/cheryl/hooks/udhcpc-mgmt -x "hostname:$UPLINK_HOSTNAME" \
		< /dev/null > /dev/null 2>&1 &
}
