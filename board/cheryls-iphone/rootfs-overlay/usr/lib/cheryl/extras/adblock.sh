# shellcheck shell=sh
# extras/adblock.sh: ad and tracker blocking.
#
# Downloads a hosts-format blocklist, keeps only safe "0.0.0.0 name"
# lines, and hands it to dnsmasq, which answers 0.0.0.0 for those names.
#
# Switched on by ADBLOCK_ENABLE. Sourced by /usr/sbin/cheryl-extras.
#
# Functions:
#   adblock_update      download, clean and install the list now
#   adblock_due         is the list missing or older than ADBLOCK_REFRESH_DAYS?

ADBLOCK_HOSTS=$CONF_DIR/adblock.hosts
ADBLOCK_META=$CONF_DIR/adblock.meta

adblock_update() {
	[ "$ADBLOCK_ENABLE" = 1 ] || { echo "ad blocking is off"; return 1; }
	tmp=$RUN/adblock.dl
	if ! curl -fsSL --max-time 300 -o "$tmp" "$ADBLOCK_URL"; then
		log "adblock: download failed from $ADBLOCK_URL"
		echo "ADBLOCK_ERROR='download failed' ADBLOCK_TRIED='$(now)'" > "$RUN/adblock.state"
		rm -f "$tmp"
		return 1
	fi
	# Keep only "0.0.0.0 name" / "127.0.0.1 name" lines with plain host names,
	# so a tampered list can only block names, never redirect them
	tr -d '\r' < "$tmp" | awk '
		($1 == "0.0.0.0" || $1 == "127.0.0.1") && NF >= 2 {
			d = tolower($2)
			if (d ~ /^[a-z0-9]([a-z0-9_.-]*[a-z0-9])?$/ && d ~ /\./ &&
			    d != "localhost" && d != "localhost.localdomain" && !seen[d]++)
				print "0.0.0.0 " d
		}' > "$ADBLOCK_HOSTS.tmp"
	rm -f "$tmp"
	n=$(wc -l < "$ADBLOCK_HOSTS.tmp")
	if [ "$n" -lt 10 ]; then
		log "adblock: list had only $n usable entries, keeping the old one"
		echo "ADBLOCK_ERROR='list looked empty' ADBLOCK_TRIED='$(now)'" > "$RUN/adblock.state"
		rm -f "$ADBLOCK_HOSTS.tmp"
		return 1
	fi
	sync
	mv -f "$ADBLOCK_HOSTS.tmp" "$ADBLOCK_HOSTS"
	echo "ADBLOCK_COUNT='$n' ADBLOCK_UPDATED='$(now)'" > "$ADBLOCK_META"
	sync
	rm -f "$RUN/adblock.state"
	log "adblock: $n names blocked"
	/usr/sbin/cheryl dns
	echo "$n"
}

adblock_due() {
	[ "$ADBLOCK_ENABLE" = 1 ] || return 1
	[ -s "$ADBLOCK_HOSTS" ] || return 0
	. "$ADBLOCK_META" 2>/dev/null
	[ $(( $(now) - ${ADBLOCK_UPDATED:-0} )) -ge $(( ${ADBLOCK_REFRESH_DAYS:-7} * 86400 )) ]
}
