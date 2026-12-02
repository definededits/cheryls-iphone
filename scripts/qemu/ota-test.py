#!/usr/bin/env python3
"""End-to-end OTA test in QEMU (make qemu-ota-test).

Boots a fresh copy of the A/B image under scripts/qemu/pi-firmware.py and pushes
updates to it with scripts/ota/push.sh, over SSH, exactly as you would to
the Pi:

  1. a good update: slot B boots once (tryboot), passes its health check
     and becomes permanent; it stays on B after a plain reboot
  2. a broken update (--test-fail): the trial boot of slot A fails its
     health check, reboots, and the router is back on B
  3. a hanging update (--test-hang): slot A starts but never confirms; we
     cut the power, and the router comes back on B
  4. settings on /data survive all of it

Needs your SSH key in the image (scripts/ota/setup-key.sh before building).
"""
import functools
import http.server
import os
import shutil
import subprocess
import sys
import threading
import time

TOP = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(TOP, 'scripts', 'qemu'))
from importlib.machinery import SourceFileLoader  # noqa: E402
fwmod = SourceFileLoader('qemu_fw', os.path.join(TOP, 'scripts', 'qemu', 'pi-firmware.py')).load_module()

O = os.environ.get('O', os.path.join(TOP, 'output-qemu'))
LOGS = os.path.join(O, 'ota-test')
SSH_PORT = 12322
SSH = ['ssh', '-p', str(SSH_PORT), '-o', 'StrictHostKeyChecking=no',
       '-o', 'UserKnownHostsFile=/dev/null', '-o', 'LogLevel=ERROR',
       '-o', 'ConnectTimeout=5', '-o', 'BatchMode=yes', 'root@127.0.0.1']

results = []
import threading  # noqa: E402


def say(msg):
    print(msg, flush=True)


def check(name, ok, detail=''):
    results.append(ok)
    say(f'{"PASS" if ok else "FAIL"}: {name}{"  (" + detail + ")" if detail and not ok else ""}')
    return ok


def ssh(cmd, timeout=60):
    r = subprocess.run(SSH + [cmd], capture_output=True, text=True, timeout=timeout)
    return r.returncode, r.stdout


def status():
    rc, out = ssh('cheryl-ota status', timeout=30)
    if rc:
        return None
    return dict(l.split('=', 1) for l in out.splitlines() if '=' in l)


def wait_ssh(limit=240):
    end = time.time() + limit
    while time.time() < end:
        try:
            if ssh('true', timeout=15)[0] == 0:
                return True
        except subprocess.TimeoutExpired:
            pass
        time.sleep(3)
    return False


def wait_status(pred, limit=300):
    end = time.time() + limit
    st = None
    while time.time() < end:
        try:
            st = status()
        except subprocess.TimeoutExpired:
            st = None
        if st and pred(st):
            return st
        time.sleep(5)
    return st


def push(*args):
    env = dict(os.environ, O=O, OTA_SSH_OPTS=' '.join(SSH[3:-1]))
    r = subprocess.run([os.path.join(TOP, 'scripts', 'ota', 'push.sh'), '-p', str(SSH_PORT),
                        '--no-wait', *args, '127.0.0.1'],
                       capture_output=True, text=True, env=env, timeout=900)
    with open(os.path.join(LOGS, 'push.log'), 'a') as f:
        f.write(f'\n### ota-push {" ".join(args)} -> {r.returncode}\n{r.stdout}{r.stderr}')
    return r.returncode


class Machine:
    """The QEMU 'Pi', rebooting itself as the guest asks, until stopped."""

    def __init__(self, disk):
        self.fw = fwmod.Firmware(disk, os.path.join(O, 'host', 'bin'), web_port=18088,
                                 ssh_port=SSH_PORT, serial=os.path.join(LOGS, 'console.log'),
                                 log=lambda m: say(f'  [firmware] {m}'))
        self.stop = False
        self.t = threading.Thread(target=self._loop, daemon=True)
        self.t.start()

    def _loop(self):
        while not self.stop:
            self.fw.start()
            self.fw.wait()

    def power_cut(self):
        say('  [test] cutting the power')
        self.fw.power_cut()

    def shutdown(self):
        self.stop = True
        if self.fw.proc and self.fw.proc.poll() is None:
            self.fw.proc.kill()


def make_release(dest, bump=0, tamper=False):
    """Build a release dir from this build with scripts/ota/release.sh; bump
    its BUILD_EPOCH (re-signed), or tamper with it after signing."""
    subprocess.run([os.path.join(TOP, 'scripts', 'ota', 'release.sh'), '-O', O], check=True,
                   capture_output=True)
    shutil.rmtree(dest, ignore_errors=True)
    shutil.copytree(os.path.join(O, 'ota-release'), dest)
    mf = os.path.join(dest, 'cheryl-ota.manifest')
    lines = open(mf).read().splitlines()
    if bump:
        lines = [f'BUILD_EPOCH={int(l.split("=")[1]) + bump}' if l.startswith('BUILD_EPOCH=') else
                 (l + '-newer' if l.startswith('VERSION=') else l) for l in lines]
        open(mf, 'w').write('\n'.join(lines) + '\n')
        key = os.path.join(os.environ.get('CHERYL_OTA_KEYDIR', os.path.expanduser('~/.config/cheryl-ota')), 'signing.key')
        subprocess.run(['openssl', 'pkeyutl', '-sign', '-inkey', key, '-rawin', '-in', mf,
                        '-out', mf + '.sig'], check=True)
    if tamper:
        open(mf, 'a').write('# changed after signing\n')


def serve(directory):
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=directory)
    handler.log_message = lambda *a: None
    srv = http.server.ThreadingHTTPServer(('0.0.0.0', 0), handler)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv


def pull_tests(m):
    rel = os.path.join(LOGS, 'release')
    srv = serve(rel)
    port = srv.server_address[1]
    # QEMU's user network reaches this host as 10.0.2.2
    ssh(f'cheryl set OTA_PULL_URL http://10.0.2.2:{port}')

    make_release(rel)
    rc, out = ssh('cheryl-ota pull-check')
    check('same build: "up to date"', rc != 0 and 'up to date' in out, out.strip())

    make_release(rel, bump=3600, tamper=True)
    rc, out = ssh('cheryl-ota pull-check 2>&1')
    check('tampered release refused (bad signature)', rc != 0 and 'signature' in out, out.strip())

    make_release(rel, bump=3600)
    rc, out = ssh('cheryl-ota pull-check')
    check('newer signed release found', rc == 0 and 'available' in out, out.strip())
    before = status()
    ssh('setsid cheryl-ota pull-install > /tmp/pull.log 2>&1 < /dev/null &')
    target = 'a' if before['running'] == 'b' else 'b'
    st = wait_status(lambda s: s.get('running') == target and s.get('state_RESULT') in ('ok', 'rolled-back'), 600)
    check(f'release pulled, installed on slot {target} and committed',
          st and st.get('state_RESULT') == 'ok' and st['committed'] == target and
          st.get(f'version_{target}', '').endswith('-newer'), str(st))
    srv.shutdown()


def main():
    shutil.rmtree(LOGS, ignore_errors=True)
    os.makedirs(LOGS)
    disk = os.path.join(LOGS, 'disk.img')
    shutil.copy(os.path.join(O, 'images', 'disk.img'), disk)
    m = Machine(disk)
    try:
        say('== Boot the fresh image')
        if not check('router reachable over SSH', wait_ssh()):
            return
        st = wait_status(lambda s: 'running' in s, 60)
        check('running slot A, committed A', st and st['running'] == 'a' and st['committed'] == 'a', str(st))
        ssh('cheryl set SHAPE_DOWN_KBIT 12345')

        say('== 1. Good update to slot B')
        check('push to slot B succeeds', push() == 0)
        st = wait_status(lambda s: s.get('state_RESULT') in ('ok', 'rolled-back'))
        check('slot B passed its health check and was committed',
              st and st.get('state_RESULT') == 'ok' and st['running'] == 'b' and st['committed'] == 'b', str(st))
        check('slot B was booted through tryboot', ('b', True) in m.fw.boots, str(m.fw.boots))
        ssh('reboot')
        time.sleep(15)
        wait_ssh()
        st = wait_status(lambda s: 'running' in s, 60)
        check('still on slot B after a plain reboot', st and st['running'] == 'b', str(st))

        say('== 2. Broken update to slot A (fails its health check)')
        check('push to slot A succeeds', push('--test-fail') == 0)
        # The trial records its failure, then reboots into the old slot
        st = wait_status(lambda s: s.get('state_RESULT') == 'ok'
                         or (s.get('state_RESULT') == 'rolled-back' and s.get('running') == 'b'))
        check('rolled back to slot B', st and st.get('state_RESULT') == 'rolled-back'
              and st['running'] == 'b' and st['committed'] == 'b', str(st))
        check('reason is the failed health check', st and 'health check failed' in st.get('state_REASON', ''), str(st))

        say('== 3. Hanging update to slot A (never confirms)')
        boots_before = len(m.fw.boots)
        check('push to slot A succeeds', push('--test-hang') == 0)
        st = wait_status(lambda s: s.get('running') == 'a', 240)
        check('slot A started on trial', st and st['running'] == 'a' and st['committed'] == 'b', str(st))
        time.sleep(10)
        m.power_cut()
        time.sleep(5)
        wait_ssh()
        st = wait_status(lambda s: s.get('running') == 'b' and s.get('state_RESULT') != 'pending')
        check('back on slot B after the power cut', st and st['running'] == 'b'
              and st.get('state_RESULT') == 'rolled-back', str(st))
        check('reason says it never confirmed', st and 'never confirmed' in st.get('state_REASON', ''), str(st))
        say(f'  boots: {m.fw.boots[boots_before:]}')

        say('== 4. Pulling a signed release (OTA from anywhere)')
        pull_tests(m)

        say('== 5. Settings')
        rc, out = ssh('cheryl get SHAPE_DOWN_KBIT')
        check('settings survived every update and rollback', out.strip() == '12345', out.strip())
        rc, out = ssh('cheryl-ota status')
        say('  ' + out.replace('\n', '\n  '))
    finally:
        m.shutdown()
        passed = sum(results)
        say(f'OTA TEST RESULT pass={passed} fail={len(results) - passed}')
        say(f'Logs: {LOGS}')
    sys.exit(0 if all(results) else 1)


if __name__ == '__main__':
    main()
