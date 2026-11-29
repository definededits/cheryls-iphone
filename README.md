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

## Layout

```
buildroot/                      Buildroot 2025.02.20 (submodule)
external.desc, external.mk,     BR2_EXTERNAL glue
Config.in
configs/cheryls_iphone_defconfig  derived from raspberrypi3_defconfig
board/cheryls-iphone/
  config.txt, cmdline.txt       Pi boot files
  linux.fragment                kernel options (mt76x2u, nftables, CAKE)
  post-build.sh                 target fixups (mdev rule, firmware check)
  rootfs-overlay/               files copied into the root filesystem
package/                        custom packages (none yet)
```

## Updating Buildroot

```sh
git -C buildroot fetch --tags
git -C buildroot checkout 2025.02.21   # or the next LTS point release
git add buildroot && git commit -m "Bump Buildroot to 2025.02.21"
```

## Status

This is the skeleton. Included so far: the Pi 3B base config, MT7612U
firmware and mode switching, and the router packages (hostapd,
wpa_supplicant, dnsmasq, nftables, iproute2 for CAKE, iw, regdb).

Still to do:

- [ ] Verify both adapters with `lsusb` and `iw list` on real hardware
- [ ] 5 GHz access point (hostapd)
- [ ] Hotel uplink (wpa_supplicant) and captive portal pass-through
- [ ] DHCP/DNS (dnsmasq), NAT and firewall (nftables)
- [ ] CAKE fair sharing for up to 6 devices
- [ ] Read-only root filesystem
- [ ] Boot time tuning
