# 10 — Hardware Support

| Field | Value |
|-------|-------|
| Status | Draft |
| Version | 0.1.0 |
| Last updated | 2026-12-12 |

## 1. Terminology

* **Board** — the single-board computer running Janus OS.
* **Peripheral** — an add-on device attached to a Board.

## 2. Support tiers

| Tier | Meaning |
|------|---------|
| **1** | Release-blocking. Image built and boot/route-tested for every release on hardware the project can power-cycle; power-cut test performed. Binary cache available. Tier 1 does not mean every board meets the NanoPi R4S throughput targets. |
| **2** | Image built in CI for every release; boot tested best-effort by maintainers or community. |
| **3** | Board profile exists; builds may take hours (no binary cache); community-tested only. |

1.0 includes every Tier 1, Tier 2, and Tier 3 board in §3 and every
peripheral marked supported in §4.3 (D-0046). A planned or unsupported
row stays out. `x86_64-test` stays a CI image. Tier is the test
obligation for that release, not a reason to omit the profile. What
this bench has tried is *24*.

## 3. Boards

| Board | SoC / Arch | Ports | Tier | Notes |
|-------|------------|-------|------|-------|
| **NanoPi R4S** | RK3399 · aarch64 | 2× 1 GbE (RTL8211E + RTL8111H/PCIe) | 1 | Reference router board. Mainline U-Boot at raw offset (sector 64); GPT. No Wi-Fi. The SD slot stays at 3.3 V high-speed (§3.4). |
| **ROCK Pi 4C** (`rockpi-4c`) | RK3399 · aarch64 | 1× 1 GbE (RTL8211E). A second port is a USB peripheral. M.2 is NVMe. Wi-Fi 5 onboard. | 1 | Lab unit is v1.2 (D-0016, D-0053). Mainline U-Boot at sector 64; GPT. SPI NOR is tried first and this image does not program it (§3.5). One `eth0`; the profile does not choose a WAN. The onboard radio is a WPA2 access point when `match.onboard` is set (§4.10). ROCK 4C+ is not this profile. |
| **Raspberry Pi 4 / CM4** (`rpi4`) | BCM2711 · aarch64 | Pi 4: 1× 1 GbE. CM4: that port on the official IO board. USB 3 NICs are peripherals. Wi-Fi 5 onboard when the chip is fitted. | 2 | Tier 2 (D-0016). EEPROM firmware, FAT `config.txt`, hybrid MBR so the bootloader finds the GPT boot partition. One `eth0`; the profile does not choose a WAN. The onboard radio is a WPA2 access point, 2.4 GHz or 5 GHz, when `match.onboard` is set (§4.12, D-0064). A Compute Module 4 without the wireless chip leaves that unset. The Pi 400 is not a board: it has no Ethernet jack (D-0032). |
| **Raspberry Pi 3 / 3+** (`rpi3`) | BCM2837 · aarch64 | 1× 100 MbE (USB 2 shared). Onboard Wi-Fi on the Pi 3 and Pi 3+. | 2 | Low throughput; fine for tunnel-only use behind another router. FAT `config.txt`, hybrid MBR so the boot ROM finds the GPT boot partition. The SD card is built-in `sdhost`. The boot files are `bcm2837-rpi-3-b.dtb` and `bcm2837-rpi-3-b-plus.dtb`. The onboard radio is a 2.4 GHz WPA2 access point when `match.onboard` is set (§4.12, D-0064). A Pi 2 v1.2 uses this profile and leaves that unset. |
| **Raspberry Pi Zero 2 W** | BCM2710A1 · aarch64 | Wi-Fi 4 + Bluetooth, no Ethernet | 1 | Owner's lab. 512 MiB RAM. Needs a USB Ethernet peripheral for a wired WAN or LAN. The micro-USB port is a host (§3.7, D-0072). FAT `config.txt`, hybrid MBR. The onboard radio is a 2.4 GHz WPA2 access point (§4.7, D-0043). Bluetooth is present and unused. Later audio output is *13*. Not a 500-node target. INA219 UPS overlay is part of this board's lab setup (FR-HW-008). |
| **Libre Computer Le Potato (AML-S905X-CC)** | S905X · aarch64 | 1× 100 MbE | 1 | Owner's lab. Mainline U-Boot FIP at sector 1 (`u-boot.gxl.sd.bin`); DOS table plus a backup GPT (§3.6, D-0055). eMMC or SD. Lab peripherals: Fibocom NL668 as USB Ethernet (§4.2), RTL8188CUS as the station and RTL8188GU as the access point (§4.4, *24*), CSR Bluetooth. |
| **StarFive VisionFive 2** | JH7110 · riscv64 | 2× 1 GbE | 3 | Needs recent kernel. U-Boot 2026.04 runs from QSPI (D-0047). One GPT image for SD, eMMC, and NVMe. Boot order is eMMC, then SD, then NVMe. No binary cache. v1.3B clocks both MACs from the Motorcomm PHY. The kernel keeps that receive clock running so the DMA reset can finish with no link. |
| **Raspberry Pi 2 (v1.1)** | BCM2836 · armv7l | 1× 100 MbE | 3 | 32-bit; no cache; RPi 2 v1.2 is BCM2837 and uses the `rpi3` profile. |
| **Yanyu STX-R19F** (`yanyu-stx-r19f`) | Intel Celeron J1900 (Bay Trail-D) · x86_64 | 4× Intel 82583V GbE on PCIe, SATA SSD. DB15 VGA. No Wi-Fi, Bluetooth, or WWAN. | 1 | Lab reference x86 board. Legacy AMI BIOS, 4 GiB RAM. VGA has no audio. The lab OpenWrt install uses GRUB. The Janus image uses Limine. Case labels in §3.1. |
| **Bestv R3300-L** (`bestv-r3300-l`) | S905L · aarch64 | 1× 100 MbE. HDMI. | — | After 1.0 (§3.9, D-0046, D-0088). One `eth0`. The profile does not choose a WAN, a RAM size, or a CMA size. U-Boot `p212_defconfig` with the p212 BL2 at an ACS DDR clock of 792 MHz (T-0137, T-0138) at sector 1, `meson-gxl-s905x-p212.dtb`, DOS table and backup GPT. The lab unit has 1 GiB RAM and a 7456 MiB eMMC user area, plus an infrared receiver. Other RAM sizes exist. The RTL8189FTV stays undeclared. No Janus userspace has been booted. |
| **Jiesai S65** (`jiesai-s65`) | S905L-B · aarch64 | 1× 100 MbE. HDMI. | — | After 1.0 (§3.9, D-0046, D-0088). The same image and the same Ethernet profile. The lab unit has 1 GiB RAM and a 7456 MiB eMMC user area. Other RAM sizes exist. This unit has no radio. The image does not depend on Wi-Fi. The image has not been booted. |
| **Toybrick TB-RK3399ProD** (`toybrick-tb-rk3399prod`) | RK3399Pro · aarch64 | 1× 1 GbE (RTL8211E). HDMI 2.0. | — | After 1.0 (§3.11, D-0046, D-0087). Lab marking `T331040232D`: 6 GiB RAM, 4 GiB usable and 2 GiB reserved for the NPU, and 32 GiB eMMC. Other variants exist. One `eth0`. The profile does not choose a WAN, a RAM size, an eMMC size, a bootloader, a device tree, or a flash procedure. The onboard USB Wi-Fi stays undeclared. |
| **`x86_64-test`** | QEMU | virtio NICs | — | CI/VM test target only, not for deployment. |

Each board profile (`modules/boards/<board>.nix`) provides:

* kernel package/config and device trees; redistributable firmware, including closed blobs when the board does not work without them;
* boot method and boot partition contents (FAT layout, `extlinux.conf`,
  U-Boot binaries, raw offsets `firmwareOffsetMiB`);
* partition table type (GPT/MBR/hybrid);
* default `janus.network.ports` mapping with human names (`wan`, `lan`);
* known quirks (e.g. R4S PCIe NIC MAC randomization → stable MAC derived
  from SoC serial; RPi USB NIC enumeration order → match by path);
* thermal/fan hooks if any; onboard status LEDs when the board has them
  (§3.2 for the NanoPi R4S).

`bestv-r3300-l` and `jiesai-s65` install one GXL FIP and one device
tree (FR-STB-007, D-0088, §3.9). `toybrick-tb-rk3399prod` is the
exception in this revision (FR-STB-008, §3.11). That profile names
`eth0` and does not provide a device tree, a boot method, or a
firmware offset.

The image sets `boot.initrd.includeDefaultModules` to false
(`modules/janus/storage/default.nix`). The initrd contains the modules
that board profile lists, plus `f2fs`, `vfat`, `nls_cp437`, and
`nls_iso8859_1`. It does not add the NixOS default set. The Yanyu
profile lists `ahci`, and that board builds `SATA_AHCI` as a module.
`boot.initrd.allowMissingModules` stays false (T-0005, T-0027).

### 3.1 Yanyu STX-R19F

Measured on the lab unit (OpenWrt kernel 4.14, hostname Mercury). The
Janus image has since booted on that board, including Limine (*24*).

| Item | Value |
|------|--------|
| CPU | Intel Celeron J1900 @ 1.99 GHz. 64-bit (`lm`). No `aes` in `/proc/cpuinfo` flags, so AES-NI is absent. |
| RAM | 4 GiB (`MemTotal` ≈ 3.75 GiB). The 500-node memory budget applies. |
| Firmware | American Megatrends 5.6.5, 2018-10-10. No `/sys/firmware/efi`: legacy BIOS only. DMI `board_vendor=YANYU`, `board_name=STX-R19F`. `sys_vendor` and `product_name` are the generic string `baytrail`. |
| Disk | Samsung SSD PM83, ≈ 32 GB, kernel name `sda` on the E3800 SATA AHCI controller. The image is written over the whole disk. The OpenWrt squashfs partition table is not kept. |
| Boot | Legacy BIOS only. The Janus image is GPT and boots with Limine (D-0029): stage 2 is the unformatted partition `JANUS_BIOS`, and `limine-bios.sys` plus `limine.conf` are on `JANUS_BOOT`. `limine.conf` sets `editor_enabled: no`. The lab unit's OpenWrt install uses GRUB; that bootloader is not part of the Janus image. UEFI and systemd-boot do not apply. Consoles: `tty0` and `ttyS0,115200n8` (16550A at I/O `0x3f8`). `/dev/rtc0` exists. No `/dev/watchdog`. |
| NICs | Four Intel 82583V, driver `e1000e`, PCIe x1 Gen2, one function behind each root port. Probe order on that kernel: `01:00.0`, `02:00.0`, `03:00.0`, `04:00.0`. On that boot the kernel named them `eth0`–`eth3` in the same order. The profile matches the PCI paths and does not use `eth0`–`eth3`. MACs on the lab unit are sequential; they are not part of the profile. |
| Video | One DB15 VGA port. The lab boot's `tty0` is that port. |
| Audio | No audio jack. VGA carries no sound. With no Bluetooth dongle, playback is silent. Sound is `janus.audio` with `playback.output = bluetooth` and an allowlisted dongle. |
| Absent | USB peripherals, Wi-Fi, onboard Bluetooth, WWAN. The only USB device besides the root hub is the onboard Intel function `8087:07e6`. |

The case labels on the lab unit, on that same boot:

| Case label | Kernel name on that boot | PCI | Profile port |
|------------|--------------------------|-----|--------------|
| LAN1 | `eth0` | `01:00.0` | `lan1` |
| LAN2 | `eth1` | `02:00.0` | `lan2` |
| LAN3 | `eth2` | `03:00.0` | `lan3` |
| LAN4 | `eth3` | `04:00.0` | `lan4` |

LAN1 was unplugged during the link check, and `01:00.0` had no link. The profile binds `lan1`–`lan4` to those PCI addresses. It does not declare which jack is WAN. The user assigns the role.

### 3.2 NanoPi R4S port LEDs

The WAN and LAN lights are GPIO LEDs in `rk3399-nanopi-r4s.dtb`
(`green:wan` on GPIO1_A0, `green:lan` on GPIO1_A1). The device tree
leaves both off. The case print is the reference, not the PCB silk
(D-0081). The PCB names the SoC GMAC `LAN2`. That jack is the RTL8211E
(driver `rk_gmac-dwmac`). With `net.ifnames=0` the kernel calls it
`eth0`, and the case prints WAN. The PCIe jack is the RTL8111H (driver
`r8169`, kernel `eth1`). The case prints LAN. The profile binds
`green:wan` to `rk_gmac-dwmac` and `green:lan` to `r8169`. The `netdev`
trigger lights the LED while that jack has link and blinks it on
traffic. The green SYS light is `red:power` on GPIO0_B5. The profile
sets its trigger to `heartbeat`, so it blinks while the kernel is
scheduling. The red PWR light is wired to the supply. The profile still
does not choose which jack is the WAN role.

### 3.3 NanoPi R4S LAN firmware

The case LAN is the PCIe RTL8111H (§3.2). The kernel names that chip
RTL8168h/8111h. On open, `r8169` applies `rtl_nic/rtl8168h-2.fw` before
its built-in PHY setup. The profile copies that redistributable file from the pinned
`linux-firmware` package. The rest of that collection stays out of the
image. This board has no radio.

### 3.4 NanoPi R4S SD signalling

The SD slot's I/O rail is RK808 LDO4 (`vcc_sdio`), 1.8 V or 3.3 V. Card
power stays at 3.0 V. The mainline DTB sets `sd-uhs-sdr104` on `sdmmc`.
Linux then runs a UHS card at 1.8 V and leaves the rail there. The boot
ROM and U-Boot need 3.3 V to read the card, so the next start finds no
card. The profile removes `sd-uhs-sdr104`, keeps `cap-sd-highspeed`, and sets
`no-1-8-v`. The card stays in high-speed mode at 3.3 V. A later UHS mode
on the same node cannot switch the rail. A U-Boot that can raise the
rail still starts only after the boot ROM has loaded SPL off the card.

### 3.5 ROCK Pi 4C

The lab unit is v1.2. One profile covers that board (D-0053). v1.2 is
the tighter micro-HDMI connector and shares `rk3399-rock-pi-4c.dtb`
(`radxa,rockpi4c`, also `radxa,rockpi4`). RAM size comes from the U-Boot
TPL. The v1.2 schematic fits an RTL8211E on the SoC GMAC. That jack is
`eth0`. The profile does not choose a WAN. A second port is a USB
peripheral. The M.2 slot is NVMe. The PHY needs no `linux-firmware`
file. The blue status LED is already `heartbeat` in the device tree.

The image follows the NanoPi R4S: GPT, and mainline U-Boot written at
sector 64. The console is `ttyS2` at 1500000 8N1. The boot partition
starts at 16 MiB. nixpkgs `ubootRockPi4` is the 4A/4B defconfig
(`rock-pi-4-rk3399_defconfig`) and installs `idbloader.img` and
`u-boot.itb` only. The profile sets `rock-pi-4c-rk3399_defconfig` and
installs `u-boot-rockchip.bin`, the same way the R4S profile does for
`ubootRockPro64`. The kernel is the NixOS kernel. This profile adds no
kernel patch, so aarch64 keeps the binary cache.
`janus.hardware.heartbeat.enable` is the exception: that switch adds
`janus-heartbeat-led` and rebuilds the kernel (§3.8).

SPI NOR is fitted. The boot ROM tries it before eMMC and SD. The image
does not program SPI, and it does not install `u-boot-rockchip-spi.bin`.
A bootloader left in SPI is what the ROM starts, so it never reads the
U-Boot at sector 64. The operator clears SPI, or holds the maskrom
button while power is applied, and that ROM read of SPI fails. U-Boot
then runs from the eMMC if a module is present, and from the SD card
otherwise.

That U-Boot shows a menu on `ttyS2` for two seconds. The first entry
tries the eMMC (`mmc0`) and, when that medium has no Janus image, the
SD card (`mmc1`). The second entry boots the SD card. `mmc0` is the
eMMC host and `mmc1` is the SD slot, which is the alias order in
`rk3399-rock-pi-4.dtsi`. An image on the eMMC is used even when a
bootable SD card is inserted, unless the menu selects the SD card.

The SD I/O rail (`vcc_sdio`, RK808 LDO4) is fixed at 3.0 V, and `sdmmc`
does not advertise a UHS mode. The R4S 1.8 V switch (§3.4) does not
apply. The initrd names the SD host, the eMMC host, and the eMMC PHY
so the root can mount from either medium.

The onboard radio is an access point when the configuration sets
`match.onboard = true` (§4.10). Until then the profile blacklists
`brcmfmac`, so the driver does not request firmware. The SKU names an
AP6256. The June 2020 schematic names an AP6255. The mainline Wi-Fi
node is `brcm,bcm4329-fmac` and the Bluetooth node is `brcm,bcm4345c5`.
`hci_uart` stays blacklisted until `janus.audio.enable` is true and `janus.audio.playback.output` is `bluetooth` (D-0061, T-0012). `btusb` stays available for a USB dongle.
That playback uses the onboard controller.
ROCK 4C+ is another board
(`rk3399-rock-4c-plus.dtb`, RK3399-T, RK809,
`rock-4c-plus-rk3399_defconfig`, AW-CM256SM, SPI not fitted) and is
not this profile.

### 3.6 Le Potato

The Libre Computer AML-S905X-CC boots the SD card and the eMMC user
area from the same image (D-0055). SD and eMMC share the built-in
`meson-gx-mmc` host. The initrd lists `mmc_block` only, so that host
stays built in, including under `matched`. The GXL mask ROM reads sector 1 and
expects `@AML` at offset 16 of that sector. `u-boot.gxl.sd.bin` from
nixpkgs `ubootLibreTechCC` carries that header in its sector 1. The
image writes it with the two `dd` lines that package documents: the
file from sector 1 onto disk sector 1, then the first 444 bytes onto
the start of sector 0. Those 444 bytes leave the MBR partition slots
and the `55 AA` signature. The same bytes are what the eMMC user area
expects. The file ends before the hint sector, the last sector before
`JANUS_BOOT`.

Sector 1 is the firmware, so a primary GPT cannot occupy it. Restoring
a primary header there after boot would erase the firmware, and the
next power-on would fail the mask-ROM check. `janus-grow-state` on
this board leaves sector 1 unchanged and does not call `sgdisk`.

Sector 0 is a DOS table. Slot 1 is the FAT boot partition. Slot 2 is
an extended partition. Each of `JANUS_ROOT`, `JANUS_NIX`, the slot
copies, and `JANUS_STATE` is a logical partition with one EBR sector
immediately before the filesystem. A computer that does not pass `gpt`
reads this table and sees the filesystems on a card larger than the
image, before the first boot. U-Boot reads the same DOS table: a type
`0xEE` entry would make it treat the disk as GPT and then find no
partitions. The boot flag is on the FAT primary only.

The backup GPT keeps the PARTUUIDs in *05* §2. Its header stays at the
last sector of the image until the first boot. The kernel command line
includes `gpt`, so once that header is at the last sector of the card
the kernel exposes those PARTUUIDs. A hint sector immediately before
`JANUS_BOOT` records where the header is. The first boot copies the
backup to the card's last sector and updates the hint. It leaves the
old header in place. `janus-grow-state` then grows `JANUS_STATE` in
that backup and in the DOS state entry, and publishes the table before
it exits, including when the size does not change. With slots enabled,
`/` and `/nix` follow `/dev/disk/by-janus/root` and
`/dev/disk/by-janus/nix`. Those links match the kernel `PARTUUID`.
blkid's partition id on this disk stays the DOS id. A plain GPT disk
also matches blkid's UUID, because `partx` can publish a partition
without the kernel property. Grow waits for both links before it exits.

### 3.7 Zero 2 W USB host

The micro-USB socket is the only data port. A wired WAN or LAN on this
board is a USB peripheral on that socket (§4.3). The mainline tree
`bcm2837-rpi-zero-2-w.dts` includes `bcm283x-rpi-usb-otg.dtsi`. That
sets `dr_mode = "otg"` and the gadget FIFO sizes `g-rx-fifo-size`,
`g-np-tx-fifo-size`, and `g-tx-fifo-size`. There is no `vbus-supply`.
`dwc2` binds `brcm,bcm2835-usb`, registers the root hub, and does not
enumerate a device. The Pi 2 and Pi 3 trees include
`bcm283x-rpi-usb-host.dtsi`, which sets `dr_mode = "host"` and leaves
the gadget FIFO sizes out. `dwc2` reads those sizes only for peripheral
or OTG mode. The Zero 2 W image uses the host include (D-0072). The
initrd still lists `dwc2`. This kernel has no `dwc_otg`. The image
uses that port as a host.

### 3.8 Header heartbeat

`janus.hardware.heartbeat.enable` defaults to false (D-0075). False
installs no overlay and leaves the kernel config alone. True blinks one
LED from the kernel `heartbeat` trigger, on a GPIO of the 40-pin header.
Pin 1 is 3.3 V, pins 2 and 4 are 5 V, and pins 6 and 9 are ground. The
pin number is that header position. `heartbeat.pin` is `7` unless set
to `11`, `12`, `13`, `15`, or `16`. Any other value fails the type.
With the switch on, a pin this board does not wire as a GPIO fails
evaluation.

The header boards are `rockpi-4c`, `rpi2`, `rpi3`, `rpi4`,
`rpi-zero-2w`, `le-potato`, and `visionfive2`. `nanopi-r4s`,
`yanyu-stx-r19f`, and `x86_64-test` have no such header. Enabling the
switch on one of those fails evaluation.

| Board | 7 | 11 | 12 | 13 | 15 | 16 |
|-------|---|----|----|----|----|----|
| `rpi2`, `rpi3`, `rpi4`, `rpi-zero-2w` | BCM 4 | BCM 17 | BCM 18 | BCM 27 | BCM 22 | BCM 23 |
| `rockpi-4c` | GPIO2_B3 | GPIO4_C2 | GPIO4_A3 | GPIO4_C6 | GPIO4_C5 | GPIO4_D2 |
| `le-potato` | GPIOCLK_0 | — | GPIOAO_6 | GPIOAO_9 | GPIO_TEST_N | GPIOX_14 |
| `visionfive2` | GPIO55 | GPIO42 | GPIO38 | GPIO43 | GPIO47 | GPIO54 |

Le Potato pin 11 is GPIOAO_8. Switch 9J3 ties that pad to HDMI CEC or
to the header, and the boot tree enables CEC. The pin is not in the
table. ROCK Pi 4C pin 7 is also routed to the MIPI CSI connector. The
header pin remains a GPIO while that connector is empty. The ROCK Pi
4C blue LED and the Le Potato blue LED already use `heartbeat` on
other pads. This option adds the header LED beside those.

On a Raspberry Pi the image installs `overlays/janus-heartbeat.dtbo`
and `config.txt` names it. On the ROCK Pi 4C and Le Potato the image
applies that overlay to the FDT `extlinux.conf` names. On the
VisionFive 2 the default `extlinux.conf` still names no DTB, and
U-Boot passes its own tree. With the switch on, both `extlinux.conf`
copies gain `FDTDIR /`. U-Boot loads `$fdtfile`, which is
`starfive/jh7110-starfive-visionfive-2-v1.2a.dtb` or the v1.3b name.
Those two files are the kernel DTBs with the overlay applied. The
copies at the FAT root stay the stock trees (T-0061). The A/B rewrite
and `janus-boot-install` keep that `FDTDIR` line. True rebuilds the
kernel, so the aarch64 and x86_64 binary cache does not apply.

The Zero 2 W and the Pi 2 v1.1 select `alt0` on BCM 4, which is header
pin 7. The Pi 2 also selects I2S on BCM 18, which is header pin 12.
The overlay drops that group from the GPIO controller before the LED
claims the pin (T-0060). The Pi 3 and Pi 4 define `alt0` and do not
select it. The trigger is built in only when the switch is on.

### 3.9 Bestv R3300-L and Jiesai S65

These two boards are after 1.0 (D-0082, UC-27, FR-STB-007). They are
not Tier 1, Tier 2, or Tier 3, so 1.0 does not include them (D-0046).
The profile is in the tree and `lib.mkRouter` accepts the board. Both
units are in the lab. The Janus image has not been booted on either
(*24*). `le-potato` stays the Libre Computer AML-S905X-CC. The same
image may route and play (§3.10). One Ethernet may carry an untagged
LAN and a tagged uplink. That tagged case is the network row, not
this profile.

The profile names one port, `eth0`, and does not choose which role
that jack has. An untagged WAN is `janus.network.wans` with `mode =
"dhcp"` on `eth0`. SSH is the existing key login. The profile does
not add a second port. A USB NIC belongs in a setup that tests
routing or proxy, not in this profile. The profile adds no option.
It does not set a RAM size or a CMA size.

The image is the D-0055 disk (D-0088). U-Boot is `p212_defconfig`.
BL30, BL301, and BL31 are the `p212` directory of
`LibreELEC/amlogic-boot-fip` commit
`4369a138ca24c5ab932b8cbd1af4504570b709df`, packed by that directory's
`aml_encrypt_gxl`. The signed BL2 is the published p212 `bl2.bin`
(`gxl gc3c9a84`) with the ACS DDR clock set to 792 MHz (T-0137).
p212 BL30 accepts chip id `0xc0` (T-0138). The image writes `u-boot.gxl.sd.bin` at
sector 1 with the two `dd` lines in §3.6. `firmwareOffsetMiB` is 3, so
`JANUS_BOOT` starts at 4 MiB. Sector 0 is the DOS table. The kernel
command line includes `console=ttyAML0,115200n8` and `gpt`.
`janus-grow-state` leaves sector 1 unchanged. The Le Potato package
and its `lepotato` FIP inputs are not this file. BL30, BL31, and BL33
are not bytes from the eMMC dumps.

The device tree is the kernel's `meson-gxl-s905x-p212.dtb`. UART
`serial@4c0` is `0xc81004c0` size `0x18`. The eMMC host `mmc@74000` is
`0xd0074000` size `0x800`. Ethernet is `phy-mode` `rmii` with the
internal PHY `ethernet-phy-id0181.4400` at address 8. Both lab units
enumerate that card at DDR 50 MHz. The stored index-0 tree sets
`MMC_CAP_1_8V_DDR`, `ocr_avail` `0x200080`, and `f_max` 50 MHz, and the
running `caps2` is 0. The image deletes `mmc-hs200-1_8v`, sets
`max-frequency` to 50 MHz, leaves `mmc-ddr-1_8v` and `VDDIO_BOOT` at
1.8 V, and deletes the p212 `linux,cma` node of 256 MiB (T-0134). U-Boot's copy of the tree gets the same edit. The file's
`/memory` node is 2 GiB. `dram_init` does not read it. `dram_init` reads
`GX_AO_SEC_GP_CFG0`, the size the firmware trained, through
`get_effective_memsize` (T-0132). U-Boot's boot targets are `mmc2`
then `mmc1`. `sd_emmc_a` is mmc 0, `sd_emmc_b` is mmc 1, and
`sd_emmc_c` is the eMMC at mmc 2. The Janus FAT is on that eMMC.
U-Boot waits 2 seconds. Any key opens the prompt before `bootcmd`.
`bootcmd` is `run distro_bootcmd`. A scan that finds nothing returns
to that prompt. The environment is not stored (T-0135).

`matched` keeps in-tree `DWMAC_MESON` and keeps `MMC_MESON_GX` built
in. The initrd lists `mmc_block` only (T-0005). That host is the Meson
GXL eMMC controller. The slot layout, with `ROOT` and `NIX` duplicated,
has to fit the measured user area, 7456 MiB. Evaluation checks the
configured sizes. The image build measures the Nix partition and
refuses a layout over 7456 MiB. The image is written to the eMMC user
area. It does not write `boot0`, `boot1`, or RPMB, and it does not
keep the stock unify-key area. *24* stays "not tested" until a Janus
userspace has booted. An unmodified ACS clock of 912 MHz failed
AddrBus on the Bestv unit. The same BL2 at 792 MHz passed AddrBus,
then p212 BL30 reset on `Wrong chip c0` (T-0137, T-0138). With the
chip check, this unit printed board id 7, `Inits done`, `opteed_fast`,
`<debug_uart>`, `F`, `setup_mon_len`, `initf_malloc`, and `fdtdec_setup` through `d8` and `initf_upl`. The header words matched the file. The scan inside `initf_dm` printed `A rsa_mod_exp` and `chosen` at offset `00000290` with `z`, `l`, and `b`. On the card that writes 0 to the GX watchdog, `board_init_f` printed `P 00000000 03ff7e30`, `W 01205dbf`, `M 00205dbf`, and `N 00000000`. The addresses were `01098b80 010a2dc8 010acd40`. The BL33 log size was `0x000b7e00`. Board id printed 6 and 7. One boot aborted after `w` on `root_driver` (`esr 0x96000000`, `far 0xccfb0000a82b0000`). The other aborted after `s` on `fixed_factor_clock` (`esr 0x96000010`, `far 0x79f912c8`). Both then printed `System reset not supported` (T-0140, T-0141, T-0142, T-0143, T-0144, T-0145, T-0146, T-0147, T-0148, T-0149, T-0150, T-0151, T-0152, T-0153, T-0154, T-0155, T-0156, T-0157, T-0158, T-0159, T-0160, T-0161, T-0162, T-0163, T-0164, T-0165, T-0166). The clean card printed `N 00000000` and then stopped. Both boots were board id 6. The BL33 log size was `0x000b5e00`. There was no abort, no reset, and no banner. The mark card printed `01` through `34`, the `p212` banner, and `1 GiB`. One boot with a key printed `=>`. Two boots without a key stopped at `Card did not respond to voltage select! : -110`. Later boots of that card stopped after `0b`, after the model line, and in an abort at `0x3ffe970` (`esr 0x02000000`, T-0167). One prompt read 1953 SD blocks, selected `mmc2`, and did not return from `mmc write` of 1952 blocks at eMMC sector 1. Sector 0 was not written. Two eMMC reads of sector 1 match: `7a168382deeba2c064f26e72296c6569` then `@AML`. The mark image starts `786ff96c80a76a159fb47bf1e68df111`. The stock dump starts `bcd959ea63597ceabe6f959f145e9d48`. The mark write did not replace sector 1. Sector 2 compared equal and is shared padding. Sector `0x100` starts `0xd1` on the eMMC and `0x61` in the mark image. Sector `0x7A0` starts `0xbb` on the eMMC and `0x34` in the mark image. A one-block write of sector 1 then printed `1 blocks written: OK`, and the read-back matched all 512 bytes. A two-block write at sector `0x100` printed `2 blocks written: OK`, and the read-back of that sector matched all 512 bytes. A 16-block write at sector `0x791` printed `16 blocks written: OK`, and the read-back of sector `0x7A0` matched all 512 bytes. Sector `0x141` differed (`0x5f` on the eMMC, `0x9b` on the card). A 64-block write at sector `0x102` printed `64 blocks written: OK`, and the read-back matched all 512 bytes. Sector `0x1C1` differed (`0xac` on the eMMC, `0x32` on the card). A 128-block write at sector `0x142` printed no result line. The next SD boot aborted once after `0f` at `0x3ffbe00` (`esr 0x02000000`). A later boot reached `=>`. Sector `0x142` then differed: eMMC `0xf8`, card `0x7e`. Sector `0x1C1` still differed (`0xac` on the eMMC, `0x32` on the card). A following 64-block write at sector `0x142` printed no result line. Four later SD boots stopped during environment load, after `0b`, after `0f`, and during `GXL CPU setup`. The boot that reached `=>` still read sector `0x142` as `0xf8` against `0x7e`. A 16-block write there printed `16 blocks written: OK`, and the read-back of sector `0x151` matched all 512 bytes. Sector `0x161` differed (`0x49` on the eMMC, `0x9f` on the card). A 16-block write at sector `0x152` printed `16 blocks written: OK`, and the read-back matched all 512 bytes. Sector `0x171` differed (`0x43` on the eMMC, `0x1c` on the card). A 16-block write at sector `0x162` printed `16 blocks written: OK`, and the read-back matched all 512 bytes. Sector `0x181` differed (`0x5c` on the eMMC, `0xa4` on the card). A 16-block write at sector `0x172` printed `count 16 ...` and then a prompt, with no `blocks written` line. The read-back of sector `0x181` then matched all 512 bytes. The sector 0 splice printed `1 blocks written: OK`, and the read-back of the first 444 bytes matched. Two eMMC cold boots looped at `SIG CHK : 231` after the BL30 load. A later SD boot reached `=>`. Sector `0xAD` differs in 16 bytes, from byte `0x142` through `0x15f`. Sectors `0xAE` through `0xEB` matched all 31744 bytes. A one-block write of sector `0xAD` printed `1 blocks written: OK`, and the read-back matched all 512 bytes. A compare of sectors `0x81` through `0xEB` after that write printed `Total of 54784 byte(s) were the same`. Two later eMMC cold boots loaded BL30 and then BL31 from eMMC at `0x20200` to `0x05100000`, and printed `SIG CHK : 231 for address 0x05100000` and `reset...`. A later SD boot reached `=>`. A compare of BL31 sectors `0x101` through `0x1C2` stopped at offset `0x1942`: eMMC `0x89`, card `0xdc`, `6466` bytes the same. That offset is sector `0x10D`, byte `0x142`. The dumps of sector `0x10D` differ in 16 bytes, from byte `0x142` through `0x15f`. A compare of sectors `0x10E` through `0x1C2` stopped at offset `0x2782`: eMMC `0x00`, card `0x35`, `10114` bytes the same. That offset is sector `0x121`, byte `0x182`. The dumps of sector `0x121` differ in 16 bytes, from byte `0x182` through `0x19f`. Those 16 eMMC bytes are `0x00`. Sectors `0x122` through `0x1C2` matched all 82432 bytes. One-block writes of sectors `0x10D` and `0x121` each printed `1 blocks written: OK`, and each read-back matched all 512 bytes. A compare of sectors `0x101` through `0x1C2` after those writes printed `Total of 99328 byte(s) were the same`. A compare of FIP header sectors `0x61` through `0x80` printed `Total of 16384 byte(s) were the same`. The gap sectors `0x1C3` through `0x1E0` matched all 15360 bytes. The BL33 compare of sectors `0x2A1` through `0x360` stopped at offset `0x9942`: eMMC `0xb4`, card `0x2c`, `39234` bytes the same. That offset is sector `0x2ED`, byte `0x142`. Sectors `0x1E1` through `0x2A0` and `0x361` through `0x790` matched their compare lengths. The dumps of sector `0x2ED` differ in 16 bytes, from byte `0x142` through `0x15f`. A compare of sectors `0x2EE` through `0x360` stopped at offset `0x5F42`: eMMC `0x94`, card `0xd2`, `24386` bytes the same. That offset is sector `0x31D`, byte `0x142`. The dumps of sector `0x31D` differ in 16 bytes, from byte `0x142` through `0x15f`. A compare of sectors `0x31E` through `0x360` stopped at offset `0x7F83`: eMMC `0x28`, card `0xd0`, `32643` bytes the same. That offset is sector `0x35D`, byte `0x183`. The dumps of sector `0x35D` differ in 15 bytes, from byte `0x183` through `0x19f`. Byte `0x182` matches. Sectors `0x35E` through `0x360` matched all 1536 bytes. Sectors `1` through `0x60` matched all 49152 bytes. Sectors `0x791` through `0x7A0` matched all 8192 bytes. Sectors `0xEC` through `0x100` matched all 10752 bytes. One-block writes of sectors `0x2ED`, `0x31D`, and `0x35D` each printed `1 blocks written: OK`, and each read-back matched all 512 bytes. A compare of sectors `0x2A1` through `0x360` after those writes printed `Total of 98304 byte(s) were the same`. Three eMMC boots, with the card removed and the pin 9 wire connected to nothing, each printed `EMMC:0` and loaded BL30, BL31, and BL33 from eMMC. BL33 size was `0x000b6000`. No `SIG CHK` line. The first boot stopped after mark `0b`. The second boot printed marks `16` and `17`, then `D`, then a synchronous abort: `esr 0x96000210`, `far 0x8`, `elr 0x10295f8`, `x0` `0`. The handler printed `System reset not supported`. The third boot printed the `p212` banner, `1 GiB`, `Hit any key to stop autoboot`, and `=>`. At that prompt, `mmc dev 2` selected `mmc2`, `mmc info` printed `mmc@74000`, name `8WPD3R`, user capacity `7.3 GiB`, `bootcmd=run distro_bootcmd`, and `boot_targets=mmc2 mmc1`. The pin 9 wire was still on the pad and connected to nothing. `part list mmc 2` printed `Partition Type: DOS`. Partition 1 starts at sector `8192`, size `524288`, type `0c Boot`. Partition 2 is extended. Logical partitions 5 through 9 are type `83`. The UUID prefix is `dad6aa39`. No partition name is printed. `ls mmc 2:1` printed `cmdline-a.txt`, `cmdline-b.txt`, `cmdline.txt`, `extlinux/`, `extlinux.conf`, `initrd`, `initrd-b`, `meson-gxl-s905x-p212.dtb`, `slot`, `vmlinuz`, and `vmlinuz-b`. The count was `10 file(s), 1 dir(s)`. `ls mmc 2:1 extlinux` printed `./`, `../`, and `extlinux.conf` of 589 bytes. The count was `1 file(s), 2 dir(s)`. `test -e mmc 2:1 /extlinux/extlinux.conf` returned 0. The `/boot` copy returned 1. Both `extlinux.conf` copies matched all 589 bytes. The default label is `slot-a`. The console is `ttyAML0,115200n8`. The FDT line is `/meson-gxl-s905x-p212.dtb`. `slot` is `a` followed by a newline. `fstype` of partitions 5 through 9 printed no type name. `mmc dev 1` printed `Card did not respond to voltage select! : -110`. The following `mmc dev 2` printed no result line. A later eMMC boot with no key printed `Scanning mmc 2:1...`, `Found /extlinux/extlinux.conf`, `1: slot-a`, and `Retrieving file: /vmlinuz`, then a new ROM banner. Board id printed 8, then 6. `sysboot mmc 2:1 any 08000000 /extlinux/extlinux.conf` then printed `Moving Image from 0x8080000 to 0x8200000, end=0xb330000`. `Loading Ramdisk` and `Starting kernel` are absent. A later boot set `kernel_addr_r` to `08200000`. `sysboot` printed no `Moving Image` line. It printed `## Flattened Device Tree blob at 08008000`, `Booting using the fdt blob at 0x8008000`, and `Loading Ramdisk to 3b430000, end 3cf2d137 ...`. The `OK` after that line is absent. A later boot kept `kernel_addr_r` at `08200000` and set `initrd_high` to 16 `f` digits. `Loading Ramdisk` was absent. `sysboot` printed `Loading Device Tree to 000000003cf21000, end 000000003cf2de62 ... OK`, then `fdt_find_or_add_subnode: memory: FDT_ERR_BADSTRUCTURE`, `ERROR: arch-specific fdt fixup failed`, `FDT creation failed!`, and `resetting ...`. `Starting kernel` is absent. The ramdisk line in that log is followed on the same line by a new ROM banner. Later eMMC boots reset at different places. Two printed the model line and the next line is a new ROM banner. One printed `Retrieving file: /extlinux/extlinux.conf` and the next line is a new ROM banner. One aborted after mark `34`: `esr 0x02000000`, relocated `elr 0x3ff7dff0`, code word `e906027f`, then `Resetting CPU`. Two stopped after mark `0b` and the next line is a new ROM banner. Two stopped at `[BL31]: GXL CPU setup!` and the next line is a new ROM banner. One printed the model line, then a PC alignment abort at `0x500d430690b9bce5`, then `System reset not supported`. One reached `=>`, accepted `setenv kernel_addr_r 08200000`, and the next line is a new ROM banner. One stopped during `Loading Environment from nowhere...` and the next line is a new ROM banner. Boots that reached `N` printed `N 00000000`. The mark image has no `amlogic_wdt` driver. A later boot printed `Using Device Tree in place at 0000000008008000` and `Starting kernel ...`. No kernel line and no new ROM banner follow. A later prompt printed `c11098d0: 00000000`. One `sysboot` then printed `bad MBR sector signature 0x0e30` 124 times, then read the config, `/vmlinuz`, `/initrd`, and the DTB. Every printed signature was `0x0e30`. A valid DOS signature is `55 aa`. That boot printed `Starting kernel ...`, then a synchronous abort: `esr 0x96000004`, `far 0x8b4e0000c206dd08`, relocated `elr 0x3ff7eb38`, `x20 0x8b4e0000c206dc90`, instruction `f9403e81`. The load is `ldr x1, [x20, #0x78]`. Offset `0x78` is `sibling_node` in `struct udevice`. `Starting kernel` is printed before `dm_remove_devices_active`. U-Boot then printed `Resetting CPU`, `bl31 reboot reason: 0xd`, and a new ROM banner. The following boot scanned without a key and the log ends at `Retrieving file: /vmlinuz`. A later prompt read eMMC sector 0. `mmc read` printed `1 blocks read: OK`. Bytes `0x1fe` and `0x1ff` are `55 aa`. A later read of sector `532480` printed `1 blocks read: OK`, and bytes `0x1fe` and `0x1ff` of that sector are `55 aa`. A later read of sector `796673` printed `1 blocks read: OK`, and those two bytes are `55 aa`. Later reads of sectors `6039554`, `6303747`, and `11546628` each printed `1 blocks read: OK`, and bytes `0x1fe` and `0x1ff` of those sectors are `55 aa`. The same prompt printed `c11098d0: 00000000`. `sysboot` with `kernel_addr_r` at `08200000` and both high addresses set to 16 `f` digits printed no `bad MBR` line, printed `Using Device Tree in place at 0000000008008000`, and printed `Starting kernel ...`. No abort line, no kernel line, and no new ROM banner follow. The next line is a new `GXL:BL1`. No `Resetting CPU` line and no `bl31 reboot reason` line are between them. The following boot printed `N 00000000`, marks through `34`, board id 7, and `=>`. Four later `load` commands printed no byte count, and the next line of each was a new `GXL:BL1`. One of them was the DTB. The file ends on `load mmc 2:1 08200000 /vmlinuz` with no result line. The operator power-cycled those ROM banners. A later prompt printed `out of memory` twice, `Adding partition for mmc@74000.blk:1 failed`, and `Card did not respond to voltage select! : -110`. Pin 9 was then unsoldered. A later prompt printed `Bus Speed: 40000000`, `Mode: MMC High Speed (52MHz)`, and `Bus Width: 8-bit`. `load` of the DTB printed `40547 bytes read`. `load` of `/initrd` printed `28299575 bytes read in 794 ms (34 MiB/s)`. The earlier file ended on `load mmc 2:1 08200000 /vmlinuz` with no result line. A later prompt loaded the DTB (`40547 bytes read` in 3 ms). `load mmc 2:1 13000000 /initrd` printed no byte count. Later boots stopped at `[BL31]: GXL CPU setup!` and after mark `0b`. A later prompt printed `Bus Speed: 40000000` again. `size mmc 2:1 /vmlinux` left `filesize` unset. `size mmc 2:1 /vmlinuz` set `filesize=2f26a00`. `size mmc 2:1 /initrd` set `filesize=1afd137`. Those are the `ls` sizes. `mmc read` of 1, 16, 256, and 2048 blocks at sector `0x2000` each printed `blocks read: OK`. `load` of 1 MiB of `/initrd` printed `1048576 bytes read in 29 ms (34.5 MiB/s)`. Ten more 1 MiB loads returned. The file ends on `load mmc 2:1 13a00000 /initrd 100000 a00000` with no byte count. Do not type into that line. The serial probe
leaves the UART programming BL2 wrote (T-0139, T-0140). That stop is not a
second profile. The S65 has not been flashed with this BL2.

| Board | SoC | What this request names | Attachment |
|-------|-----|-------------------------|------------|
| Bestv R3300-L (`bestv-r3300-l`) | Amlogic S905L | Lab unit: 1 GiB RAM, 7456 MiB eMMC user area; HDMI; infrared receiver; RTL8189FTV SDIO | One 100 MbE port. The radio stays undeclared. |
| Jiesai S65 (`jiesai-s65`) | Amlogic S905L-B | Lab unit: 1 GiB RAM, 7456 MiB eMMC user area; HDMI; infrared receiver; no radio on this unit | The same Ethernet client. The image must not depend on Wi-Fi. |

The printed model is not one bill of materials. Both lab units are 1 GiB
RAM and a 7456 MiB eMMC user area. Other RAM sizes of the same names
exist, so the profile does not pick a RAM size or a CMA size. The slot
layout still has to fit that user area. `meson-gxl-s905x-libretech-cc.dtb`
is the Le Potato tree and is not this recipe.

The S905L has no VP9 decode block. A later profile must not treat a VP9
capability from `meson-vdec` as this chip. Redistributable firmware a
mainline driver requests is allowed, including the meson vdec blobs
(D-0010, FR-HW-006). The RTL8189FTV needs the out-of-tree `rtl8189fs`
module. That driver is not added. CVBS is not a `janus.video.output`
name. The infrared receiver is how the box is operated, so `matched`
keeps that receiver while the player is on (D-0082). Scanout follows
`janus.video` (D-0085).

### 3.10 Player boards

The player is `janus.setTop` on `lib.mkRouter` (D-0082, FR-STB-005).
The picture is `janus.video` (D-0085). `output` is a type, or a type
plus a number. The number is present only when that board has more
than one connector of that type, and it starts at 0. The types in this
revision are `hdmi`, `vga`, and `dp`. A mini or micro plug uses that
same type. A USB-C port that carries video is `hdmi` or `dp`, whichever
alt mode the profile records for that jack. There is no `usbc` name.
`edp` and `dsi` name a later panel. Each needs a display peripheral
with a panel profile. No such peripheral exists in this revision, so
those names fail evaluation. CVBS is not a name. A board with one
connector still names it. `mode` is unset or `WIDTHxHEIGHT@RATE`.
Unset follows EDID on `hdmi`, `vga`, and `dp`, and the panel profile
on `edp` and `dsi`. A set value replaces that choice, for a sink that
advertises a smaller mode than it can show and for a dummy plug.
Sound for the picture option is `janus.audio`. While that switch is
false, the picture option plays with no sound (D-0085). The player
plays the clip's tone on the HDMI playback PCM for that connector.
`hdmi` and `hdmi0` use the first, and `hdmi1` uses the second. The
match ignores case, and a missing index does not use another device
(T-0116, T-0117). `playback.output = hdmi` plays on a listed HDMI
connector and does not need `janus.video.enable`. The HDMI controller
still comes up, and the framebuffer may show (Q-0084).
The player is off in a 1.0 image. The rows marked
yes are the boards it is built for. `visionfive2` stays out: upstream has no player path for
that SoC. `nanopi-r4s` has no video output. `rpi-zero-2w` stays out
because it has 512 MiB. `x86_64-test` is the same CI guest. It may
enable the player so evaluation and a boot check run. That check does
not open a connector and does not decode on a SoC. There is no second
CI board. The module is in the tree. The player is `kodi-gbm` from
`oh-my-nix-channel` branch `main`. `flake.lock` records the commit.
`nix flake update` moves it (D-0082, T-0136):
Kodi 22.0rc2, GBM, GLES, no X11, linked to FFmpeg 9.0.2. This tree does
not carry the LibreELEC v4l2-request patch or the Amlogic FFmpeg fork.
The channel package applies them. The StarFive OMX plugins are not
applied. With the player on, the service plays a generated local file,
bars and a 440 Hz tone, on the connector `janus.video.output` names.
No carrier address is configured (Q-0089).

| Board | `janus.video.output` | Player | Decode with that package |
|-------|---------------------|--------|--------------------------|
| Libre Computer Le Potato (`le-potato`) | `hdmi` | yes | `kodi-gbm-amlogic`. Mainline `meson-vdec` is stateful H.264 and VP9. The player enables that driver and the GXL firmware it requests. The Amlogic fork's DRM_PRIME path does not cover this stateful decoder, so H.264 plays with a copy. |
| ROCK Pi 4C (`rockpi-4c`) | `hdmi` | yes | `kodi-gbm-request`. Mainline stateless decode is H.264, VP8, and VP9. HEVC needs kernel patches this revision does not take. The request package is the FFmpeg side. The NPU is not this decoder. |
| Raspberry Pi 4 / CM4 (`rpi4`) | `hdmi0` or `hdmi1`. On the Pi 4, `hdmi0` is the micro-HDMI next to the USB-C power inlet, and `hdmi1` is the other one. A CM4 needs a carrier that wires the named port. | yes | `kodi-gbm-request`. The chip's H.264 block is stateful. HEVC is `rpivid` through that package. |
| Raspberry Pi 3 / 3+ (`rpi3`) | `hdmi` | yes | `kodi-gbm-request`. The hardware decoder is H.264 only. A Pi 2 v1.2 uses this profile. Software decode remains the fallback. |
| Raspberry Pi 2 v1.1 (`rpi2`) | `hdmi` | yes | `kodi-gbm-request`, same codec limit as the Pi 3, on a slower CPU. |
| Yanyu STX-R19F (`yanyu-stx-r19f`) | `vga`. The DB15 port. It has no audio jack. | yes | `kodi-gbm-vaapi`. VAAPI H.264 is in that FFmpeg, through i915. Bay Trail has no HEVC decoder. The VGA port has no HDMI PCM. Sound needs a Bluetooth dongle through `janus.audio`. With no dongle the picture is silent. Kodi does not attach that dongle. |
| Bestv R3300-L (`bestv-r3300-l`) | `hdmi` | yes | `kodi-gbm-amlogic`. Hardware H.264, not 4K HEVC. S905L has no VP9 block. `meson-vdec` and the GXL firmware are enabled. That firmware's VP9 blob does not make this chip decode VP9. |
| Jiesai S65 (`jiesai-s65`) | `hdmi` | yes | `kodi-gbm-amlogic`. Hardware H.264, not 4K HEVC. S905L-B has no VP9 block. Same driver and firmware as the Bestv row. |
| Toybrick TB-RK3399ProD (`toybrick-tb-rk3399prod`) | `hdmi` | yes | `kodi-gbm-request`. The vendor VPU advertises 4K VP9 and 4K H.265. Mainline stateless decode on this RK3399 family is H.264, VP8, and VP9. HEVC needs kernel patches this revision does not take. The NPU is not this decoder. |
| StarFive VisionFive 2 (`visionfive2`) | HDMI | no | Upstream has no player path. `kodi-gbm` wants GLES, and this kernel has none for the IMG BXE. The vendor path is OMX and `wave5`. Those plugins are not applied. |
| NanoPi R4S (`nanopi-r4s`) | none | no | No connector. The player fails evaluation. |
| Raspberry Pi Zero 2 W (`rpi-zero-2w`) | The plug is mini-HDMI. The name would be `hdmi`. | no | 512 MiB. The player fails evaluation. |
| `x86_64-test` | `virtio`. QEMU's DRM name is `Virtual-1`. | CI only | `kodi-gbm-vaapi`. The guest may enable the player. A passing check is evaluation, not a picture. Not a deployment board. |

### 3.11 Toybrick TB-RK3399ProD

This board is after 1.0 (D-0082, D-0087, UC-27, FR-STB-008). It is not
Tier 1, Tier 2, or Tier 3, so 1.0 does not include it (D-0046). The
profile is in the tree and `lib.mkRouter` accepts the board id
`toybrick-tb-rk3399prod`. The lab unit is marked `T331040232D`. The
Janus image has not been booted on it (*24*). `rockpi-4c` stays the
ROCK Pi 4C. That board's U-Boot and `rk3399-rock-pi-4c.dtb` are not
this recipe (T-0115).

The vendor product page is TB-RK3399ProD
(<https://t.rock-chips.com/en/portal.php?aid=4&mod=view>, and the
Chinese page at `portal.php?aid=4`). The board guide is
<https://t.rock-chips.com/wiki.php?filename=%E6%9D%BF%E7%BA%A7%E6%8C%87%E5%8D%97/TB-RK3399ProD>.
Those pages describe one product with two memory builds. Seeed lists
them as 3 GiB LPDDR3 with 16 GiB eMMC (SKU 110110064) and 6 GiB LPDDR3
with 32 GiB eMMC (SKU 110110065). Neither page, nor the vendor page,
uses the string `T331040232D`. The lab unit with that marking is the
6 GiB build: 4 GiB is usable by the host and 2 GiB is reserved for the
NPU, and the eMMC is 32 GiB (*24*). Other variants exist, so the
profile does not pick a RAM size, a CMA size, or an eMMC size, and it
does not set `emmcLimitMiB`. Speech uses the 4 GiB usable fit
(D-0062).

| Item | What the vendor pages name |
|------|----------------------------|
| SoC | Rockchip RK3399Pro. Dual Cortex-A72 and quad Cortex-A53, up to 1.8 GHz. GPU Mali-T860MP4. NPU up to 3.0 TOPS, 8-bit and 16-bit. |
| Memory | 3 GiB or 6 GiB LPDDR3. eMMC 16 GiB or 32 GiB. A TF-card slot. |
| Ethernet | One RJ45, 10/100/1000, Realtek RTL8211E. |
| Display | One HDMI 2.0 Type-A, up to 4K60. One DisplayPort 1.2 Type-A. One MIPI, 1920×1080 at 60. One eDP 1.3. |
| Audio | HDMI or DisplayPort. A speaker, a headset jack, an onboard microphone, and 8-channel I2S. |
| Wireless | An onboard USB Wi-Fi and Bluetooth module. 2.4 GHz 802.11b/g/n and Bluetooth 4.2. The product page does not name the chip. |
| Other | Two USB 2.0 host Type-A, one USB 3.0 host Type-A, one USB 3.0 OTG Type-C. Mini PCIe for an LTE module, one PCIe x4, one SIM socket. Micro USB debug serial. DC 12 V / 2 A. PCB 145 mm × 106 mm. |
| Vendor software | Android and Linux, dual boot, GPT. The vendor kernel tree is <https://github.com/rockchip-toybrick/kernel> and the Linux device tree it builds for this board is `rk3399pro-toybrick-prod-linux`. Mainline Rockchip trees in this kernel's generation list `rk3399pro-rock-pi-n10` and `rk3399pro-vmarc-som`, not a Toybrick board. |

The profile names one port, `eth0`, and does not choose which role
that jack has. An untagged WAN is `janus.network.wans` with `mode =
"dhcp"` on `eth0`. SSH is the existing key login. The profile does
not add a second port. A USB NIC, the PCIe slot, and the mini PCIe
LTE socket are not ports in this profile. The image is the ordinary
GPT image with no firmware gap. `matched` keeps `DWMAC_ROCKCHIP` and
`REALTEK_PHY` for the RTL8211E, and keeps `MMC_DW_ROCKCHIP` and
`MMC_SDHCI_OF_ARASAN` as modules. The initrd lists `dw_mmc-rockchip`,
`sdhci-of-arasan`, `phy-rockchip-emmc`, and `mmc_block` (T-0005).
That is the RK3399 SD host and the RK3399 eMMC host. It is not a
device tree and it is not the ROCK Pi 4C boot path.

`janus.video.output` for this board is `hdmi` (§3.10). DisplayPort,
eDP, and MIPI are on the vendor page. eDP and MIPI are not output
names in this revision. DisplayPort is not the name this profile
records. The onboard speaker, headset, and microphone are not
`janus.audio` `embedded`: the product page does not name a codec.
HDMI playback is allowed. The onboard radio stays undeclared, so the
image does not depend on Wi-Fi and does not start onboard Bluetooth.
The NPU is not `janus.edge.llm`. That option does not exist yet.

## 4. Peripherals

### 4.1 Classes

| Class | Purpose | Backing software |
|-------|---------|------------------|
| `nic` | Additional Ethernet port (USB 3 GbE, USB 2.5 GbE) | kernel drivers (`r8152`, `ax88179`, `aqc111`); udev naming |
| `wifi` | Access point for a LAN, or a WPA2 station uplink when the profile lists `sta` (*06* §11, D-0063) | `hostapd` or `wpa_supplicant`, mac80211; firmware from `linux-firmware` |
| `wwan` | 4G/5G uplink | `usb_modeswitch`, kernel `cdc_ether`/`cdc_ncm`/`huawei_cdc_ncm`/`rndis_host`/`qmi_wwan`/`cdc_mbim`/`cdc_acm`/`qcserial`; `qmicli` / `mbimcli` for QMI and MBIM (ADR-0015); `AT+CGDCONT` and `AT*ENAP` for the Ericsson MBM row (ADR-0038) |
| `bluetooth` | Allowlisted. No routing feature. BlueZ starts when `janus.audio.playback.output` or `janus.audio.recording.input` is `bluetooth`, without Soloist (D-0061, FR-HW-009). `recording.input = bluetooth` still fails while HFP and HSP stay off. | BlueZ |
| `hmi` | Small LCD/OLED/e-ink status display, optional buttons | `janus-hmi` daemon (framebuffer/SPI drivers), `gpio-keys` |
| `power` | Battery voltage, current, power (INA219) | in-tree `ti,ina219` hwmon; a generated device-tree overlay on boards that need one |

### 4.2 WWAN model

A 4G dongle is *one Peripheral of class `wwan`* regardless of how it
presents itself. The `wwan.mode` selects the data-plane driver.

QMI connects with `qmicli` before DHCP. MBIM connects with `mbimcli`
before DHCP. `ecm`, `ncm`, and `rndis` are DHCP clients, except the
Ericsson MBM row `413c:818d`, which sends `AT+CGDCONT` and `AT*ENAP`
on a CDC ACM port before DHCP (ADR-0038, §4.14). That dial opens the
PDP context. It does not choose the WAN role or the metric. AT on every
other row is status only (signal, operator, SIM state, data usage) and
is not a routing decision.

| Mode | Data plane | Appears as | Control plane |
|------|------------|------------|---------------|
| `ecm` / `ncm` / `rndis` | The module serves DHCP, except `413c:818d`, which has no PDP context until `AT*ENAP` | Ethernet NIC, named `wwan-<peripheral>` | AT port (`/dev/ttyUSB<n>` or `ttyACM*`) for status. `413c:818d` dials on `ttyACM*` before DHCP |
| `qmi` | raw-IP via `qmi_wwan` | `wwan-<peripheral>` | `qmicli` for connect/status |
| `mbim` | `cdc_mbim` | `wwan-<peripheral>` | `mbimcli` |

`wwan.mode = "auto"` uses the mode the allowlist records for that USB ID.
Evaluation fails when the ID is absent or the row records no mode. An
explicit `ecm`, `ncm`, `rndis`, `qmi`, or `mbim` overrides that row.
Huawei `12d1:1506` in `ncm` uses `huawei_cdc_ncm`. That driver selects
`cdc_ncm`. Other `ncm` sticks use `cdc_ncm` alone.
Janus sends `apn` for `qmi`, `mbim`, and the Ericsson MBM row
`413c:818d`. That row is `ncm` and still dials `AT+CGDCONT` and
`AT*ENAP` before DHCP (ADR-0038, §4.14). Other `ecm`, `ncm`, and
`rndis` rows ignore `apn`; the module already has an APN.

The board-agnostic module handles mode switching, link bring-up per mode,
and health reporting into `/run/janus/wwan/<name>`. On `413c:818d` the
connect script writes `dial=up` or `dial=failed` in that file. Health
leaves a `dial=` line in place. A file with no such line gets
`dial=down` (T-0123). The allowlist has no
`usb_modeswitch` message. An empty `wwan.modeSwitch` does not invent one.
A non-empty set is written as a usb_modeswitch config and run before the
link comes up. A WAN with `mode = "wwan"` references the
peripheral; internally it becomes a `dhcp` WAN (Ethernet modes, after
the Ericsson dial when the row is `413c:818d`) or a QMI/MBIM-managed
link. The netdev is `wwan-<peripheral>`. networkd
matches that name, and nftables forward and masquerade use it. The
peripheral name is not an interface (T-0065).

Support is an allowlist (FR-HW-007). Many dongles implement several USB
compositions and only one of them is reliable; some need vendor tools or
a sequence that breaks on the next firmware. Those devices are out of
scope. A USB ID that is not in §4.3 fails evaluation. Users do not get a
generic "try AT commands until it connects" path.

The lab Fibocom NL668 enumerates as USB ID `05c6:90b6`, product string
`Android`, and the kernel creates a normal Ethernet device
(`enp…u…` / `enx…`). That is Ethernet mode (`ecm`, `ncm`, or `rndis`):
the module does NAT and runs a DHCP server, and a WAN with `mode = "wwan"`
is a DHCP client on that port. With the SIM and the antennas removed the
lab unit still creates the Ethernet device and does not answer DHCP; with
both fitted, it does. Janus does not send an APN in this composition; the
module already has one. `05c6:90b6` is Qualcomm's generic Android-gadget
ID, so the profile matches it only when the user declares that peripheral.
The MAC and the interface name belong to one USB port on one board and
are not part of the profile. QMI and MBIM are not how this unit attaches.

### 4.3 Support matrix (initial)

| Peripheral | IDs | Class | Status |
|------------|-----|-------|--------|
| Realtek RTL8153 USB 3 GbE | `0bda:8153` | nic | supported via in-tree `r8152` (§4.9) |
| Realtek RTL8156 USB 2.5 GbE | `0bda:8156` | nic | supported via in-tree `r8152` (§4.9) |
| ASIX AX88179 | `0b95:1790` | nic | supported |
| MediaTek MT7612U (e.g. Alfa AWUS036ACM) | `0e8d:7612` | wifi (AP, STA, concurrent) | supported (§4.8, D-0066) |
| MediaTek MT7921AU | `0e8d:7961` | wifi (AP, STA, concurrent) | supported (§4.8, D-0066) |
| Realtek RTL8812AU | `0bda:8812` | wifi | unsupported (out-of-tree driver) |
| Realtek RTL8188CUS | `0bda:8176` | wifi (STA, 2.4 GHz HT20) | supported via in-tree `rtl8xxxu` (§4.4) |
| Realtek RTL8188EUS | `0bda:8179` | wifi (STA, 2.4 GHz HT20) | supported via in-tree `rtl8xxxu` (§4.4). A FAST FW150US without 免驱版 2.0 is this id. |
| Realtek RTL8192EU | `0bda:818b` | wifi (AP or STA, 2.4 GHz HT20) | supported via in-tree `rtl8xxxu` (§4.4) |
| Realtek RTL8188FU | `0bda:f179` | wifi (AP or STA, 2.4 GHz HT20) | supported via in-tree `rtl8xxxu` (§4.4) |
| Realtek RTL8188GU (RTL8710BU, FAST FW150US 免驱版 2.0) | `0bda:b711` (cold plug `0bda:1a2b`) | wifi (AP or STA, 2.4 GHz HT20) | supported via in-tree `rtl8xxxu` after StandardEject (§4.4, D-0074) |
| Raspberry Pi Zero 2 W onboard CYW43430 | board radio, `match.onboard` | wifi (AP, 2.4 GHz HT20, WPA2) | supported via in-tree `brcmfmac` (§4.7) |
| ROCK Pi 4C onboard AP6256 | board radio, `match.onboard` | wifi (AP, 2.4/5 GHz HT20, WPA2) | supported via in-tree `brcmfmac` (§4.10) |
| Raspberry Pi 3 / 3+ onboard CYW43430 / CYW43455 | board radio, `match.onboard` | wifi (AP, 2.4 GHz HT20, WPA2) | supported via in-tree `brcmfmac` (§4.12) |
| Raspberry Pi 4 / CM4 onboard CYW43455 / CYW43456 | board radio, `match.onboard` | wifi (AP, 2.4/5 GHz HT20, WPA2) | supported via in-tree `brcmfmac` (§4.12) |
| Fibocom NL668 (LTE Cat.4) | `05c6:90b6` (product string `Android`) | wwan, Ethernet mode | supported on Le Potato. Same USB ID as other Qualcomm gadgets; the user declares the peripheral. |
| EigenComm / OpenLuat Air600E-EA | `19d1:0001` | wwan (ethernet mode, LTE Cat.1) | supported on Zero 2 W. The micro-USB port is a host (§3.7). Declare `rndis` or `ecm` (§4.14). |
| mcuzone Pi Zero UPS (INA219) | I²C `0x40` | power | supported on Zero 2 W (FR-HW-008) |
| Waveshare Pi Zero UPS (INA219) | I²C `0x43` | power | Address reserved. No discharge measurement, so no readings and shutdown stays unarmed (FR-HW-008). |
| Huawei E3372h (HiLink) | `12d1:14dc` / `12d1:1f01` | wwan (ecm/rndis) | supported |
| Huawei E3372s (stick) | `12d1:1506` | wwan (ncm) + AT | supported via in-tree `huawei_cdc_ncm` |
| Quectel EC25, EC20 R2.0 Mini PCIe (EC20CEFA-MINIPCIE-C), EC20CEHDLG-128-SNNS1 | `2c7c:0125` | wwan (qmi) + AT | supported. One USB ID. `lsusb` names it EC25. EC20CEHDLG has no GPS (§4.14). |
| Quectel EM12 (USB) | `2c7c:0512` | wwan (qmi) + AT | supported |
| Quectel EC20 R1.0 Mini PCIe (EC20CEA-MINIPCIE-C) | `05c6:9215` | wwan (qmi) + AT (`qcserial`) | supported. `lsusb` still prints Acer Gobi 2000 (§4.14). |
| Dell DW5550 / 2XGNJ / Ericsson F5521gw | `413c:818d` | wwan (ncm) + `AT*ENAP` | supported. HSPA+ only. Dial, then DHCP (ADR-0038, §4.14). |
| ZTE MF833 | `19d2:1405` | wwan (rndis) | supported |
| Generic CSR BT 4.0 dongle | `0a12:0001` | bluetooth | supported; confirmed on Le Potato. Allowlisted. Soloist A2DP playback uses this dongle when `janus.audio.playback.output` is `bluetooth` (D-0061, FR-HW-009). |
| Waveshare 1.3" OLED HAT | 40-pin HAT, SH1106, 4-wire SPI | hmi | supported on Raspberry Pi boards (§4.6) |
| SSD1306 128×64 I²C OLED | — | hmi | supported |
| Waveshare 2.13" e-Paper HAT | — | hmi | supported |
| ST7789 240×240 SPI LCD | — | hmi | planned |

Peripherals not in the matrix produce an evaluation warning (FR-HW-005);
users may add `hardware.firmware`/kernel modules via raw NixOS options.

### 4.4 Realtek USB on `rtl8xxxu`

These ids share one in-tree driver, `rtl8xxxu`. Declaring any of
them loads that module. The image does not load `rtl8192cu` and does
not blacklist `rtl8xxxu`. `rtl8192cu` still lists `0bda:8176`, so that
id blacklists `rtl8192cu` and the image does not rebind the stick
(D-0070, T-0040). NixOS answers `RTL8XXXU_UNTESTED=y`, which is what
puts `0bda:8176` in this driver's table. `standard` keeps that cache.
`matched` keeps `RTL8XXXU` and turns `RTL8192CU` off.

The driver has no 40 MHz channels. `hostapd` sets
`ht_capab=[HT20][SHORT-GI-20]`. An access point on `0bda:818b`,
`0bda:f179`, or `0bda:b711` fails evaluation for `band = "5g"`, for
`security` other than `wpa2`, and for a channel outside 1–13.
`channel = "auto"` is 6.
The access point keeps that channel. It does not follow the station.
An out-of-tree Realtek driver is forbidden (FR-HW-006).

| USB id | Chip | Roles | Firmware |
|--------|------|-------|----------|
| `0bda:8176` | RTL8188CUS | `sta` | `rtlwifi/rtl8192cufw_A.bin`, `rtl8192cufw_B.bin`, `rtl8192cufw_TMSC.bin` |
| `0bda:8179` | RTL8188EUS | `sta` | `rtlwifi/rtl8188eufw.bin` |
| `0bda:818b` | RTL8192EU | `ap` or `sta` | `rtlwifi/rtl8192eu_nic.bin` |
| `0bda:f179` | RTL8188FU | `ap` or `sta` | `rtlwifi/rtl8188fufw.bin` |
| `0bda:b711` | RTL8188GU (RTL8710BU) | `ap` or `sta` | `rtlwifi/rtl8710bufw_SMIC.bin`, `rtl8710bufw_UMC.bin` |

Mainline binds `0bda:f179` as RTL8188FU. RTL8192FU is a separate
chip on `rtl8192fu`, with firmware `rtlwifi/rtl8192fufw.bin`. The
tested Realtek ids for that chip are `0bda:f192` and `0bda:318b`.
This profile leaves those two ids out.

RTL8192EU advertises an access point since `8c34b621` (2023-07-10).
The author tested that path only briefly and expected it to work as
well as RTL8188FU, which already set `supports_ap`. Both are 2.4 GHz.
Neither profile lists `concurrent`, so one stick has one role (D-0066).

RTL8188GU is the kernel's RTL8710BU. The measured unit is a FAST
FW150US marked 免驱版 2.0. A cold plug is `0bda:1a2b`, product `DISK`,
one mass-storage interface, and `usb-storage` logs `device ignored`.
`rtl8xxxu` does not list that id. `usb_modeswitch` StandardEject makes
the stick reappear as `0bda:b711`, product `802.11n WLAN Adapter`, and
that id binds `rtl8xxxu`. The configuration names `0bda:b711`. Naming
`0bda:1a2b` fails evaluation: the netdev's USB id is `b711`, so a
rename rule for `1a2b` never matches (D-0074, T-0054). Declaring
`0bda:b711` runs that eject at boot and again when `1a2b` is added.
The unit restarts when the stick is still `1a2b`. It is not ordered
before networkd, so a failed eject does not hold the other links
(T-0055). The driver
picks `rtl8710bufw_SMIC.bin` or `rtl8710bufw_UMC.bin` from the package
revision, so the image ships both. `rtl8710bu_fops` sets `supports_ap`
and does not set `supports_concurrent`. The profile is an access point
or a station, 2.4 GHz. On the measured station the interface came up
HT20. The Le Potato access point on this stick works (*24*). A FAST
FW150US without the mark 免驱版 2.0 is RTL8188EUS (`0bda:8179`). That
stick is a station and does not use this eject.

RTL8188CUS is a station. The same driver sets `supports_ap` for that
family, and the measured access-point rate was about 4 Mbit/s. Janus
does not offer the role. RTL8188EUS does not set the flag. The driver
picks one of the three RTL8188CUS names from the chip revision.

The lab Le Potato uses RTL8188CUS as the station and RTL8188GU as the
access point (*24*). The ids differ, so `match.usbPath` is optional. Two
sticks of one id still need a distinct port or a distinct MAC. The
port is the kernel USB name, such as `1-1.2`, the directory under
`/sys/bus/usb/devices/` that has no colon. The role follows that
socket. `match.mac` follows the stick. One stick of an id still
matches the id alone (D-0071).

Any board may declare these ids. Declaring one copies only the
firmware that id requests. `hostapd` uses `nl80211`.

An access point on one of these sticks is a LAN member. networkd leaves
`wifi-<ap>` unmanaged. `rtl8xxxu` returns `Operation not supported` if
the interface is enslaved before it is in AP mode. networkd then enters
`failed` and refuses to reconfigure that port. The start script runs
`ip link set nomaster` before `hostapd`, so a master left from an earlier
enslavement is cleared. `hostapd` sets `bridge=br-<lan>` and joins the
bridge after `AP-ENABLED`. It also sets `ap_isolate=1`, so station frames
are delivered to the bridge instead of being bridged inside the radio.
With `isolation = true`, the start script marks that bridge port isolated
and does not enable bridge-port hairpin. With isolation off, the script
sets bridge-port hairpin on after the port joins, so two stations on
this access point can reach each other (D-0076). The port has joined
when `bridge -d link show` prints `master br-<lan> `. A zero exit is not
membership. Hairpin and isolated are on that detailed show; a show
without `-d` omits both (T-0064). If the port never joins, or that flag
does not stick, the script exits and systemd restarts the access point
(T-0063). `ip link set
down` and the `brcmfmac` step that sets the interface type to `__ap` stay
on the onboard radio (§4.7). An RTL8192EU access point uses this same
networkd file (T-0056).

### 4.5 Battery shutdown

A `power` peripheral is `class = "power"` and `match.i2cAddress` (*08* §2).
The mcuzone INA219 board is `0x40`. The Waveshare board is `0x43`. The
peripheral measures the cell. Janus shuts
the router down while the cell can still hold the board up, instead of
running it into a brown-out. The default is that early cutoff. Readings
stay visible in `janus status` either way.

| Rule | Default |
|------|---------|
| Armed | Yes, when the peripheral's profile records which current sign means discharge. |
| While charging, or current near zero | Do not shut down. Within 5 mA of zero is near zero. A low cell on mains power must not take the router down. |
| No readings, or a failed sensor | Do not shut down. |
| Warning | Bus voltage ≤ 3.60 V while discharging. Journal, and the HMI if present. |
| Shutdown | ≤ 3.50 V for 60 s while discharging, then `systemctl poweroff`. |
| Fast shutdown | ≤ 3.30 V for 10 s while discharging. |
| Boot | If the cell is already discharging and below 3.55 V, power off before WAN and the proxy start. Software does not reboot to try again. |
| Override | The user may raise a threshold or set `shutdown.enable = false`. Lowering a threshold past these defaults is rejected. |

These voltages are for one Li-ion cell, which is what the mcuzone (`0x40`)
and Waveshare (`0x43`) boards are. On the mcuzone board the cell was
discharging when the capture was taken, and `curr1_input` was negative
(about −33 mA, shunt about −4 mV, bus about 4.108 V). For that profile a
negative current means discharge, and shutdown may arm. The Waveshare
board (`0x43`) has no capture. Its profile exposes nothing and does not
arm. On a Raspberry Pi the image installs
`overlays/janus-ina219.dtbo` (a 0.1 Ω shunt, which matches that capture).
The overlay matches `brcm,bcm2837` and `brcm,bcm2711` and targets the
mainline header bus `&i2c1` on GPIO 2 and 3. Those trees have no
firmware symbol `i2c_arm`.

### 4.6 Waveshare 1.3" OLED HAT

The panel is part of Janus, not a separate input project. The pages it
shows and the actions it runs are Janus operations. A second repository
would only move the same code behind another release pin. Split it out if
some other system needs the same panel.

The HAT is a 128×64 SH1106 panel. The factory link is 4-wire SPI (BCM 11
clock, 10 data, 8 chip select, 24 data/command, 25 reset). I2C is a
resistor option on the board and is not the profile default, so the HAT
does not take the INA219 address. It uses the 40-pin header. The profile
names BCM numbers and applies to Raspberry Pi boards, including the Zero
2 W. Another board needs its own pin map. The image installs
`overlays/janus-spi.dtbo`, which enables the mainline `&spi` controller
on GPIO 7–11 and exposes `/dev/spidev0.0`. The panel clock is 4 MHz.

On the Zero 2 W the boot tree selects `alt0` and `gpioout` as the GPIO
controller's own pinctrl. `alt0` is BCM 4, 5, 7, 8, 9, 10, and 11.
`gpioout` drives BCM 6 as an output. The overlay keeps BCM 4 in `alt0`,
sets BCM 5 and BCM 6 to inputs with pull-ups, and drops BCM 7–11 from
that controller so `&spi` can select `spi0_gpio7` (T-0044). BCM 5 is
joystick left and BCM 6 is joystick up.

The behaviour is *15 — Panel User Interface*. This profile only binds the
controls. Left and right move between pages. Up and down move the focused
row. Press confirms. The three keys default to:

| Key | BCM | Default |
|-----|-----|---------|
| KEY1 | 21 | Refresh subscriptions. |
| KEY2 | 20 | Unbound. |
| KEY3 | 16 | Reboot, only if held for at least 3 seconds. |

Factory reset stays unbound unless the configuration sets it. The inputs
are active-low and the profile enables pull-ups on BCM 6, 19, 5, 26, 13,
21, 20, and 16. A user may replace a key's action. The user may not turn
the joystick into a set of unrelated commands without leaving the profile.

### 4.7 Zero 2 W onboard radio

The radio is soldered to the board. It is not a USB dongle. Declare it
once:

```
janus.hardware.peripherals.<name> = { class = "wifi"; match.onboard = true; };
janus.network.wifi.<ap> = { peripheral = "<name>"; ssid; passphrase…; lan; };
```

`janus.network.lans.<lan>.members` names `<ap>`. `hostapd` joins `br-<lan>`
and waits for that bridge device, the same wait `dnsmasq` uses.
networkd leaves the radio unmanaged, because `brcmfmac` will not enter
AP mode after the interface is already a bridge port. The start script
clears a leftover master with `ip link set nomaster`, then sets the
interface down and to `__ap`. `hostapd` sets `ap_isolate=1`. With
`isolation = true`, the start script marks that bridge port isolated and
leaves bridge-port hairpin off. With isolation off, it sets bridge-port
hairpin on after `bridge -d link show` prints `master br-<lan> `
(D-0076, T-0064). If the port never joins, or that flag does not stick,
the script exits and systemd restarts the access point (T-0063).

The chip is a CYW43430 (firmware names `43430` and `43436`). The NVRAM
file is 2.4 GHz, 20 MHz, `ccode=ALL`. Evaluation fails for `band = "5g"`,
for a channel outside 1–13, and for `security` other than `wpa2`.
`channel = "auto"` is 6. `hostapd` uses `nl80211`, `wmm_enabled=1`, and
`ht_capab=[HT20][SHORT-GI-20]`.

The driver is in-tree `brcmfmac` (D-0010). Firmware is the
redistributable `raspberrypiWirelessFirmware` package (FR-HW-006): the
board-specific files `brcmfmac43430b0-sdio.raspberrypi,model-zero-2-w.*`,
`brcmfmac43436-sdio.raspberrypi,model-zero-2-w.*`, and
`brcmfmac43436s-sdio.raspberrypi,model-zero-2-w.*`. The image enables
`hardware.enableRedistributableFirmware` and adds that package when an
access point uses this radio.

The 43436s chip asks for `brcmfmac43436s-sdio.clm_blob` and
`brcmfmac43436s-sdio.raspberrypi,model-zero-2-w.clm_blob`. The package
ships the regulatory blob as `brcmfmac43436-sdio.clm_blob`, and nixpkgs
already points the 43430b0 CLM name at that file. An access point on
this radio copies that blob to the two 43436s names.

The SDIO host is the Arasan controller (`brcm,bcm2835-sdhci`). The
generic arm64 defconfig does not build `MMC_SDHCI_IPROC`. An image that
declares this access point enables that option as a module and loads
`sdhci_iproc` with `brcmfmac`. The initrd does not list `sdhci_iproc`.
The SD card stays on `sdhost` (`MMC_BCM2835`), which the defconfig
builds in, and `matched` leaves that host built in.

The boot file is the mainline tree `bcm2837-rpi-zero-2-w.dtb`, with the
USB port set to host (§3.7). Its compatible string is
`raspberrypi,model-zero-2-w`, which is how the kernel picks those
firmware files. The downstream name
`bcm2710-rpi-zero-2-w.dtb` is not what this kernel installs.

### 4.8 MediaTek USB firmware

MT7612U (`0e8d:7612`) and MT7921AU (`0e8d:7961`) are USB peripherals.
The board is not part of the match. Declaring the peripheral copies
the redistributable files the driver requests out of the pinned
`linux-firmware` package. The rest of that collection stays out of the
image. The in-tree `mt76` driver advertises an access point and a
station on one radio. The profile lists `concurrent` for that pair
(D-0066). Janus adds the station interface with `iw` and leaves the
driver's own netdev for `hostapd`.

| USB id | Driver requests |
|--------|-----------------|
| `0e8d:7612` | `mt7662.bin`, `mt7662_rom_patch.bin` |
| `0e8d:7961` | `mediatek/WIFI_RAM_CODE_MT7961_1.bin`, `mediatek/WIFI_MT7961_patch_mcu_1_2_hdr.bin` |

### 4.9 RTL8153 and RTL8156 (`r8152`)

`0bda:8153` and `0bda:8156` use the in-tree driver `r8152`. On open it
requests a patch under `rtl_nic/`. A missing file is a warning. The driver
continues with its built-in setup, and the link comes up. The image does
not ship those files (D-0050). Add them from the pinned `linux-firmware`
package if a link problem shows up.

### 4.10 ROCK Pi 4C onboard radio

The radio is soldered to the board. Declare it the same way as §4.7:
`match.onboard = true`, one access point, and a LAN member of that
name. `hostapd` uses the same `nl80211` shape, including
`wmm_enabled=1` and `ht_capab=[HT20][SHORT-GI-20]`. `channel = "auto"`
is 6 on `2g` and 36 on `5g`. Evaluation fails for `security` other than
`wpa2`, and for a channel outside 1–13 or
36, 40, 44, 48, 149, 153, 157, 161, 165. The regulatory country is
`janus.network.wifiCountry`. Unset, it follows `janus.system.region`
(D-0054). The NVRAM has no `ccode`, so this is the country the kernel
applies. A channel that country disallows fails when `hostapd` starts.

The SKU names an AP6256. The kernel maps that chip to
`brcmfmac43456-sdio` and asks first for
`brcmfmac43456-sdio.radxa,rockpi4c.txt`, then
`brcmfmac43456-sdio.txt`. Pinned `linux-firmware` has neither, and it
has no 43456 blob. The image copies the bin, the CLM blob, and the
NVRAM from Armbian firmware commit `9934dbd5541bb49e2063089437a981f752c87b7f`
and installs the NVRAM under both names. The NVRAM text is
`AP6256_NVRAM_V1.1_08252017`. It has no `ccode`. The June 2020
schematic names an AP6255. That chip asks for `brcmfmac43455-sdio`,
which this image does not ship. Bluetooth playback uses `hci_uart` when
`janus.audio.enable` is true and `janus.audio.playback.output` is `bluetooth` (D-0053, D-0061). Until
then `hci_uart` stays blacklisted.

The SDIO host is `dw_mmc-rockchip`, which the arm64 defconfig builds
in. Declaring the access point does not add a kernel patch.
`brcmfmac` is loaded for that access point and is blacklisted
otherwise.

### 4.11 Station uplink

A peripheral whose profile lists `sta` is a WAN with `mode = "wifi"`
(*06* §4, §11, FR-NET-018, D-0063). `wpa_supplicant` associates,
networkd takes DHCP, and the interface joins the `wan` zone. The
dongle keeps its permanent MAC. The interface name is `wifi-<uplink>`.
udev renames the kernel's `wlan*` device. The rule matches the USB id
and, when set, `match.usbPath` or `match.mac` (§4.4).

RTL8188CUS (`0bda:8176`) and RTL8188EUS (`0bda:8179`) are stations.
RTL8192EU (`0bda:818b`), RTL8188FU (`0bda:f179`), and RTL8188GU
(`0bda:b711`) are an access point or a station (§4.4). The RTL8188GU
configuration names `b711`. The image ejects the cold-plug id
`0bda:1a2b` (D-0074). The lab Le Potato uses RTL8188CUS as
`role = "backup"` and RTL8188GU as the LAN access point (*24*). Both radios
are 2.4 GHz HT20. The access point keeps its configured channel.
Unset, that is 6. The expected load is a few clients. With a lease
on the Ethernet WAN, that WAN keeps the default route (D-0036).

`ap` and `sta` on one profile mean either role. One peripheral then
has one role. `concurrent` means the in-tree driver advertises both
at once, and that peripheral may be the access point and the station
together (D-0066). MT7612U and MT7921AU list it (§4.8). The Realtek
profiles do not.

Known networks are WPA2-PSK. The SSID is configuration. The passphrase
is one sops file, the same shape as an access-point passphrase
(FR-SEC-002). Open networks, WPA-Enterprise, a network added on the
router without a rebuild, and captive-portal completion are after 1.0
(*06* §11).

### 4.12 Raspberry Pi 3 and Pi 4 onboard radios

The Pi 3, the Pi 3+, and the Pi 4 have a soldered radio. Declare it
the same way as §4.7: `match.onboard = true`, one access point, and a
LAN member of that name. `hostapd` uses the same `nl80211` shape.
Firmware is `raspberrypiWirelessFirmware`. Bluetooth stays unused.

The `rpi3` profile is also the Pi 2 v1.2 (BCM2837, no radio). The
`rpi4` profile is also a Compute Module 4, and that module's wireless
chip is optional (D-0032). `match.onboard` states that this unit has
the soldered radio. A Pi 2 v1.2 and a Compute Module 4 without the
chip leave it unset. Evaluation cannot see the unit. Setting it on a
unit that has no chip fails when the access point starts, because the
interface never appears (D-0064, Q-0058).

The Pi 3 is a CYW43430, 2.4 GHz only. The Pi 3+ is a CYW43455, 2.4 GHz
and 5 GHz. One profile cannot tell them apart, so the band list is
2.4 GHz, which both chips do. 5 GHz on the Pi 3+ is not this profile.
Channels are 1–13. `security` other than `wpa2` fails evaluation.
`channel = "auto"` is 6.

The boot trees are mainline `bcm2837-rpi-3-b.dtb` and
`bcm2837-rpi-3-b-plus.dtb`. The downstream names
`bcm2710-rpi-3-b.dtb` and `bcm2710-rpi-3-b-plus.dtb` are not what this
kernel installs. The compatible strings are `raspberrypi,3-model-b`
and `raspberrypi,3-model-b-plus`. The driver asks for
`brcmfmac43430-sdio.raspberrypi,3-model-b.*` and
`brcmfmac43455-sdio.raspberrypi,3-model-b-plus.*`.

The radio's SDIO host is the Arasan controller (`brcm,bcm2835-sdhci`),
the same host as §4.7. The SD card stays on `sdhost`. The NixOS arm64
config answers `MMC_SDHCI_IPROC=m`. Left there, udev loads
`sdhci_iproc` and `brcmfmac` asks for firmware on a Pi 2 v1.2, which
has no chip. The profile pins `n` until an access point sets
`match.onboard`. That access point then enables the symbol as a module
and loads `sdhci_iproc` with `brcmfmac`. The initrd does not list
`sdhci_iproc`.

The Pi 4 is a CYW43455. A Compute Module 4 that has wireless is a
CYW43455 or a CYW43456. Both do 2.4 GHz and 5 GHz, HT20, WPA2.
Channels are 1–13 and 36, 40, 44, 48, 149, 153, 157, 161, 165.
`channel = "auto"` is 6 on `2g` and 36 on `5g`. The boot trees are
`bcm2711-rpi-4-b.dtb` (`raspberrypi,4-model-b`) and
`bcm2711-rpi-cm4-io.dtb` (`raspberrypi,4-compute-module`). The driver
asks for `brcmfmac43455-sdio.raspberrypi,4-model-b.*`,
`brcmfmac43455-sdio.raspberrypi,4-compute-module.*`, and
`brcmfmac43456-sdio.raspberrypi,4-compute-module.*`.

On the Pi 4 the SD card is `emmc2` (`brcm,bcm2711-emmc2`). That
controller and the radio's Arasan host are both `sdhci-iproc`. The
NixOS arm64 config answers `MMC_SDHCI_IPROC=m` even though
`ARCH_BCM_IPROC=y`. A module would leave the card dependent on the
initrd, and the initrd does not list `sdhci_iproc`, so every Pi 4
image pins `MMC_SDHCI_IPROC=y`. The device tree still enables the
radio node, including on a Compute Module 4 with no chip. `brcmfmac`
stays blacklisted until `match.onboard = true`.

### 4.13 Planned later, not in 1.0

These rows are after 1.0 (D-0056). Speech is specified in D-0062 and is not in the image. The accelerator rows have no allowlist id, so declaring that hardware fails evaluation.

| Item | Bus | Status |
|------|-----|--------|
| Bluetooth audio output | onboard HCI or CSR `0a12:0001` | `janus.audio.enable` and `playback.output = bluetooth` start BlueZ as an A2DP source with AVRCP, without Soloist (UC-23, FR-HW-009, D-0059, D-0061). Board audio, a USB interface, and an HDMI sink still need `playback.node`. `hdmi` does not need `janus.video.enable` (Q-0084). `compact` drops kernel sound; A2DP does not use it. `matched` includes an embedded, USB, or HDMI driver only when `janus.audio.enable` selects that device (D-0057, D-0061). |
| CPU speech | host CPU | After 1.0. `janus.edge.speech` switches exist and default off, so a 1.0 image does not start them. Recognition is `whisper.cpp` `base`. Synthesis is Piper. They share `janus.edge.api` (UC-25, FR-SVC-004, D-0062). Recognition fails evaluation on the Zero 2 W, the Pi 2, the Pi 3, Le Potato, the VisionFive 2, the Bestv R3300-L, and the Jiesai S65. Synthesis fails on the Zero 2 W and the VisionFive 2. The Pi 2, the Pi 3, Le Potato, the Bestv R3300-L, and the Jiesai S65 may enable synthesis only. The Toybrick TB-RK3399ProD may enable either. The lab unit leaves 4 GiB usable, and the profile does not name that SKU. The accelerator does not run them. |
| NXP Ara240 DNPU | PCIe or USB | After 1.0. No USB or PCI ID is recorded. No peripheral class. Other devices call `janus.edge.api` for an LLM of 0.5B to 3B parameters (UC-24, FR-HW-010, FR-SVC-002, D-0060, D-0062). Vision models are out. Speech stays on the CPU. `compact` drops compute accelerators (D-0057). |
| Hailo-10H | PCIe, M.2 | After 1.0. No PCI ID is recorded. No peripheral class. Hailo-8 and Hailo-8L are not this row. Other devices call HailoRT GenAI on `janus.edge.api` for an LLM of 0.5B to 3B parameters (UC-24, FR-HW-011, FR-SVC-003, D-0060, D-0062). Vision models are out. Speech stays on the CPU. `compact` drops compute accelerators (D-0057). |

### 4.14 Mini-PCIe cellular modules

These cards use the USB pins on the Mini-PCIe connector. They do not
speak PCI Express. A slot that wires only the PCIe lanes will not see
them. The SIM uses the UIM pins on that edge. None of them needs a
host firmware file. `linux-firmware` has nothing to install for these
modules. Quectel's out-of-tree `qmi_wwan_q` and GobiNet drivers are
not used. ModemManager is not used (ADR-0015).

The readings below are from a NixOS machine on 2026-12-08, with no SIM
and no antennas. Each card created a WWAN netdev and that netdev was
down. That is enumeration. It is not a carrier, and it is not a missing
driver (T-0121). The names `wwp0s20f0u2i4` and `wwp0s20f0u2i6` are that
host's predictable names for one USB port. They are not part of the
profile. Janus names the netdev `wwan-<peripheral>`.

#### Dell DW5550 / 2XGNJ / Ericsson F5521gw

One card, three labels. The module is the Ericsson F5521gw. Dell sells
it as the DW5550. The part number is 2XGNJ. The measured unit
enumerated as `413c:818d`, product Dell DW5550. The host netdev was
`wwp0s20f0u2i6`.

HSPA+ only. There is no LTE. Published rates are 21 Mbit/s down and
5.76 Mbit/s up. A network that has retired UMTS will not carry traffic.
The card has a GPS receiver. GPS is not the data path, and Janus does
not open it.

The data plane is CDC NCM (`cdc_ncm`). The command ports are CDC ACM
(`cdc_acm`, `ttyACM*`). `matched` keeps `USB_ACM` for this row. Other
`ncm` rows do not dial. This row does not already hold an APN. Janus
sends AT commands on a CDC ACM port of this device, then DHCP
(ADR-0038). When `wwan.pin` is set and the SIM asks for it, `AT+CPIN`
comes first. The data dial is:

1. `AT+CGDCONT=1,"IP","<apn>"`
2. `AT*ENAP=1,1`

The connect process holds that port open. Closing it drops DTR and the
PDP context (T-0121). The script probes every `ttyACM` of this USB
device. `wwan.atPort` names one port instead. The port is opened, and
then `stty` sets 115200 8N1 with echo off on that open fd. `HUPCL`
stays set. The kernel drops DTR on the last close only while that flag
is set, and `stty` while the hold fd is open is not that close
(T-0125). `stty -F` before the open does not survive it: `cdc_acm`
returns to 9600 on the next first open (T-0122). `apn` is letters, digits,
`.`, `_`, and `-`. A quote fails evaluation. With no SIM the netdev
still appears, `AT*ENAP` fails, and the connect unit fails. DHCP has
nothing to take. Inserting a SIM later needs that unit started again.

`wwan.pin`, when set, is 4 to 8 digits. The script sends `AT+CPIN?`.
It sends `AT+CPIN` only while the answer is `SIM PIN`. The status file
records the command name and not the digits. A QMI row reads
`qmicli --uim-get-card-status` and sends `--uim-verify-pin=PIN1,<pin>`
only while the line `PIN1 state` is `enabled-not-verified` (libqmi
1.38). `PIN2 state` is `enabled-not-verified` on a normal SIM even
when PIN1 is `disabled` or `enabled-verified`. That line is not a
reason to send PIN1 (T-0124). The card-status text includes the ICCID
and is not copied into the status file.
No allowlist row is `mbim`. A PIN on an `mbim` mode is rejected. The
connect script exits `pin=unsupported` if one is reached.
`wwan.auth` fails evaluation. One string does not name a username, a
password, and a protocol (Q-0093).

Other brandings of the same module were not this card and are not
rows: Ericsson `0bdb:190d` and `0bdb:1911`, HP `03f0:3a1d`, Toshiba
`0930:1313` and `0930:1314`.

#### Quectel EC20-CE and EC25

`2c7c:0125` is one QMI composition. Mainline names it Quectel EC25 and
EC20 R2.0 Mini PCIe. The measured cards are:

| Order code | GPS | USB ID | What `lsusb` printed |
|------------|-----|--------|----------------------|
| EC20CEFA-MINIPCIE-C | yes | `2c7c:0125` | Quectel EC25 LTE |
| EC20CEHDLG-128-SNNS1 | no | `2c7c:0125` | Quectel EC25 LTE |

Both created `wwp0s20f0u2i4` on that host, down, with no SIM and no
antennas. The allowlist matches the USB ID. It does not match the
product string, and it does not match the GPS pad (T-0120). The EM12
is the other ID, `2c7c:0512`.

The data plane is `qmi_wwan`. AT ports on this ID bind `option`
(`ttyUSB*`). Janus sends the APN with `qmicli --wds-start-network`,
turns raw IP on, and then takes DHCP. Where the card has GPS, that
receiver is an NMEA port. Janus does not open it.

The published EC20-CE bands are LTE FDD B1, B3, and B8, LTE TDD B38,
B39, B40, and B41, WCDMA B1 and B8, and GSM 900 and 1800 MHz. B7 and
B20 are absent. EC20CEHDLG-128-SNNS1 is that radio family without a
GNSS receiver. A unit switched to ECM with `AT+QCFG="usbnet"`
enumerates as a different device and is not this row.

EC20CEA-MINIPCIE-C is EC20-CE hardware R1.0 in the same Mini PCIe-C
form, not the R2.0 ID. The measured unit enumerated as `05c6:9215`.
`lsusb` still prints Acer Gobi 2000 and Quectel EC20 LTE. The host
netdev was `wwp0s20f0u2i4`, down, with no SIM and no antennas.

The data plane is the same QMI path as `2c7c:0125`. `qmi_wwan` binds
interface 4. The serial ports bind `qcserial`, not `option`.
`matched` keeps `USB_SERIAL_QUALCOMM` and the image loads `qcserial`.
The QMI channel does not need that serial driver. AT status does. The
card includes GPS. Janus does not open the NMEA port. The bands are
the EC20-CE set above. `05c6:90b6` is the Fibocom Ethernet-mode row, a
different product.

#### OpenLuat Air600E-EA

Air600E-EA is the EigenComm row `19d1:0001`. The default AT
composition is RNDIS, so the declaration is `wwan.mode = "rndis"`.
`AT+SETUSB=2` is `ecm`. `auto` fails evaluation because the row lists
more than one mode. Ethernet modes ignore `apn`. The command ports are
CDC ACM. `matched` keeps `USB_ACM` for this row. This unit was not
attached for the 2026-12-08 reading.

#### Quectel EC600NCNAC-N05-UNNSA

Not an allowlist row. No USB ID was read from that order code.
Published candidates under the EC600N name are `2c7c:6001` and
`2c7c:6002`. Those numbers are not this label until a unit is read.
Declaring either ID fails evaluation. The standard AT firmware on that
series holds the APN and serves DHCP on ECM or RNDIS. That is not
enough to add a row.

## 5. Performance notes (guidance for NFR-004/005)

| Board | NAT (1500 B) | VLESS+Vision through tunnel | Note |
|-------|--------------|-----------------------------|------|
| NanoPi R4S | line rate 1 GbE | 300–500 Mbit/s | RK3399 crypto extensions help TLS |
| ROCK Pi 4C | untested; one native GbE | untested | Same RK3399 as the R4S. One RTL8211E, no PCIe NIC |
| RPi 4 (Tier 2) | ~900 Mbit/s | 200–350 Mbit/s | Guidance only. USB NIC for a second port costs CPU |
| RPi 3 | ~95 Mbit/s | 40–60 Mbit/s | USB 2 bus shared |
| RPi Zero 2 W | ~90 Mbit/s via USB NIC | 30–50 Mbit/s | 512 MiB RAM; Wi-Fi AP and a tunnel together are the tight case |
| VisionFive 2 | ~900 Mbit/s | untested | |
| Le Potato | ~95 Mbit/s | 40–60 Mbit/s | |
| Yanyu STX-R19F | untested; four native GbE ports | untested | J1900 has no AES-NI; expect ChaCha to beat AES |

Figures are targets to validate on the bench, not guarantees.

## 6. Adding a board (checklist for UC-14)

1. Create `modules/boards/<name>.nix` with the fields listed in §3.
2. Add the board to `janus.hardware.board` enum and to this matrix.
3. Add `checks.build-<name>`; for Tier 1/2 add a lab boot test entry.
4. Document quirks and default port naming in this file.
