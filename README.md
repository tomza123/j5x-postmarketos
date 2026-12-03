# Samsung Galaxy J5 2016 — mainline Linux (postmarketOS)

Running **postmarketOS v26.06** with **Linux 6.12.1-msm8916** on a
**Samsung Galaxy J5 2016 (SM-J510FN, j5xnlte)**, booting from internal eMMC
without Android.

This repository documents how the port was done, what works, what does not,
and contains the kernel patches, config and userspace services needed to
reproduce it.

## Status

| | |
|---|---|
| Device | Samsung Galaxy J5 2016 (SM-J510FN / j5x) |
| SoC | Qualcomm MSM8916, 4× Cortex-A53 |
| RAM / display | 2 GB / 720×1280 OLED |
| Bootloader | lk2nd `09fb57e-no-screen-log` (replaces Android boot on `p16`) |
| Kernel | `linux-postmarketos-qcom-msm8916` 6.12.1-r15 |
| Rootfs | postmarketOS v26.06, ext4 on `userdata` (`p28`) |
| Boot files | ext2 on `system` (`p25`), extlinux |
| UI | console + cage/Wayland (separate app) |

```
Samsung aboot (p16)
  └─ lk2nd
       └─ p25 (ext2) /extlinux/extlinux.conf → /vmlinuz + /dtb + /initramfs
       └─ p28 (ext4) postmarketOS root
```

## What works

- Boot from eMMC via lk2nd + extlinux
- Display (720×1280), brightness 0–255, touchscreen, capacitive touch keys
- Wi-Fi, SSH, USB networking (`172.16.42.1`)
- Bluetooth (basic)
- Audio playback and microphone (with the ALSA/UCM quirks described in the doc)
- Accelerometer (`lis2hh12`), hall sensor, buttons
- Battery gauge, charger, 70% charge limit
- GPU/DRM firmware (Adreno A300)
- Power management workaround: screen-off + auto-shutdown

## What does not work (or is partial)

- **Suspend/s2idle**: sleeps but does not wake (no MPM/RPM wakeup in mainline
  msm8916); masked, replaced by auto-shutdown
- **Camera**: driver patches exist, but not in the final kernel package and no
  userspace
- **Modem calls/SMS/mobile data**: modem runs only for the audio DSP
- **GNSS**, **proximity sensor**, **flashlight**: not enabled
- **Hardware video decode**: Venus nodes exist, untested

## Repository contents

| Path | Contents |
|---|---|
| [`REPRODUCE.md`](REPRODUCE.md) | Full write-up (English): boot chain, lk2nd, pmbootstrap, migration to eMMC, gotchas, restore |
| [`REPRODUCE.et.md`](REPRODUCE.et.md) | Same document in Estonian |
| `patches/` | 10 kernel patches (SM5703 MFD/regulators/fuel gauge/charger, j5x DT, regmap debugfs, panel backlight, Coreriver touch keys) |
| `config/` | Exact kernel config (`config-postmarketos-qcom-msm8916.aarch64`) |
| `services/` | charge-limit, idle-monitor, ac-keepawake, modem-off, Wi-Fi powersave |

## Quick start

Read [`REPRODUCE.md`](REPRODUCE.md). The minimum to boot:

1. Flash lk2nd to `p16` with TWRP `dd` or `heimdall` (not `fastboot flash boot`).
2. Put kernel + dtb + initramfs + `extlinux.conf` on `p25` (ext2).
3. Put the rootfs on `p28` (ext4), with `fstab` and `extlinux.conf` using
   **PARTUUIDs**.
4. Keep the Android bootloader unlocked; `p25`/`p28` are overwritten and
   Android is lost.

> **Warning:** these steps destroy Android. Back up boot/system/data and EFS
> first.

## Upstream

- lk2nd: https://github.com/msm8916-mainline/lk2nd
- Kernel: https://github.com/msm8916-mainline/linux (`v6.12.1-msm8916`)
- pmaports: https://gitlab.postmarketos.org/postmarketOS/pmaports (`v26.06`)
- Device wiki: https://wiki.postmarketos.org/wiki/Samsung_Galaxy_J5_2016_(samsung-j5x)

## License

Kernel patches are `GPL-2.0-only`, matching the kernel. Documentation and
userspace service scripts are provided under the same terms unless noted
otherwise. See [`COPYING`](COPYING).
