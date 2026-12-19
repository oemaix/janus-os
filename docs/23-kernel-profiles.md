# 23 — Kernel profiles

| Field | Value |
|-------|-------|
| Status | Draft |
| Version | 0.1.0 |
| Last updated | 2026-12-19 |

This document explains how `janus.system.kernelProfile` is built.
The principles of the `matched` cut are §2.
The option contract is *08* §1. The binding choices are D-0051 and
D-0052. Whether `compact` stays is D-0073 and is not decided. A failure
that shows up only in a later build or boot is *22*.
This file does not add a choice. When it and a decision disagree, the
decision wins.

## 1. The three values

`standard` is the NixOS kernel. Janus adds no kernel patch, so aarch64
and x86_64 keep the binary cache. `janus.hardware.heartbeat.enable`
is outside that rule. True adds the patch `janus-heartbeat-led`, and
that image rebuilds the kernel (D-0075).

`compact` is one config for every board. It drops a subsystem only when
no household router board, current or later, has a use for it. The
patch is `janus-kernel-compact`.

`matched` starts from that cut, then keeps a driver only when this
board or a declared peripheral uses it. It is one config per board.
The patch is `janus-kernel-matched`. The SoC-platform cut belongs here.
`compact` stays one kernel.

Both cuts are `boot.kernelPatches` on the NixOS kernel. They do not
switch the tree to a downstream defconfig.

## 2. Principles of the matched cut

`matched` is a deny list with explicit keepers, on top of `compact`.
The principles below restate D-0051 and D-0052. A change that breaks
one of them is a change of those decisions, not a local cleanup.

1. **Stay on the NixOS kernel.** The cut is a patch on the NixOS
   config. It does not switch the tree to a downstream defconfig.
   `standard` adds no patch, so aarch64 and x86_64 keep the binary
   cache. `janus.hardware.heartbeat.enable` adds `janus-heartbeat-led`
   and rebuilds that kernel (D-0075).

2. **Share the subsystem cut. Match the board.** `compact` is one
   kernel for every board. `matched` includes that cut, then applies
   a second cut for this board and its declared peripherals. The SoC
   platforms and the per-driver restore belong only to `matched`.
   Putting them on `compact` would build a different kernel per board.

3. **Drop foreign SoC platforms first.** Each board keeps one vendor
   platform. The Raspberry Pi boards keep `ARCH_BCM` and
   `ARCH_BCM2835`. The NanoPi R4S and the ROCK Pi 4C keep
   `ARCH_ROCKCHIP`. Le Potato, the Bestv R3300-L, the Jiesai S65, and the Khadas VIM1 keep `ARCH_MESON`. The VisionFive 2
   keeps `SOC_STARFIVE`. The Yanyu, the Intel NUC D54250WYK, and `x86_64-test` receive no ARM
   or RISC-V platform symbol. A hidden symbol that follows a prompt
   is not named. One kept vendor still builds that vendor's other
   SoCs: an RK3399 board still builds the RK3562 clock. Clocks inside
   a vendor are not listed. A menu the kept platform does not select
   is forced on when the board needs it. Le Potato, the Bestv R3300-L, the Jiesai S65, and the Khadas VIM1 force `PINCTRL`
   and `RESET_CONTROLLER`.

4. **Drop subsystems no router board uses.** This is the `compact`
   cut, and `matched` includes it. The subsystems are sound, desktop
   and 3D GPUs, compute accelerators, cameras and TV, HDMI-CEC and
   infrared remotes, industrial I/O and Comedi, InfiniBand, and SAN
   (Fibre Channel, FCoE, iSCSI, SAS RAID, the SCSI target, and
   NVMe-oF). Display is two steps. `compact` still keeps simpledrm,
   the virtio and bochs display, and SoC scanout that does not depend
   on ALSA. Pi HDMI depends on ALSA, so it is not in that set. The
   consoles are serial. `matched` then turns `DRM` off except on
   `x86_64-test`, which keeps it for the virtio and bochs display, and
   except a connector `janus.video` selects (D-0085), and except HDMI
   playback, which builds that controller while the picture switch is
   off (Q-0084).
   An HMI panel is not restored as a DRM panel. It is the SPI or I²C
   bus the panel uses.

5. **Start from off, and restore a driver from a declaration.** The
   catalogs list drivers the architecture defconfig turns on. They
   are optional `n` unless a keeper names them. A keeper is this
   board's own Ethernet or storage, or a peripheral the configuration
   declares: a USB id, a WWAN mode, an onboard radio with
   `match.onboard`, a Bluetooth dongle, an HMI bus, an INA219,
   `janus.video.output` while `enable` is true, or
   `janus.audio.playback.output = hdmi`.
   An undeclared device stays out. Onboard Bluetooth UART comes back
   only when playback is `bluetooth`.

6. **Restore the device, not the subsystem.** A feature turns on the
   driver it uses. `janus.audio.enable` with an embedded, USB, or HDMI
   device turns `SOUND` back on and then only that device's driver.
   `hdmi` also builds the HDMI controller while `janus.video.enable` is
   false (Q-0084).    `janus.video` does not turn playback on. Meson and Rockchip picture
   leave `SOUND` off unless playback is `hdmi` or the player is on
   (T-0116). Yanyu VGA leaves `SOUND` off. The NUC `hdmi` and `dp`
   picture keeps `DRM_I915` and leaves `SOUND` off. The player on
   either NUC connector turns the HDA HDMI codec on.
   The Pi HDMI driver depends on the kernel sound tree, so that
   connector turns `SOUND` on and still starts no player when playback
   is not `hdmi`. Bluetooth playback does not turn sound on. One USB Wi-Fi stick
   does not enable every WLAN vendor. `x86_64-test` restores virtio
   net, virtio block, and the virtio and bochs display, and no other
   board does.

7. **Build in a driver the initrd cannot load.** An MMC host that
   `boot.initrd.availableKernelModules` does not list stays `y`.
   Forcing it to `m` leaves the root disk with no driver until the
   module would have to be loaded from that disk.

8. **Name a driver the platform cut does not hide.** Turning a SoC
   platform off does not hide a driver that depends only on
   `ARM64`, on `DRM`, or on `ARM_SCMI_PROTOCOL`. `autoModules` would
   build that driver as `m`. Those survivors are named `n`. Nixpkgs
   restates some answers in a string after the structured set. The
   last line wins, so a board that does not use that answer repeats
   it as optional `n`.

9. **Do not fight Kconfig.** A `select` holds its target. Turn the
   selector off, or keep the target. Optional `n` is the answer when
   the question may disappear. Required `n` is reserved for a parent
   that must fail the build if a `select` turns it back on. An answer
   of `n` is legal only when the prompt offers `n`.

## 3. Files

| File | Role |
|------|------|
| `modules/janus/system/kernel-profile.nix` | The option, the `compact` lists, and the patch |
| `modules/janus/system/kernel-matched.nix` | The per-board keepers. A pure function of the board, the peripherals, and the audio flags. No `pkgs` |
| `modules/janus/system/kernel-compact-arm64-defconfig.patch` | Drops the HiSilicon SAS and MPT SAS lines from the arm64 defconfig seed |
| `tests/eval.nix` | `eval-kernel-profile` and `eval-kernel-profile-matched` read the Nix attribute set |
| `tests/kernel-config.nix` | `eval-kernel-config` runs `generate-config.pl` and reads the `.config` |

`kernel-matched.nix` returns `{ symbols, extraConfig }`. The profile
module merges `symbols` on top of the compact set and appends
`extraConfig` only for `matched`.

## 4. How an answer reaches `.config`

NixOS renders `structuredExtraConfig` to lines such as `FOO y` or
`FOO? n`. `generate-config.pl` then answers `make config`. The last
line for a symbol wins. A `?` is optional: a symbol that was not asked
is a warning. Without `?`, the same case is `error: unused option`
and the build stops (T-0001, T-0003).

The pieces are appended in this order:

1. Nixpkgs `common-config.nix`, as structured settings.
2. The Janus patch `structuredExtraConfig`. `mkForce` replaces a
   common-config value.
3. `stdenv.hostPlatform.linux-kernel.extraConfig`, a string. On
   aarch64 this restates the Pi firmware, ThunderX ECAM, and Tegra
   PCIe answers.
4. The patch `extraConfig` string. This is the last word (T-0041).

The profile uses four answers:

| Helper | Line | Use |
|--------|------|-----|
| `deny` | `FOO n` | A parent that must stay off. A later `select` that turns it back on fails the config |
| `forceOff` / `off` | `FOO? n` | A child that may disappear once its parent is `n` |
| `asMod` | `FOO m` | A driver this board loads |
| `asYes` | `FOO y` | A bool, or a driver the initrd does not list as a module |
| `clear` | unset | A freeform integer whose question disappears with its parent |

`autoModules` and `preferBuiltin` are on for the NixOS ARM and RISC-V
platforms. A tristate whose prompt default is `n`, shown as
`[N/m/y/?]`, is answered `m` unless Janus names it. A prompt that
shows a capital `Y` stays built in. Two passes run. Answering `n`
when the alternatives have no `n` repeats the question and stops the
script. `select` holds the target at `y` or `m`; turn the selector
off, or keep the target (T-0002).

## 5. `compact`

The cut applies for both `compact` and `matched`.

Required `n` on the parents: `SOUND`, `IIO`, `COMEDI`, `INFINIBAND`,
`MEDIA_SUPPORT`, `SCSI_SAS_ATTRS`, `SCSI_SAS_LIBSAS`. Optional `n` on
the children: desktop and 3D GPUs, compute accelerators, the sound
options common-config turns on, cameras and TV, HDMI-CEC and infrared
remotes, and SAN (Fibre Channel, FCoE, iSCSI, SAS RAID, the SCSI
target, NVMe-oF). `SND_AC97_POWER_SAVE_DEFAULT` and
`SND_HDA_POWER_SAVE_DEFAULT` are cleared because `n` is not an answer
for those integers.

The arm64 defconfig patch exists because HiSilicon SAS and MPT SAS
`select` the SAS transport before its question. Two passes then leave
the transport `y` after the HBAs are turned off (T-0001).

What stays is the same on every board: NIC drivers, Wi-Fi, USB, WWAN,
Bluetooth, MMC, the NVMe host, AHCI, f2fs, vfat, virtio, simpledrm,
and SoC scanout that does not depend on ALSA. Raspberry Pi HDMI
(`DRM_VC4`) depends on `SND`, so it is not in the GPU list. The board
consoles are serial. Rockchip and Meson scanout stay in `compact`.
`matched` turns them off later, unless `janus.video` selects that
connector (D-0085, T-0107).

## 6. `matched`

The function builds catalogs of drivers the architecture defconfig
turns on. A keeper is removed from the catalog and then forced to `m`
or `y`. Everything else in the catalog is optional `n`. A symbol this
architecture does not ask is a warning, so one catalog can cover
aarch64, armv6, armv7, riscv64, and x86_64. The Pi 1 reuses the
armv7 platform list. A name that catalog does not ask is optional
`n` (T-0194).

The board implies the architecture. ARM and RISC-V platform symbols
are not emitted for the Yanyu, the Intel NUC D54250WYK, or
`x86_64-test`.

### 6.1 SoC platforms

One vendor platform stays. That vendor's other SoCs stay with it.
An RK3399 board still builds the RK3562 clock. The profile does not
name `CLK_RK*`.

| Boards | Kept |
|--------|------|
| Raspberry Pi 1 Model B, Zero 2 W, Pi 2, Pi 3, Pi 4 | `ARCH_BCM`, `ARCH_BCM2835` |
| NanoPi R4S, ROCK Pi 4C | `ARCH_ROCKCHIP` |
| Le Potato, Bestv R3300-L, Jiesai S65, Khadas VIM1 | `ARCH_MESON` |
| VisionFive 2 | `SOC_STARFIVE` |
| Yanyu, Intel NUC D54250WYK, `x86_64-test` | no ARM or RISC-V platform symbol |

Hidden symbols are not named. `ARCH_STARFIVE` follows
`SOC_STARFIVE`. On arm64, `ARCH_MICROCHIP` has no prompt. On armv7,
`ARCH_BCM_IPROC` and `ARCH_BCM_MOBILE` have no prompt. Sibling
platforms under a kept menu are named and set `n`. Under `ARCH_BCM`
that is every Broadcom SoC other than `ARCH_BCM2835`.

`ARCH_MESON` selects neither `PINCTRL` nor
`ARCH_HAS_RESET_CONTROLLER`. Le Potato, the Bestv R3300-L, the
Jiesai S65, and the Khadas VIM1 force both `y`, or the GXL pinctrl and reset drivers are
not asked (T-0041).

### 6.2 The Nixpkgs platform string

On aarch64 the platform string sets the Pi firmware, the mini UART,
`PCI_HOST_THUNDER_ECAM`, `PCI_TEGRA`, and `USB_XHCI_TEGRA` after the
structured set. `matched` repeats the ones this board does not use as
`SYMBOL? n` in the patch `extraConfig`. The Pi boards keep the
firmware and the mini UART: that console is `ttyS0`.
`PCI_HOST_THUNDER_PEM` is `y` in the arm64 defconfig and is not in
the platform string, so structured optional `n` is enough.

### 6.3 What a platform `n` does not hide

`autoModules` still builds a tristate that depends only on `ARM64`,
on `DRM`, or on `ARM_SCMI_PROTOCOL` (T-0042).

`matched` sets `SPMI` `n` and the i.MX SCMI extensions `n` on ARM and
RISC-V. `DRM` is `n` except on `x86_64-test`, which keeps it for the
virtio and bochs display, and except when `janus.video` selects a
connector. That selection sets `DRM` `y` and leaves
`DRM_FBDEV_EMULATION` `y` (T-0107). When `DRM` is `n`, the common-config
DRM children that then stop being asked (`DRM_FBDEV_EMULATION`,
`DRM_LOAD_EDID_FIRMWARE`, `DRM_DISPLAY_DP_AUX_CHARDEV`, `DRM_PANIC`
and its screen, `DRM_NOVA`) are optional `n`. `DRM_FBDEV_EMULATION`
is not in that list while a connector is selected. The same pass covers `FSL_MC_UAPI_SUPPORT` once
`ARCH_LAYERSCAPE` is `n`, and `SUN8I_DE2_CCU` once `ARCH_SUNXI` is
`n`.

HMI panels are not `DRM_PANEL_*`. `sh1106`, `st7789`, and the e-paper
HAT keep `SPI_BCM2835` and `SPI_SPIDEV`. `ssd1306` and the INA219 keep
`I2C_BCM2835`.

### 6.4 Board and peripheral keepers

A keeper is added only from the board or from a declared peripheral.
The catalogs in `kernel-matched.nix` are the full deny list. The
keepers are:

| Input | What stays |
|-------|------------|
| Onboard Ethernet | `E1000E` on the Yanyu and the Intel NUC D54250WYK, `R8169` on the NanoPi R4S, `BCMGENET` on the Pi 4, `DWMAC_ROCKCHIP` on the RK3399 boards, `DWMAC_MESON` on Le Potato, the Bestv R3300-L, the Jiesai S65, and the Khadas VIM1, `DWMAC_STARFIVE` on the VisionFive 2, and that MAC's PHY |
| Storage | MMC on the boards that boot from it. NVMe on the ROCK Pi 4C and the VisionFive 2. AHCI and USB storage on the Yanyu and the Intel NUC D54250WYK |
| USB NIC, USB Wi-Fi, WWAN mode | The driver for that id or mode. Huawei `12d1:1506` in `ncm` also keeps `huawei_cdc_ncm`. `413c:818d` and `19d1:0001` keep `USB_ACM`. `05c6:9215` keeps `USB_SERIAL_QUALCOMM` |
| Onboard radio | `BRCMFMAC` when `match.onboard` is set. `0bda:8176` keeps `rtl8xxxu` and leaves `rtl8192cu` off |
| Bluetooth dongle | `BT_HCIBTUSB` when a `bluetooth` peripheral is declared |
| Onboard Bluetooth | `BT_HCIUART` when `janus.audio.enable` is true and playback is `bluetooth`, on the Zero 2 W, the Pi 3, the Pi 4, and the ROCK Pi 4C |
| `x86_64-test` | virtio net, virtio block, virtio SCSI, and the virtio and bochs display |
| `janus.video.output` | That connector's scanout driver, only while `enable` is true and `output` is set. Meson HDMI keeps `DRM_MESON` and `DRM_MESON_DW_HDMI` and leaves `DRM_DW_HDMI_I2S_AUDIO` off unless playback is `hdmi` or the player is on (T-0116). Rockchip HDMI keeps `DRM_ROCKCHIP`, `ROCKCHIP_VOP`, `ROCKCHIP_DW_HDMI`, and `ROCKCHIP_IOMMU`, and leaves the I2S codec off unless playback is `hdmi` or the player is on (T-0116). The Pi keeps `DRM_VC4`, which depends on `SND`. The Yanyu VGA keeps `DRM_I915` and leaves `SOUND` off. The NUC `hdmi` and `dp` picture keeps `DRM_I915` and leaves `SOUND` off. `DRM_FBDEV_EMULATION` stays `y`. CEC stays off. The picture starts no player (D-0085, T-0107) |
| `janus.audio.playback.output = hdmi` | The HDMI controller and its codec, even when `janus.video.enable` is false. Meson and Rockchip keep `DRM_DW_HDMI_I2S_AUDIO`. The Pi keeps `DRM_VC4` and the codec it selects. The NUC keeps `DRM_I915` and `SND_HDA_CODEC_HDMI`. The analog card stays off. `DRM_FBDEV_EMULATION` stays `y` so the link has a mode (Q-0084, T-0108) |

An MMC host the initrd does not list stays built in: `MMC_MESON_GX`
on Le Potato, the Bestv R3300-L, the Jiesai S65, and the Khadas VIM1, `MMC_BCM2835` on the Zero 2 W and the Pi 3, and
`MMC_SDHCI_IPROC` on the Pi 4. The Arasan host on the Zero 2 W and
the Pi 3 is the radio SDIO and is `m` only when that radio is
declared. The Pi 2 lists both hosts in the initrd, so both are
modules (T-0005, T-0007). The Pi 1 keeps `MMC_BCM2835`, `USB_DWC2`,
and `USB_NET_SMSC95XX` built in. The initrd lists `mmc_block` only.
`MMC_SDHCI_IPROC` is `n`: that symbol is the Arasan host, and the
card is `sdhost`. The closure accepts a built-in name, so listing
`bcm2835`, `dwc2`, or `smsc95xx` does not fail the image. `matched`
must not turn those three into modules (T-0194). The Pi 1 also turns
`MISC_FILESYSTEMS` on and sets `EROFS_FS` to `m`. `bcm2835_defconfig`
leaves that menu off, and the symbol is then absent. The initrd needs
`erofs.ko` for the `/etc` metadata image (T-0201). The same initrd does
not list `tpm-crb` or `tpm-tis`. `TCG_CRB` depends on ACPI, which this
kernel does not have. Leave `boot.initrd.systemd.tpm2.enable` false.
Do not answer `TCG_CRB` (T-0202).

The Pi 4 USB 3 controller sits behind
`PCIE_BRCMSTB`. That symbol defaults to `ARCH_BRCMSTB`, which this
profile turns off. The initrd lists `pcie_brcmstb`, so the driver is
`m` on the Pi 4 and `n` on the other boards (T-0043).

### 6.5 Sound

`compact` leaves `SOUND` `n`. `matched` applies the sound catalog
when `janus.audio.enable` selects an embedded, USB, or HDMI device.
The catalog is then optional `n` except that device's driver.
`hdmi` keeps the HDMI codec and builds the controller (Q-0084).
`janus.video` does not apply the catalog, except the Pi HDMI connector:
`DRM_VC4` depends on `SND` and selects the HDMI codec, so that
connector applies the catalog for the codec and still starts no player.
Bluetooth playback does not turn `SOUND` on. `DRM_VC4` stays `n`
even when the Pi sound driver is on, unless `janus.video` selects the
Pi HDMI connector (T-0107). `SND_SOC_ROCKCHIP` is not a
symbol on 6.18 and is not set (T-0018). Meson and Rockchip picture
leave `DRM_DW_HDMI_I2S_AUDIO` and the analog card off unless playback
is `hdmi` or `janus.setTop.player.enable` is true (T-0116).

## 7. Checks

The attribute-set checks read `structuredExtraConfig` and the patch
`extraConfig`. They do not run `generate-config.pl`. A keeper that
is only `y` in the defconfig seed is invisible there, so the platform
keepers are also forced `y` in the set.

`eval-kernel-config` builds the `.config`, including Le Potato with
the player on (T-0118). `off` accepts `n` or an absent line, because
a child is not asked once its parent is `n`.
The `compact` checks still expect `DRM_ROCKCHIP` and `DRM_MESON` on.
A new file is invisible to the flake until `git add` (T-0008).

## 8. Picture

`janus.video` is in the module tree (D-0085, FR-HW-012). `compact`
fails while `enable` is true. `matched` keeps the scanout driver for
`janus.video.output`, and EDID where that connector has it, only when
`enable` is true and `output` is set. While `janus.audio.enable` is
false, the picture option plays with no sound. The player plays the
clip's tone on the HDMI playback PCM for that connector. `hdmi` and
`hdmi0` use the first, and `hdmi1` uses the second (T-0116, T-0117).
The infrared receiver a set-top board declares is still not a `matched`
symbol (D-0082, FR-STB-005). The player itself is in the image. With video off, `matched`
keeps `DRM` off except on `x86_64-test` and except
`janus.audio.playback.output = hdmi`, which builds the HDMI controller
(Q-0084, T-0108). A set `mode` is a `video=`
kernel parameter for that connector. A set `mode` while `output` is
unset fails evaluation. Unset follows EDID through
`DRM_FBDEV_EMULATION` (T-0107).
