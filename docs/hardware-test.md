# Hardware test checklist (Phase 5)

Run this when the two COMFAST MT7612U adapters arrive. Each step says what
to look for. `cheryl-hwcheck` automates the device-side checks.

You need: the Pi 3B, both adapters, a 5 V / 3 A micro-USB supply (and the
power bank for step 9), a phone, a laptop, and ideally a USB-serial cable on
the GPIO header (pins 6/8/10, 115200 baud) for a console.

## 0. Flash

```sh
make                                   # on brian-server
sudo dd if=output/images/sdcard.img of=/dev/sdX bs=4M conv=fsync status=progress
```

Log in on the serial or HDMI console as `root` (no password). For SSH,
put your public key in `/data/ssh/authorized_keys`, then
`ssh root@192.168.77.1` from a device on the router's Wi-Fi.

## 1. Adapters switch out of CD-ROM mode

Plug both adapters in and boot.

```sh
cheryl-hwcheck
```

- PASS lines for two `0e8d:7612` devices at USB 480 Mbit/s.
- A FAIL `0e8d:2870 still in CD-ROM mode` means the switch didn't happen.
  Run `mt7612u-modeswitch` by hand and check `logread | grep mt7612u`. If
  `usb_modeswitch` itself fails, run it verbosely to see why:
  `usb_modeswitch -v 0x0e8d -p 0x2870 -K -W`. If a different switch
  method works by hand, put it in
  `board/cheryls-iphone/rootfs-overlay/etc/usb_modeswitch.d/mt7612u.conf`
  and rebuild.

## 2. Driver, firmware and capabilities

Same report, next sections:

- `driver mt76x2u` on both interfaces, both firmware files present, no
  firmware errors from `dmesg`.
- Each radio: AP mode, 5 GHz band, 802.11ac.

Also note which adapter became which role (`roles:` line). Roles follow the
USB port, so label the ports "AP" and "uplink" on the case once you know.

## 3. Access point

- `access point up: 5 GHz channel 36` in the report.
- On the phone, join **Cheryl's iPhone** (password `cheryl-travel-2026`).
- Open http://cheryl.lan (or http://192.168.77.1). The page should load
  and show the router's Wi-Fi as `5 GHz, channel 36`.
- Change the Wi-Fi password on the page, reconnect with the new one.

## 4. Uplink on a normal network

- On the page, **Find networks**, join your home Wi-Fi.
- Banner turns green (**Online**) within about 30 s.
- On the phone, browse a few sites.

## 5. Captive portal

Needs a real portal: a café, library, hotel or a phone hotspot app that has
one. At home, skip to step 6 and do this on the trip.

1. Join the portal network from the page. The banner should turn amber,
   **Login needed**, with an **Open login page** button.
2. On the phone, tap the button (or the phone may pop up the login sheet
   by itself). Log in.
3. Within about 15 s the banner turns green, and a second device (laptop)
   gets online without logging in.
4. If the portal remembers devices by MAC: set **Uplink MAC address** to
   "A new random address (saved)", log in again, reboot the router, and
   check you're still online without logging in.

## 6. Throughput (USB bus limit)

The Pi 3B's shared USB 2.0 bus should give roughly 60 to 90 Mbit/s total.

```sh
iperf3 -s                    # on the Pi
iperf3 -c 192.168.77.1 -t 20 # on the laptop, joined to the router's Wi-Fi
iperf3 -c 192.168.77.1 -t 20 -R
```

Then a speed test from the laptop through the uplink (fast.com). Write the
numbers down here:

| Test | Down | Up |
|---|---|---|
| Laptop to Pi (AP only) | | |
| Laptop to internet (AP + uplink) | | |

## 7. CAKE fair sharing

1. Run a speed test on the laptop and note the result.
2. On the page, set download and upload to about 90% of it.
3. Start a big download on the laptop and, at the same time, a video call
   or a speed test on the phone. Without CAKE the phone stalls; with it,
   both get roughly half and the call stays smooth.
4. `tc -s qdisc show dev ifb4up` should show traffic and drops in `cake`.

## 8. Heat and power

```sh
cheryl-hwcheck watch
```

Leave it running during the throughput tests. Under-voltage on a good
5 V / 3 A supply means the cable is too thin or long. Above 80 °C the Pi
throttles; a small heatsink fixes it.

## 9. Power bank and power cuts

- Run from the power bank for 30 minutes under load; watch for
  `under-voltage` in `cheryl-hwcheck watch`.
- Pull the power while the page is saving a setting. Plug back in: the
  router must boot normally (the root filesystem is read-only, and the
  settings partition is repaired or reformatted automatically).
- Boot time: `cheryl-hwcheck` prints `router up after N s`. Target is under
  15 s from power on.

## 10. Hotplug

Unplug the uplink adapter and plug it back in. It should switch modes again
(`logread | grep mt7612u`). Then press **Restart network** on the page; the
uplink comes back and rejoins on its own.

## 11. Cruise ship notes (for the trip)

- Ship portals usually tie a login to one device's MAC. Join the ship
  network from the router and log in from the phone through it; the ship
  then counts only the router.
- If the ship already has your phone logged in, copy the phone's MAC for
  the ship network (iPhone: Settings, Wi-Fi, the ship network, Private Wi-Fi
  Address) into **An address I type**, and turn the phone's own Wi-Fi to
  the router.
- Leave **Hide device sharing (TTL fix)** on.
- Set fair-sharing speeds after a speed test; ship links vary a lot, so
  redo it if things feel slow.
