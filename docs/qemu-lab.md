# Trying the router in QEMU

The QEMU image is the real router (same packages, same scripts) with five
virtual Wi-Fi radios standing in for the adapters, a hotel, a ship and a
phone. You can click through the web page exactly as you would on a trip.

## 1. Build (once, about 45 minutes)

On brian-server, from the repo folder:

```sh
git checkout claude/project-thread-3c1u7l   # until it's merged into main
make qemu
```

The build goes to `output-qemu/` and doesn't touch the Pi build in
`output/`. Later changes rebuild in a minute or two.

## 2. Boot it

```sh
make qemu-run
```

The console is this terminal. It's ready when you see
`cheryls-iphone login:` (about 30 seconds). Log in as `root`, no password.
To quit QEMU, press **Ctrl-A**, then **X**.

`make qemu-run` keeps its disk in `output-qemu/images/disk-run.img`, so
settings and saved networks survive between runs. Delete that file to start
from factory defaults.

## 3. Open the web page

QEMU forwards the page to port 8088 on brian-server, bound to localhost
only. From your desktop, open an SSH tunnel and leave it running:

```sh
ssh -L 8088:localhost:8088 brian@brian-server
```

Then browse to **http://localhost:8088**. (SSH is forwarded too, on 2222.)
Sign in as `admin` with the password from `board/cheryls-iphone/local.conf`,
or `cheryl-admin` if you haven't made one.

In the emulator the page answers in about 3 seconds per refresh, and slower
while a build is using every core. A real Pi is much faster.

## 4. Things to try

| Try | What happens |
|---|---|
| **Find networks**, join **Lab-Hotel** (open) | Banner turns amber: **Login needed** |
| On the console: `cheryl-lab login` | The lab phone signs in through the router; within 15 s the banner turns green |
| On the console: `cheryl-lab logout` | The hotel forgets the login; **Check internet** shows the portal again |
| **Uplink MAC address**, type `02:11:22:33:44:55`, **Apply** | The uplink reconnects with a MAC the hotel hasn't seen: Login needed again. Set it back to the adapter's address and you're online without signing in |
| Join **Lab-Ship**, password `shipshape2026` | Lab-Ship uses the router's own LAN subnet, so the LAN moves to 10.177.77.1 by itself |
| **Fair sharing**: Fixed, 20000 / 5000, **Save** | On the console, `tc qdisc show dev ifb4up` shows CAKE at 20 Mbit |
| **Fair sharing**: Automatic, join Lab-Ship, then on the console `cheryl-lab speed 3000` and `ip netns exec phone iperf3 -c 203.0.113.10 -R -t 30` | "Limit now" settles near 3 Mbit/s; `cheryl-lab speed 0` and it climbs back |
| **This router's Wi-Fi**: rename it | The AP restarts with the new name |
| **Factory reset** | Reboots with defaults (QEMU exits instead of rebooting if you used `make qemu-test`) |

The **Open login page** button links to the hotel portal at 10.88.0.1,
which only exists inside the VM, so it won't load in your desktop browser.
`cheryl-lab login` does that step for you.

Useful on the console: `cheryl status` (what the page shows, as JSON),
`logread | tail`, `cheryl-hwcheck`.

## 5. Automated test

```sh
make qemu-test
```

Boots a fresh copy three times and runs 51 checks; prints `SELF-TEST PASSED`
or the failures. Logs: `output-qemu/selftest/`.
