# shellcheck shell=sh
# router/status.sh: the JSON the web page shows (`cheryl status`).
#
# Only reads state files and tools; changes nothing.
#
# Functions:
#   status_json         print everything the page shows, as one JSON object
#   kv                  one "name":"value" pair
#
# Sourced by /usr/sbin/cheryl (after common.sh). Not run on its own.

kv() { # kv NAME VALUE [last]
	printf '%s:%s%s' "$(json_str "$1")" "$(json_str "$2")" "${3:+}"
}

status_json() {
	[ -f "$RUN/portal.state" ] && . "$RUN/portal.state"
	[ -f "$RUN/ap.state" ] && . "$RUN/ap.state"
	[ -f "$RUN/uplink.state" ] && . "$RUN/uplink.state"
	up_ssid=''
	up_signal=''
	wpa_state=''
	if [ "$UP_TYPE" = wifi ] && [ -n "$UP_IF" ]; then
		ws=$(wpa_cli -p "$WPA_CTRL" -i "$UP_IF" status 2>/dev/null)
		wpa_state=$(echo "$ws" | sed -n 's/^wpa_state=//p')
		up_ssid=$(echo "$ws" | sed -n 's/^ssid=//p')
		up_signal=$(iw dev "$UP_IF" link 2>/dev/null | sed -n 's/^[[:space:]]*signal: \(-*[0-9]*\).*/\1/p')
	fi
	mac_mode=hardware
	[ -n "$UPLINK_MAC" ] && mac_mode=custom
	printf '{'
	kv hostname "$(hostname)"; printf ','
	kv version "$(cat /etc/cheryl/version 2>/dev/null)"; printf ','
	kv uptime "$(cut -d' ' -f1 /proc/uptime)"; printf ','
	printf '"internet":{'
	kv state "${STATE:-unknown}"; printf ','
	kv portal_url "$PORTAL_URL"; printf ','
	kv checked "$CHECKED"
	printf '},"ap":{'
	kv iface "$AP_IF"; printf ','
	kv state "${AP_STATE:-down}"; printf ','
	kv ssid "$AP_SSID"; printf ','
	kv band "$AP_BAND_USED"; printf ','
	kv channel "$AP_CH"; printf ','
	kv country "$COUNTRY"
	printf '},"uplink":{'
	kv iface "$UP_IF"; printf ','
	kv type "$UP_TYPE"; printf ','
	kv wpa_state "$wpa_state"; printf ','
	kv ssid "$up_ssid"; printf ','
	kv signal "$up_signal"; printf ','
	kv ip "$UP_ADDR"; printf ','
	kv gateway "$UP_GW"; printf ','
	kv dns "$UP_DNS"; printf ','
	kv mac "$(iface_mac "$UP_IF")"; printf ','
	kv hw_mac "$( [ -n "$UP_IF" ] && iface_perm_mac "$UP_IF")"; printf ','
	kv mac_mode "$mac_mode"
	printf '},"lan":{'
	kv ip "$LAN_IP"
	[ -f "$RUN/autorate.state" ] && . "$RUN/autorate.state"
	printf '},"shaping":{'
	kv mode "$SHAPE_MODE"; printf ','
	kv down_kbit "$SHAPE_DOWN_KBIT"; printf ','
	kv up_kbit "$SHAPE_UP_KBIT"; printf ','
	kv auto_min_down "$AUTO_MIN_DOWN_KBIT"; printf ','
	kv auto_max_down "$AUTO_MAX_DOWN_KBIT"; printf ','
	kv auto_min_up "$AUTO_MIN_UP_KBIT"; printf ','
	kv auto_max_up "$AUTO_MAX_UP_KBIT"; printf ','
	kv auto_down "$AUTO_DOWN"; printf ','
	kv auto_up "$AUTO_UP"; printf ','
	kv auto_rtt "$AUTO_RTT"; printf ','
	kv auto_base "$AUTO_BASE"; printf ','
	kv auto_method "$AUTO_METHOD"; printf ','
	kv fix_ttl "$FIX_TTL"
	exp=$(cat "$RUN/portal.expired" 2>/dev/null)
	eval "$(/usr/sbin/cheryl-extras vpn-status)"
	[ -f "$CONF_DIR/adblock.meta" ] && . "$CONF_DIR/adblock.meta"
	[ -f "$RUN/adblock.state" ] && . "$RUN/adblock.state"
	[ -f "$RUN/ota-pull.state" ] && . "$RUN/ota-pull.state"
	printf '},"extras":{'
	kv adblock "$ADBLOCK_ENABLE"; printf ','
	kv adblock_count "$ADBLOCK_COUNT"; printf ','
	kv adblock_updated "$ADBLOCK_UPDATED"; printf ','
	kv adblock_error "$ADBLOCK_ERROR"; printf ','
	kv usage "$USAGE_ENABLE"; printf ','
	kv autoreconnect "$AUTORECONNECT_ENABLE"; printf ','
	kv portal_expired "$exp"; printf ','
	kv vpn "$VPN_ENABLE"; printf ','
	kv vpn_state "$VPN_STATE"; printf ','
	kv vpn_handshake_age "$VPN_HANDSHAKE_AGE"; printf ','
	kv vpn_endpoint "$VPN_ENDPOINT"; printf ','
	kv ota_pull "$( [ -x /usr/sbin/cheryl-ota ] && echo "$OTA_PULL" || echo unavailable)"; printf ','
	kv ota_available "$OTA_AVAILABLE"; printf ','
	kv ota_new_version "$OTA_NEW_VERSION"; printf ','
	kv ota_checked "$OTA_CHECKED"; printf ','
	kv ota_error "$OTA_ERROR"; printf ','
	kv ota_result "$( [ -f /data/ota/state ] && sed -n 's/^RESULT=//p' /data/ota/state)"
	printf '},"clients":['
	first=1
	if [ -f "$RUN/dnsmasq.leases" ]; then
		while read -r exp mac ip name rest; do
			[ $first = 1 ] || printf ','
			first=0
			[ "$name" = '*' ] && name=''
			printf '{'
			kv mac "$mac"; printf ','
			kv ip "$ip"; printf ','
			kv name "$name"; printf ','
			kv expires "$exp"
			printf '}'
		done < "$RUN/dnsmasq.leases"
	fi
	printf ']}\n'
}
