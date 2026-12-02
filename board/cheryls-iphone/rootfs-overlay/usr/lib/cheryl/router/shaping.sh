# shellcheck shell=sh
# router/shaping.sh: fair sharing of the uplink with CAKE.
#
# Upload is shaped on the uplink itself, download on an IFB device the
# uplink's incoming traffic is redirected through. In auto mode
# /usr/sbin/cheryl-autorate keeps adjusting the limits.
#
# Functions:
#   shaping_apply       put CAKE on the uplink (upload) and the IFB (download)
#   autorate_stop       stop cheryl-autorate if it is running
#
# Sourced by /usr/sbin/cheryl (after common.sh). Not run on its own.

shaping_apply() {
	[ -n "$UP_IF" ] || return 0
	iface_exists "$UP_IF" || return 0
	autorate_stop
	bw_up=unlimited
	bw_down=unlimited
	if [ "$SHAPE_MODE" = auto ]; then
		# Start in the middle; cheryl-autorate moves it from there
		bw_up="bandwidth $((AUTO_MAX_UP_KBIT / 2))kbit"
		bw_down="bandwidth $((AUTO_MAX_DOWN_KBIT / 2))kbit"
	else
		[ "${SHAPE_UP_KBIT:-0}" -gt 0 ] 2>/dev/null && bw_up="bandwidth ${SHAPE_UP_KBIT}kbit"
		[ "${SHAPE_DOWN_KBIT:-0}" -gt 0 ] 2>/dev/null && bw_down="bandwidth ${SHAPE_DOWN_KBIT}kbit"
	fi

	# Upload: share fairly between LAN hosts (nat = look through NAT)
	tc qdisc replace dev "$UP_IF" root cake $bw_up besteffort dual-srchost nat ||
		log "CAKE egress failed on $UP_IF"

	# Download: redirect ingress through an IFB so CAKE can shape it
	modprobe -q ifb numifbs=0 2>/dev/null
	iface_exists "$IFB" || ip link add "$IFB" type ifb
	ip link set "$IFB" up
	tc qdisc del dev "$UP_IF" ingress 2>/dev/null
	tc qdisc add dev "$UP_IF" handle ffff: ingress &&
		tc filter add dev "$UP_IF" parent ffff: matchall \
			action mirred egress redirect dev "$IFB" ||
		log "ingress redirect failed on $UP_IF"
	tc qdisc replace dev "$IFB" root cake $bw_down besteffort dual-dsthost nat ingress ||
		log "CAKE ingress failed on $IFB"

	if [ "$SHAPE_MODE" = auto ]; then
		setsid /usr/sbin/cheryl-autorate < /dev/null > /dev/null 2>&1 &
	fi
}

autorate_stop() {
	pid=$(cat "$RUN/autorate.pid" 2>/dev/null)
	# It runs in its own session: stop the whole pipeline
	[ -n "$pid" ] && kill -TERM "-$pid" 2>/dev/null
	kill "$pid" 2>/dev/null
	rm -f "$RUN/autorate.pid" "$RUN/autorate.state"
}
