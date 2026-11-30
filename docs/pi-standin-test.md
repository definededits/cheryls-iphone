# Testing on the Pi before the adapters arrive (Phase 4)

The image works on a bare Pi 3B. With no USB adapters plugged in, the
router picks these roles by itself:

| Role | Interface |
|---|---|
| Access point | built-in Wi-Fi (`wlan0`, 2.4 GHz only on the 3B) |
| Uplink | Ethernet (`eth0`), plugged into your home router |

So you can test almost everything except the 5 GHz radios: the web page,
DHCP and DNS, NAT, the firewall, CAKE, portal detection, MAC cloning and the
read-only system.

Boot waits up to 12 s for adapters before falling back, so the first boot
without them is a little slow. That's expected.

## Steps

1. Flash `output/images/sdcard.img`, plug Ethernet into your home router,
   power on.
2. On the phone, join **Cheryl's iPhone** (2.4 GHz, password
   `cheryl-travel-2026`).
3. Open http://cheryl.lan. The banner should be green (**Online**), the
   router's Wi-Fi should say `2.4 GHz, channel 6`, and the uplink should
   say `Ethernet (eth0)`.
4. Fair sharing: set download and upload, save, and check
   `tc qdisc show dev ifb4up` on the console shows the new bandwidth.
5. MAC cloning: set **An address I type** to `02:11:22:33:44:55`. Your home
   router's device list should show a new device with that address. Set it
   back to the adapter's own address.
6. Read-only system: on the console, `touch /x` must fail with
   "Read-only file system". Reboot and check the settings from steps 4 and 5
   stayed.
7. Factory reset: put an empty file named `cheryl-reset` on the SD card's
   boot partition from a computer, boot, and check the settings are back to
   defaults (or use **Factory reset** on the page).
8. Run `cheryl-hwcheck`. Adapter lines will warn (no adapters yet); the
   router and Pi health sections should pass.

## Alternative: built-in Wi-Fi as the uplink

To test joining a Wi-Fi network (and a real captive portal) without
adapters, make the built-in Wi-Fi the uplink and use Ethernet for the LAN:

```sh
cheryl set AP_IFACE none
cheryl set UPLINK_IFACE wlan0
cheryl restart
```

Plug a laptop into the Pi's Ethernet port; it gets an address from the
router and can open http://cheryl.lan to pick a network. Undo with
`cheryl unset AP_IFACE; cheryl unset UPLINK_IFACE; cheryl restart`.

## The QEMU lab

`make qemu-test` on brian-server runs the same checks (and more) against
virtual radios, including a fake hotel with a captive portal and a WPA2
"ship" network. `make qemu-run` boots it interactively; the web page is on
http://localhost:8080 on the server.
