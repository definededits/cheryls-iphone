# OTA updates

Over-the-air updates let you (or Claude) push a new build from brian-server
to the router over SSH. A bad build can't strand it: the router tries a new
build once and only keeps it if it comes up healthy.

## How it works

The SD card has two copies of the system, slot A and slot B:

| Partition | Holds |
|---|---|
| p1 boot (FAT, 96 MB) | Pi firmware, `config.txt`, and the kernel files for each slot in `a/` and `b/` |
| p2 root A (256 MB) | System for slot A (read-only) |
| p3 root B (256 MB) | System for slot B (read-only) |
| p4 data (32 MB) | Settings, saved networks, OTA state; shared by both slots |

`config.txt` ends with `os_prefix=a/` (or `b/`). The Pi firmware reads the
kernel, device tree, overlays and `cmdline.txt` from that folder, and the
`cmdline.txt` there points at that slot's root partition. So the slot named
in `config.txt` is the committed one.

An update:

1. `scripts/ota/push.sh HOST` asks the router which slot isn't running.
2. It streams the new `rootfs.ext4` (gzip) over SSH into that slot's
   partition, and the router checks its SHA-256.
3. It sends the kernel files; the router puts them in `a/` or `b/` and writes
   that slot's `cmdline.txt`.
4. The router writes `tryboot.txt`: a copy of `config.txt` pointing at the
   new slot. Then it reboots with the argument `0 tryboot`, which tells the
   firmware to read `tryboot.txt` instead of `config.txt` for **one** boot.
5. The new system boots. `S98ota` runs the health check: interfaces
   assigned, access point up, dnsmasq and the web page running, `/data`
   writable. If it passes within 120 s, it copies `tryboot.txt` over
   `config.txt`, and the new slot is now permanent.
6. If the check fails, it reboots, and the firmware goes back to
   `config.txt`, which still names the old slot. If the new system hangs,
   the hardware watchdog (started by `S03ota`, 15 s) resets the Pi, or you
   pull the power, with the same result, because the tryboot flag only
   lasts one boot.

The old slot then records why the update was rolled back
(`cheryl-ota status`).

## Using it

Once, before building: let brian-server's key into the image.

```sh
scripts/ota/setup-key.sh       # copies ~/.ssh/id_*.pub to board/cheryls-iphone/ota/
make                           # BR2_PACKAGE_CHERYL_OTA=y is on in the defconfig
```

Flash `output/images/sdcard.img` once (the A/B layout is new). After that:

```sh
make                            # build your change
scripts/ota/push.sh 192.168.0.119   # the Pi's address
```

It prints the slot it wrote, reboots the Pi, and waits for `UPDATED` or
`ROLLED BACK`. The Pi has to be reachable over SSH: from its own Wi-Fi
(192.168.77.1), or from your home LAN in debug mode (an empty `cheryl-debug`
file on the boot partition).

On the router: `cheryl-ota status` shows the running and committed slots,
each slot's version, and the last few update events.

### Confirmed on the Pi 3

On 2026-12-01 two pushes to the real Pi 3B (slot B, then back to A) each
booted once through tryboot, passed the health check and committed, about
2.5 minutes per update over Ethernet. So the Pi 3 firmware (the cut-down
`start_cd.elf` Buildroot ships) honours both `tryboot` and `os_prefix`.

### If some firmware ignores tryboot

If a firmware ever doesn't honour it, the Pi just reboots into
the old slot, and `cheryl-ota status` says
`firmware didn't boot slot b; it may not support tryboot`. Then use:

```sh
scripts/ota/push.sh --direct 192.168.0.119
```

`--direct` switches `config.txt` before rebooting. A failed health check
still rolls back (the old `config.txt` is restored), but a hang would keep
rebooting into the new slot until you fix it by hand. So prefer tryboot if
it works.

## Pulling updates from GitHub

Besides pushing from brian-server, the router can pull signed releases over
HTTPS from anywhere (Extras, "Updates from GitHub"). `scripts/ota/release.sh`
packages and signs a build; `cheryl-ota pull-check` / `pull-install` verify
the Ed25519-signed manifest against the key built into the image, then
install through the same tryboot path. See docs/extras.md.

## Turning it off

OTA is the Buildroot option `BR2_PACKAGE_CHERYL_OTA` (menu: External
options, cheryl-ota). It's on in both defconfigs for development. For a
release build, remove it from `configs/cheryls_iphone_defconfig` (or
`make menuconfig`). The card then goes back to boot, root and data, with no
second slot, no `cheryl-ota`, no reboot helper and no watchdog daemon.

## The pieces

| File | Runs on | Does |
|---|---|---|
| `package/cheryl-ota/Config.in`, `cheryl-ota.mk` | build | The on/off option; builds the reboot helper and installs the files below |
| `package/cheryl-ota/src/cheryl-ota` | router | `status`, `prepare`, `write-root`, `write-boot`, `activate`, `boot-check` |
| `package/cheryl-ota/src/cheryl-reboot.c` | router | Reboots with an argument (`0 tryboot`), which BusyBox's `reboot` can't |
| `package/cheryl-ota/src/S03ota` | router, boot | Starts the watchdog, notes a trial boot started, installs the build host's key |
| `package/cheryl-ota/src/S98ota` | router, boot | Runs `boot-check` in the background |
| `package/cheryl-ota/src/ota.conf` | router | Partition names and how to request tryboot |
| `board/cheryls-iphone/post-image.sh`, `image/genimage-ota.cfg`, `boot/cmdline-ota.txt.in` | build | The A/B card layout and per-slot boot folders; `images/ota-boot/` for updates |
| `scripts/ota/push.sh` | build host | Pushes a build and waits for the result |
| `scripts/ota/setup-key.sh` | build host | Adds your SSH key to the image |
| `scripts/qemu/pi-firmware.py` | build host | Plays the Pi firmware in QEMU: reads `config.txt` / `tryboot.txt` from the disk's FAT partition, boots that slot's kernel |
| `scripts/qemu/ota-test.py` (`make qemu-ota-test`) | build host | Good update, failing update, hanging update with a power cut, settings kept |

In QEMU there's no firmware or mailbox to carry the tryboot flag, so the
router leaves a `TRYBOOT` file on the boot partition instead
(`OTA_TRYBOOT=flagfile` in the QEMU `ota.conf`), and `pi-firmware.py` deletes it
when it uses it.

## Why not RAUC, SWUpdate or Mender

All three would work and are in Buildroot (Mender isn't). They bring signed
bundles, a daemon and bootloader integration, at several MB, and on a Pi
they still need custom glue for the firmware's boot selection. Here the
firmware already provides the one-shot trial boot, and the router already
has a shell, SSH and sha256sum. So the whole mechanism is about 300 lines
of shell, plus a 20-line C helper, and it all disappears when the option is
off. If updates ever come from the internet rather than your own server,
switch to RAUC for signed bundles.
