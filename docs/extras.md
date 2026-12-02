# Extras

Five optional features, each a switch under **Extras** on the page, all
off by default. Switches are kept in `/data/cheryl/settings.conf`, so they
survive reboots and updates; a factory reset turns them all off again.
An extra that's off costs nothing: no kernel module, no download, no boot
wait. `cheryl-extras` runs the ones that are on, in the background.

| Extra | Setting | What it does |
|---|---|---|
| Block ads and trackers | `ADBLOCK_ENABLE` | Downloads a hosts-format list (StevenBlack's, about 80,000 names) over HTTPS weekly; dnsmasq answers those names with 0.0.0.0. Only `0.0.0.0`/`127.0.0.1` lines with plain names are used, so a bad list can block names but never redirect them. |
| Count data used per device | `USAGE_ENABLE` | nftables counts bytes per address; every minute the totals are folded in per device (MAC), and saved to `/data` every 5 minutes. Shown under Connected devices, with a reset button. |
| Reconnect automatically | `AUTORECONNECT_ENABLE` | Every 20 s: if not associated for 1 min, rescan; 2 min, restart the uplink; associated but no address for 1 min, ask for a new lease; no internet for 3 min, reconnect; Wi-Fi client crashed, restart at once. The page also says when a portal login expired. |
| VPN home | `VPN_ENABLE` | WireGuard to your home server. Only traffic from the router's Wi-Fi goes through it (the router's own portal checks don't), DNS goes through it too, and it stays down while a portal needs signing in to. |
| Updates from GitHub | `OTA_PULL` | `off`, `check` (daily, shows "Update available") or `auto` (installs when found). Downloads a release over HTTPS, checks its Ed25519 signature against the key built into the image, then installs through the usual A/B tryboot path. |

## Setting up VPN home

On brian-server (needs sudo once), with your public IP or a dynamic DNS name:

```sh
sudo scripts/vpn/server-setup.sh myhome.example.net
```

Forward UDP 51820 on your home router to brian-server. Paste the block the
script prints into **Extras → VPN configuration** on the router's page, then
switch **VPN home** on.

## Publishing an update for "Updates from GitHub"

```sh
make                          # the build to publish
scripts/ota/release.sh        # signs it; first run creates the key
gh release create v2026.12.02 output/ota-release/*
```

The signing key is `~/.config/cheryl-ota/signing.key` on brian-server; its
public half (`board/cheryls-iphone/ota/signing.pub`, not in git) is built
into every image, so a router only trusts releases you signed. Routers look
at `https://github.com/definededits/cheryls-iphone/releases/latest/download/`
by default (`OTA_PULL_URL`).

## Cost of each extra (measured on the Pi 3B, 2026-12-02)

| | Bandwidth | Boot | CPU and memory |
|---|---|---|---|
| All off | none | router ready 7.7 s after kernel start (7.8 s before the extras existed) | idle CPU about 0.05%, 30 MB RAM used |
| Ad blocking | 2.5 MB list per week; saves the ad traffic | no change (7.7 s); DNS is answering about 1.7 s later after a restart while dnsmasq loads the list | +7 MB RAM; list update about 8 s of one core per week |
| Data usage | none | no change | no measurable change (19.2 vs 19.6 Mbit/s, CPU 2-3% either way) |
| Auto-reconnect | none | no change | one check every 20 s; recovered in 6 s after the Wi-Fi client was killed |
| VPN home | about 4% header overhead, plus a 148-byte keepalive every 25 s | none when off (module not loaded); when on, the tunnel comes up in the background about 0.6 s after the router is online | 246 Mbit/s through the tunnel with both ends on the Pi at 90% of 4 cores, so a 20 Mbit/s ship link costs roughly 4% CPU |
| Updates from GitHub | a 1 KB check daily; an update is about 35 MB | no change | negligible; installing writes about 1 minute, then the usual 2-minute reboot |
| All on (VPN off) | as above | 7.7 s | idle CPU about 0.14%, +7 MB RAM |

The Pi 3B idles around 1.4 W, so the idle differences don't move battery
life; the VPN under heavy use is the only extra that noticeably adds CPU.
