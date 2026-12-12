# Bestv R3300-L and Jiesai S65

| Field | Value |
|-------|-------|
| Status | Lab specification |
| Date | 2026-12-12 |
| Boards | `bestv-r3300-l`, `jiesai-s65` |
| SoC family | Amlogic Meson GXL |

This file is the measured specification of the two lab units. How many
images those measurements justify is
`misc/tv-boxes/gxl-tv-profile-gap.md`. It is not part of the definition
suite. It adds no requirement. The profile installs the boot recipe in
*10* §3.9 and D-0088, and it edits the p212 tree before boot (T-0134).
It still chooses no RAM size and no CMA size.
*24* stays "not tested" until a Janus image has booted.

Sources:

| Unit | What |
|------|------|
| Bestv R3300-L | `misc/tv-boxes/bestv-r3300l-boot.txt`, `bestv-r3300l-dmesg.txt`, `misc/tv-boxes/dumps/bestv-r3300l-mmcblk0.img`, and the matching `boot0`, `boot1`, and `rpmb` images |
| Jiesai S65 | `misc/tv-boxes/jiesai-s65-boot.txt`, `jiesai-s65-dmesg.txt`, `misc/tv-boxes/dumps/jiesai-s65-mmcblk0.img`, and the matching `boot0`, `boot1`, and `rpmb` images |
| Interactive reads | `tmp/r3300l-diag/` and `tmp/s65-diag/` (`version`, `help`, `/proc/device-tree`) |

The boot and dmesg files are the run with one SD card inserted in each
unit. Both captures used 115200 8N1. The Bestv header that answered is
3.3 V TTL. `screen /dev/ttyUSB0 115200` reached a root shell on that
unit. Each user-area image is 7818182656 bytes, which is 15269888 × 512.

## 1. Units

| | Bestv R3300-L | Jiesai S65 |
|--|---------------|------------|
| Profile id | `bestv-r3300-l` | `jiesai-s65` |
| Printed model | `R3300-L` | `S65` |
| Definition SoC | S905L | S905L-B |
| `getprop` device | `p201_iptv` | `p201_iptv` |
| `getprop` platform / hardware | `gxl` / `amlogic` | `gxl` / `amlogic` |
| `amlogic-dt-id` | `gxl_p211_1g` | `gxl_p211_1g` |
| U-Boot prompt | `gxl_p211_v1` | `gxl_p211_v1` |
| Chip line in dmesg | `RevE (21:E - C2:0)` | `RevD (21:D - C4:0)` |
| SD slot, card inserted | `mmcblk1`, SDHC `aaaa`, `SD32G`, 29.7 GiB | the same card |
| SDIO radio | RTL8188F on `8189fs`, `wlan0` comes up | no SDIO card; commands time out |
| eMMC name | `8WPD3R` | `BAH38G` |
| eMMC user area | 15269888 × 512 bytes, 7456 MiB (7.28 GiB) | the same size |
| RPMB | 512 KiB | 4 MiB |

Other RAM sizes of these printed names exist. Both lab units are the
1 GiB DDR3 SKU. A later profile must not freeze that size, or a CMA
size, from these two units.

The Janus system for both ids is `aarch64-linux`. Each profile names
`eth0` and does not choose a WAN. The S65 image must not depend on
Wi-Fi. The Bestv radio stays undeclared.

## 2. Shared boot chain

The boot ROM reads eMMC (`POC:3`, `EMMC:0`). BL2 loads a new FIP. The
eMMC source offsets and sizes are the same on both units:

| Piece | Source | Size |
|-------|--------|------|
| FIP header | `0xc200` | `0x4000` |
| BL30 | `0x10200` | `0x7600` |
| BL301 | `0x18200` | `0x2200` |
| BL31 | `0x1c200` | `0x19600` |
| BL33 | `0x38200` | `0x5b600` |

On each unit, `boot0` and `boot1` are a byte-for-byte copy of the first
4 MiB of the user area. That 4 MiB copy differs between the units. From
`0x100000` through `0x400000` the two user areas match. The captured
boot does not read that range. BL33 ends at `0x93800`.

BL2 is cleartext and differs in 65 bytes: a 16-byte prefix, a 32-byte
prefix, the build time, the build id, and two single bytes. The Bestv
id is `gxl g64082aa` (15:10:35, Sep 1 2017). The S65 id is
`gxl gd63f2e8` (17:08:11, Nov 8 2017).

The FIP header contains the text `AES-CBC` and a stamp:
`2018/05/17 20:48:01` on the Bestv unit, `2017/11/22 15:49:35` on the
S65. BL30, BL301, BL31, and BL33 match for the first `0x20` bytes and
differ after that. BL31 at runtime is `v1.0(debug):3048f05`, built
2017-08-20, image `gxl_v1.1.3098-cf1f353`, on both units. It reports no
OP-TEE (`tee size: 0`) and exits to U-Boot at `0x1000000` with
`spsr = 0x3c9`. U-Boot is a 64-bit program. `version` on the Bestv unit
prints `2015.01-gea7f458-dirty (May 17 2018 - 20:46:59)`, built with
`aarch64-none-elf-gcc`. The S65 banner, read out of the interleaved
task text, is `2015.01-gafbc8925-dirty (Nov 22 2017 - 15:49:21)`.
`version` was not run on that unit.

Both prompts are `gxl_p211_v1`. `bootcmd` is `run storeboot`. The
countdown prints `1`, then `0`.

```text
storeboot=if imgread kernel boot ${loadaddr}; then bootm ${loadaddr}; fi;run update;
loadaddr=1080000
dtb_mem_addr=0x1000000
baudrate=115200
```

`imgread` reads the Android image from the partition named `boot` into
`loadaddr` (`0x01080000`). `bootm` starts it. The DTB is loaded from
`0x1000000`. There is no environment variable named `dt`. The Bestv env
does have `aml_dt=gxl_p211_1g`. The S65 env has no `aml_dt`. The
multi-DTB tool still prints `aml_dt soc: gxl platform: p211 variant: 1g`
on both. `bdinfo` is not a command on the Bestv build. `fw_printenv` is
absent on the Bestv shell.

`storeargs` builds the kernel command line from `initargs` and
`cmdline_keys`. The Android header cmdline is empty, so that command
line is not stored in the `boot` image. `initargs` on both units is:

```text
rootfstype=ramfs init=/init console=ttyS0,115200 no_console_suspend earlyprintk=aml-uart,0xc81004c0 ramoops.pstore_en=1 ramoops.record_size=0x8000 ramoops.console_size=0x4000 use_cma_first=1 androidboot.selinux=disabled
```

`cmdline_keys` reads the `mac` key onto the command line. The Bestv
script also reads `usid` and `usid2`, and the running command line has
two `androidboot.serialno` tokens. The S65 script reads `usid` only, and
the running command line has one. `ethaddr` in the env is
`00:15:18:01:81:31` on both units. That is not the MAC on the command
line. `fdt_high` is `0x20000000` on both.

If `imgread` fails, `storeboot` runs `update`. Both builds describe
`update` as v2 USB burning mode.

`help` on both builds includes `booti` (arm64 Linux Image), `bootm`,
`imgread`, `fatload`, `tftpboot`, `emmc`, `mmc`, `amlmmc`, and `store`.
Neither list includes `ext4load`.

Early DRAM setup is the same shape: board id 7, two-layer board,
`ddr_set[0]`, DDR3 rank 0, 1024 MB, 792 MHz, 2T, timing 11. The ADC
reading was about 545 on the Bestv unit and about 546 to 573 on the
S65. CPU clock is 1200 MHz. `vcck` and `vddee` are 1070 mV.
The Bestv boot log prints `adc=532` and does not print a rank 0+1
line. `boot0` on both units holds that set in the clear at file
offset `0xa0ec`, 412 bytes. The clock halfword at `+0x0e` is 792.
The 1 µs count at `+0x110` is 396 and the 100 ns count at `+0x112`
is 39. The word at `+0xf0` is `0xb`. The three words at `+0xfc`,
`+0x100`, and `+0x104` are `0x00007717`, `0x0006fc3d`, and
`0x0006fc3d`. Bytes `+4` and `+5` are `02 00`. The unused
`ddr_set[1]` at `0xa288` is 912 MHz, with `0x0005d95d` in those
three words. The running p212 BL2 already has 792, 396, and 39.
It still has `0x0005d95d` in the three words, and `0f 0f` at `+4`.
It prints `Rank0+1` FAIL and then rank 0, and it prints
`vcck` 1120 mV and `vddee` 1000 mV. The voltage table bytes match
the dump. See T-0168.

The multi-DTB blob is gzip (`magic 08088b1f`). It lists eight entries
and selects index 0:

| Index | SoC | Platform | Variant | Stored bytes |
|-------|-----|----------|---------|--------------|
| 0 | gxl | p211 | 1g | differ |
| 1 | gxl | p211 | 2g | same |
| 2 | gxl | p215 | 1g | same |
| 3 | gxl | p215 | 2g | same |
| 4 | gxlx | p261 | 1g | differ |
| 5 | gxlx | p261 | 2g | differ |
| 6 | gxlx | p265 | 1g | same |
| 7 | gxlx | p265 | 2g | same |

The two copies of that blob sit in `reserved`, at `0x2800000` and
`0x2840000`, 256 KiB each. On the S65 both copies are the same bytes (`calc 9e1f6a92`,
`store 9e1f6a92`, `total valid 2`) and `dtb_read` does nothing further.
On the Bestv unit the slot at `0x2800000` is a gzip whose payload matches
the Android `dt.img`. The slot at `0x2840000` does not start with gzip.
`dtb_read` reports `total valid 0` (`store 0` and `store f5fff7ff`).
The multi-DTB tool still selects index 0, and the running keypad name is
the one in that entry.

`fdt_instaboot` reports `get header err` on both, and the boot
continues. `hpd_state=0` at U-Boot on both. The Bestv logo BMP is 24-bit
and the canvas is 3840×1440. The S65 logo BMP is 16-bit and the canvas
is 3840×2160. Both canvases are at `0x3d800000`. With the SD card
inserted, U-Boot on both units still prints `cmd8` and `cmd55` timeouts
on port B (`card out`). Port C is present. eMMC switches to high speed
at 52 MHz and the partition table checks OK. Linux then finds that card
on the `sd` host.
U-Boot `Net:` is `dwmac.c9410000` on both.

The environment offset is `0x27400000` on both, which is the `env`
partition. The Bestv `preboot` runs `upgrade_key`, which reads
`GPIOAO_2`. That pin prints value 1. The S65 `preboot` has no
`upgrade_key`, and the boot log does not print `GPIOAO_2`.

## 3. Stock kernel and device tree

Both stock kernels are 32-bit `3.14.29`, PREEMPT SMP, four Cortex-A53
cores. The MIDR is `410fd034` (implementer `0x41`, part `0xd03`,
revision 4). The banner text is `ARMv71`.

| | Bestv R3300-L | Jiesai S65 |
|--|---------------|------------|
| Release string | `3.14.29-g1df1e27-dirty` | `3.14.29-g5610776-dirty` |
| Built | Sun Sep 2 21:45:41 EDT 2018, `chaiq@ter` | Thu Nov 29 10:02:10 HKT 2018, `chinagci@ubuntu14` |
| `MemTotal` | 997732 kB | 997720 kB |
| Early memory line | `553388K/1044480K available` | `553376K/1044480K available` |
| Chip line in dmesg | `Meson chip version = RevE (21:E - C2:0)` | `Meson chip version = RevD (21:D - C4:0)` |

The running tree's model is `Amlogic` and its compatible string is
`amlogic, Gxbb`. Those two properties are the same in the stored index-0
tree. `chosen` on the Bestv unit has `bootargs`, `linux,initrd-start`,
and `linux,initrd-end`, and has no `stdout-path`. The console name comes
from `console=` on the command line. The S65 capture lists
`chosen/bootargs`, and that string is the command line.

The root is a ramfs with `init=/init`. `/system` is ext4 and read-only.
The vendor tree has no `mmc@` node. Storage nodes are named `emmc`,
`sd`, `sdio`, and `nand`. The memory node is `memory@00000000`,
`device_type` `memory`. `/proc/device-tree/memory/reg` does not exist;
the node name is `memory@00000000`.

The running `memory@00000000/reg` is the same on both units, one range
at address 0, size `0x38000000` (896 MiB):

```text
00 00 00 00 00 00 00 00 00 00 00 00 38 00 00 00
```

That byte string is not in the stored `dt.img`. The stored
`linux,usable-memory` is in the file, and it matches the running
property on both units. The value is 16 bytes: address `0x100000`,
length `0x3ff00000` (1023 MiB from 1 MiB through the 1 GiB boundary).
The stored file has no `linux,cma` node. Both logs reserve several
CMA pools. The largest is 316 MiB at `0x20000000`, which is
`linux,codec_mm_cma`, size `0x13c00000`.

```text
00 00 00 00 00 10 00 00 00 00 00 00 3f f0 00 00
```

The bootloader's DDR3 size is 1024 MB.

The selected index-0 trees match on the nodes a boot uses:

| Node | Both stored trees |
|------|-------------------|
| `/serial@c81004c0` | `okay`, `amlogic, meson-uart`, base `0xc81004c0`, size `0x18` |
| `/emmc` | `okay`, `amlogic, aml_sd_emmc`, `dev_name` `aml_newsd.0`, base `0xd0074000`, size `0x2000` |
| `/sdio` | `okay`, same compatible string, base `0xd0070000`, size `0x2000`, child `pinname` `sdio` |
| `/sd` | `okay`, base `0xd0072000`, size `0x2000` |
| `/nand` | `disabled`, `amlogic, aml_nand`, base `0xd0074800` |
| `/ethernet@0xc9410000` | `amlogic, gxbb-rmii-dwmac`, `phy-mode` `rmii`, MAC `0xc9410000` |
| `/usb2phy@d0078000` | `amlogic, amlogic-new-usb2`, size `0x80` |
| `/usb3phy@d0078080` | `amlogic, amlogic-new-usb3` |
| `/wifi` | `okay`, `amlogic, aml_wifi`, `GPIO_IRQ_LOW`, same power and interrupt cells |

The `/emmc` child named `emmc` has `pinname` `emmc`, `card_type` 1, and
`status` `disabled` on both stored trees. The kernel still probes that
pin name and enumerates the card. That child has `ocr_avail`
`0x200080`, `f_min` 300 kHz, and `f_max` 50 MHz. Its caps are
`MMC_CAP_8_BIT_DATA`, `MMC_CAP_MMC_HIGHSPEED`, `MMC_CAP_SD_HIGHSPEED`,
`MMC_CAP_NONREMOVABLE`, `MMC_CAP_1_8V_DDR`, `MMC_CAP_HW_RESET`,
`MMC_CAP_ERASE`, and `MMC_CAP_CMD23`. Both logs print
`emmc:pdata->caps = c0000d47` and `caps2 = 0`. The stored `/sd` child
allows `f_max` 100 MHz and caps `MMC_CAP_4_BIT_DATA`,
`MMC_CAP_MMC_HIGHSPEED`, and `MMC_CAP_SD_HIGHSPEED`. The stored `/sdio`
child allows `f_max` 200 MHz and UHS SDR12 through SDR104. Its running
`caps2` is 0. The SDIO child is `okay`.

The same index-0 trees differ in the stock peripherals:

| Node | Bestv R3300-L | Jiesai S65 |
|------|---------------|------------|
| Keypad | name `clear`, code `0x91` | name `power`, code `0x74` |
| LEDs | `net_led` and `power_led`, type `R&G` | two `net_led` nodes, types `G` and `R` |
| IR | `meson_remote` status `ok`, no LED gpio | status `okay`, LED gpio present |
| Partitions | 12 names, no `bootfiles` | 13 names, includes `bootfiles` |
| Unify keys | 12, including `usid2` | 11, no `usid2` |

The p211 2g entry and the p215 and p265 entries match between the units.
The p261 entries differ. The boot selects p211 1g.

## 4. Serial console

Both kernels open the console on `ttyS0` at 115200. The command line
contains:

```text
console=ttyS0,115200 no_console_suspend earlyprintk=aml-uart,0xc81004c0
```

`alias serial0` is `/serial@c81004c0`. dmesg on both units:

```text
ttyS0 at MMIO 0xc81004c0 (irq = 225, base_baud = 1500000) is a meson_uart
ttyS0 use xtal(8M) 24000000 change 0 to 115200
```

`serial@c81004c0` is `okay` on both, compatible `amlogic, meson-uart`.
The Bestv node also has clock name `clk_uart`. The `reg` bytes are the
same in both stored trees and in the Bestv live `od`:

```text
00 00 00 00 c8 10 04 c0 00 00 00 00 00 00 00 18
```

The base is `0xc81004c0` and the size is `0x18`. The other aliases on
both units are `serial1` `/serial@c11084c0`, `serial2`
`/serial@c11084dc`, `serial3` `/serial@c1108700`, and `serial4`
`/serial@c81004e0`. The kernel also registers `ttyS1` at `0xc11084c0`.
On the S65 the Broadcom Bluetooth path later sets that UART to 115200
after a 9600 step. The Bestv log registers a MediaTek USB Bluetooth
driver and does not show that UART step.

The stock driver registers `ttyS0`. The mainline Meson UART driver used
by Le Potato registers `ttyAML0`, and that board's command line is
`console=ttyAML0,115200n8`. A later image has to use the name of the
driver it actually builds. The vendor compatible string contains a
space (`amlogic, meson-uart`). A boot that keeps `storeboot` and
`storeargs` passes `console=ttyS0,115200` from `initargs`.

## 5. eMMC

Both user areas are 15269888 sectors of 512 bytes (7456 MiB). Linux
reports an unknown partition table, then applies the Amlogic map.
`/proc/partitions` reports 1 KiB blocks. There is no `by-name` directory
on the Bestv unit.

The on-disk table is `MPT`, version `01.00.00`, at byte `0x2400000`
(the start of `reserved`). The Bestv table has 15 entries. The S65 table
has 16. U-Boot prints 12 and 13 names because it skips `bootloader`,
`reserved`, and `env`. Its `data` size prints as `ffffffffffffffff`.
The MPT stores a concrete `data` length, and that length ends at
`0x1d2000000`, which is the end of the user area.

The map through `params` is the same. Offsets are bytes, from the
kernel log and the MPT. `boot` is the partition `imgread` uses.

| Name | Offset | Size | 1 KiB blocks | Node | MPT flag |
|------|--------|------|--------------|------|----------|
| bootloader | `0x0` | 4 MiB | 4096 | mmcblk0p1 | 0 |
| reserved | `0x2400000` | 64 MiB | 65536 | mmcblk0p2 | 0 |
| cache | `0x6c00000` | 512 MiB | 524288 | mmcblk0p3 | 2 |
| env | `0x27400000` | 8 MiB | 8192 | mmcblk0p4 | 0 |
| logo | `0x28400000` | 32 MiB | 32768 | mmcblk0p5 | 1 |
| recovery | `0x2ac00000` | 32 MiB | 32768 | mmcblk0p6 | 1 |
| rsv | `0x2d400000` | 8 MiB | 8192 | mmcblk0p7 | 1 |
| tee | `0x2e400000` | 8 MiB | 8192 | mmcblk0p8 | 1 |
| crypt | `0x2f400000` | 32 MiB | 32768 | mmcblk0p9 | 1 |
| misc | `0x31c00000` | 32 MiB | 32768 | mmcblk0p10 | 1 |
| instaboot | `0x34400000` | 512 MiB | 524288 | mmcblk0p11 | 1 |
| boot | `0x54c00000` | 32 MiB | 32768 | mmcblk0p12 | 1 |
| system | `0x57400000` | 1 GiB | 1048576 | mmcblk0p13 | 1 |
| params | `0x97c00000` | 64 MiB | 65536 | mmcblk0p14 | 2 |

The tail differs.

| | Bestv R3300-L | Jiesai S65 |
|--|---------------|------------|
| Next part | `data` at `0x9c400000`, 5074944 × 1 KiB, mmcblk0p15, flag 4 | `bootfiles` at `0x9c400000`, 512 MiB, mmcblk0p15, flag 2 |
| Last part | ends at `0x1d2000000` | `data` at `0xbcc00000`, 4542464 × 1 KiB, mmcblk0p16, flag 4, ends at `0x1d2000000` |
| U-Boot part count | 12 names, no `bootfiles` | 13 names, includes `bootfiles` |
| `boot0` / `boot1` | 4 MiB, copy of user bytes 0 through 4 MiB | the same, with that unit's bytes |

`cache`, `system`, `params`, and `data` are ext4. S65 `bootfiles` is
ext4. `env` is the U-Boot environment. `logo` starts with `AML_RES!`.
`recovery` and `boot` start with `ANDROID!`. `rsv`, `tee`, `crypt`,
`misc`, and `instaboot` are all zeros on both units. The eMMC key area
the kernel reports is LBA `0x12020` through `0x12220` on both, inside
`reserved`.

The `boot` image is an Android boot image, page size 2048, kernel
address `0x1080000`, empty cmdline, gzip kernel, and a gzip second stage
whose payload is `dt.img`.

| | Bestv R3300-L | Jiesai S65 |
|--|---------------|------------|
| Kernel size | 6851148 | 6846806 |
| Ramdisk size | 896652 | 896576 |
| `dt.img` gzip size | 79858 | 79847 |
| `dt.img` payload | 321536 bytes | 321536 bytes, different from the Bestv payload |

On each unit the `dt.img` payload matches the reserved DTB payload that
`dtb_read` looks at (Bestv copy 0; S65 both copies).

After U-Boot's 52 MHz switch, Linux puts the card in DDR at 50 MHz,
8-bit. The Bestv log retries once on a response CRC and moves
`rx_phase` from 0 to 1. The S65 log does not. Both cards are address
`0001`. `BKOPS_EN` is unset on both. The Bestv name is `8WPD3R`. The
S65 name is `BAH38G`.

The `emmc` host node is `okay` on both, compatible
`amlogic, aml_sd_emmc`, `dev_name` `aml_newsd.0`. Its `reg` bytes are:

```text
00 00 00 00 d0 07 40 00 00 00 00 00 00 00 20 00
```

The base is `0xd0074000` and the size is `0x2000`.

The Janus image for these ids is the D-0055 disk with
`u-boot.gxl.sd.bin` at sector 1 and `meson-gxl-s905x-p212.dtb`
(D-0088). The signed BL2 in that file is the p212 BL2
`gxl gc3c9a84` with the ACS DDR clock at 792 MHz (T-0137). p212 BL30
accepts chip id `0xc0` (T-0138). The serial probe leaves the UART
programming BL2 wrote (T-0139). Unmodified, that BL2 trained board id
6 at 912 MHz timing 13 on this Bestv unit and failed AddrBus. At 792
MHz it passed AddrBus and then BL30 printed `Wrong chip c0`. With the
chip check, this unit printed `<debug_uart>`, `F`, and `fdtdec_setup` through `d8` and `initf_upl`. The header words matched the file. The scan inside `initf_dm` printed `A rsa_mod_exp` and `chosen` at offset `00000290` with `z`, `l`, and `b`. On the card that writes 0 to the GX watchdog, `board_init_f` printed `P 00000000 03ff7e30`, `W 01205dbf`, `M 00205dbf`, and `N 00000000`. The addresses were `01098b80 010a2dc8 010acd40`. The BL33 log size was `0x000b7e00`. Board id printed 6 and 7. One boot aborted after `w` on `root_driver` (`esr 0x96000000`, `far 0xccfb0000a82b0000`). The other aborted after `s` on `fixed_factor_clock` (`esr 0x96000010`, `far 0x79f912c8`). Both then printed `System reset not supported` (T-0141, T-0142, T-0143, T-0144, T-0145, T-0146, T-0147, T-0148, T-0149, T-0150, T-0151, T-0152, T-0153, T-0154, T-0155, T-0156, T-0157, T-0158, T-0159, T-0160, T-0161, T-0162, T-0163, T-0164, T-0165, T-0166). The clean card printed `N 00000000` and then stopped. Both boots were board id 6. The BL33 log size was `0x000b5e00`. There was no abort, no reset, and no banner. The mark card printed `01` through `34`, the `p212` banner, and `1 GiB`. One boot with a key printed `=>`. Two boots without a key stopped at `Card did not respond to voltage select! : -110`. Later boots of that card stopped after `0b`, after the model line, and in an abort at `0x3ffe970` (`esr 0x02000000`, T-0167). One prompt read 1953 SD blocks, selected `mmc2`, and did not return from `mmc write` of 1952 blocks at eMMC sector 1. Sector 0 was not written. Two eMMC reads of sector 1 match: `7a168382deeba2c064f26e72296c6569` then `@AML`. The mark image starts `786ff96c80a76a159fb47bf1e68df111`. The stock dump starts `bcd959ea63597ceabe6f959f145e9d48`. The mark write did not replace sector 1. Sector 2 compared equal and is shared padding. Sector `0x100` starts `0xd1` on the eMMC and `0x61` in the mark image. Sector `0x7A0` starts `0xbb` on the eMMC and `0x34` in the mark image. A one-block write of sector 1 then printed `1 blocks written: OK`, and the read-back matched all 512 bytes. A two-block write at sector `0x100` printed `2 blocks written: OK`, and the read-back of that sector matched all 512 bytes. A 16-block write at sector `0x791` printed `16 blocks written: OK`, and the read-back of sector `0x7A0` matched all 512 bytes. Sector `0x141` differed (`0x5f` on the eMMC, `0x9b` on the card). A 64-block write at sector `0x102` printed `64 blocks written: OK`, and the read-back matched all 512 bytes. Sector `0x1C1` differed (`0xac` on the eMMC, `0x32` on the card). A 128-block write at sector `0x142` printed no result line. The next SD boot aborted once after `0f` at `0x3ffbe00` (`esr 0x02000000`). A later boot reached `=>`. Sector `0x142` then differed: eMMC `0xf8`, card `0x7e`. Sector `0x1C1` still differed (`0xac` on the eMMC, `0x32` on the card). A following 64-block write at sector `0x142` printed no result line. Four later SD boots stopped during environment load, after `0b`, after `0f`, and during `GXL CPU setup`. The boot that reached `=>` still read sector `0x142` as `0xf8` against `0x7e`. A 16-block write there printed `16 blocks written: OK`, and the read-back of sector `0x151` matched all 512 bytes. Sector `0x161` differed (`0x49` on the eMMC, `0x9f` on the card). A 16-block write at sector `0x152` printed `16 blocks written: OK`, and the read-back matched all 512 bytes. Sector `0x171` differed (`0x43` on the eMMC, `0x1c` on the card). A 16-block write at sector `0x162` printed `16 blocks written: OK`, and the read-back matched all 512 bytes. Sector `0x181` differed (`0x5c` on the eMMC, `0xa4` on the card). A 16-block write at sector `0x172` printed `count 16 ...` and then a prompt, with no `blocks written` line. The read-back of sector `0x181` then matched all 512 bytes. The sector 0 splice printed `1 blocks written: OK`, and the read-back of the first 444 bytes matched. Two eMMC cold boots looped at `SIG CHK : 231` after the BL30 load. A later SD boot reached `=>`. Sector `0xAD` differs in 16 bytes, from byte `0x142` through `0x15f`. Sectors `0xAE` through `0xEB` matched all 31744 bytes. A one-block write of sector `0xAD` printed `1 blocks written: OK`, and the read-back matched all 512 bytes. A compare of sectors `0x81` through `0xEB` after that write printed `Total of 54784 byte(s) were the same`. Two later eMMC cold boots loaded BL30 and then BL31 from eMMC at `0x20200` to `0x05100000`, and printed `SIG CHK : 231 for address 0x05100000` and `reset...`. A later SD boot reached `=>`. A compare of BL31 sectors `0x101` through `0x1C2` stopped at offset `0x1942`: eMMC `0x89`, card `0xdc`, `6466` bytes the same. That offset is sector `0x10D`, byte `0x142`. The dumps of sector `0x10D` differ in 16 bytes, from byte `0x142` through `0x15f`. A compare of sectors `0x10E` through `0x1C2` stopped at offset `0x2782`: eMMC `0x00`, card `0x35`, `10114` bytes the same. That offset is sector `0x121`, byte `0x182`. The dumps of sector `0x121` differ in 16 bytes, from byte `0x182` through `0x19f`. Those 16 eMMC bytes are `0x00`. Sectors `0x122` through `0x1C2` matched all 82432 bytes. One-block writes of sectors `0x10D` and `0x121` each printed `1 blocks written: OK`, and each read-back matched all 512 bytes. A compare of sectors `0x101` through `0x1C2` after those writes printed `Total of 99328 byte(s) were the same`. A compare of FIP header sectors `0x61` through `0x80` printed `Total of 16384 byte(s) were the same`. The gap sectors `0x1C3` through `0x1E0` matched all 15360 bytes. The BL33 compare of sectors `0x2A1` through `0x360` stopped at offset `0x9942`: eMMC `0xb4`, card `0x2c`, `39234` bytes the same. That offset is sector `0x2ED`, byte `0x142`. Sectors `0x1E1` through `0x2A0` and `0x361` through `0x790` matched their compare lengths. The dumps of sector `0x2ED` differ in 16 bytes, from byte `0x142` through `0x15f`. A compare of sectors `0x2EE` through `0x360` stopped at offset `0x5F42`: eMMC `0x94`, card `0xd2`, `24386` bytes the same. That offset is sector `0x31D`, byte `0x142`. The dumps of sector `0x31D` differ in 16 bytes, from byte `0x142` through `0x15f`. A compare of sectors `0x31E` through `0x360` stopped at offset `0x7F83`: eMMC `0x28`, card `0xd0`, `32643` bytes the same. That offset is sector `0x35D`, byte `0x183`. The dumps of sector `0x35D` differ in 15 bytes, from byte `0x183` through `0x19f`. Byte `0x182` matches. Sectors `0x35E` through `0x360` matched all 1536 bytes. Sectors `1` through `0x60` matched all 49152 bytes. Sectors `0x791` through `0x7A0` matched all 8192 bytes. Sectors `0xEC` through `0x100` matched all 10752 bytes. One-block writes of sectors `0x2ED`, `0x31D`, and `0x35D` each printed `1 blocks written: OK`, and each read-back matched all 512 bytes. A compare of sectors `0x2A1` through `0x360` after those writes printed `Total of 98304 byte(s) were the same`. Three eMMC boots, with the card removed and the pin 9 wire connected to nothing, each printed `EMMC:0` and loaded BL30, BL31, and BL33 from eMMC. BL33 size was `0x000b6000`. No `SIG CHK` line. The first boot stopped after mark `0b`. The second boot printed marks `16` and `17`, then `D`, then a synchronous abort: `esr 0x96000210`, `far 0x8`, `elr 0x10295f8`, `x0` `0`. The handler printed `System reset not supported`. The third boot printed the `p212` banner, `1 GiB`, `Hit any key to stop autoboot`, and `=>`. At that prompt, `mmc dev 2` selected `mmc2`, `mmc info` printed `mmc@74000`, name `8WPD3R`, user capacity `7.3 GiB`, `bootcmd=run distro_bootcmd`, and `boot_targets=mmc2 mmc1`. The pin 9 wire was still on the pad and connected to nothing. `part list mmc 2` printed `Partition Type: DOS`. Partition 1 starts at sector `8192`, size `524288`, type `0c Boot`. Partition 2 is extended. Logical partitions 5 through 9 are type `83`. The UUID prefix is `dad6aa39`. No partition name is printed. `ls mmc 2:1` printed `cmdline-a.txt`, `cmdline-b.txt`, `cmdline.txt`, `extlinux/`, `extlinux.conf`, `initrd`, `initrd-b`, `meson-gxl-s905x-p212.dtb`, `slot`, `vmlinuz`, and `vmlinuz-b`. The count was `10 file(s), 1 dir(s)`. `ls mmc 2:1 extlinux` printed `./`, `../`, and `extlinux.conf` of 589 bytes. The count was `1 file(s), 2 dir(s)`. `test -e mmc 2:1 /extlinux/extlinux.conf` returned 0. The `/boot` copy returned 1. Both `extlinux.conf` copies matched all 589 bytes. The default label is `slot-a`. The console is `ttyAML0,115200n8`. The FDT line is `/meson-gxl-s905x-p212.dtb`. `slot` is `a` followed by a newline. `fstype` of partitions 5 through 9 printed no type name. `mmc dev 1` printed `Card did not respond to voltage select! : -110`. The following `mmc dev 2` printed no result line. A later eMMC boot with no key printed `Scanning mmc 2:1...`, `Found /extlinux/extlinux.conf`, `1: slot-a`, and `Retrieving file: /vmlinuz`, then a new ROM banner. Board id printed 8, then 6. `sysboot mmc 2:1 any 08000000 /extlinux/extlinux.conf` then printed `Moving Image from 0x8080000 to 0x8200000, end=0xb330000`. `Loading Ramdisk` and `Starting kernel` are absent. A later boot set `kernel_addr_r` to `08200000`. `sysboot` printed no `Moving Image` line. It printed `## Flattened Device Tree blob at 08008000`, `Booting using the fdt blob at 0x8008000`, and `Loading Ramdisk to 3b430000, end 3cf2d137 ...`. The `OK` after that line is absent. A later boot kept `kernel_addr_r` at `08200000` and set `initrd_high` to 16 `f` digits. `Loading Ramdisk` was absent. `sysboot` printed `Loading Device Tree to 000000003cf21000, end 000000003cf2de62 ... OK`, then `fdt_find_or_add_subnode: memory: FDT_ERR_BADSTRUCTURE`, `ERROR: arch-specific fdt fixup failed`, `FDT creation failed!`, and `resetting ...`. `Starting kernel` is absent. The ramdisk line in that log is followed on the same line by a new ROM banner. Later eMMC boots reset at different places. Two printed the model line and the next line is a new ROM banner. One printed `Retrieving file: /extlinux/extlinux.conf` and the next line is a new ROM banner. One aborted after mark `34`: `esr 0x02000000`, relocated `elr 0x3ff7dff0`, code word `e906027f`, then `Resetting CPU`. Two stopped after mark `0b` and the next line is a new ROM banner. Two stopped at `[BL31]: GXL CPU setup!` and the next line is a new ROM banner. One printed the model line, then a PC alignment abort at `0x500d430690b9bce5`, then `System reset not supported`. One reached `=>`, accepted `setenv kernel_addr_r 08200000`, and the next line is a new ROM banner. One stopped during `Loading Environment from nowhere...` and the next line is a new ROM banner. Boots that reached `N` printed `N 00000000`. The mark image has no `amlogic_wdt` driver. A later boot printed `Using Device Tree in place at 0000000008008000` and `Starting kernel ...`. No kernel line and no new ROM banner follow. A later prompt printed `c11098d0: 00000000`. One `sysboot` then printed `bad MBR sector signature 0x0e30` 124 times, then read the config, `/vmlinuz`, `/initrd`, and the DTB. Every printed signature was `0x0e30`. A valid DOS signature is `55 aa`. That boot printed `Starting kernel ...`, then a synchronous abort: `esr 0x96000004`, `far 0x8b4e0000c206dd08`, relocated `elr 0x3ff7eb38`, `x20 0x8b4e0000c206dc90`, instruction `f9403e81`. The load is `ldr x1, [x20, #0x78]`. Offset `0x78` is `sibling_node` in `struct udevice`. `Starting kernel` is printed before `dm_remove_devices_active`. U-Boot then printed `Resetting CPU`, `bl31 reboot reason: 0xd`, and a new ROM banner. The following boot scanned without a key and the log ends at `Retrieving file: /vmlinuz`. A later prompt read eMMC sector 0. `mmc read` printed `1 blocks read: OK`. Bytes `0x1fe` and `0x1ff` are `55 aa`. A later read of sector `532480` printed `1 blocks read: OK`, and bytes `0x1fe` and `0x1ff` of that sector are `55 aa`. A later read of sector `796673` printed `1 blocks read: OK`, and those two bytes are `55 aa`. Later reads of sectors `6039554`, `6303747`, and `11546628` each printed `1 blocks read: OK`, and bytes `0x1fe` and `0x1ff` of those sectors are `55 aa`. The same prompt printed `c11098d0: 00000000`. `sysboot` with `kernel_addr_r` at `08200000` and both high addresses set to 16 `f` digits printed no `bad MBR` line, printed `Using Device Tree in place at 0000000008008000`, and printed `Starting kernel ...`. No abort line, no kernel line, and no new ROM banner follow. The next line is a new `GXL:BL1`. No `Resetting CPU` line and no `bl31 reboot reason` line are between them. The following boot printed `N 00000000`, marks through `34`, board id 7, and `=>`. Four later `load` commands printed no byte count, and the next line of each was a new `GXL:BL1`. One of them was the DTB. The file ends on `load mmc 2:1 08200000 /vmlinuz` with no result line. The operator power-cycled those ROM banners. A later prompt printed `out of memory` twice, `Adding partition for mmc@74000.blk:1 failed`, and `Card did not respond to voltage select! : -110`. Pin 9 was then unsoldered. A later prompt printed `Bus Speed: 40000000`, `Mode: MMC High Speed (52MHz)`, and `Bus Width: 8-bit`. `load` of the DTB printed `40547 bytes read`. `load` of `/initrd` printed `28299575 bytes read in 794 ms (34 MiB/s)`. The earlier file ended on `load mmc 2:1 08200000 /vmlinuz` with no result line. A later prompt loaded the DTB (`40547 bytes read` in 3 ms). `load mmc 2:1 13000000 /initrd` printed no byte count. Later boots stopped at `[BL31]: GXL CPU setup!` and after mark `0b`. A later prompt printed `Bus Speed: 40000000` again. `size mmc 2:1 /vmlinux` left `filesize` unset. `size mmc 2:1 /vmlinuz` set `filesize=2f26a00`. `size mmc 2:1 /initrd` set `filesize=1afd137`. Those are the `ls` sizes. `mmc read` of 1, 16, 256, and 2048 blocks at sector `0x2000` each printed `blocks read: OK`. `load` of 1 MiB of `/initrd` printed `1048576 bytes read in 29 ms (34.5 MiB/s)`. Ten more 1 MiB loads returned. The file ends on `load mmc 2:1 13a00000 /initrd 100000 a00000` with no byte count. Do not type into that line. The installed node is
size `0x800`. The image deletes HS200, keeps 1.8 V DDR, caps the clock
at 50 MHz, leaves `VDDIO_BOOT` at 1.8 V, and deletes `linux,cma`
(T-0134). The vendor node measured above stays size `0x2000`. `JANUS_BOOT` starts
at 4 MiB. The slot layout is checked against 7456 MiB. The Le Potato
FIP and `meson-gxl-s905x-libretech-cc.dtb` stay on that board. *24*
stays "not tested". The
lab write procedure for a later image is
`misc/tv-boxes/gxl-tv-flash.md`.

## 6. Network and radio

`eth0` is the DesignWare MAC at `0xc9410000`. The stored compatible
string is `amlogic, gxbb-rmii-dwmac` and `phy-mode` is `rmii` on both.
With no cable the interface stays `NO-CARRIER`. Both kernel logs say
`internal phy` and `PHY ID 01814400 at 8`. The MAC on the command line
comes from the `mac` key. `ethaddr` in the env is the same placeholder
on both units and is not that address.

The `sd` host and the `sdio` host are different devices. With one SD
card inserted in each unit, both kernels enumerate it on `sd` as
`mmcblk1`: high speed, 50 MHz, 4-bit, address `aaaa`, name `SD32G`,
29.7 GiB, partitions `p1` `p2` `p3`. The stored host `f_max` is 100 MHz.
The card in these captures links at 50 MHz. FAT and UDF mounts of those
partitions fail on both. That card is the SD slot. It is the same on
both units.

The SDIO host stays different with that card inserted. The stored host
allows 200 MHz and UHS modes. The Bestv kernel enumerates a high-speed
SDIO card at `d0070000.sdio`, address `0001`, 50 MHz, 4-bit, after
`card claims to support voltages below defined range`. `8189fs` then fails
to link until `cfg80211` is loaded. The module that stays loaded is
`rtl8189fs v4.3.24.3_18928.20160808`. It reports `CHIP TYPE: RTL8188F`,
`CHIP_8188F_Normal_Chip_SMIC_B_CUT_1T1R`, and `module init ret=0`. It
registers `wlan0` and `p2p0`. The radio MAC is per unit. The S65 kernel
log shows SDIO timeouts on commands 52, 8, 5, 55, and 1, and no
`8189fs` and no `wlan0`. Both `system` partitions contain `8189fs.ko`.
The S65 partition also contains `wlan_mt76x8_sdio.ko`. The stored
`aml_wifi` node is `okay` on both. The profile leaves the radio
undeclared. The S65 image must not depend on Wi-Fi.

This Bestv log probes xHCI at `0xc9000000` (bus 1 has two ports; bus 2
has none) and DWC2 at `0xc9100000`, and that probe says host only. The
paired S65 log ends during the SD mount, before those lines. An earlier
S65 log printed the same two addresses. The stored USB PHY nodes match,
as §3 lists.

## 7. What a later boot has to satisfy

A Janus image that boots on these units and answers on this serial port
has to meet the measured chain above.

* The boot ROM on these units loads the FIP from the eMMC offsets in §2.
  The Le Potato FIP at sector 1 is not that layout. The installed FIP
  ciphertext differs between the units. `boot0` and `boot1` repeat the
  first 4 MiB of that unit's user area.
* The installed U-Boot can `bootm` an Android image from the `boot`
  partition and can `booti` an arm64 Image from memory. It can
  `fatload` and `tftpboot`. It has no `ext4load`. `storeargs` writes
  `console=ttyS0,115200` from `initargs`. The Android header cmdline is
  empty.
* The kernel is the `aarch64` Janus kernel. The stock kernel is the
  32-bit 3.14 tree. BL31 already enters U-Boot in 64-bit mode.
* The device tree has to describe the UART at `0xc81004c0` (size `0x18`)
  and the eMMC host at `0xd0074000` (size `0x2000`). The stored eMMC
  port the stock kernel applied has `f_max` 50 MHz, `ocr_avail`
  `0x200080`, `MMC_CAP_1_8V_DDR`, and running `caps2` 0. The stock index-0
  trees match on that UART, that eMMC host, the SDIO host at
  `0xd0070000`, and the RMII MAC at `0xc9410000`. They differ on LEDs,
  the keypad, the IR LED, `bootfiles`, and one unify key.
  `gxl_p211_1g` is the multi-DTB selector, not a mainline file name.
  `meson-gxl-s905x-libretech-cc.dtb` is the Le Potato tree.
* The console parameter has to name the device node created by the
  driver in that image. Stock Linux creates `ttyS0`. Mainline Meson
  UART creates `ttyAML0`. Keeping `storeboot` keeps the stock name.
* The user area is 7456 MiB and ends at `0x1d2000000`. The shared `boot`
  partition is 32 MiB at `0x54c00000`. The bytes after `params` are not
  the same on the two units. `data` on each unit ends at the end of the
  user area.
* RAM and CMA stay unset in the profile. Both lab units report 1024 MB
  of DDR3. The running `reg` is 896 MiB and is not in the stored
  `dt.img`. `linux,usable-memory` in that file is 16 bytes on both
  units: `0x100000` and `0x3ff00000`. Other RAM sizes of the same
  printed names exist.

This file does not choose which of those shapes the image uses, and it
does not choose a flash procedure.
