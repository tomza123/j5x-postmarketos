#!/usr/bin/env python3
"""Screen blanking + auto-shutdown on inactivity (robust)."""
import glob
import os
import select
import struct
import subprocess
import time

CHG = "/sys/class/power_supply/sm5703-charger/online"
BL_POWER = "/sys/class/backlight/panel/bl_power"
SCREEN_OFF_MIN = float(os.environ.get("SCREEN_OFF_MIN", "2"))
SHUTDOWN_MIN = float(os.environ.get("SHUTDOWN_MIN", "10"))
SSHD_BLOCKS = os.environ.get("SSHD_BLOCKS", "yes") == "yes"

EV_FMT = "llHHi"   # aarch64 input_event
EV_SZ = struct.calcsize(EV_FMT)


def open_inputs():
    fds = {}
    for dev in sorted(glob.glob("/dev/input/event*")):
        try:
            fds[os.open(dev, os.O_RDONLY | os.O_NONBLOCK)] = dev
        except OSError:
            pass
    return fds


def dpms_set(value):
    """value: "on" or "off" — use backlight bl_power (no DRM master needed)."""
    v = "0" if value == "on" else "4"
    try:
        with open(BL_POWER, "w") as f:
            f.write(v)
    except Exception:
        pass


def ssh_sessions():
    try:
        out = subprocess.run(["who"], capture_output=True, text=True, timeout=5).stdout
        return len([l for l in out.splitlines() if l.strip()])
    except Exception:
        return 0


def main():
    fds = open_inputs()
    last = time.time()
    screen_off = False
    dpms_set("on")
    print(f"idle-monitor: {len(fds)} input seadet, screen {SCREEN_OFF_MIN} min, "
          f"shutdown {SHUTDOWN_MIN} min, sshd_blocks={SSHD_BLOCKS}", flush=True)

    while True:
        try:
            ready, _, _ = select.select(list(fds), [], [], 1.0)
        except Exception:
            ready = []
        for fd in ready:
            try:
                while True:
                    data = os.read(fd, EV_SZ * 8)
                    if len(data) < EV_SZ:
                        break
                    last = time.time()
                    if len(data) < EV_SZ * 8:
                        break
            except OSError:
                pass

        idle = time.time() - last
        try:
            online = int(open(CHG).read().strip())
        except Exception:
            online = 0

        if screen_off and idle < SCREEN_OFF_MIN * 60:
            dpms_set("on")
            screen_off = False
        if not screen_off and idle >= SCREEN_OFF_MIN * 60:
            dpms_set("off")
            screen_off = True

        block_ssh = SSHD_BLOCKS and ssh_sessions() > 0
        if idle >= SHUTDOWN_MIN * 60 and online == 0 and not block_ssh:
            print(f"idle-monitor: {int(idle/60)} min idle -> poweroff", flush=True)
            subprocess.run(["sync"])
            # -f: do not get stuck waiting for units to stop (shutdown hangs)
            subprocess.run(["systemctl", "poweroff", "--force"])
            return

        # if devices are added/removed, reopen them
        if len(fds) != len(glob.glob("/dev/input/event*")):
            for fd in list(fds):
                try:
                    os.close(fd)
                except Exception:
                    pass
            fds = open_inputs()


if __name__ == "__main__":
    main()
