# Cheryl's iPhone

A fast-booting travel router image for a Raspberry Pi 3B v1.2, built with
Buildroot 2025.02.20 LTS. It shares one cruise ship or hotel Wi-Fi login
across your own devices: one adapter joins the ship or hotel network, the
other runs a private 5 GHz access point.

This repo is a Buildroot external tree (`BR2_EXTERNAL`). Buildroot itself
is pinned as a git submodule in `buildroot/` and is never modified.

## Hardware

- Raspberry Pi 3B v1.2, powered over micro-USB (5 V / 3 A)
- 2x COMFAST MT7612U USB Wi-Fi adapters (driver `mt76x2u`). They enumerate
  as a CD-ROM (`0e8d:2870`) and are switched to Wi-Fi mode (`0e8d:7612`)
  by `usb_modeswitch` at boot and on hotplug.

## Build

Needs a Linux host with the usual Buildroot dependencies
(see the [Buildroot manual](https://buildroot.org/downloads/manual/manual.html#requirement)).

```sh
git clone --recurse-submodules git@github.com:definededits/cheryls-iphone.git
cd cheryls-iphone
make            # first build takes a while
```

The SD card image is written to `output/images/sdcard.img`. Flash it with:

```sh
sudo dd if=output/images/sdcard.img of=/dev/sdX bs=4M conv=fsync status=progress
```

Other useful targets (anything else is passed straight to Buildroot):

```sh
make menuconfig        # change the config
make savedefconfig     # save it back to configs/cheryls_iphone_defconfig
make linux-menuconfig  # change the kernel config
make clean             # wipe output/
```

Build output goes to `output/` and downloads to `dl/`. Both are ignored by
git. Set `BR2_DL_DIR` to share a download cache between trees.

## Using it

Join **Cheryl's iPhone** and open http://cruise-wifi.com (or
http://cheryl.lan). Each device signs in once (user `admin`). Default
passwords are `cheryl-travel-2026` (Wi-Fi) and `cheryl-admin` (page); put
your own in `board/cheryls-iphone/local.conf` (see `local.conf.example`,
ignored by git) so they never land in this public repo. From the page you can:

- pick the hotel or ship network (open or WPA2, hidden too)
- see whether there's a captive portal, and open its login page. Log in
  once from your phone: the portal sees the router, so every device behind
  it gets online
- set the uplink MAC address (keep a portal login across reboots, or copy a
  device that's already logged in)
- set fair sharing: fixed speeds, or Automatic, which follows the hotel or
  ship link by watching latency (`cheryl-autorate`)
- see connected devices, change the admin password
- rename the router's Wi-Fi, reboot, factory reset

On the console, `cheryl` does the same things (`cheryl status`,
`cheryl set KEY VALUE`, `cheryl restart`), and `cheryl-hwcheck` checks the
adapters and the Pi's power and temperature.

### How it works

| Piece | What it does |
|---|---|
| `S00data` | mounts the settings partition on `/data` (fsck, or reformat if broken) |
| `S12mt7612u` | switches the adapters out of CD-ROM mode, loads `mt76x2u` |
| `S41cheryl` | roles, LAN bridge `br-lan`, dnsmasq, nftables NAT, hostapd, wpa_supplicant, udhcpc, CAKE, portal watcher |
| `S45cheryl-web` | BusyBox httpd serving the page and its CGI API |

Roles: the first USB adapter (by USB port) is the access point, the second
is the uplink. With fewer adapters, the Pi's built-in Wi-Fi and Ethernet
fill in (see [docs/pi-standin-test.md](docs/pi-standin-test.md)).

The root filesystem is mounted read-only, so pulling the plug can't corrupt
it. Settings and saved networks live on a small ext4 partition (`p3`,
`/data`). To factory reset from a computer, put a file named
`cheryl-reset` on the SD card's boot partition.

## Testing without hardware (QEMU)

```sh
make qemu        # build the QEMU image into output-qemu/
make qemu-test   # boot it three times and run the self-test
make qemu-run    # boot it; web page on http://localhost:8088
```

The QEMU image uses the same packages and overlay as the Pi, plus a lab
built from `mac80211_hwsim` virtual radios: an open "Lab-Hotel" network with
a captive portal, a WPA2 "Lab-Ship" network on the same subnet as the LAN,
and a phone that joins the router. The self-test covers the AP, DHCP, DNS,
portal detection and login through NAT, MAC cloning, CAKE, LAN readdressing,
settings persistence across reboots and factory reset.

To click through it yourself (SSH tunnel, things to try), see
[docs/qemu-lab.md](docs/qemu-lab.md).

## Extras

Ad blocking, data usage per device, auto-reconnect, VPN home and updates
from GitHub releases: each a switch on the page, off by default. See
[docs/extras.md](docs/extras.md), including their measured cost.

## OTA updates

With `BR2_PACKAGE_CHERYL_OTA` (on by default for now), the card has two
system slots, and `scripts/ota-push.sh <pi-ip>` pushes a new build over
SSH. The Pi tries it once and rolls back if it fails its health check or
hangs. See [docs/ota.md](docs/ota.md); `make qemu-ota-test` tests it.

## Hardware test

[docs/hardware-test.md](docs/hardware-test.md) is the checklist for when
the adapters arrive.

## Layout

```
buildroot/                      Buildroot 2025.02.20 (submodule)
external.desc, external.mk,     BR2_EXTERNAL glue
Config.in
configs/cheryls_iphone_defconfig  derived from raspberrypi3_defconfig
board/cheryls-iphone/
  config.txt, cmdline.txt       Pi boot files
  linux.fragment                kernel options (mt76x2u, nftables, CAKE)
  busybox.fragment              httpd, timeout, ntpd, nc
  genimage.cfg.in, post-image.sh, mkdata.sh
                                SD card layout: boot, root (ro), data
  post-build.sh                 target fixups (mdev rule, read-only root)
  rootfs-overlay/               the router: /usr/sbin/cheryl, init scripts,
                                web page, defaults in /etc/cheryl
board/cheryls-iphone-qemu/      QEMU kernel fragment, disk layout, test lab
configs/cheryls_iphone_qemu_defconfig
scripts/qemu-run.sh, qemu-test.sh
docs/                           Pi and hardware test checklists
package/                        custom packages (none yet)
```

## Updating Buildroot

```sh
git -C buildroot fetch --tags
git -C buildroot checkout 2025.02.21   # or the next LTS point release
git add buildroot && git commit -m "Bump Buildroot to 2025.02.21"
```

## Status

Done: adapter support, read-only root with a settings partition, AP,
uplink, DHCP/DNS, NAT, CAKE, captive portal detection and pass-through, MAC
cloning, the web page, and a QEMU test lab with an automated self-test.

Still to do, once the adapters arrive: the checks in
[docs/hardware-test.md](docs/hardware-test.md).
