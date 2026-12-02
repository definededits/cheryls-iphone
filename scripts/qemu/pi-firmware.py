#!/usr/bin/env python3
"""Stand-in for the Raspberry Pi firmware when booting the A/B (OTA) image
in QEMU.

On a Pi, the GPU firmware reads config.txt from the FAT boot partition,
takes the kernel and cmdline.txt from the folder named by os_prefix=, and
boots it. After a "reboot 0 tryboot" it reads tryboot.txt instead, once.
This script does the same against the QEMU disk image before every boot:

  * reads config.txt (or tryboot.txt if the guest left a TRYBOOT file,
    which it deletes, so the trial happens once),
  * copies <os_prefix>zImage and <os_prefix>cmdline.txt out with mtools,
  * starts QEMU with them, and boots again whenever the guest reboots.

It stops when the guest powers off (or after one boot with --once).
Used by scripts/qemu/run.sh and scripts/qemu/ota-test.py.
"""
import argparse
import json
import os
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time


def p1_offset(disk):
    """Byte offset of the first MBR partition (the FAT boot partition)."""
    with open(disk, 'rb') as f:
        mbr = f.read(512)
    if mbr[510:512] != b'\x55\xaa':
        raise SystemExit(f'{disk}: no MBR')
    start = struct.unpack_from('<I', mbr, 446 + 8)[0]
    return start * 512


class Firmware:
    def __init__(self, disk, host_bin, qemu=None, append='', web_port=8088,
                 ssh_port=2222, serial=None, log=None):
        self.disk = disk
        self.bin = host_bin
        self.qemu = qemu or os.path.join(host_bin, 'qemu-system-arm')
        self.append = append
        self.web_port = web_port
        self.ssh_port = ssh_port
        self.serial = serial      # None = this terminal; else a log file path
        self.log = log or (lambda m: print(f'[firmware] {m}', file=sys.stderr))
        self.proc = None
        self.reason = None
        self.boots = []           # (slot, tryboot?) per boot

    def _mtools(self, tool, *args):
        img = f'{self.disk}@@{p1_offset(self.disk)}'
        env = dict(os.environ, MTOOLS_SKIP_CHECK='1')
        return subprocess.run([os.path.join(self.bin, tool), '-i', img, *args],
                              capture_output=True, env=env)

    def _read(self, name):
        r = self._mtools('mtype', f'::{name}')
        return r.stdout.decode() if r.returncode == 0 else None

    def choose(self):
        """Pick config.txt or tryboot.txt, like the firmware does."""
        tryboot = self._mtools('mdir', '-b', '::TRYBOOT').returncode == 0
        cfg = None
        if tryboot:
            self._mtools('mdel', '::TRYBOOT')   # one-shot, like the real flag
            cfg = self._read('tryboot.txt')
            if cfg is None:
                self.log('TRYBOOT set but no tryboot.txt; using config.txt')
                tryboot = False
        if cfg is None:
            cfg = self._read('config.txt') or ''
        prefix = ''
        for line in cfg.splitlines():
            if line.startswith('os_prefix='):
                prefix = line.split('=', 1)[1].strip()
        return prefix, tryboot

    def start(self, extra_qemu=()):
        prefix, tryboot = self.choose()
        tmp = tempfile.mkdtemp(prefix='qemu-fw-')
        for f in ('zImage', 'cmdline.txt'):
            r = self._mtools('mcopy', '-n', f'::{prefix}{f}', os.path.join(tmp, f))
            if r.returncode:
                raise SystemExit(f'firmware: no {prefix}{f} on the boot partition')
        cmdline = open(os.path.join(tmp, 'cmdline.txt')).read().strip()
        if self.append:
            cmdline += ' ' + self.append
        slot = prefix.strip('/') or '?'
        self.boots.append((slot, tryboot))
        self.log(f'booting slot {slot}{" (tryboot)" if tryboot else ""}')
        self.qmp_path = os.path.join(tmp, 'qmp.sock')
        args = [self.qemu, '-M', 'virt', '-cpu', 'max', '-smp', '2', '-m', '512',
                '-kernel', os.path.join(tmp, 'zImage'), '-append', cmdline,
                '-drive', f'file={self.disk},if=none,format=raw,id=hd0',
                '-device', 'virtio-blk-device,drive=hd0',
                '-netdev', f'user,id=mgmt,hostfwd=tcp:127.0.0.1:{self.web_port}-:80,'
                           f'hostfwd=tcp:127.0.0.1:{self.ssh_port}-:22',
                '-device', 'virtio-net-device,netdev=mgmt',
                '-device', 'virtio-rng-device',
                '-no-reboot', '-qmp', f'unix:{self.qmp_path},server=on,wait=off',
                *extra_qemu]
        if self.serial is None:
            args += ['-nographic']
            out = None
        else:
            args += ['-display', 'none', '-serial', 'stdio', '-monitor', 'none']
            out = open(self.serial, 'ab')
        self.reason = None
        self.proc = subprocess.Popen(args, stdin=subprocess.DEVNULL if out else None,
                                     stdout=out, stderr=subprocess.STDOUT if out else None)
        self._tmp = tmp
        threading.Thread(target=self._watch_qmp, daemon=True).start()
        return slot, tryboot

    def _watch_qmp(self):
        """Learn whether the guest rebooted or powered off."""
        for _ in range(100):
            try:
                s = socket.socket(socket.AF_UNIX)
                s.connect(self.qmp_path)
                break
            except OSError:
                time.sleep(0.1)
        else:
            return
        f = s.makefile('rw')
        f.readline()
        f.write(json.dumps({'execute': 'qmp_capabilities'}) + '\n')
        f.flush()
        for line in f:
            try:
                msg = json.loads(line)
            except ValueError:
                continue
            if msg.get('event') == 'SHUTDOWN':
                self.reason = msg.get('data', {}).get('reason')

    def wait(self):
        self.proc.wait()
        shutil.rmtree(self._tmp, ignore_errors=True)
        return self.reason

    def power_cut(self):
        """Pull the plug: kill QEMU without letting the guest shut down."""
        self.reason = 'power-cut'
        self.proc.kill()

    def run(self, once=False, extra_qemu=()):
        while True:
            self.start(extra_qemu)
            reason = self.wait()
            if once or reason not in ('guest-reset',):
                self.log(f'stopped ({reason or "qemu exited"})')
                return reason
            self.log('guest rebooted')


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--disk', required=True)
    ap.add_argument('--host-bin', required=True, help='output-qemu/host/bin')
    ap.add_argument('--append', default='')
    ap.add_argument('--web-port', type=int, default=8088)
    ap.add_argument('--ssh-port', type=int, default=2222)
    ap.add_argument('--once', action='store_true', help='stop after one boot')
    a = ap.parse_args()
    fw = Firmware(a.disk, a.host_bin, append=a.append, web_port=a.web_port,
                  ssh_port=a.ssh_port)
    fw.run(once=a.once)


if __name__ == '__main__':
    main()
