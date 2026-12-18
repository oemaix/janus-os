# One image for the Bestv R3300-L and the Jiesai S65

| Field | Value |
|-------|-------|
| Status | Recipe is in the profile. Boot is not tested |
| Date | 2026-12-14 |
| Boards | `bestv-r3300-l`, `jiesai-s65` |
| Measured hardware | `misc/tv-boxes/gxl-tv-board-spec.md` |
| Profile in the tree | `modules/boards/amlogic-tv.nix` |

This file decides how many Janus images and profile ids these two units
take. The profile now installs the boot recipe in D-0088: one p212 FIP
at sector 1, `meson-gxl-s905x-p212.dtb`, the D-0055 disk layout, and a
7456 MiB slot check. It still chooses no RAM size and no CMA size. It
is not part of the definition suite. It adds no requirement. *24* records that flash as
"won't work" until a Janus userspace has booted. The published `p212`
BL2 does not train DDR on these units. Writing the image this tree
builds to the soldered eMMC bricks the unit (D-0089, T-0175). The later
bootloader is <https://github.com/oemaix/gxl-tv-boot>, once the faults
still open there are closed. The measured work stays on branch
`hw/s65-r3300l-boot`.

## 1. Decision

One disk image. Two board ids. One Nix module, which is already
`modules/boards/amlogic-tv.nix`.

The ids stay `bestv-r3300-l` and `jiesai-s65`. Each names the product
the definition already names: S905L and S905L-B, one `eth0`, HDMI as
`hdmi`. With one SD card in each unit, both kernels enumerate that card
on the `sd` host. The SDIO host still finds a card only on the Bestv
unit. That card is an RTL8188F, and `8189fs` brings up `wlan0` there.
The S65 SDIO host times out and has no `wlan0`. The definition leaves
the Bestv radio undeclared, and the S65 image must not depend on Wi-Fi.
One image meets both sentences by leaving Wi-Fi out. `le-potato` is a
third board. Its FIP and its device tree stay on that board. Both
images pass `console=ttyAML0,115200n8` because both kernels use the
mainline Meson UART.

A second image is not justified by the captures or the eMMC dumps. The
ROM, the FIP source offsets, the U-Boot prompt, `storeboot`, the UART,
the eMMC host, the Ethernet MAC and its RMII internal PHY, the
multi-DTB selector, and the partition map through `params` are the same
shape on both units. The Nix settings that affect the built system are
the same list for both ids (§2).

The bytes after `params` differ. The Bestv tail is `data`. The S65
tail is `bootfiles` and then `data`. That difference does not create
a second image. The profile replaces the user area with the D-0055
disk. It does not keep `boot` at `0x54c00000`.

The installed FIP is not one shared blob. BL2 differs in the build id
(`g64082aa` of 2017-09-01, BL30 loaded at `0x01100000`, versus
`gd63f2e8` of 2017-11-08, BL30 loaded at `0x013c0000`). The FIP header
says `AES-CBC` with a different stamp on each unit. BL30, BL301, BL31,
and BL33 match for the first `0x20` bytes and differ after that. The
BL31 banner that runs is the same string. The U-Boot banner is not.
The eMMC source offsets match. `boot0` and `boot1` on each unit are a
copy of that unit's first 4 MiB. Bytes `0x100000` through `0x400000`
match across the units. Those bytes are the firmware already installed.
The Janus image contains none of them. One system image still covers
both units. The FIP it installs is the published `p212` blob, written
at sector 1, unless a boot on one unit rejects it.

The stored index-0 trees are not the same bytes. They match on the
UART, the eMMC host, the SDIO host, the RMII MAC, and
`linux,usable-memory`. They differ on LEDs, the keypad, the IR LED,
the `bootfiles` partition, and one unify key. Those differences are
stock peripherals. They do not fork the system image.

## 2. What the tree already shares

`janus.hardware.board` selects the id. For either id the module sets
the same boot-relevant configuration:

| Setting | Both ids |
|---------|----------|
| Nix system | `aarch64-linux` |
| Ports | `eth0` only, no WAN role |
| Kernel command line | `console=ttyAML0,115200n8`, `net.ifnames=0`, `gpt` |
| Initrd modules from this profile | `mmc_block` |
| eMMC host | `MMC_MESON_GX` built in, with `DWMAC_MESON` and `MESON_GXL_PHY` kept for the Meson family |
| Loaders | GRUB, systemd-boot, and extlinux off. The builder still writes `extlinux.conf` |
| Firmware gap | `firmwareOffsetMiB` is 3, so `JANUS_BOOT` starts at 4 MiB |
| Device tree | `meson-gxl-s905x-p212.dtb` |
| Installed bootloader | p212 `u-boot.gxl.sd.bin` at sector 1. `amlogicSd` is true. The Le Potato FIP is rejected |
| RAM and CMA | a `mem=` or `cma=` parameter fails evaluation. `dram_init` reads `GX_AO_SEC_GP_CFG0` |
| Slot check | the measured layout must be at most 7456 MiB |
| Player package | `kodi-gbm-amlogic` when the player is on |
| Picture output | `hdmi` |
| Radio | no `rtl8189fs`, no onboard Wi-Fi capability |

The image builder writes `vmlinuz`, `initrd`, `extlinux.conf`, and
`meson-gxl-s905x-p212.dtb` on a FAT `JANUS_BOOT`. The storage module
puts `f2fs` and `vfat` in the initrd. Root, store, and state are f2fs.
`JANUS_BOOT` defaults to 256 MiB and starts at 4 MiB. Sector 1 is the
FIP, so the table is the DOS table from D-0055, not a primary GPT.

## 3. Measured differences that stay out of the image

| Difference | Bestv R3300-L | Jiesai S65 | Effect on the image |
|------------|---------------|------------|---------------------|
| Printed SoC | S905L | S905L-B | The id records it. The kernel family is GXL for both. |
| Chip line | `RevE (21:E - C2:0)` | `RevD (21:D - C4:0)` | Same GXL boot path. The id does not select a chip revision. |
| eMMC name | `8WPD3R` | `BAH38G` | Same user area, 7456 MiB. The driver binds the host, not the chip name. |
| RPMB | 512 KiB | 4 MiB | The image does not use RPMB. |
| Tail after `params` | `data` at `0x9c400000` | `bootfiles` at `0x9c400000`, then `data` | The image replaces the user area. It does not keep either tail. |
| Installed FIP | `g64082aa`, BL30 at `0x01100000` | `gd63f2e8`, BL30 at `0x013c0000` | Ciphertext differs after a 32-byte prefix. The image does not copy it. The build uses the published `p212` inputs. |
| Stored DTB | index 0 differs; `dtb_read` reports `total valid 0` | both copies match `9e1f6a92` | UART, eMMC, SDIO, RMII, and usable memory match. A Janus tree is one file. |
| Stock kernel string | `3.14.29-g1df1e27-dirty` | `3.14.29-g5610776-dirty` | Both are the 32-bit 3.14 tree. Janus is one aarch64 kernel. |
| Stock HDMI / logo | `1080p60hz`, 24-bit 3840×1440 | `720p60hz`, 16-bit 3840×2160 | `hpd_state=0` on both. Janus follows EDID when video is on. |
| PHY | `internal phy`, id `01814400` at 8, `phy-mode` `rmii` | the same | Same MAC at `0xc9410000`. |
| SD slot | `mmcblk1` SDHC `aaaa` `SD32G` 29.7 GiB, with a card inserted | the same card | The slot is the `sd` host. FAT and UDF on `p1` `p2` `p3` fail on both. The image does not use the slot. |
| SDIO radio | RTL8188F, `8189fs`, `wlan0` and `p2p0` | SDIO timeouts, no `wlan0` | The card in the SD slot is on both units. The radio is only on the Bestv unit. The image depends on neither. |
| LEDs, keypad, IR | `clear` / `R&G` LEDs / remote status `ok` | `power` / split `net_led` / remote LED | Stock nodes. The image does not use them. |
| MAC and serial | per unit, from the `mac` and `usid` keys | per unit, one serial token | `ethaddr` is the placeholder `00:15:18:01:81:31` on both. Not a board constant. |

`linux,usable-memory` is 16 bytes on both units. The address word is
`0x100000` and the length word is `0x3ff00000`. The running
`memory@00000000/reg` is 896 MiB at address 0 on both, and those bytes
are not in the stored `dt.img`. DDR3 is 1024 MB on both. Other RAM
sizes of these printed names exist, so the profile keeps `mem=` and
`cma=` unset.

## 4. Gap between this image and both units

The profile gap above is closed for both ids by one recipe (D-0088).
What remains is a boot. *24* records that flash as "won't work" until that boot happens.

| Topic | On both units | In the current image | Still open |
|-------|---------------|----------------------|------------|
| Reset path | ROM reads eMMC (`POC:3`). FIP header at `0xc200`, BL33 at `0x38200`. BL31 enters U-Boot at `0x1000000`, 64-bit. The first 4 MiB differs by unit. `boot0` and `boot1` repeat it. Bytes `0x100000` through `0x400000` match. | p212 `u-boot.gxl.sd.bin` at sector 1. `firmwareOffsetMiB` is 3. The Le Potato FIP is rejected. | No Janus image has booted. The published `p212` BL2 has not trained DDR on these units. |
| What U-Boot runs | `bootcmd` is `run storeboot`: `imgread` of the Android image in the partition `boot`, then `bootm`. The Android cmdline is empty. `storeargs` writes the command line, including `console=ttyS0,115200`. The countdown is about one second. The prompt is `gxl_p211_v1#`. | The new U-Boot waits 2 seconds, stops for any key, and the prompt is `=>`. `bootcmd` is `run distro_bootcmd`. It scans `mmc2` then `mmc1` for `extlinux.conf` on FAT `JANUS_BOOT` at 4 MiB. The kernel line is `console=ttyAML0,115200n8`. The environment is not stored (T-0135). | The scan has not run on these units. |
| Kernel | 32-bit Linux 3.14.29, four Cortex-A53, MIDR `410fd034`. | `aarch64-linux`. | The CPU is already in 64-bit mode when U-Boot starts. The image kernel still has to be loaded. |
| Device tree | Selector `gxl_p211_1g`. Model `Amlogic`, compatible `amlogic, Gxbb`. UART `0xc81004c0` size `0x18`. eMMC host `0xd0074000` size `0x2000`. The eMMC child has `ocr_avail` `0x200080`, `f_max` 50 MHz, and `MMC_CAP_1_8V_DDR`. Running `caps2` is 0. MAC `phy-mode` `rmii`. | `meson-gxl-s905x-p212.dtb`. UART `0xc81004c0` size `0x18`, eMMC `0xd0074000` size `0x800`. The image deletes `mmc-hs200-1_8v`, sets the eMMC clock to 50 MHz, leaves `mmc-ddr-1_8v` and `VDDIO_BOOT` at 1.8 V, and deletes the 256 MiB `linux,cma` node (T-0134). Internal PHY `0181.4400` at address 8. The Le Potato tree is rejected. The `/memory` node in that file is 2 GiB and is not the size U-Boot uses. | The tree has not been handed to a kernel on these units. |
| Serial console | `console=ttyS0,115200` from `initargs`, early console `0xc81004c0`. The stock driver registers `ttyS0`. | `console=ttyAML0,115200n8`. Mainline Meson UART registers `ttyAML0`. | The shell has not been seen on these units. |
| eMMC size | 15269888 × 512 bytes, 7456 MiB, end `0x1d2000000`. | The slot layout must be ≤ 7456 MiB. | A layout over that user area fails the image build. |
| Partition map | Shared through `params`. `boot` is mmcblk0p12. `rsv`, `tee`, `crypt`, `misc`, and `instaboot` are all zeros. | `JANUS_BOOT`, two roots, two stores, and state, on the D-0055 DOS table. The image replaces the user area. | The stock tail is not kept. The unify-key area is not kept. |
| RAM | 1024 MB DDR3 on these two units. Running `reg` is 896 MiB and is not in the stored `dt.img`. Usable range is 1023 MiB from `0x100000`, 16 bytes on both. The stored file has no `linux,cma` node. The largest CMA pool in both logs is 316 MiB, `linux,codec_mm_cma`. | `mem=` and `cma=` fail evaluation. `dram_init` reads the trained size. The p212 `/memory` node stays 2 GiB in the file and is not that size. The image deletes the p212 256 MiB `linux,cma` node and does not install the stock 316 MiB pool. | The register has not been read by this U-Boot on these units. |
| Ethernet | DesignWare MAC `0xc9410000`, `phy-mode` `rmii`, internal PHY `01814400` at address 8 on both. No cable in the captures. | `eth0`. `DWMAC_MESON` and `MESON_GXL_PHY` are kept. No WAN is chosen. | The stock kernel bound that PHY on both units. The Janus driver has not bound on these units. |
| Wi-Fi | SD slot matches when a card is inserted. SDIO is an RTL8188F only on the Bestv unit, and `8189fs` registers `wlan0` there. The S65 SDIO host times out. | The out-of-tree module is not added. | No boot gap. The image stays independent of the radio and of the SD slot. |
| HDMI | `hpd_state=0`. CVBS `576cvbs` is on the stock command line. | `janus.video.output` is `hdmi`. CVBS is not an output name. The picture is off unless the operator enables it. | Serial boot does not need HDMI. The picture is untested on both units. |
| Root filesystem | ramfs, `init=/init`, `/system` ext4. | f2fs, read-only root and store. The initrd lists `f2fs` and `vfat`. U-Boot loads the kernel from the FAT and does not mount f2fs. | The kernel has not mounted the root on these units. |
| Lab result | Stock Android boots to `root@p201_iptv`. | No Janus boot on either unit. | *24* records that flash as "won't work". |

## 5. What would force a second image later

A second image waits on a boot that the captures do not already
explain:

* A device tree that binds the UART and the eMMC host on one unit and
  fails on the other. The stored index-0 trees match on those nodes,
  on the SDIO host, and on the RMII MAC. They do not match on LEDs,
  the keypad, the IR LED, or `bootfiles`.
* A requirement that the image bring up `wlan0`. This boot does that
  on the Bestv unit only, with `8189fs` on an RTL8188F. The S65 unit
  has no SDIO card. The definition leaves the radio undeclared, and
  the S65 image must not depend on Wi-Fi.

Both kernel logs print the same internal PHY, id `01814400` at address
8, and both stored trees say `phy-mode` `rmii`. That pair is not a
reason for a second image.

A different RAM SKU of the same printed name is another hardware
configuration. The profile already refuses to freeze the 1 GiB size
these two units reported. That refusal is why one image still covers
both lab units and does not pretend to be every SKU of the name.

## 6. What this file leaves in place

`modules/boards/amlogic-tv.nix` installs the recipe in D-0088.
*24* records that flash as "won't work". A boot that rejects the p212 BL2 on one unit
is the next measurement. It is not a second profile. The lab write steps for a
later raw image are `misc/tv-boxes/gxl-tv-flash.md`. They add no
requirement.
