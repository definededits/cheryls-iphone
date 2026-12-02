# shellcheck shell=sh
# router/portal.sh: captive portal detection.
#
# Asks Apple's (then Google's) connectivity check and records nolink,
# offline, portal or online in /run/cheryl/portal.state. `cheryl portal
# watch` repeats that in the background; `kick` makes it check now.
#
# Functions:
#   portal_check        probe once, update portal.state, print the state
#   portal_watch        loop forever: probe every 15 s to 5 min
#   portal_kick         wake the watcher so it probes right away
#
# Sourced by /usr/sbin/cheryl (after common.sh). Not run on its own.

PROBE_URL=http://captive.apple.com/hotspot-detect.html
PROBE2_URL=http://connectivitycheck.gstatic.com/generate_204

# Writes STATE (nolink|offline|portal|online) and PORTAL_URL to portal.state
portal_check() {
	state=offline
	url=''
	if [ ! -s "$RUN/uplink.state" ]; then
		state=nolink
	else
		hdr=$RUN/probe.hdr
		body=$RUN/probe.body
		rm -f "$hdr" "$body"
		timeout 15 wget -q -S -T 8 -U 'CaptiveNetworkSupport wispr' \
			-O "$body" "$PROBE_URL" 2> "$hdr"
		if grep -q 'Success' "$body" 2>/dev/null && ! grep -qi '^ *location:' "$hdr"; then
			state=online
		elif grep -q 'HTTP/' "$hdr"; then
			state=portal
			url=$(sed -n 's/^ *[Ll]ocation: *//p' "$hdr" | tr -d '\r' | sed -n 1p)
			[ -n "$url" ] || url=$PROBE_URL
		else
			# Apple unreachable: try Google's check before calling it offline
			timeout 15 wget -q -S -T 8 -O /dev/null "$PROBE2_URL" 2> "$hdr"
			if grep -q 'HTTP/1.[01] 204' "$hdr"; then
				state=online
			elif grep -q 'HTTP/' "$hdr"; then
				state=portal
				url=$(sed -n 's/^ *[Ll]ocation: *//p' "$hdr" | tr -d '\r' | sed -n 1p)
				[ -n "$url" ] || url=$PROBE2_URL
			fi
		fi
	fi
	old=$(sed -n "s/^STATE='\(.*\)'.*/\1/p" "$RUN/portal.state" 2>/dev/null)
	printf "STATE='%s'\nPORTAL_URL=%s\nCHECKED='%s'\n" "$state" \
		"$(sh_quote "$url")" "$(date +%s)" > "$RUN/portal.state.tmp"
	mv -f "$RUN/portal.state.tmp" "$RUN/portal.state"
	if [ "$state" != "$old" ]; then
		log "internet: $state${url:+ ($url)}"
		# Signed in before, and the portal is back: the session expired
		if [ "$old" = online ] && [ "$state" = portal ]; then
			date +%s > "$RUN/portal.expired"
			log "internet: the portal session expired, sign in again"
		fi
		[ "$state" = online ] && rm -f "$RUN/portal.expired"
		# Drop DNS answers cached while the portal was hijacking DNS
		[ "$state" = online ] && kill -HUP "$(cat "$RUN/dnsmasq.pid" 2>/dev/null)" 2>/dev/null
	fi
	echo "$state"
}

portal_watch() {
	echo $$ > "$RUN/portal-watch.pid"
	trap 'kill $sp 2>/dev/null' USR1
	trap 'rm -f "$RUN/portal-watch.pid"; exit 0' TERM INT
	while :; do
		st=$(portal_check)
		case "$st" in
			online) n=300 ;;
			portal) n=15 ;;
			*) n=20 ;;
		esac
		sleep "$n" &
		sp=$!
		wait $sp 2>/dev/null
	done
}

portal_kick() {
	pid=$(cat "$RUN/portal-watch.pid" 2>/dev/null)
	[ -n "$pid" ] && kill -USR1 "$pid" 2>/dev/null
}
