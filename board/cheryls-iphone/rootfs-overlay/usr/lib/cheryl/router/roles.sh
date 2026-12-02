# shellcheck shell=sh
# router/roles.sh: decide which interface does which job.
#
# Reads AP_IFACE, UPLINK_IFACE, MGMT_IFACE, ETH_LAN from the settings and
# writes the answer to /run/cheryl/roles as AP_IF, UP_IF, UP_TYPE,
# LAN_PORTS and MGMT_IF. Everything else reads those.
#
# Functions:
#   wait_for_adapters   at boot, give USB adapters time to appear
#   roles_assign        pick AP, uplink, LAN ports and mgmt port; save them
#
# Sourced by /usr/sbin/cheryl (after common.sh). Not run on its own.

wait_for_adapters() {
	# Both roles pinned to interface names: nothing to wait for
	case "$AP_IFACE$UPLINK_IFACE" in
		*usb*|*builtin*) ;;
		*) [ -n "$AP_IFACE" ] && [ -n "$UPLINK_IFACE" ] && return 0 ;;
	esac
	want=$EXPECTED_ADAPTERS
	n=0
	while [ "$n" -lt "$ADAPTER_WAIT" ]; do
		[ "$(wifi_external | wc -l)" -ge "$want" ] && return 0
		# Roles named by kind: one USB adapter plus the built-in radio is enough
		case "$AP_IFACE$UPLINK_IFACE" in
			*usb*) [ "$(wifi_external | wc -l)" -ge 1 ] && [ -n "$(wifi_onboard)" ] && return 0 ;;
		esac
		sleep 1
		n=$((n + 1))
	done
	log "found $(wifi_external | wc -l) of $EXPECTED_ADAPTERS USB Wi-Fi adapters after ${ADAPTER_WAIT}s"
}

roles_assign() {
	ap=''
	up=''
	up_type=wifi
	ext=$(wifi_external)
	onb=$(wifi_onboard)

	# AP_IFACE / UPLINK_IFACE may name an interface, or a kind of radio:
	# "builtin" (the Pi's own Wi-Fi) or "usb" (first USB adapter), which
	# stays right even if the wlanN numbering changes between boots
	pick() { # pick KIND EXCLUDE
		case "$1" in
			builtin) list=$onb ;;
			usb) list=$ext ;;
			*) echo "$1"; return ;;
		esac
		for i in $list; do
			[ "$i" = "$2" ] && continue
			echo "$i"
			return
		done
	}
	AP_IFACE=$(pick "$AP_IFACE" '')

	if [ "$AP_IFACE" = none ]; then
		ap=''
	elif [ -n "$AP_IFACE" ]; then
		iface_exists "$AP_IFACE" && ap=$AP_IFACE
	else
		ap=$(echo "$ext" | sed -n 1p)
		[ -z "$ap" ] && ap=$(echo "$onb" | sed -n 1p)
	fi

	# Uplink: a second USB adapter, else Ethernet if a cable is plugged in,
	# else the built-in Wi-Fi, else Ethernet anyway
	eth_link=0
	[ "$(cat /sys/class/net/eth0/carrier 2>/dev/null)" = 1 ] && [ "$MGMT_IFACE" != eth0 ] && eth_link=1
	UPLINK_IFACE=$(pick "$UPLINK_IFACE" "$ap")
	if [ -n "$UPLINK_IFACE" ]; then
		iface_exists "$UPLINK_IFACE" && up=$UPLINK_IFACE
	else
		for i in $ext; do
			[ "$i" = "$ap" ] && continue
			up=$i
			break
		done
		[ -z "$up" ] && [ $eth_link = 1 ] && up=eth0
		if [ -z "$up" ]; then
			for i in $onb; do
				[ "$i" = "$ap" ] && continue
				up=$i
				break
			done
		fi
	fi
	if [ -n "$up" ] && ! iface_is_wifi "$up"; then
		up_type=wired
	fi
	if [ -z "$up" ] && iface_exists eth0 && [ "$MGMT_IFACE" != eth0 ]; then
		up=eth0
		up_type=wired
	fi

	# Ethernet that isn't the uplink is a management port by default: an
	# address from whatever it's plugged into, nothing routed or bridged.
	# Bridging it into the LAN (ETH_LAN=1) would put our DHCP server on
	# that network, so it's only for a cable straight to your own device.
	lan_ports=''
	mgmt=$MGMT_IFACE
	if iface_exists eth0 && [ "$up" != eth0 ] && [ "$MGMT_IFACE" != eth0 ]; then
		if [ "$ETH_LAN" = 1 ]; then
			lan_ports=eth0
		elif [ -z "$mgmt" ]; then
			mgmt=eth0
		fi
	fi

	{
		echo "AP_IF='$ap'"
		echo "UP_IF='$up'"
		echo "UP_TYPE='$up_type'"
		echo "LAN_PORTS='$lan_ports'"
		echo "MGMT_IF='$mgmt'"
	} > "$RUN/roles"
	AP_IF=$ap UP_IF=$up UP_TYPE=$up_type LAN_PORTS=$lan_ports MGMT_IF=$mgmt
	log "roles: ap=${ap:-none} uplink=${up:-none} ($up_type) lan-ports=${LAN_PORTS:-none} mgmt=${MGMT_IF:-none}"
}
