# shellcheck shell=sh
# extras/usage.sh: data used per device.
#
# The firewall counts bytes per LAN IP (sets usage_down / usage_up). This
# turns those counters into running totals per MAC address, kept in /run
# and saved to /data every few minutes so they survive a reboot.
#
# Switched on by USAGE_ENABLE. Sourced by /usr/sbin/cheryl-extras.
#
# Functions:
#   usage_sample        add traffic since the last sample to the totals
#   usage_save          copy the totals to /data
#   usage_reset         start counting from zero
#   usage_json          totals as JSON for the page
#   nft_counts, mac_of, name_of   small lookups used above

USAGE_SAVED=$CONF_DIR/usage
USAGE_RUN=$RUN/usage.totals

# Current per-IP byte counters from nftables: "ip bytes"
nft_counts() {
	nft list set inet cheryl "$1" 2>/dev/null | tr ',{}' '\n\n\n' |
		awk '$1 ~ /^[0-9.]+$/ { for (i = 2; i <= NF; i++) if ($i == "bytes") print $1, $(i + 1) }'
}

mac_of() {
	awk -v ip="$1" '$3 == ip { print $2; exit }' "$RUN/dnsmasq.leases" 2>/dev/null
}

name_of() {
	awk -v m="$1" '$2 == m { print ($4 == "*" ? "" : $4); exit }' "$RUN/dnsmasq.leases" 2>/dev/null
}

usage_load() {
	[ -f "$USAGE_RUN" ] && return 0
	if [ -f "$USAGE_SAVED" ]; then cp "$USAGE_SAVED" "$USAGE_RUN"; else echo "SINCE $(now)" > "$USAGE_RUN"; fi
}

usage_sample() {
	[ "$USAGE_ENABLE" = 1 ] || return 0
	usage_load
	nft_counts usage_down > "$RUN/usage.now.down"
	nft_counts usage_up > "$RUN/usage.now.up"
	touch "$RUN/usage.last.down" "$RUN/usage.last.up"
	# Delta since the last sample per IP (a counter that went down was
	# reset by a firewall reload: count it from zero), folded into the
	# per-MAC totals, so a device keeps its numbers across new leases
	for dir in down up; do
		awk 'FILENAME == ARGV[1] { last[$1] = $2; next }
			{ d = $2 - (($1 in last) ? last[$1] : 0); if (d < 0) d = $2; if (d > 0) print $1, d }' \
			"$RUN/usage.last.$dir" "$RUN/usage.now.$dir" > "$RUN/usage.delta.$dir"
		cp "$RUN/usage.now.$dir" "$RUN/usage.last.$dir"
	done
	: > "$RUN/usage.delta"
	for dir in down up; do
		while read -r ip b; do
			m=$(mac_of "$ip")
			[ -n "$m" ] && echo "$m $dir $b" >> "$RUN/usage.delta"
		done < "$RUN/usage.delta.$dir"
	done
	awk 'FILENAME == ARGV[1] { if ($2 == "down") dn[$1] += $3; else up[$1] += $3; seen[$1] = 1; next }
		$1 == "SINCE" { print; next }
		{ m = $1; print m, $2 + dn[m], $3 + up[m]; done[m] = 1 }
		END { for (m in seen) if (!(m in done)) print m, dn[m] + 0, up[m] + 0 }' \
		"$RUN/usage.delta" "$USAGE_RUN" > "$USAGE_RUN.tmp"
	mv -f "$USAGE_RUN.tmp" "$USAGE_RUN"
}

usage_save() {
	[ -f "$USAGE_RUN" ] || return 0
	cp "$USAGE_RUN" "$USAGE_SAVED.tmp" && sync && mv -f "$USAGE_SAVED.tmp" "$USAGE_SAVED" && sync
}

usage_reset() {
	echo "SINCE $(now)" > "$USAGE_RUN"
	cp "$RUN/usage.now.down" "$RUN/usage.last.down" 2>/dev/null
	cp "$RUN/usage.now.up" "$RUN/usage.last.up" 2>/dev/null
	usage_save
}

usage_json() {
	usage_load
	since=$(awk '$1 == "SINCE" { print $2 }' "$USAGE_RUN")
	printf '{"enabled":%s,"since":"%s","devices":[' "$([ "$USAGE_ENABLE" = 1 ] && echo true || echo false)" "$since"
	first=1
	sort -k2,2nr "$USAGE_RUN" | while read -r m d u; do
		[ "$m" = SINCE ] && continue
		[ $first = 1 ] || printf ','
		first=0
		printf '{"mac":"%s","name":%s,"down":%s,"up":%s}' "$m" "$(json_str "$(name_of "$m")")" "$d" "$u"
	done
	printf ']}\n'
}
