# Shared helpers for Cheryl's iPhone. Sourced, not executed.
# shellcheck shell=sh
#
# Every router script starts with `. /usr/lib/cheryl/common.sh` and
# `load_settings`. This file holds:
#
#   Paths             where settings, state and control sockets live
#   Logging           log, die
#   Settings          load_settings, setting_set, setting_unset, pass_hash
#   JSON output       json_str
#   Interfaces        iface_*, wifi_external, wifi_onboard, phy_*
#   Addresses         ip2int, nets_overlap, lan_prefix, valid_mac, random_mac
#   Processes         pid_alive, kill_pidfile
#
# Where state lives:
#   /etc/cheryl/      read-only defaults baked into the image
#   /data/cheryl/     your settings and saved networks (survive reboots)
#   /run/cheryl/      live state, rebuilt every boot (roles, leases, *.state)

# --- Paths -----------------------------------------------------------------

DATA_DIR=/data
CONF_DIR=$DATA_DIR/cheryl
SETTINGS=$CONF_DIR/settings.conf
WPA_CONF=$CONF_DIR/wpa_supplicant.conf
DEFAULTS=/etc/cheryl/defaults.conf
PLATFORM=/etc/cheryl/platform.conf
# Your own defaults (passwords), built in from board/cheryls-iphone/local.conf,
# which is not in git
LOCAL=/etc/cheryl/local.conf
SESSIONS=$CONF_DIR/sessions
RUN=/run/cheryl
WPA_CTRL=/run/wpa_supplicant
HOSTAPD_CTRL=/run/hostapd
LAN_BR=br-lan
IFB=ifb4up

# Files in /run/cheryl must stay readable by dnsmasq (runs as nobody), even
# when started from an SSH session (dropbear's umask is 077)
umask 022

mkdir -p "$RUN"

# --- Logging ---------------------------------------------------------------

log() {
	logger -t cheryl -- "$*"
}

die() {
	log "error: $*"
	echo "cheryl: $*" >&2
	exit 1
}

# --- Settings --------------------------------------------------------------

# Load settings in layers, each overriding the one before:
#   defaults.conf -> platform.conf (QEMU) -> local.conf (yours, built in)
#   -> /data/cheryl/settings.conf (changed on the page) -> live roles and LAN
load_settings() {
	. "$DEFAULTS"
	[ -f "$PLATFORM" ] && . "$PLATFORM"
	[ -f "$LOCAL" ] && . "$LOCAL"
	[ -f "$SETTINGS" ] && . "$SETTINGS"
	[ -f "$RUN/roles" ] && . "$RUN/roles"
	[ -f "$RUN/lan" ] && . "$RUN/lan"
	: "${LAN_IP:=$LAN_ADDR}"
}

# Quote a value so that sourcing it gives back exactly the same string.
sh_quote() {
	printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

# setting_set KEY VALUE: write one setting to /data, atomically.
setting_set() {
	case "$1" in
		*[!A-Z0-9_]*|'') die "bad setting name: $1" ;;
	esac
	mkdir -p "$CONF_DIR"
	tmp="$SETTINGS.tmp.$$"
	{
		[ -f "$SETTINGS" ] && grep -v "^$1=" "$SETTINGS"
		printf '%s=%s\n' "$1" "$(sh_quote "$2")"
	} > "$tmp"
	sync "$tmp" 2>/dev/null || sync
	mv -f "$tmp" "$SETTINGS"
	sync
}

# setting_unset KEY: go back to the default.
setting_unset() {
	[ -f "$SETTINGS" ] || return 0
	tmp="$SETTINGS.tmp.$$"
	grep -v "^$1=" "$SETTINGS" > "$tmp"
	sync
	mv -f "$tmp" "$SETTINGS"
	sync
}

# Admin password hash, as stored in ADMIN_PASS_SHA
pass_hash() {
	printf 'cruise-wifi:%s' "$1" | sha256sum | cut -d' ' -f1
}

# --- JSON output ---------------------------------------------------------

# json_str VALUE: print VALUE as a quoted JSON string.
json_str() {
	printf '"%s"' "$(printf '%s' "$1" | tr -d '\000-\010\013-\037' |
		sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/\t/\\t/g' | sed -e ':a;N;$!ba;s/\n/\\n/g')"
}

# --- Interfaces ----------------------------------------------------------

iface_exists() {
	[ -n "$1" ] && [ -e "/sys/class/net/$1" ]
}

iface_is_wifi() {
	[ -e "/sys/class/net/$1/phy80211" ]
}

iface_driver() {
	d=$(readlink "/sys/class/net/$1/device/driver" 2>/dev/null) || return 0
	basename "$d"
}

iface_mac() {
	cat "/sys/class/net/$1/address" 2>/dev/null
}

# Permanent (burned-in) MAC, even after the address has been changed.
iface_perm_mac() {
	if [ -f "$RUN/permmac.$1" ]; then
		cat "$RUN/permmac.$1"
	else
		iface_mac "$1" | tee "$RUN/permmac.$1"
	fi
}

iface_phy() {
	basename "$(readlink "/sys/class/net/$1/phy80211")"
}

# Wireless interfaces split into USB adapters and the Pi's built-in radio,
# each list sorted by its physical (USB port) path so roles stay stable.
wifi_external() {
	for d in /sys/class/net/*; do
		i=${d##*/}
		iface_is_wifi "$i" || continue
		[ "$(iface_driver "$i")" = brcmfmac ] && continue
		printf '%s %s\n' "$(readlink -f "$d/device" 2>/dev/null)" "$i"
	done | sort | awk '{print $2}'
}

wifi_onboard() {
	for d in /sys/class/net/*; do
		i=${d##*/}
		iface_is_wifi "$i" || continue
		[ "$(iface_driver "$i")" = brcmfmac ] && echo "$i"
	done
}

# phy_has_band IFACE BAND: BAND is 1 (2.4 GHz) or 2 (5 GHz).
phy_has_band() {
	iw phy "$(iface_phy "$1")" info 2>/dev/null | grep -q "^[[:space:]]*Band $2:"
}

phy_info() {
	iw phy "$(iface_phy "$1")" info 2>/dev/null
}

# --- Addresses -----------------------------------------------------------

ip2int() {
	oldifs=$IFS
	IFS=.
	set -- $1
	IFS=$oldifs
	echo $(( (($1 * 256 + $2) * 256 + $3) * 256 + $4 ))
}

# nets_overlap IP1 PREFIX1 IP2 PREFIX2
nets_overlap() {
	p=$2
	[ "$4" -lt "$p" ] && p=$4
	a=$(ip2int "$1")
	b=$(ip2int "$3")
	[ $((a >> (32 - p))) -eq $((b >> (32 - p))) ]
}

lan_prefix() {
	echo "${1%.*}"
}

valid_mac() {
	echo "$1" | grep -Eq '^[0-9a-fA-F]{2}(:[0-9a-fA-F]{2}){5}$' || return 1
	# Must be unicast (low bit of the first byte clear)
	first=$(printf '%d' "0x${1%%:*}")
	[ $((first & 1)) -eq 0 ]
}

random_mac() {
	# Locally administered, unicast
	hexdump -n 6 -e '6/1 "%02x " "\n"' /dev/urandom | awk '{
		b = 0; for (i = 1; i <= 2; i++) { c = substr($1, i, 1); b = b * 16 + index("0123456789abcdef", c) - 1 }
		b = b - (b % 4) + 2
		printf "%02x:%s:%s:%s:%s:%s\n", b, $2, $3, $4, $5, $6
	}'
}

# --- Processes -------------------------------------------------------------

pid_alive() {
	[ -f "$1" ] && kill -0 "$(cat "$1")" 2>/dev/null
}

kill_pidfile() {
	if [ -f "$1" ]; then
		kill "$(cat "$1")" 2>/dev/null
		rm -f "$1"
	fi
}
