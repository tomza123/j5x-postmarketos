# Samsung Galaxy J5 (2016) — Running Linux

**Status:** 2026-12-03. The phone runs postmarketOS from internal storage,
without Android. Kernel 6.12.1-msm8916-r15, pmOS v26.06, lk2nd bootloader.

This document covers only the Linux bring-up: what we did, what it requires,
what works and what does not. The Jutumasin/LLM stack is a separate topic.

---

## 1. Result

```
Samsung aboot (p16, 13 MB)
  └─ lk2nd 09fb57e-no-screen-log (430 KB, 444432 bytes written to p16)
       └─ eMMC p25 "system" (2.9 GB, ext2) = pmOS /boot
            /extlinux/extlinux.conf
              kernel  /vmlinuz
              fdt     /msm8916-samsung-j5x.dtb
              initrd  /initramfs
              append  pmos_boot=PARTUUID... pmos_root=PARTUUID...
       └─ eMMC p28 "userdata" (11.3 GB, ext4) = pmOS /
```

| Partition | Former role | New role | Filesystem |
|---|---|---|---|
| `mmcblk0p16` (13 MB) | Android BOOT | lk2nd | — |
| `mmcblk0p25` (2.9 GB) | Android system | pmOS `/boot` | ext2 |
| `mmcblk0p28` (11.3 GB) | Android userdata | pmOS `/` | ext4 |

Android `system` and `userdata` are gone. Partition `p16` contains lk2nd,
not the Android kernel.

---

## 2. Hardware and software

- Samsung Galaxy J5 2016, **SM-J510FN** (j5xnlte), Qualcomm MSM8916,
  4× Cortex-A53, 2 GB RAM (~1.8 GiB usable), 720×1280 OLED.
- Host: Arch Linux, `pmbootstrap` + pmaports **v26.06**, `heimdall`,
  `android-tools` (fastboot/adb), `e2fsprogs`, `rsync`.
- Kernel: `linux-postmarketos-qcom-msm8916` **6.12.1-r15**
  (msm8916-mainline/linux, tag `v6.12.1-msm8916`).
- pmOS: `postmarketos v26.06`, user `tom` (uid 10000), hostname
  `samsung-j5x`.

---

## 3. Stage 0 — backup and preparation

Before writing anything:

1. Unlock the bootloader (`OEM unlock`) and make a full TWRP backup of
   **boot, system, data, EFS/modem** (EFS is critical — without it the modem
   will not work later). TWRP is assumed to be installed; if not, flash it
   once with `heimdall flash --RECOVERY twrp-3.7.0_9-0-j5xnlte.img` and boot
   it with **Vol Up + Home + Power**.
2. Save the original contents of the Android `boot` partition:
   ```bash
   adb shell su -c 'dd if=/dev/block/bootdevice/by-name/boot of=/sdcard/boot-orig.img'
   adb pull /sdcard/boot-orig.img
   ```
3. Record the Android partition table (`sgdisk --print` or `lsblk`),
   especially the PARTUUIDs of `p16`, `p25`, `p28` — you will need them later.

Our final layout:

```
p16  PARTLABEL=boot      13 MB
p25  PARTLABEL=system    2.9 GB   PARTUUID=00000019-0000-0000-0000-000000000000
p28  PARTLABEL=userdata  11.3 GB  PARTUUID=0000001c-0000-0000-0000-000000000000
```

> **Warning:** writing `p25` and `p28` destroys Android. Do not do it until
> the backup exists and has been verified.

---

## 4. Stage 1 — lk2nd

Samsung's aboot does not boot extlinux or a standard pmOS kernel directly.
You need **lk2nd** (the msm8916-mainline bootloader) in between; it scans
eMMC, finds `/boot/extlinux/extlinux.conf`, and boots the kernel + dtb +
initramfs.

### Installation

1. Put the phone into download mode: **Vol Down + Home + Power**, then
   Vol Up.
2. On the host:
   ```bash
   heimdall print-pit                    # check that the device is visible
   heimdall flash --BOOT lk2nd-msm8916.img
   ```
   Release image: `https://github.com/msm8916-mainline/lk2nd/releases`
   (`lk2nd-msm8916.img`, ~428 KB).

### Building lk2nd yourself (this worked)

The initial hand-packaged image did not boot, but **lk2nd's own build
system** automatically packages the QCDT table and device DTB that Samsung's
aboot requires. An image built this way boots. Source: commit `09fb57e`
(`msm8916-mainline/lk2nd`).

Build dependencies: `arm-none-eabi-gcc`, `dtc`, `libfdt`, `python3`, `make`.

```bash
git clone https://github.com/msm8916-mainline/lk2nd.git
cd lk2nd && git checkout 09fb57e

# disable the on-screen log: project/msm8916.mk
#   #DEFINES += ENABLE_FBCON_LOGGING=1

make -j8 \
  TOOLCHAIN_PREFIX=arm-none-eabi- \
  LK2ND_VERSION=09fb57e-no-screen-log \
  DEBUG=1 \
  lk2nd-msm8916

# output: build-lk2nd-msm8916/lk2nd.img  (430096 B)
# sha256: 11d76135ace8530b99c542dfd627e3f0b05295890d31a3df949b6adebd068f25
```

Important build flags:

| Flag | Effect |
|---|---|
| `LK2ND_VERSION=...` | Version string shown by `fastboot getvar lk2nd:version` and, in Linux, `/proc/device-tree/chosen/lk2nd,version` |
| `DEBUG=2` | Prints the filesystem tree to the display before looking for `extlinux.conf` (diagnostics) |
| `DEBUG_FBCON=1` | Log to the display; `0` + `ENABLE_FBCON_LOGGING` disabled = clean screen, log still readable over fastboot |
| `LK2ND_FORCE_FASTBOOT=1` | Always enter the fastboot menu — reaching it with the volume key was not reliable |

Images we verified: `debug` (444432 B), `force-fastboot` (444432 B),
`quiet` and `no-screen-log` (430096 B). 444432 bytes are written to p16
(the rest is null padding).

### Writing to p16

From TWRP (this worked):

```bash
adb push lk2nd-msm8916-no-screen-log.img /tmp/lk2nd.img
adb shell
dd if=/tmp/lk2nd.img of=/dev/block/bootdevice/by-name/boot
sync
```

- TWRP's toybox `dd` does not support `conv=fsync`; if you get
  `dd: conv option disabled`, drop `conv` and run `sync` separately.
- Before writing, make a full copy of the BOOT partition; afterwards compare
  the read-back bytes with the image (`sha256sum` of the first 444432 bytes).
- `heimdall flash --BOOT lk2nd-msm8916.img` also works (download mode).
- **`fastboot flash boot` does not write where aboot reads** — do not use it.

Verify:

```bash
# in lk2nd fastboot:
fastboot getvar lk2nd:version
# in Linux:
cat /proc/device-tree/chosen/lk2nd,version
```

Both must show the same version (ours: `09fb57e-no-screen-log`). This is the
strongest proof that p16 booted exactly the image you just wrote — not an old
release and not a partial write.

### What went wrong here

- **The hand-made image from `lk.bin` (409600 B) did not boot.** `lk.bin`
  itself was built correctly, but aboot requires lk2nd's build-system
  packaging (QCDT + DTB + header). Do not package it yourself — use
  `make ... lk2nd-msm8916`.
- One earlier attempt also stalled at the `dd` stage: TWRP `dd` does not
  support `conv=fsync`. The final 430096 B `no-screen-log` image was written
  with `sync`, and its version is currently `09fb57e-no-screen-log` on the
  phone.
- **QCDT requirement:** if you boot a `boot.img` directly (not through
  lk2nd), it must contain a QCDT dtb table. Without it, aboot says
  `dtb not found`. lk2nd's own build adds it automatically; pmbootstrap
  produces a correct boot.img.

---

## 5. Stage 2 — building the pmOS image

### 5.1 pmbootstrap

```bash
git clone https://gitlab.postmarketos.org/postmarketOS/pmbootstrap.git ~/pmbootstrap
git clone -b v26.06 --depth 1 \
  https://gitlab.postmarketos.org/postmarketOS/pmaports.git ~/pmaports
cd ~/pmbootstrap
./pmbootstrap.py config aports ~/pmaports
./pmbootstrap.py init
```

`init` answers:

```
Vendor:    samsung
Device:    samsung-j5x
UI:        none              # console; later cage + Jutumasin
Hostname:  j5
Username:  tom
Kernel:    linux-postmarketos-qcom-msm8916 (default)
SSH:       yes
```

### 5.2 Kernel patches

The final package contains **10 patches** (files in `patches/`):

| Patch | What it does |
|---|---|
| `0001-mfd-sm5703-...patch` | SM5703 MFD core (I2C, regmap, IRQ) |
| `0002-regulator-sm5703-...patch` | SM5703 regulators (LDO/BUCK) |
| `0006-power-supply-Add-Silicon-Mitus-SM5703-fuel-gauge...patch` | fuel gauge |
| `0011-power-supply-Add-SM5703-charger-status...patch` | charger status |
| `0012-power-supply-sm5703-fuel-gauge-Derive-status...patch` | derive charging status from battery data |
| `j5x-sm5703.dts.patch` | j5x DT: SM5703 @0x49, fuel gauge @0x71, battery tables |
| `0013-regmap-allow-write-via-debugfs.patch` | make regmap debugfs writable (charge-limit) |
| `0014-panel-samsung-s6e8aa5x01-add-backlight.patch` | panel backlight (`/sys/class/backlight/panel`) |
| `0005-Input-tm2-touchkey-Add-Coreriver-TC300K-bitmap-key-r.patch` | `tm2-touchkey`: add the Coreriver TC300K bitmap variant (press bits low nibble, release bits high nibble) |
| `0015-arm64-dts-qcom-samsung-j5x-add-touchkeys.patch` | j5x DT: i2c-touchkey at `0x20`, GPIO 101/102 SDA/SCL, IRQ 98, 3.3 V enable 120, `KEY_APPSELECT`/`KEY_BACK` |

Add the patches to the pmaports kernel package's `source=` and
`sha512sums`. Easiest: copy `patches/*` into
`device/testing/linux-postmarketos-qcom-msm8916/`, add the names to
`source=`, then run `pmbootstrap checksum linux-postmarketos-qcom-msm8916`.

### 5.3 Kernel config

Added to `config-postmarketos-qcom-msm8916.aarch64`:

```
CONFIG_MFD_SM5703=m
CONFIG_REGULATOR_SM5703=m
CONFIG_BATTERY_SM5703=m
CONFIG_CHARGER_SM5703=m
CONFIG_KEYBOARD_TM2_TOUCHKEY=m   # already present in the base config
CONFIG_INTERCONNECT_QCOM=y
CONFIG_INTERCONNECT_QCOM_MSM8916=y
CONFIG_SUSPEND=y
CONFIG_REGMAP_ALLOW_WRITE_DEBUGFS=y
```

`INTERCONNECT` was needed so the bimc/pcnoc/snoc providers appear; without
them several devices did not read their clocks. `SUSPEND` was added later
for s2idle, but wake-up still did not work — see section 8.

### 5.4 Build and image

```bash
cd ~/pmbootstrap
./pmbootstrap.py checksum linux-postmarketos-qcom-msm8916
./pmbootstrap.py build --force linux-postmarketos-qcom-msm8916
./pmbootstrap.py install --split        # separate boot + root images
./pmbootstrap.py export                 # symlinks/copies images for use
# or write directly to an SD card:
./pmbootstrap.py install --disk /dev/sdX
```

`pmbootstrap export` puts the images under `/tmp/postmarketOS-export/`;
the exact filenames depend on the pmbootstrap version. We used the
`--split` outputs:

```
pmos-boot-p1.img   510 MB  ext2  (label pmOS_boot)
pmos-root.ext4     871 MB  ext4  (label pmOS_root)
```

These are ordinary filesystem images that can be written to a partition with
`dd`, or modified with `debugfs` before writing.

---

## 6. Stage 3 — first boot from an SD card

Before writing to internal storage, it made sense to bring the whole system
up from an SD card:

1. Write the pmOS image to the SD card (`pmbootstrap install --disk /dev/sdX`
   or `dd` the split images).
2. Insert the SD card; lk2nd will scan it.
3. First boot: USB cable → `172.16.42.1`, SSH `tom@172.16.42.1`.
4. Check:
   ```bash
   findmnt / /boot
   ls /sys/class/power_supply/
   cat /sys/class/backlight/panel/brightness
   ```

The advantage of booting from SD: if something breaks, Android is untouched
and you can simply remove the card.

---

## 7. Stage 4 — moving to internal storage

We did this **from the running SD system**, not from the host. The internal
partitions were formatted and the rootfs copied with `rsync`.

### 7.1 Formatting

```bash
# in the system booted from SD, as root:
mkfs.ext2 -L pmOS_boot /dev/mmcblk0p25
mkfs.ext4 -L pmOS_root /dev/mmcblk0p28

mkdir -p /mnt/boot /mnt/root
mount /dev/mmcblk0p25 /mnt/boot
mount /dev/mmcblk0p28 /mnt/root
```

### 7.2 Copying rootfs and boot

```bash
rsync -aHAX --numeric-ids \
  --exclude=/boot/* --exclude=/proc/* --exclude=/sys/* \
  --exclude=/dev/* --exclude=/run/* --exclude=/tmp/* \
  --exclude=/mnt/* \
  / /mnt/root/

cp -a /boot/. /mnt/boot/
```

> `rsync` runs on a **live** system. This worked, but the correct approach is
> to stop services first (`systemctl isolate multi-user.target`) or do it
> from initramfs/another system. We saw a few changed files, which did not
> cause problems.

### 7.3 PARTUUIDs — mandatory

After copying, **both** `extlinux.conf` and `fstab` must use PARTUUIDs, not
filesystem UUIDs or device names. In our case:

`/mnt/boot/extlinux/extlinux.conf`:

```
timeout 1
default postmarketOS
menu title boot prev kernel

label postmarketOS
	kernel /vmlinuz
	fdt /msm8916-samsung-j5x.dtb
	initrd /initramfs
	append quiet loglevel=0 vt.global_cursor_default=0 splash \
	  plymouth.ignore-serial-consoles plymouth.prefer-fbcon \
	  earlycon console=ttyMSM0,115200 \
	  pmos_boot=/dev/disk/by-partuuid/00000019-0000-0000-0000-000000000000 \
	  pmos_root=/dev/disk/by-partuuid/0000001c-0000-0000-0000-000000000000 \
	  pmos_rootfsopts=defaults
```

`/mnt/root/etc/fstab`:

```
PARTUUID=0000001c-0000-0000-0000-000000000000 /      ext4 defaults           0 0
PARTUUID=00000019-0000-0000-0000-000000000000 /boot  ext2 nodev,nosuid,noexec 0 0
```

If you use different PARTUUIDs, take them from `blkid`. **Do not leave the
`UUID=` variant in place** — the initramfs looks up root by PARTUUID, and the
mix-up is silent (it appears to boot, but from the wrong partition).

### 7.4 lk2nd on p16

If lk2nd is not yet on p16, write it there **from TWRP** (`dd`, see section 4)
or with **heimdall** in download mode:

```bash
heimdall flash --BOOT lk2nd-msm8916-no-screen-log.img
```

This is the only step that **cannot** be done from a running Linux system;
you need TWRP or download mode. After that, remove the SD card and boot —
lk2nd should find extlinux on p25 and boot pmOS from p28.

---

## 8. What works

| Item | Status | Notes |
|---|---|---|
| Boot: aboot → lk2nd → extlinux → pmOS | ✅ | p16/p25/p28, without SD |
| Display 720×1280 | ✅ | DSI, msmdrmfb |
| Brightness 0–255 | ✅ | `/sys/class/backlight/panel/` |
| Touchscreen | ✅ | Imagis IST3038C |
| Capacitive touch keys | ✅ | Coreriver TC300K; left = `KEY_MENU` (139), right = `KEY_BACK` (158) |
| Wi-Fi | ✅ | WCNSS + NetworkManager |
| SSH / USB networking | ✅ | 172.16.42.1, `cdc_ncm` |
| Bluetooth | ✅ | bluez, `hci0` (basic functionality tested) |
| Audio output | ✅ | speaker/headphones; needs UCM + mixer settings |
| Microphone | ✅ | **only** when `DEC1 MUX=ADC1`, see section 9 |
| Accelerometer | ✅ | `lis2hh12`, IIO, 10/50/100/200/400/800 Hz |
| Hall sensor, buttons | ✅ | input0–3 |
| Battery gauge + charger | ✅ | `sm5703-fuel-gauge`, `sm5703-charger` |
| 70% charge limit | ✅ | regmap debugfs, `charge-limit.service` |
| GPU / DRM | ✅ | Adreno A300 firmware, `/dev/dri` (UI uses cairo) |
| LEDs | ✅ | `/sys/class/leds/led` (max 8) |

### Touch keys

The capacitive keys are a Coreriver TC300K on the downstream `i2c_7` bus
(SDA GPIO 101, SCL GPIO 102, falling-edge IRQ GPIO 98, 3.3 V enable GPIO 120).
`0005` adds the bitmap variant to `tm2-touchkey` (press bits in the low
nibble, release bits in the high nibble); `0015` adds the DT node at address
`0x20` with `KEY_APPSELECT` and `KEY_BACK`.

After boot the kernel binds `2-0020` and creates the input device
`tm2-touchkey`. The existing udev keymap turns the left key into `KEY_MENU`
(139); the right one stays `KEY_BACK` (158). Both press and release events
are delivered — this is what the Jutumasin game uses.

Measured power draw (battery, charger disconnected): screen on −105 mA,
screen off −69 mA. There is no suspend, so 10 min idle → `poweroff` (0 mA).

---

## 9. What does not work, or is partial

| Item | Status | Reason / workaround |
|---|---|---|
| **Suspend / s2idle** | ❌ | It sleeps but **does not wake** from the power button or USB. Mainline lacks msm8916 MPM/RPM wakeup. `sleep.target`/`suspend.target` are masked; replaced by auto-shutdown. |
| **Camera** | ❌ | S5K5E3 driver patches exist, but did not go into the final kernel package (r15) and there is no userspace. `/dev/video*` is only Venus encode/decode. |
| **Modem: calls, SMS, mobile data** | ❌ / unused | The modem (remoteproc0) runs only for the audio DSP (`q6voiced`). `modem-off.service` is disabled, otherwise audio disappears. Mobile data/calls were not set up. |
| **GNSS** | ❌ | Depends on the modem; the modem is usually off. |
| **Proximity sensor** | ❌ | The `gp2ap002` DT patch did not go into the final package; `/sys/bus/iio` has only ADC + accelerometer. |
| **Flashlight** | ❌ | No LED/trigger configuration. |
| **Hardware video decode** | ⚠️ | `/dev/video0/1` (Venus) exist, but player support was not tested. |
| **Auto-suspend / long battery life** | ⚠️ | Only screen-off + auto-shutdown; no real suspend. |
| **FDE / encryption** | ❌ | Not used. |
| **lk2nd extlinux early on** | ✅ eventually | Initially it did not find the SD card (`mmc2`, not `mmc1`) or boot from cache; the solution was eMMC p25 + lk2nd. |

### Audio quirks

- Output requires UCM and mixer settings; without them `aplay` "succeeds" but
  is silent. The working sequence on this device:

  ```bash
  alsaucm -c hw:0 set _verb HiFi
  alsaucm -c hw:0 set _enadev Speaker
  amixer -c 0 cset numid=74 on     # SPK DAC Switch
  amixer -c 0 cset numid=72 1      # HPHL
  amixer -c 0 cset numid=73 1      # HPHR
  amixer -c 0 cset numid=1 60      # RX1 Digital Volume (0..124)
  amixer -c 0 cset numid=2 60      # RX2
  amixer -c 0 cset numid=3 60      # RX3
  ```

  `numid`s are stable for this ASoC card, but verify with
  `amixer -c 0 controls` if the kernel changes. RX at 60/124 is roughly
  −28 dB; higher values are much louder.
- Microphone: **`DEC1 MUX` must be `ADC1`**, not `ZERO`. That was the cause of
  all the silence. Install `services/99-j5-mic.conf` as
  `/etc/alsa/conf.d/99-j5-mic.conf`; it defines the ALSA PCM `j5_mic`,
  which sets `DEC1 MUX=ADC1`, `CIC1 MUX=AMIC`, `ADC1 Volume=8` in its hooks.
- Audio requires the **modem DSP to be running** (the j5x DT routes audio via
  QDSP6). If `modem-off.service` is active, `/proc/asound/cards` is empty.

### Brightness quirk

The panel backlight driver must not use `backlight_get_brightness()` when
`backlight_is_blank()` is true — it returns 0. Use `bl->props.brightness`.
Samsung's AID table (43 values) + level→idx map; write sequence:
`F0 5A 5A` (unlock) → `B2 0x51` → `F7 03` → `F0 A5 A5`.

---

## 10. Known gotchas (summary)

1. **lk2nd packaging** — `lk.bin` alone does not boot; aboot requires lk2nd's
   own build-system packaging (QCDT + DTB + header). `fastboot flash boot`
   does not write to the right place; use TWRP `dd` or `heimdall`.
2. **QCDT** — a direct `boot.img` without a QCDT table → `dtb not found`.
3. **extlinux + fstab** — PARTUUID only, not UUID/`/dev/mmcblkXpY`.
4. **p25/p28 are destroyed** — Android is lost; an EFS backup is mandatory.
5. **Modem DSP** — audio does not work without the modem; `modem-off` turns
   audio off.
6. **DEC1 MUX=ADC1** — otherwise the microphone records zeros.
7. **backlight_get_brightness()** — returns 0 when blanked; use
   `bl->props.brightness`.
8. **Suspend** — mainline msm8916 does not wake; do not enable s2idle, use
   auto-shutdown.
9. **Regmap debugfs** — `CONFIG_REGMAP_ALLOW_WRITE_DEBUGFS=y`, otherwise
   charge-limit cannot write the SM5703 register.

---

## 11. Restoring Android

To go back:

```bash
heimdall flash --BOOT boot-magisk-trimmed.img     # or a TWRP backup
# then restore from TWRP: system + data
```

`boot-magisk-trimmed.img` is the original Android boot with Magisk patched
in. Exact restoration depends on the backup you made — the important part is
that p16 gets an Android boot image again and p25/p28 get Android
system/data.

---

## 12. Files and references

| File | Location |
|---|---|
| Kernel patches (10) | `patches/` |
| Kernel config | `config/config-postmarketos-qcom-msm8916.aarch64` |
| DT patch | `patches/j5x-sm5703.dts.patch` |
| pmOS services | `services/` (charge-limit, idle-monitor, ac-keepawake, modem-off) |
| ALSA microphone config | `services/99-j5-mic.conf` → `/etc/alsa/conf.d/` |
| pmaports kernel package | `device/testing/linux-postmarketos-qcom-msm8916/` |
| lk2nd | https://github.com/msm8916-mainline/lk2nd |
| Kernel | https://github.com/msm8916-mainline/linux tag `v6.12.1-msm8916` |
| pmaports | https://gitlab.postmarketos.org/postmarketOS/pmaports `v26.06` |
| pmOS device | https://wiki.postmarketos.org/wiki/Samsung_Galaxy_J5_2016_(samsung-j5x) |

### Minimum reproduction set

If you only want to restore the boot chain:

1. lk2nd on p16 (`heimdall` or TWRP `dd`);
2. pmOS rootfs + kernel + dtb + initramfs;
3. p25 ext2 `/boot` + `extlinux.conf` with the correct PARTUUIDs;
4. p28 ext4 `/` + `fstab` with PARTUUIDs.

The SM5703/backlight patches are needed for battery, charging and brightness,
not for booting. Without them the phone still boots, but battery/charging and
brightness do not work.
