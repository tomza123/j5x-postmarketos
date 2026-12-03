# Samsung Galaxy J5 (2016) — Linuxi pealelaskmine

**Seis:** 2026-12-03. Telefon töötab sisemisest mälust postmarketOS-iga, ilma
Androidita. Kernel 6.12.1-msm8916-r15, pmOS v26.06, lk2nd bootloader.

See dokument kirjeldab ainult Linuxi pealelaskmist: mida tegime, mida see
nõuab, mis tööle hakkas ja mis mitte. Jutumasin/LLM osa on eraldi teema.

---

## 1. Tulemus

```
Samsung aboot (p16, 13 MB)
  └─ lk2nd 09fb57e-no-screen-log (430 KB, p16-le 444432 baiti)
       └─ eMMC p25 "system" (2,9 GB, ext2) = pmOS /boot
            /extlinux/extlinux.conf
              kernel  /vmlinuz
              fdt     /msm8916-samsung-j5x.dtb
              initrd  /initramfs
              append  pmos_boot=PARTUUID... pmos_root=PARTUUID...
       └─ eMMC p28 "userdata" (11,3 GB, ext4) = pmOS /
```

| Partitsioon | Endine roll | Uus roll | Failsüsteem |
|---|---|---|---|
| `mmcblk0p16` (13 MB) | Android BOOT | lk2nd | — |
| `mmcblk0p25` (2,9 GB) | Android system | pmOS `/boot` | ext2 |
| `mmcblk0p28` (11,3 GB) | Android userdata | pmOS `/` | ext4 |

Androidi `system` ja `userdata` hävisid. `boot` Partitsioon p16 sisaldab
lk2nd-i, mitte Androidi kernelit.

---

## 2. Riistvara ja tarkvara

- Samsung Galaxy J5 2016, **SM-J510FN** (j5xnlte), Qualcomm MSM8916,
  4× Cortex-A53, 2 GB RAM (kasutatav ~1,8 GiB), 720×1280 OLED.
- Host: Arch Linux, `pmbootstrap` + pmaports **v26.06**, `heimdall`,
  `android-tools` (fastboot/adb), `e2fsprogs`, `rsync`.
- Kernel: `linux-postmarketos-qcom-msm8916` **6.12.1-r15**
  (msm8916-mainline/linux, tag `v6.12.1-msm8916`).
- pmOS: `postmarketos v26.06`, kasutaja `tom` (uid 10000), hostname
  `samsung-j5x`.

---

## 3. Etapp 0 — backup ja ettevalmistus

Enne mistahes kirjutamist:

1. Ava bootloader (`OEM unlock`) ja tee TWRP-ga täisbackup **boot, system,
   data, EFS/modem** (EFS on kriitiline — ilma selleta modem ei tööta hiljem).
   Eeldame, et TWRP on paigaldatud; kui pole, kirjuta see kord
   `heimdall flash --RECOVERY twrp-3.7.0_9-0-j5xnlte.img` ja käivita
   **Vol Up + Home + Power**.
2. Salvesta Androidi `boot` partitsiooni algne sisu:
   ```bash
   adb shell su -c 'dd if=/dev/block/bootdevice/by-name/boot of=/sdcard/boot-orig.img'
   adb pull /sdcard/boot-orig.img
   ```
3. Kirjuta üles Androidi partitsioonitabel (`sgdisk --print` või `lsblk`),
   eriti `p16`, `p25`, `p28` PARTUUID-d — neid läheb hiljem vaja.

Meie lõplikus seadistuses olid:

```
p16  PARTLABEL=boot      13 MB
p25  PARTLABEL=system    2,9 GB   PARTUUID=00000019-0000-0000-0000-000000000000
p28  PARTLABEL=userdata  11,3 GB  PARTUUID=0000001c-0000-0000-0000-000000000000
```

> **Hoiatus:** `p25` ja `p28` kirjutamine hävitab Androidi. Ära tee seda enne,
> kui backup on kontrollitult olemas ja testitud.

---

## 4. Etapp 1 — lk2nd

Samsungi aboot ei käivita extlinux'i ega tavalist pmOS kernelit otse. Vahele
on vaja **lk2nd**-i (msm8916-mainline bootloader), mis skaneerib eMMC-d, leiab
`/boot/extlinux/extlinux.conf` ja käivitab kernel + dtb + initramfs.

### Paigaldus

1. Telefon download mode'i: **Vol Down + Home + Power**, siis Vol Up.
2. Hostis:
   ```bash
   heimdall print-pit                    # kontrolli, et seade on nähtav
   heimdall flash --BOOT lk2nd-msm8916.img
   ```
   Release-image: `https://github.com/msm8916-mainline/lk2nd/releases`
   (`lk2nd-msm8916.img`, ~428 KB).

### lk2nd ise ehitamine (see töötas)

Algne käsitsi pakendatud image ei käivitunud, aga **lk2nd enda build-süsteem**
pakendab Samsungi abooti jaoks vajaliku QCDT tabeli ja seadme DTB
automaatselt. Nii ehitatud image käivitub. Lähtekood: commit `09fb57e`
(`msm8916-mainline/lk2nd`).

Buildi sõltuvused: `arm-none-eabi-gcc`, `dtc`, `libfdt`, `python3`, `make`.

```bash
git clone https://github.com/msm8916-mainline/lk2nd.git
cd lk2nd && git checkout 09fb57e

# ekraanilogi välja: project/msm8916.mk
#   #DEFINES += ENABLE_FBCON_LOGGING=1

make -j8 \
  TOOLCHAIN_PREFIX=arm-none-eabi- \
  LK2ND_VERSION=09fb57e-no-screen-log \
  DEBUG=1 \
  lk2nd-msm8916

# tulemus: build-lk2nd-msm8916/lk2nd.img  (430096 B)
# sha256: 11d76135ace8530b99c542dfd627e3f0b05295890d31a3df949b6adebd068f25
```

Olulisemad build-lippid:

| Lipp | Mõju |
|---|---|
| `LK2ND_VERSION=...` | Versioonistring, mida näeb `fastboot getvar lk2nd:version` ja Linuxis `/proc/device-tree/chosen/lk2nd,version` |
| `DEBUG=2` | Enne `extlinux.conf` otsimist prindib failipuu ekraanile (diagnostika) |
| `DEBUG_FBCON=1` | Logi ekraanile; `0` + `ENABLE_FBCON_LOGGING` väljas = puhas ekraan, logi jääb fastbooti kaudu loetavaks |
| `LK2ND_FORCE_FASTBOOT=1` | Alati fastboot menüüsse — helitugevusnupuga menüüsse jõudmine polnud usaldusväärne |

Meie kontrollitud image'id: `debug` (444432 B), `force-fastboot`
(444432 B), `quiet` ja `no-screen-log` (430096 B). P16-le kirjutatakse
444432 baiti (ülejäänud nullpad).

### Kirjutamine p16-le

TWRP-st (töötas):

```bash
adb push lk2nd-msm8916-no-screen-log.img /tmp/lk2nd.img
adb shell
dd if=/tmp/lk2nd.img of=/dev/block/bootdevice/by-name/boot
sync
```

- TWRP toybox `dd` ei toeta `conv=fsync`; kui tuleb
  `dd: conv option disabled`, jäta `conv` välja ja tee `sync` eraldi.
- Enne kirjutamist tee BOOT-partitsioonist täiskoopia ja pärast võrdle
  tagasiloetud baidid image'iga (`sha256sum` esimesest 444432 baidist).
- `heimdall flash --BOOT lk2nd-msm8916.img` töötab samuti (download mode).
- **`fastboot flash boot` ei kirjuta sinna, kuhu aboot loeb** — ära kasuta.

Kontroll:

```bash
# lk2nd fastbootis:
fastboot getvar lk2nd:version
# Linuxis:
cat /proc/device-tree/chosen/lk2nd,version
```

Mõlemad peavad näitama sama versiooni (meil `09fb57e-no-screen-log`). See on
kõige kindlam tõestus, et p16-l käivitus just see image, mille sa just
kirjutasid — mitte vana release ega poolik kirjutus.

### Mida siin valesti läks

- **Käsitsi `lk.bin`-ist tehtud image (409600 B) ei käivitunud.** `lk.bin`
  ise oli õigesti ehitatud, aga aboot nõuab lk2nd build-süsteemi pakendit
  (QCDT + DTB + päis). Ära paki ise — kasuta `make ... lk2nd-msm8916`.
- Üks varasem katse jäi pooleli ka `dd` tasemel: TWRP `dd` ei toeta
  `conv=fsync`-i. Lõplik 430096 B `no-screen-log` kirjutati `sync`-iga ja
  selle versioon on telefonis praegu `09fb57e-no-screen-log`.
- **QCDT nõue:** kui käivitad `boot.img`-i otse (mitte lk2nd-i kaudu), peab
  selles olema QCDT dtb-tabel. Ilma selleta annab aboot `dtb not found`.
  lk2nd-i enda build teeb selle automaatselt; pmbootstrap teeb õige boot.img.

---

## 5. Etapp 2 — pmOS image ehitamine

### 5.1 pmbootstrap

```bash
git clone https://gitlab.postmarketos.org/postmarketOS/pmbootstrap.git ~/pmbootstrap
git clone -b v26.06 --depth 1 \
  https://gitlab.postmarketos.org/postmarketOS/pmaports.git ~/pmaports
cd ~/pmbootstrap
./pmbootstrap.py config aports ~/pmaports
./pmbootstrap.py init
```

`init` vastused:

```
Vendor:    samsung
Device:    samsung-j5x
UI:        none              # console, hiljem cage + Jutumasin
Hostname:  j5
Username:  tom
Kernel:    linux-postmarketos-qcom-msm8916 (default)
SSH:       yes
```

### 5.2 Kernelipatchid

Lõplikusse paketti läks **10 patchit** (failid on `patches/` kaustas):

| Patch | Mida teeb |
|---|---|
| `0001-mfd-sm5703-...patch` | SM5703 MFD tuum (I2C, regmap, IRQ) |
| `0002-regulator-sm5703-...patch` | SM5703 regulaatorid (LDO/BUCK) |
| `0006-power-supply-Add-Silicon-Mitus-SM5703-fuel-gauge...patch` | kütusemõõtur |
| `0011-power-supply-Add-SM5703-charger-status...patch` | laadija staatus |
| `0012-power-supply-sm5703-fuel-gauge-Derive-status...patch` | laadimise staatus akuandmetest |
| `j5x-sm5703.dts.patch` | j5x DT: SM5703 @0x49, fuel gauge @0x71, aku tabelid |
| `0013-regmap-allow-write-via-debugfs.patch` | regmap debugfs kirjutatav (charge-limit) |
| `0014-panel-samsung-s6e8aa5x01-add-backlight.patch` | paneeli backlight (`/sys/class/backlight/panel`) |
| `0005-Input-tm2-touchkey-Add-Coreriver-TC300K-bitmap-key-r.patch` | `tm2-touchkey`: Coreriver TC300K bitmap-variant (vajutused alumises, vabastused ülemises poolbais) |
| `0015-arm64-dts-qcom-samsung-j5x-add-touchkeys.patch` | j5x DT: i2c-touchkey @0x20, GPIO 101/102 SDA/SCL, IRQ 98, 3,3 V enable 120, `KEY_APPSELECT`/`KEY_BACK` |

Patchid lisatakse pmaports kernelipaketi `source=` reale ja `sha512sums`-i.
Kõige lihtsam: kopeeri `patches/*` kausta
`device/testing/linux-postmarketos-qcom-msm8916/`, lisa nimed `source=`-i ja
jooksuta `pmbootstrap checksum linux-postmarketos-qcom-msm8916`.

### 5.3 Kernel config

`config-postmarketos-qcom-msm8916.aarch64`-sse lisandusid:

```
CONFIG_MFD_SM5703=m
CONFIG_REGULATOR_SM5703=m
CONFIG_BATTERY_SM5703=m
CONFIG_CHARGER_SM5703=m
CONFIG_KEYBOARD_TM2_TOUCHKEY=m   # oli baaskonfigis juba olemas
CONFIG_INTERCONNECT_QCOM=y
CONFIG_INTERCONNECT_QCOM_MSM8916=y
CONFIG_SUSPEND=y
CONFIG_REGMAP_ALLOW_WRITE_DEBUGFS=y
```

`INTERCONNECT` oli vajalik, et bimc/pcnoc/snoc providerid tekiksid; ilma
nendeta ei lugenud mitmed seadmed oma kellasid. `SUSPEND` lisati hiljem
(s2idle), aga ärkamine jäi tööle mitte — vt ptk 8.

### 5.4 Build ja image

```bash
cd ~/pmbootstrap
./pmbootstrap.py checksum linux-postmarketos-qcom-msm8916
./pmbootstrap.py build --force linux-postmarketos-qcom-msm8916
./pmbootstrap.py install --split        # boot + root eraldi image'id
./pmbootstrap.py export                 # kopeerib/lingib image'id kasutamiseks
# või otse SD-le:
./pmbootstrap.py install --disk /dev/sdX
```

`pmbootstrap export` paneb image'id `/tmp/postmarketOS-export/` alla;
täpsed nimed sõltuvad pmbootstrap'i versioonist. Meie kasutasime `--split`
väljundeid:

```
pmos-boot-p1.img   510 MB  ext2  (label pmOS_boot)
pmos-root.ext4     871 MB  ext4  (label pmOS_root)
```

Need on tavalised failisüsteemi image'id, mida saab `dd`-ga partitsioonile
kirjutada või `debugfs`-iga enne kirjutamist muuta.

---

## 6. Etapp 3 — esimene käivitus SD-kaardilt

Enne sisemällu kirjutamist oli mõistlik kogu süsteem SD-kaardilt käima saada.
Selleks:

1. Kirjuta pmOS image SD-le (`pmbootstrap install --disk /dev/sdX` või
   `dd` split-image'id).
2. Pane SD telefonist sisse, lk2nd skaneerib selle.
3. Esimene boot: USB-kaabel → `172.16.42.1`, SSH `tom@172.16.42.1`.
4. Kontrolli:
   ```bash
   findmnt / /boot
   ls /sys/class/power_supply/
   cat /sys/class/backlight/panel/brightness
   ```

SD-lt käivitamise eelis: kui midagi läheb katki, on Android puutumata ja
saab lihtsalt kaardi välja võtta.

---

## 7. Etapp 4 — kolimine sisemällu

Seda tegime **SD-lt töötavast süsteemist**, mitte hostist. Sisemälu
partitsioonid vormindati ja rootfs kopeeriti `rsync`-iga.

### 7.1 Vormindamine

```bash
# SD-lt bootinud süsteemis, root'ina:
mkfs.ext2 -L pmOS_boot /dev/mmcblk0p25
mkfs.ext4 -L pmOS_root /dev/mmcblk0p28

mkdir -p /mnt/boot /mnt/root
mount /dev/mmcblk0p25 /mnt/boot
mount /dev/mmcblk0p28 /mnt/root
```

### 7.2 Rootfs ja boot kopeerimine

```bash
rsync -aHAX --numeric-ids \
  --exclude=/boot/* --exclude=/proc/* --exclude=/sys/* \
  --exclude=/dev/* --exclude=/run/* --exclude=/tmp/* \
  --exclude=/mnt/* \
  / /mnt/root/

cp -a /boot/. /mnt/boot/
```

> `rsync` jookseb **elava** süsteemi peal. See töötas, aga õige oleks enne
> peatada teenused (`systemctl isolate multi-user.target`) või teha see
> initramfsist/teisest süsteemist. Meil tekkisid üksikud muutunud failid,
> mis ei seganud.

### 7.3 PARTUUID-id — kohustuslik

Pärast kopeerimist tuleb **nii** `extlinux.conf`-is kui `fstab`-is kasutada
PARTUUID-e, mitte failisüsteemi UUID-sid ega seadmenimesid. Meie puhul:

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

Kui kasutad teist PARTUUID-d, võta see `blkid`-st. **Ära jäta UUID=**
varianti — initramfs otsib root'i PARTUUID-i järgi ja segadus tekib vaikselt
(näiliselt bootib, aga vale partitsiooniga).

### 7.4 lk2nd p16-le

Kui lk2nd pole veel p16-l, kirjuta see sinna **TWRP-st** (`dd`, vt ptk 4)
või **heimdall**-iga download mode'is:

```bash
heimdall flash --BOOT lk2nd-msm8916-no-screen-log.img
```

See on ainus samm, mida **ei** saa teha töötavast Linuxist; vaja on TWRP-d
või download mode'i. Pärast seda eemalda SD ja käivita seade — lk2nd peaks
leidma p25 extlinux'i ja käivitama pmOS-i p28-lt.

---

## 8. Mis tööle hakkas

| Asi | Seis | Märkus |
|---|---|---|
| Boot: aboot → lk2nd → extlinux → pmOS | ✅ | p16/p25/p28, ilma SD-ta |
| Ekraan 720×1280 | ✅ | DSI, msmdrmfb |
| Heledus 0–255 | ✅ | `/sys/class/backlight/panel/` |
| Puuteekraan | ✅ | Imagis IST3038C |
| Puuteklahvid | ✅ | Coreriver TC300K; vasak = `KEY_MENU` (139), parem = `KEY_BACK` (158) |
| Wi-Fi | ✅ | WCNSS + NetworkManager |
| SSH / USB-võrk | ✅ | 172.16.42.1, `cdc_ncm` |
| Bluetooth | ✅ | bluez, `hci0` (põhifunktsioonid testitud) |
| Heli väljund | ✅ | kõlar/klapid, vaja UCM-i + mixeri seadeid |
| Mikrofon | ✅ | **ainult** kui `DEC1 MUX=ADC1`, vt ptk 9 |
| Kiirendusandur | ✅ | `lis2hh12`, IIO, 10/50/100/200/400/800 Hz |
| Hall-andur, nupud | ✅ | input0–3 |
| Aku kütusemõõtur + laadija | ✅ | `sm5703-fuel-gauge`, `sm5703-charger` |
| Laadimise piirang 70% | ✅ | regmap debugfs, `charge-limit.service` |
| GPU / DRM | ✅ | Adreno A300 firmware, `/dev/dri` (UI kasutab cairo't) |
| LED-id | ✅ | `/sys/class/leds/led` (max 8) |

### Puuteklahvid

Puuteklahvid on Coreriver TC300K downstream'i `i2c_7` siinil (SDA GPIO 101,
SCL GPIO 102, langeva frondiga IRQ GPIO 98, 3,3 V toide GPIO 120). `0005`
lisab `tm2-touchkey`-le bitmap-variandi (vajutused alumises, vabastused
ülemises poolbais); `0015` lisab DT-sõlme aadressil `0x20` klahvidega
`KEY_APPSELECT` ja `KEY_BACK`.

Pärast booti seob kernel seadme `2-0020` ja loob sisendseadme
`tm2-touchkey`. Olemasolev udev-klahvikaart teeb vasakust klahvist
`KEY_MENU` (139), parem jääb `KEY_BACK` (158). Mõlema vajutus ja vabastus
jõuavad sündmustena kohale — seda kasutab Jutumasin mängus.

Mõõdetud energiakulu (aku, laadija lahti): ekraan sees −105 mA, ekraan kinni
−69 mA. Suspendi pole, seega 10 min idle → `poweroff` (0 mA).

---

## 9. Mis ei tööta või on osaline

| Asi | Seis | Põhjus / lahendus |
|---|---|---|
| **Suspend / s2idle** | ❌ | Uni läheb, aga **ei ärka** toitenupust ega USB-st. Mainline'is puudub msm8916 MPM/RPM wakeup. `sleep.target`/`suspend.target` on maskeeritud; asenduseks auto-shutdown. |
| **Kaamera** | ❌ | S5K5E3 draiveripatchid on olemas, aga ei läinud lõplikku kernelipaketti (r15) ega ole userspace'i. `/dev/video*` on ainult Venus encode/decode. |
| **Modem: kõned, SMS, mobiilne nett** | ❌ / ei kasuta | Modem (remoteproc0) töötab ainult heli DSP jaoks (`q6voiced`). `modem-off.service` on väljas, muidu audio kaob. Mobiilset nett/kõnesid ei seadistanud. |
| **GNSS** | ❌ | Sõltub modemist; modem on enamasti väljas. |
| **Lähedusandur** | ❌ | `gp2ap002` DT-patch ei läinud lõplikku paketti; `/sys/bus/iio` on ainult ADC + kiirendusandur. |
| **Taskulamp** | ❌ | Puudub LED/trigger konfiguratsioon. |
| **Riistvara videodekodeerimine** | ⚠️ | `/dev/video0/1` (Venus) on olemas, aga pleieri tuge ei testinud. |
| **Auto-suspend / pikk akuiga** | ⚠️ | Ainult screen-off + auto-shutdown; päris suspendi pole. |
| **FDE / krüpteerimine** | ❌ | Ei kasutanud. |
| **lk2nd extlinux algus** | ✅ lõpuks | Alguses ei leidnud SD-d (`mmc2`, mitte `mmc1`) ega käivitanud cache'ist; lahendus oli eMMC p25 + lk2nd. |

### Heli eripärad

- Väljund nõuab UCM-i ja mixeri seadeid; ilma nendeta on `aplay` "edukas",
  aga vaikus. Töötav järjekord selles seadmes:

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

  `numid`-id on selle ASoC-kaardi jaoks stabiilsed, aga kontrolli
  `amixer -c 0 controls`-iga, kui kernel muutub. RX 60/124 on umbes −28 dB;
  suuremad väärtused on tunduvalt valjemad.
- Mikrofon: **`DEC1 MUX` peab olema `ADC1`**, mitte `ZERO`. See oli kogu
  vaikuse põhjus. Paigalda `services/99-j5-mic.conf` kui
  `/etc/alsa/conf.d/99-j5-mic.conf`; see defineerib ALSA PCM-i `j5_mic`,
  mis seab hookides `DEC1 MUX=ADC1`, `CIC1 MUX=AMIC`, `ADC1 Volume=8`.
- Audio eeldab, et **modemi DSP töötab** (j5x DT suunab audio QDSP6 kaudu).
  Kui `modem-off.service` on sees, siis `/proc/asound/cards` on tühi.

### Heleduse eripära

Paneeli backlight driveris ei tohi kasutada `backlight_get_brightness()`, kui
`backlight_is_blank()` on tõene — see tagastab 0. Kasuta
`bl->props.brightness`. Samsungi AID-tabel (43 väärtust) + level→idx kaart;
kirjutus: `F0 5A 5A` (unlock) → `B2 0x51` → `F7 03` → `F0 A5 A5`.

---

## 10. Teadaolevad lõksud (kokkuvõte)

1. **lk2nd packaging** — `lk.bin` üksi ei käivitu; aboot tahab lk2nd enda
   build-süsteemi pakendit (QCDT + DTB + päis). `fastboot flash boot` ei
   kirjuta õigesse kohta; kasuta TWRP `dd`-d või `heimdall`-i.
2. **QCDT** — otsene `boot.img` ilma QCDT tabelita → `dtb not found`.
3. **extlinux + fstab** — ainult PARTUUID, mitte UUID/`/dev/mmcblkXpY`.
4. **p25/p28 hävivad** — Android kaob; EFS backup on kohustuslik.
5. **Modemi DSP** — audio ilma modemita ei tööta; `modem-off` lülitab audio välja.
6. **DEC1 MUX=ADC1** — muidu mikrofon salvestab nulli.
7. **backlight_get_brightness()** — blank-olekus tagastab 0; kasuta
   `bl->props.brightness`.
8. **Suspend** — mainline msm8916 ei ärka; ära lülita s2idle'i sisse, kasuta
   auto-shutdowni.
9. **Regmap debugfs** — `CONFIG_REGMAP_ALLOW_WRITE_DEBUGFS=y`, muidu
   charge-limit ei saa SM5703 registrit kirjutada.

---

## 11. Androidi taastamine

Kui vaja tagasi minna:

```bash
heimdall flash --BOOT boot-magisk-trimmed.img     # või TWRP backup
# seejärel TWRP-st restore: system + data
```

`boot-magisk-trimmed.img` on Androidi algne boot, millele on lisatud Magisk
(patchitud boot). Täpne taastamine sõltub sellest, milline backup tehtud on —
tähtis on, et p16 saab uuesti Androidi boot-image'i ja p25/p28 Androidi
system/data.

---

## 12. Failid ja viited

| Fail | Asukoht |
|---|---|
| Kernelipatchid (10) | `patches/` |
| Kernel config | `config/config-postmarketos-qcom-msm8916.aarch64` |
| DT patch | `patches/j5x-sm5703.dts.patch` |
| pmOS teenused | `services/` (charge-limit, idle-monitor, ac-keepawake, modem-off) |
| ALSA mikrofoni config | `services/99-j5-mic.conf` → `/etc/alsa/conf.d/` |
| pmaports kernelipakett | `device/testing/linux-postmarketos-qcom-msm8916/` |
| lk2nd | https://github.com/msm8916-mainline/lk2nd |
| Kernel | https://github.com/msm8916-mainline/linux tag `v6.12.1-msm8916` |
| pmaports | https://gitlab.postmarketos.org/postmarketOS/pmaports `v26.06` |
| pmOS device | https://wiki.postmarketos.org/wiki/Samsung_Galaxy_J5_2016_(samsung-j5x) |

### Minimumpakett reprodutseerimiseks

Kui tahad ainult bootchaini taastada, piisab:

1. lk2nd release p16-le (`heimdall`);
2. pmOS rootfs + kernel + dtb + initramfs;
3. p25 ext2 `/boot` + `extlinux.conf` õigete PARTUUID-dega;
4. p28 ext4 `/` + `fstab` PARTUUID-dega.

SM5703/backlight patchid on vajalikud aku, laadimise ja heleduse jaoks, mitte
bootimise jaoks. Ilma nendeta bootib telefon ikka, aga aku/laadimine ja
heledus ei tööta.
