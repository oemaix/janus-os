# Flashing a Janus image onto the Bestv R3300-L and the Jiesai S65

| Field | Value |
|-------|-------|
| Status | Bestv eMMC now holds the v1070 FIP. The eMMC boot of that write is not logged. Recovery is §9 |
| Date | 2026-12-13 |
| Boards | `bestv-r3300-l`, `jiesai-s65` |
| Measured hardware | `misc/tv-boxes/gxl-tv-board-spec.md` |
| Image decision | `misc/tv-boxes/gxl-tv-profile-gap.md` |

This file is how to write one finished raw image into the eMMC user
area of either lab unit, and how to leave the Bestv loop in §9. It is
not part of the definition suite. It adds no requirement. The image is
the D-0088 disk: `u-boot.gxl.sd.bin` at sector 1, `JANUS_BOOT` at 4
MiB, and a slot layout that has to fit 7456 MiB (*10* §3.9,
FR-STB-007). The signed BL2 in that file is the p212 BL2
`gxl gc3c9a84` with the ACS DDR clock at 792 MHz (T-0137). p212 BL30
accepts chip id `0xc0` (T-0138). The flash steps stay in this file. *24* stays
"not tested" until a Janus userspace has booted.

The Bestv unit was written with the older image, whose BL2 is
`gxl gc3c9a84`. That pass is §9. The commands and the disk map come
from the captures. Where a step depends on a tool the captures never
invoked, the step says so and stops.

The file to write is that image, called `disk.img` below. Sector 0 is
the DOS table. The FIP occupies the rest of the first 4 MiB. The
partitions start at 4 MiB. The S65 dump runs `gxl gd63f2e8`. Both
dumps carry an ACS `ddrs_` set of version 3 and length `0x338`. The
p212 set is version 2 and length `0x180`. A training miss never prints
U-Boot. On the Bestv unit the 912 MHz BL2 failed AddrBus. The 792 MHz
BL2 passed AddrBus and then BL30 reset on `Wrong chip c0`. With the
chip check, U-Boot printed `<debug_uart>`, `F`, and `fdtdec_setup`
through `d8` and `initf_upl`. The header words matched the file.
The scan inside `initf_dm` printed `A rsa_mod_exp` and `chosen` at offset `00000290` with `z`, `l`, and `b`. On the card that writes 0 to the GX watchdog, `board_init_f` printed `P 00000000 03ff7e30`, `W 01205dbf`, `M 00205dbf`, and `N 00000000`. The addresses were `01098b80 010a2dc8 010acd40`. The BL33 log size was `0x000b7e00`. Board id printed 6 and 7. One boot aborted after `w` on `root_driver` (`esr 0x96000000`, `far 0xccfb0000a82b0000`). The other aborted after `s` on `fixed_factor_clock` (`esr 0x96000010`, `far 0x79f912c8`). Both then printed `System reset not supported` (T-0146, T-0147, T-0148, T-0149, T-0150, T-0151, T-0152, T-0153, T-0154, T-0155, T-0156, T-0157, T-0158, T-0159, T-0160, T-0161, T-0162, T-0163, T-0164, T-0165, T-0166). The clean card printed `N 00000000` and then stopped. Both boots were board id 6. The BL33 log size was `0x000b5e00`. There was no abort, no reset, and no banner. The mark card printed `01` through `34`, the `p212` banner, and `1 GiB`. One boot with a key printed `=>`. Two boots without a key stopped at `Card did not respond to voltage select! : -110`. Later boots of that card stopped after `0b`, after the model line, and in an abort at `0x3ffe970` (`esr 0x02000000`, T-0167). One prompt read 1953 SD blocks, selected `mmc2`, and did not return from `mmc write` of 1952 blocks at eMMC sector 1. Sector 0 was not written. Two eMMC reads of sector 1 match: `7a168382deeba2c064f26e72296c6569` then `@AML`. The mark image starts `786ff96c80a76a159fb47bf1e68df111`. The stock dump starts `bcd959ea63597ceabe6f959f145e9d48`. The mark write did not replace sector 1. Sector 2 compared equal and is shared padding. Sector `0x100` starts `0xd1` on the eMMC and `0x61` in the mark image. Sector `0x7A0` starts `0xbb` on the eMMC and `0x34` in the mark image. A one-block write of sector 1 then printed `1 blocks written: OK`, and the read-back matched all 512 bytes. A two-block write at sector `0x100` printed `2 blocks written: OK`, and the read-back of that sector matched all 512 bytes. A 16-block write at sector `0x791` printed `16 blocks written: OK`, and the read-back of sector `0x7A0` matched all 512 bytes. Sector `0x141` differed (`0x5f` on the eMMC, `0x9b` on the card). A 64-block write at sector `0x102` printed `64 blocks written: OK`, and the read-back matched all 512 bytes. Sector `0x1C1` differed (`0xac` on the eMMC, `0x32` on the card). A 128-block write at sector `0x142` printed no result line. The next SD boot aborted once after `0f` at `0x3ffbe00` (`esr 0x02000000`). A later boot reached `=>`. Sector `0x142` then differed: eMMC `0xf8`, card `0x7e`. Sector `0x1C1` still differed (`0xac` on the eMMC, `0x32` on the card). A following 64-block write at sector `0x142` printed no result line. Four later SD boots stopped during environment load, after `0b`, after `0f`, and during `GXL CPU setup`. The boot that reached `=>` still read sector `0x142` as `0xf8` against `0x7e`. A 16-block write there printed `16 blocks written: OK`, and the read-back of sector `0x151` matched all 512 bytes. Sector `0x161` differed (`0x49` on the eMMC, `0x9f` on the card). A 16-block write at sector `0x152` printed `16 blocks written: OK`, and the read-back matched all 512 bytes. Sector `0x171` differed (`0x43` on the eMMC, `0x1c` on the card). A 16-block write at sector `0x162` printed `16 blocks written: OK`, and the read-back matched all 512 bytes. Sector `0x181` differed (`0x5c` on the eMMC, `0xa4` on the card). A 16-block write at sector `0x172` printed `count 16 ...` and then a prompt, with no `blocks written` line. The read-back of sector `0x181` then matched all 512 bytes. The sector 0 splice printed `1 blocks written: OK`, and the read-back of the first 444 bytes matched. Two eMMC cold boots looped at `SIG CHK : 231` after the BL30 load. A later SD boot reached `=>`. Sector `0xAD` differs in 16 bytes, from byte `0x142` through `0x15f`. Sectors `0xAE` through `0xEB` matched all 31744 bytes. A one-block write of sector `0xAD` printed `1 blocks written: OK`, and the read-back matched all 512 bytes. A compare of sectors `0x81` through `0xEB` after that write printed `Total of 54784 byte(s) were the same`. Two later eMMC cold boots loaded BL30 and then BL31 from eMMC at `0x20200` to `0x05100000`, and printed `SIG CHK : 231 for address 0x05100000` and `reset...`. A later SD boot reached `=>`. A compare of BL31 sectors `0x101` through `0x1C2` stopped at offset `0x1942`: eMMC `0x89`, card `0xdc`, `6466` bytes the same. That offset is sector `0x10D`, byte `0x142`. The dumps of sector `0x10D` differ in 16 bytes, from byte `0x142` through `0x15f`. A compare of sectors `0x10E` through `0x1C2` stopped at offset `0x2782`: eMMC `0x00`, card `0x35`, `10114` bytes the same. That offset is sector `0x121`, byte `0x182`. The dumps of sector `0x121` differ in 16 bytes, from byte `0x182` through `0x19f`. Those 16 eMMC bytes are `0x00`. Sectors `0x122` through `0x1C2` matched all 82432 bytes. One-block writes of sectors `0x10D` and `0x121` each printed `1 blocks written: OK`, and each read-back matched all 512 bytes. A compare of sectors `0x101` through `0x1C2` after those writes printed `Total of 99328 byte(s) were the same`. A compare of FIP header sectors `0x61` through `0x80` printed `Total of 16384 byte(s) were the same`. The gap sectors `0x1C3` through `0x1E0` matched all 15360 bytes. The BL33 compare of sectors `0x2A1` through `0x360` stopped at offset `0x9942`: eMMC `0xb4`, card `0x2c`, `39234` bytes the same. That offset is sector `0x2ED`, byte `0x142`. Sectors `0x1E1` through `0x2A0` and `0x361` through `0x790` matched their compare lengths. The dumps of sector `0x2ED` differ in 16 bytes, from byte `0x142` through `0x15f`. A compare of sectors `0x2EE` through `0x360` stopped at offset `0x5F42`: eMMC `0x94`, card `0xd2`, `24386` bytes the same. That offset is sector `0x31D`, byte `0x142`. The dumps of sector `0x31D` differ in 16 bytes, from byte `0x142` through `0x15f`. A compare of sectors `0x31E` through `0x360` stopped at offset `0x7F83`: eMMC `0x28`, card `0xd0`, `32643` bytes the same. That offset is sector `0x35D`, byte `0x183`. The dumps of sector `0x35D` differ in 15 bytes, from byte `0x183` through `0x19f`. Byte `0x182` matches. Sectors `0x35E` through `0x360` matched all 1536 bytes. Sectors `1` through `0x60` matched all 49152 bytes. Sectors `0x791` through `0x7A0` matched all 8192 bytes. Sectors `0xEC` through `0x100` matched all 10752 bytes. One-block writes of sectors `0x2ED`, `0x31D`, and `0x35D` each printed `1 blocks written: OK`, and each read-back matched all 512 bytes. A compare of sectors `0x2A1` through `0x360` after those writes printed `Total of 98304 byte(s) were the same`. Three eMMC boots, with the card removed and the pin 9 wire connected to nothing, each printed `EMMC:0` and loaded BL30, BL31, and BL33 from eMMC. BL33 size was `0x000b6000`. No `SIG CHK` line. The first boot stopped after mark `0b`. The second boot printed marks `16` and `17`, then `D`, then a synchronous abort: `esr 0x96000210`, `far 0x8`, `elr 0x10295f8`, `x0` `0`. The handler printed `System reset not supported`. The third boot printed the `p212` banner, `1 GiB`, `Hit any key to stop autoboot`, and `=>`. At that prompt, `mmc dev 2` selected `mmc2`, `mmc info` printed `mmc@74000`, name `8WPD3R`, user capacity `7.3 GiB`, `bootcmd=run distro_bootcmd`, and `boot_targets=mmc2 mmc1`. The pin 9 wire was still on the pad and connected to nothing. `part list mmc 2` printed `Partition Type: DOS`. Partition 1 starts at sector `8192`, size `524288`, type `0c Boot`. Partition 2 is extended. Logical partitions 5 through 9 are type `83`. The UUID prefix is `dad6aa39`. No partition name is printed. `ls mmc 2:1` printed `cmdline-a.txt`, `cmdline-b.txt`, `cmdline.txt`, `extlinux/`, `extlinux.conf`, `initrd`, `initrd-b`, `meson-gxl-s905x-p212.dtb`, `slot`, `vmlinuz`, and `vmlinuz-b`. The count was `10 file(s), 1 dir(s)`. `ls mmc 2:1 extlinux` printed `./`, `../`, and `extlinux.conf` of 589 bytes. The count was `1 file(s), 2 dir(s)`. `test -e mmc 2:1 /extlinux/extlinux.conf` returned 0. The `/boot` copy returned 1. Both `extlinux.conf` copies matched all 589 bytes. The default label is `slot-a`. The console is `ttyAML0,115200n8`. The FDT line is `/meson-gxl-s905x-p212.dtb`. `slot` is `a` followed by a newline. `fstype` of partitions 5 through 9 printed no type name. `mmc dev 1` printed `Card did not respond to voltage select! : -110`. The following `mmc dev 2` printed no result line. A later eMMC boot with no key printed `Scanning mmc 2:1...`, `Found /extlinux/extlinux.conf`, `1: slot-a`, and `Retrieving file: /vmlinuz`, then a new ROM banner. Board id printed 8, then 6. `sysboot mmc 2:1 any 08000000 /extlinux/extlinux.conf` then printed `Moving Image from 0x8080000 to 0x8200000, end=0xb330000`. `Loading Ramdisk` and `Starting kernel` are absent. A later boot set `kernel_addr_r` to `08200000`. `sysboot` printed no `Moving Image` line. It printed `## Flattened Device Tree blob at 08008000`, `Booting using the fdt blob at 0x8008000`, and `Loading Ramdisk to 3b430000, end 3cf2d137 ...`. The `OK` after that line is absent. A later boot kept `kernel_addr_r` at `08200000` and set `initrd_high` to 16 `f` digits. `Loading Ramdisk` was absent. `sysboot` printed `Loading Device Tree to 000000003cf21000, end 000000003cf2de62 ... OK`, then `fdt_find_or_add_subnode: memory: FDT_ERR_BADSTRUCTURE`, `ERROR: arch-specific fdt fixup failed`, `FDT creation failed!`, and `resetting ...`. `Starting kernel` is absent. The ramdisk line in that log is followed on the same line by a new ROM banner. Later eMMC boots reset at different places. Two printed the model line and the next line is a new ROM banner. One printed `Retrieving file: /extlinux/extlinux.conf` and the next line is a new ROM banner. One aborted after mark `34`: `esr 0x02000000`, relocated `elr 0x3ff7dff0`, code word `e906027f`, then `Resetting CPU`. Two stopped after mark `0b` and the next line is a new ROM banner. Two stopped at `[BL31]: GXL CPU setup!` and the next line is a new ROM banner. One printed the model line, then a PC alignment abort at `0x500d430690b9bce5`, then `System reset not supported`. One reached `=>`, accepted `setenv kernel_addr_r 08200000`, and the next line is a new ROM banner. One stopped during `Loading Environment from nowhere...` and the next line is a new ROM banner. Boots that reached `N` printed `N 00000000`. The mark image has no `amlogic_wdt` driver. A later boot printed `Using Device Tree in place at 0000000008008000` and `Starting kernel ...`. No kernel line and no new ROM banner follow. A later prompt printed `c11098d0: 00000000`. One `sysboot` then printed `bad MBR sector signature 0x0e30` 124 times, then read the config, `/vmlinuz`, `/initrd`, and the DTB. Every printed signature was `0x0e30`. A valid DOS signature is `55 aa`. That boot printed `Starting kernel ...`, then a synchronous abort: `esr 0x96000004`, `far 0x8b4e0000c206dd08`, relocated `elr 0x3ff7eb38`, `x20 0x8b4e0000c206dc90`, instruction `f9403e81`. The load is `ldr x1, [x20, #0x78]`. Offset `0x78` is `sibling_node` in `struct udevice`. `Starting kernel` is printed before `dm_remove_devices_active`. U-Boot then printed `Resetting CPU`, `bl31 reboot reason: 0xd`, and a new ROM banner. The following boot scanned without a key and the log ends at `Retrieving file: /vmlinuz`. A later prompt read eMMC sector 0. `mmc read` printed `1 blocks read: OK`. Bytes `0x1fe` and `0x1ff` are `55 aa`. A later read of sector `532480` printed `1 blocks read: OK`, and bytes `0x1fe` and `0x1ff` of that sector are `55 aa`. A later read of sector `796673` printed `1 blocks read: OK`, and those two bytes are `55 aa`. Later reads of sectors `6039554`, `6303747`, and `11546628` each printed `1 blocks read: OK`, and bytes `0x1fe` and `0x1ff` of those sectors are `55 aa`. The same prompt printed `c11098d0: 00000000`. `sysboot` with `kernel_addr_r` at `08200000` and both high addresses set to 16 `f` digits printed no `bad MBR` line, printed `Using Device Tree in place at 0000000008008000`, and printed `Starting kernel ...`. No abort line, no kernel line, and no new ROM banner follow. The next line is a new `GXL:BL1`. No `Resetting CPU` line and no `bl31 reboot reason` line are between them. The following boot printed `N 00000000`, marks through `34`, board id 7, and `=>`. Four later `load` commands printed no byte count, and the next line of each was a new `GXL:BL1`. One of them was the DTB. The file ends on `load mmc 2:1 08200000 /vmlinuz` with no result line. The operator power-cycled those ROM banners. A later prompt printed `out of memory` twice, `Adding partition for mmc@74000.blk:1 failed`, and `Card did not respond to voltage select! : -110`. Pin 9 was then unsoldered. A later prompt printed `Bus Speed: 40000000`, `Mode: MMC High Speed (52MHz)`, and `Bus Width: 8-bit`. `load` of the DTB printed `40547 bytes read`. `load` of `/initrd` printed `28299575 bytes read in 794 ms (34 MiB/s)`. The file ends on `load mmc 2:1 08200000 /vmlinuz` with no result line. None of those stops is a measured failure of the partitions.

## 1. Why this is a different write from a Pi or Le Potato

On a Pi or on Le Potato the boot medium is the card you hold. The
image is written on a PC, then the card is inserted. These two units
boot from a soldered eMMC. The mask ROM line on a normal boot is
`EMMC:0`: the user area, not `boot0`. There is no card to swap for
the system disk.

The SD slot is a second device. With a card inserted, Linux on both
units enumerates it as `mmcblk1`. Stock U-Boot on both units times out
`cmd8` and `cmd55` on port B during the same boot, so that loader
does not see the card. The write that matches the captures is from
the stock Linux shell, which sees both `mmcblk0` and `mmcblk1`.

The running root is a ramfs (`rootfstype=ramfs`, mount `rootfs /`).
The shell can overwrite the user area and stay up until reboot. After
reboot, that shell exists only if the installed loader can start it
again.

DRAM is 1 GiB. A full user image is 7.28 GiB and does not fit in RAM,
so this procedure streams from the SD card. It does not `fatload` the
image in U-Boot.

## 2. What the ROM does when the eMMC header fails

A slow S65 power-on printed this mask-ROM line before the eMMC read
succeeded:

```text
GXL:BL1:9ac50e:bb16dc;FEAT:ADFD318C:0;POC:3;RCY:0;EMMC:0;READ:1000;READ:800;READ:800;SD:0;READ:0;CHK:A7;USB:8;LOOP:1;EMMC:0;READ:0;0.0;CHK:0;
```

`POC:3` is the boot-pin value on both units. On that pass the ROM
touched the SD slot (`SD:0`, checksum `A7` on a card that is not a
boot disk) and USB (`USB:8`, no burn cable) and then looped back to
the eMMC. That is the only captured evidence of a fallback. This lab
has not booted an SD card from the ROM, and it has not finished a USB
burn.

`boot0` and `boot1` are a copy of that unit's first 4 MiB. The
successful loads in the captures come from the user area. This
procedure does not write `mmcblk0boot0`, `mmcblk0boot1`, or
`mmcblk0rpmb`.

## 3. Bytes the image must not be copied onto

| Region | Where | What to do |
|--------|-------|------------|
| User area | `/dev/block/mmcblk0`, 15269888 × 512 bytes, 7818182656 bytes | The only target |
| First 4 MiB | bytes `0` through `0x3fffff` | Stock FIP. Write this last, in the same sitting, and only after the rest of the image is on the card |
| Key range | LBA `0x12020` through `0x12220` inclusive, 513 × 512 bytes, byte `0x2404000` | Save it per unit. It holds the `mac` and `usid` keys. Do not write it back on top of the new image |
| `boot0`, `boot1`, RPMB | separate devices | Leave them |

The key range sits 16 KiB after the start of `reserved` (`0x2400000`).
A Janus `JANUS_BOOT` that starts at 4 MiB and is 256 MiB covers that
offset. Copying the keys back after the write would punch a hole in
that filesystem. Keep the key file offline. Before the write, also
save `cat /proc/cmdline` onto the SD card so the `mac=` and
`androidboot.serialno=` tokens are on paper the image does not
contain. The two units have different keys. Do not exchange the files.

The Bestv eMMC name is `8WPD3R`. The S65 name is `BAH38G`. The image
is the same file. The key file is not.

## 4. Files on the SD card

Use a card of at least 32 GiB, with one ext4 partition. FAT32 stops at
a 4 GiB file. The stock user area is 7818182656 bytes, and a slotted
Janus image is larger than 4 GiB as well. The stock kernel mounts
ext4. U-Boot on these units has no `ext4load`, and this procedure does
not need it.

The card has to hold two files at once:

| File | Size | Role |
|------|------|------|
| `stock-user.img` | 7818182656 bytes | Same-day copy of this unit's user area. The way back, and only while the ramfs shell is still running |
| `disk.img` | at most 7818182656 bytes | Finished Janus user-area image, FIP in the first 4 MiB |

The repo already has dumps under `misc/tv-boxes/dumps/`. The abort
file is the copy taken on the day of the write. A 29.7 GiB card, the
size Linux reported for the lab card, holds both.

On the PC, identify the SD card before creating the filesystem. The
command below assumes that card is already partitioned and that
`/dev/sdX1` is the partition you mean:

```sh
mkfs.ext4 -L JANUS_FLASH /dev/sdX1
```

Copy `disk.img` on the PC. `stock-user.img` is taken from the board in
section 6, so the file matches the card you are about to overwrite.

## 5. Rehearse the serial prompt

The header that answered on the Bestv unit is 3.3 V TTL, 115200 8N1.
`screen /dev/ttyUSB0 115200` reached `root@p201_iptv`. This rehearsal
is the stock loader, before any write. The countdown prints `1`, then
`0`. The window is about one second. The prompt is `gxl_p211_v1#`.
After section 6 step 7 that banner is gone. Section 7 is the p212
line.

1. Power on with the serial adapter connected.
2. Press a key when `Hit any key to stop autoboot` appears.
3. At `gxl_p211_v1#`, run `run storeboot`. The unit continues into the
   stock system.

Stop there. Both help lists include `update` (v2 USB burning),
`usb_burn`, `usb_update`, `sdc_burn`, and `sdc_update`. Those commands
burn an Amlogic package. `disk.img` is not that package. This lab has
not run them. Do not run them as part of this write.

`help` on both builds also includes `fatload`, `tftpboot`, `mmc`,
`amlmmc`, and `store`. None of those is the write below. U-Boot does
not see the SD card in the captures, and the image does not fit in
DRAM.

## 6. Write from the stock shell

The shell is `root@p201_iptv`. Root is the ramfs. These mounts use the
user area and have to be quiescent before the write:

| Both units | S65 only |
|------------|----------|
| `/system` (`/dev/block/system`, ext4, read-only) | `/bootfiles` (`/dev/block/bootfiles`, ext4, read-write) |
| `/cache`, `/data`, `/params` (ext4, read-write) | |

1. Insert the ext4 card. Confirm the block devices and the eMMC
   identity:

   ```sh
   ls -l /dev/mmcblk0 /dev/block/mmcblk0 /dev/mmcblk1 /dev/block/mmcblk1
   cat /sys/block/mmcblk0/size
   cat /sys/block/mmcblk0/device/name
   cat /proc/partitions
   ```

   `mmcblk0` size is `15269888`. The name is `8WPD3R` on the Bestv
   unit and `BAH38G` on the S65. `mmcblk1` is the SD card. If
   `mmcblk1` is absent, stop. If `dd` does not accept `bs`, `skip`,
   `seek`, and `count`, stop. The captures never ran `dd`.

2. Mount the card. Android may expose the partition as
   `/dev/block/mmcblk1p1` rather than `/dev/mmcblk1p1`.

   ```sh
   mkdir -p /mnt/sd
   mount -t ext4 /dev/block/mmcblk1p1 /mnt/sd
   ls -l /mnt/sd/disk.img
   ```

   Refuse the write if `disk.img` is larger than 7818182656 bytes.

3. Save the way back and the keys for this unit. The key `count` is
   513 sectors because the kernel prints `lba_start:0x12020` and
   `lba_end:0x12220`, and this save includes the end sector.

   ```sh
   dd if=/dev/block/mmcblk0 of=/mnt/sd/stock-user.img bs=1048576
   dd if=/dev/block/mmcblk0 of=/mnt/sd/keys.bin bs=512 skip=73760 count=513
   cat /proc/cmdline > /mnt/sd/cmdline.txt
   sync
   ```

   `stock-user.img` has to be 7818182656 bytes before you continue.
   Leave the SD card mounted.

4. Quiesce the mounted user-area filesystems. The captures show
   `SysRq : Emergency Remount R/O` for `echo u > /proc/sysrq-trigger`.

   ```sh
   sync
   echo u > /proc/sysrq-trigger
   umount /system /cache /data /params
   umount /bootfiles
   sync
   ```

   On the Bestv unit, `umount /bootfiles` fails because that mount is
   absent. Continue only if `/system`, `/cache`, `/data`, and
   `/params` are unmounted. If a busy mount will not go, stop and
   reboot. The disk is still the stock disk.

5. Write everything except the FIP. This destroys the Amlogic map,
   including the MPT at byte `0x2400000` and the Android `boot`
   partition at `0x54c00000`. The stock FIP in the first 4 MiB is
   still the one the ROM loads. Do not reboot in the gap between this
   step and step 7. The ramfs shell is the last chance to put
   `stock-user.img` back.

   ```sh
   dd if=/mnt/sd/disk.img of=/dev/block/mmcblk0 bs=1048576 skip=4 seek=4
   sync
   ```

6. If that `dd` reports an error, put the stock user area back before
   you reboot:

   ```sh
   dd if=/mnt/sd/stock-user.img of=/dev/block/mmcblk0 bs=1048576
   sync
   ```

   Then reboot. The unit is back on the bytes you saved in step 3.
   Do not write the first 4 MiB of `disk.img`.

7. Write the FIP last. After this command the ROM will load whatever
   is in the first 4 MiB of `disk.img`.

   ```sh
   dd if=/mnt/sd/disk.img of=/dev/block/mmcblk0 bs=1048576 count=4
   sync
   ```

8. Reboot with `reboot`.

Do not restore `keys.bin` onto `mmcblk0`. Do not write `boot0`,
`boot1`, or RPMB.

## 7. After reboot

The serial line is still 115200 8N1. The adapter is the same header.
The Bestv unit has shown the AddrBus loop in §9. A Janus userspace
has not been seen.

A boot that reaches the Janus userspace is the first result that can
move *24* off "not tested". Record which unit, the eMMC name, and the
first lines through the kernel banner.

If U-Boot starts, the banner includes ` p212`. The countdown is about
two seconds and prints `Hit any key to stop autoboot`. Any key opens
`=>` before `bootcmd`. `bootcmd` is `run distro_bootcmd`. That scans
`mmc2` (the eMMC) and then `mmc1` (the SD slot) for
`/extlinux/extlinux.conf`. A scan that finds nothing returns to `=>`
on its own. `saveenv` does not keep a change. The environment is not
stored, and the next reset sets `boot_targets` back to `mmc2 mmc1`.
The kernel line, once that scan loads it, is
`console=ttyAML0,115200n8`. `ttyS0` and `gxl_p211_v1#` are the loader
this write replaced.

If the serial line repeats `gxl gc3c9a84`, `Board ID = 6`, `912MHz`,
and `AddrBus test failed!!!`, the published BL2 trained the wrong
DDR set and reset. The ROM checksum is 0, so this loop does not print
`SD:` or `USB:`. `boot0` is still the stock 4 MiB and is not consulted
while that checksum passes. Leave the loop with §9.

If the stock banner `gxl_p211_v1` appears and `imgread` fails,
`storeboot` runs `update` on its own:

```text
storeboot=if imgread kernel boot ${loadaddr}; then bootm ${loadaddr}; fi;run update;
```

That happens when the first 4 MiB is still the stock FIP and the
Android `boot` partition is already gone. It means step 7 did not run
and the unit was rebooted anyway. Power-cycle with a key ready, stop
autoboot, and do not leave it in `update`. Restoring the 7.28 GiB file
from that prompt is not a procedure this lab has run.

## 8. What this file leaves in place

`modules/boards/amlogic-tv.nix` and FR-STB-007 stay as they are. One
raw image covers both ids. The per-unit files are `stock-user.img`,
`keys.bin`, and `cmdline.txt`. The write is from the stock ramfs
shell. The signed BL2 inside `disk.img` is the p212 BL2 at 792 MHz (T-0137, T-0138). The Le
Potato FIP and an Amlogic burn package are not this procedure.

## 9. Bestv loop after the p212 BL2

Seen on the Bestv R3300-L after step 7 of an image whose BL2 prints
`gxl gc3c9a84`:

```text
Board ID = 6
set vcck to 1120 mv
set vddee to 1000 mv
DDR3 chl: Rank0+1 @ 912MHz - FAIL
DDR3 chl: Rank0 @ 912MHz - PASS
Rank0: 1024MB(auto)-2T-13
DataBus test pass!
AddrBus test failed!!!
```

The next line is `GXL:BL1` again, with `EMMC:0` and `CHK:0`. The stock
pass on this unit prints `gxl g64082aa`, `Board ID = 7, adc=532`,
1070 mV, `DDR3 chl: Rank0 @ 792MHz`, `1024MB(auto)-2T-11`, and
`AddrBus test pass!`.

The Janus partitions from step 5 can stay. Only the first 4 MiB has to
be replaced, and only after a loader that has passed AddrBus and BL30
is running. The rebuilt `u-boot.gxl.sd.bin` is that loader: p212 BL2
at 792 MHz (T-0137), p212 BL30 that accepts chip id `0xc0` (T-0138),
then the same mainline U-Boot. The eMMC still holds the 912 MHz BL2
until that write.

1. Power off. Write the whole recovery file onto a removable card,
   including its first sector. The two `dd` lines of the image install
   keep a foreign tail in sector 0. On this ROM that tail is a failed
   SD checksum. A card that is not a boot disk prints `CHK:A7`. A
   Bestv pass with pin 9 held to ground printed `EMMC:800`, `NAND:81`,
   `SD:0`, `READ:0`, `CHK:AA`, `USB:8`, and `LOOP`. `EMMC:800` is the
   masked eMMC. `NAND:81` is the empty NAND probe. `CHK:AA` is this
   card's sector 0, refused. `CHK:A7` is a missing `@AML` header.
   `CHK:AA` is a later refusal. `USB:8` is the ROM's device-port try
   in this loop. The Type-A receptacle is the host port. The micro-B
   receptacle is the candidate for that try. A USB stick is not the
   peer. Releasing pin 9 brings the eMMC back: the next power-on loads
   `gxl gc3c9a84`.

   With no card and pin 9 held, this ROM prints `SD:800` and `USB:8`
   and does not loop. `SD:800` is an empty slot. The `USB:8` in that
   line is where it waits. With the recovery file on the card, and
   again after sector 0 is zeroed, the line is `SD:0`, `READ:0`,
   `CHK:AA`. The zeroed card matches this unit's stock boot area
   through the signed BL2 (`0xC200` bytes). Those bytes pass `CHK:0`
   from the eMMC. This ROM's SD check still returns `AA`.

   Writing the same file from sector 1, so `@AML` sits at byte 16,
   still prints `CHK:AA`. This ROM does not start the stock Bestv blob
   from the SD slot.

   The signed p212 file does start from the slot. With pin 9 held, the
   line is `EMMC:800`, `SD:0`, `READ:0`, `0.0`, `CHK:0`, then
   `gxl gc3c9a84`, board id 6, 912 MHz, timing 13, and
   `AddrBus test failed!!!`. `tmp/p212-792.sd.bin` is that trainer with
   the ACS clock at 792. On this unit it printed `792MHz`, timing 11,
   `AddrBus test pass!`, loaded BL31, then `OPS=0xc2` and
   `Wrong chip c0`, and reset. The rails stayed 1120 mV and 1000 mV.
   Do not write that file again.

   `tmp/p212-792-c0.sd.bin` is that trainer with the BL30 compare
   changed so chip id `0xc0` continues (T-0138). On this unit it
   printed board id 7, `792MHz`, `AddrBus test pass!`, `Inits done`,
   `Error initializing runtime service opteed_fast`, then
   `<debug_uart>`, and stopped. The `opteed_fast` line is BL31 with no
   OP-TEE image. It continues. `<debug_uart>` is U-Boot. Do not write
   that file again.

   `tmp/p212-792-uart.sd.bin` keeps the BL2 UART programming. The DM
   probe does not rewrite the baud register and does not reset TX
   (T-0139). On this unit it printed `<debug_uart>`, then `F`, and
   stopped. `S` did not follow, so the stop is before the UART probe.
   Do not write that file again.

   `tmp/p212-792-trace.sd.bin` prints the name of each early init call
   before the call (T-0140). On this unit the names reached
   `fdtdec_setup` and stopped. `initf_upl` did not follow. Do not write
   that file again.

   `tmp/p212-792-fdt.sd.bin` marks the steps inside `fdtdec_setup`
   (T-0141). On this unit the marks reached `d5` and stopped. The
   addresses were `01097648 010a1888 010ab808`, the blob was
   `010ab808`, and the first word was `d00dfeed`. `d6` did not follow.
   Do not write that file again.

   `tmp/p212-792-hdr.sd.bin` prints `p`, the blob pointer, and ten
   header words inside `fdtdec_prepare_fdt`, and it does not call
   `fdt_check_header` (T-0142). On this unit those words matched the
   file header, `d6` through `d8` and `initf_upl` followed, and the
   names stopped at `initf_dm`. Do not write that file again.

   `tmp/p212-792-dm.sd.bin` marks the steps inside `initf_dm` (T-0143).
   On this unit the scan printed `n` and `bus@c8838000` and did not
   print `b` or `f0`. `bus@c8834000` had printed `f2` and `b`. Do not
   write that file again.

   `tmp/p212-792-bind.sd.bin` marks the bind path (T-0144). The early
   malloc pool is `0x8000`. On this unit `arm-pmu` printed `q`, `r`,
   `k`, `l`, and `b`, and did not print `t`. `psci` printed `k` and
   `l` and did not print `t` or `b`. The early malloc offsets were
   `0030` and `0108`. `alloc space exhausted` did not print. Do not
   write that file again.

   `tmp/p212-792-psci.sd.bin` prints the compatible string, and for
   `psci` the driver names, before the compare (T-0145). On this unit
   the addresses were `01097b90 010a1dc8 010abd50` and the header words
   were unchanged. The scan printed `s1` and `u` and did not print
   `v`. Do not write that file again.

   `tmp/p212-792-uclass.sd.bin` marks `uclass_get` for that bind
   (T-0146). On this unit the addresses were `01097dd8 010a2008
   010abf98` and the header words were unchanged. Root bind and
   `mod_exp_sw` returned (`v 0030`, `v 0108`). The `psci` node printed
   `N 002e` and `2` names through `mmc_bootdev`, then the CPU aborted
   (`esr 0x96000000`, `far 0x46442b334442642c`). The next lines were
   `5 007c` and `esr 0x96000021` with no new BL2 banner. Power off
   stops that loop. Do not write that file again.

   `tmp/p212-792-match.sd.bin` rejects an `of_match` pointer outside
   the loaded image (T-0147). On this unit the addresses were
   `01097e58 010a2088 010ac018` and the header words were unchanged.
   `psci` printed `3`, `t`, and `v 01e0`. `psci-sysreset` took uclass
   `007c` and `v 02b8`. The scan reached `mmc@72000`, printed `o`,
   `4`, and `b`, then aborted (`esr 0x96000210`, `far 0x5cf5`). The
   next lines were `5 007c` and `esr 0x96000021` with no new BL2
   banner. Power off stops that loop. Do not write that file again.

   `tmp/p212-792-scan.sd.bin` stops a node walk whose name is empty
   (T-0148). On this unit the addresses were `01097f28 010a2148
   010ac0e8` and the header words were unchanged. Three boots stopped
   with no reset loop, each at a different name. One boot printed `!`
   and `fb0ed070 22dc4eef` after `2 meson_gx_mmc`, then `2` and
   stopped. Do not write that file again.

   `tmp/p212-792-name.sd.bin` does not load a driver or uclass name
   outside the image (T-0149). On this unit the addresses were
   `01097f78 010a2188 010ac138` and the header words were unchanged.
   After `L clk` it printed `L` and `!` with instruction words `0x78`
   bytes apart, starting at `0x01021e80`. The `efi` entry in the file
   is `0x01091e80`. That walk does not end. Power off stops it. Do not
   write that file again.

   `tmp/p212-792-index.sd.bin` rebuilds each uclass and driver entry
   from its index (T-0150). On this unit the addresses were
   `01098010 010a2248 010ac1d0` and the header words were unchanged.
   Three boots printed `A rsa_mod_exp` and `v 0108`. The uclass walk
   passed `efi`. There was no instruction dump and no reset loop.
   The scan printed `aliases` and `reserved-memory` through `b`, then
   `chosen`, `q`, `r`, `k`, and stopped. Do not write that file again.

   `tmp/p212-792-prop.sd.bin` reads `compatible` from the blob with a
   16-property cap (T-0151). On this unit the addresses were
   `01098300 010a2548 010ac4c0` and the header words were unchanged.
   The BL33 log size was `0x000b7600`. Six boots printed `chosen` at
   offset `00000290`, `z`, `l`, and `b`. Later stops differed. There
   was no abort banner and no reset loop. One boot reached
   `bus@c1100000` and stopped after `1 simple-bus`. On four boots the
   newline after `2` and a driver name was the same extra bytes from
   `dwmac_meson8b` onward. Do not write that file again.

   `tmp/p212-792-daif.sd.bin` leaves SError masked and prints each
   newline with `printch` (T-0152). On this unit the addresses were
   `010982c0 010a2508 010ac480` and the header words were unchanged.
   The BL33 log size stayed `0x000b7600`. Five boots printed real
   newlines after `2` and each driver name. Later stops still differed.
   One boot bound `simple_bus`, printed `v 0498` and `w`, and aborted
   (`esr 0x96000000`, `far 0x6e690065636976c9`). The next lines were
   `5 007c`, `6`, and `System reset not supported on this platform`.
   Power off. Do not write that file again.

   `tmp/p212-792-sp.sd.bin` puts the early stack at `0x04000000`
   (T-0153). On this unit four boots printed `P 00000000 03ff7e40`.
   The addresses were `010982f8 010a2508 010ac4b8` and the header words
   were unchanged. The BL33 log size stayed `0x000b7600`. Every boot
   printed `chosen` at offset `00000290`, `z`, `l`, and `b`, and passed
   `soc`. Stops still differed. One boot bound the `c110` and `c810`
   buses and aborted while binding `meson-gxl-pinctrl`
   (`esr 0x96000021`, `far 0x10801bf`). `x18` was `0x0108017f`. The next
   lines were `5 007c` and a reset loop. Power off. Do not write that
   file again.

   `tmp/p212-792-gd.sd.bin` reloads the driver after the name print and
   keeps `gd` at `0x03000000` (T-0154). On this unit three boots printed
   `P 00000000 03ff7e40`. The addresses were `01098410 010a2648 010ac5d0`
   and the header words were unchanged. The BL33 log size stayed
   `0x000b7600`. There was no abort and no reset loop. All three passed
   `pinctrl@14`. One bound `bus@c8834000` and stopped after `o` on
   `meson-rng`. One stopped after `o` on `meson-gxl-pinctrl`. One bound
   `syscon` and stopped after `w`. One `!` line was `aa1503e0 9109e2b5`.
   Power off is not required. Do not write that file again.

   `tmp/p212-792-ph.sd.bin` reads `bootph-all` from the blob and reloads
   the driver flag from the index (T-0155). On this unit four boots
   printed `P 00000000 03ff7e40`. The addresses were
   `01098650 010a2888 010ac810`. The BL33 log size was `0x000b7800`.
   Board id printed 6 and 7. The stops were after `2 dwmac_meson8b`,
   after `2 eth_designware`, and after `2 syscon`. There was no `!`,
   no `3` after those names, no abort, and no reset loop. Do not write
   that file again.

   `tmp/p212-792-eq.sd.bin` compares at most 64 bytes and stops a
   compatible list at 8 entries (T-0156). On this unit four boots
   printed `P 00000000 03ff7e40`. The addresses were
   `010986c8 010a2908 010ac888`. The BL33 log size was `0x000b7a00`.
   Board id printed 6 and 7. The cap did not print. Two boots stopped
   after `2 dwmac_meson8b` and one after `2 mmc_bootdev`. One printed
   `3 psci`, bound it, and stopped at `K` with no count after it.
   There was no `!`, no abort, and no reset loop. Do not write that
   file again.

   `tmp/p212-792-nm.sd.bin` compares the node name with a 64-byte
   limit (T-0157). On this unit five boots printed `P 00000000 03ff7e40`.
   The addresses were `01098738 010a2948 010ac8f8`. The BL33 log size
   was `0x000b7a00`. Board id was 7. One boot stopped after `c2`. Two
   stopped on `5` with the space and no digits, after `root_driver`
   and after `mod_exp_sw`. One stopped after `s` on `dwmac_meson8b`.
   One bound `psci`, `fixed_clock`, `soc`, and `bus@c1100000`, and
   stopped at `f0`. There was no `!`, no abort, and no reset loop.
   Do not write that file again.

   `tmp/p212-792-tx.sd.bin` stops the debug UART wait at 1000000
   status reads (T-0158). On this unit four boots printed
   `P 00000000 03ff7e40`. The addresses were
   `01098918 010a2b48 010acad8`. The BL33 log size was `0x000b7c00`.
   Board id printed 6 and 7. The hex lines were complete. Three boots
   stopped after `q` on `aliases`. One passed `aliases` and stopped
   after `q` on `reserved-memory`. There was no `r` after that `q`,
   no `!`, no abort, and no reset loop. Do not write that file again.

   `tmp/p212-792-en.sd.bin` reads `status` from the blob, at most 16
   properties (T-0159). On this unit four boots printed
   `P 00000000 03ff7e40`. The addresses were
   `01098af8 010a2d08 010accb8`. The BL33 log size was `0x000b7e00`.
   Board id printed 7 and 8. Every node from `aliases` through `psci`
   printed `q` then `r`. The stops were after `s` and before `c`, on
   `fixed_factor_clock`, on `meson_gx_mmc`, and on `fixed_clock`.
   There was no `!`, no abort, and no reset loop. Do not write that
   file again. One later boot stopped after `s` on `bootmeth_efi_mgr`.
   The ROM banner did not return. Do not add another cap in the
   driver walk (T-0160).

   `tmp/p212-792-m.sd.bin` reads the watchdog back (T-0163). Do not
   rewrite it. Three boots printed `W 01205dbf` and `M 00205dbf`.
   Bit 24 cleared. Bit 18 stayed set. One boot stopped after `p` and
   `000000b4` on `aliases`. Two stopped after `p` and `00000290` on
   `chosen`. `tmp/p212-792-n.sd.bin` writes 0 to that register and
   prints `N` (T-0164). Do not write it again. Two boots printed
   `W 01205dbf`, `M 00205dbf`, and `N 00000000`. The addresses were
   `01098b80 010a2dc8 010acd40`. The BL33 log size was `0x000b7e00`.
   Board id printed 6 and 7. One aborted after `w` on `root_driver`
   (`esr 0x96000000`, `far 0xccfb0000a82b0000`, `elr 0x0102e868`).
   The other aborted after `s` on `fixed_factor_clock`
   (`esr 0x96000010`, `far 0x79f912c8`, `elr 0x0102f3fc`). Both then
   printed `System reset not supported`.

   `tmp/p212-792-cl.sd.bin` is the same trainer without the scan marks
   (T-0165). It writes 0 to `0xc11098d0`, pets `0xc11098dc`, prints
   `N` and the control word, and then runs the stock init. The
   published p212 BL31 blob still prints `opteed_fast`. There is no
   `F`, `P`, `W`, `M`, `d1`, `C`, or `Z`. The BL33 log size is
   `0x000b5e00`. `u-boot.bin` is 744424 bytes. After `<debug_uart>`
   the next mark is `N`. Eight digits `00000000` mean the enable
   cleared. The stock U-Boot banner is the next text if init gets
   that far. Two boots printed `N 00000000` and then stopped. Both
   were board id 6. The BL33 log size was `0x000b5e00`. There was
   no abort, no reset, and no banner. Do not write that file again.
   Do not write the eMMC.

   `tmp/p212-792-mk.sd.bin` prints `R` and a two-digit number after
   each initcall returns (T-0166). The BL33 log size is `0x000b6000`.
   `u-boot.bin` is 744944 bytes. After `N 00000000` the next mark is
   `R`. The last number is the last call that returned. The next
   call is the one that does not return. `12` means `display_options`
   returned. The banner is printed inside that call, so `12` follows
   the banner. Three boots printed `N 00000000`, `R`, and `01`
   through `34`. The banner was `U-Boot 2026.10` `p212`. DRAM
   printed `1 GiB`. One boot with a key printed `=>`. Two boots
   without a key printed `Card did not respond to voltage select!
   : -110`. The first of those then printed `mmc1 is current
   device`. Later boots of that card stopped after `0b`, after the
   model line, and in an abort at `0x3ffe970` (`esr 0x02000000`,
   T-0167). One prompt read 1953 SD blocks, selected `mmc2`, and
   did not return from `mmc write` of 1952 blocks at eMMC sector 1.
   The result line was not printed. Sector 0 was not written. Two eMMC reads of sector 1 match: `7a168382deeba2c064f26e72296c6569` then `@AML`. The mark image starts `786ff96c80a76a159fb47bf1e68df111`. The stock dump starts `bcd959ea63597ceabe6f959f145e9d48`. The mark write did not replace sector 1. Sector 2 compared equal and is shared padding. Sector `0x100` starts `0xd1` on the eMMC and `0x61` in the mark image. Sector `0x7A0` starts `0xbb` on the eMMC and `0x34` in the mark image. A one-block write of sector 1 then printed `1 blocks written: OK`, and the read-back matched all 512 bytes. A two-block write at sector `0x100` printed `2 blocks written: OK`, and the read-back of that sector matched all 512 bytes. A 16-block write at sector `0x791` printed `16 blocks written: OK`, and the read-back of sector `0x7A0` matched all 512 bytes. Sector `0x141` differed (`0x5f` on the eMMC, `0x9b` on the card). A 64-block write at sector `0x102` printed `64 blocks written: OK`, and the read-back matched all 512 bytes. Sector `0x1C1` differed (`0xac` on the eMMC, `0x32` on the card). A 128-block write at sector `0x142` printed no result line. The next SD boot aborted once after `0f` at `0x3ffbe00` (`esr 0x02000000`). A later boot reached `=>`. Sector `0x142` then differed: eMMC `0xf8`, card `0x7e`. Sector `0x1C1` still differed (`0xac` on the eMMC, `0x32` on the card). A following 64-block write at sector `0x142` printed no result line. Four later SD boots stopped during environment load, after `0b`, after `0f`, and during `GXL CPU setup`. The boot that reached `=>` still read sector `0x142` as `0xf8` against `0x7e`. A 16-block write there printed `16 blocks written: OK`, and the read-back of sector `0x151` matched all 512 bytes. Sector `0x161` differed (`0x49` on the eMMC, `0x9f` on the card). A 16-block write at sector `0x152` printed `16 blocks written: OK`, and the read-back matched all 512 bytes. Sector `0x171` differed (`0x43` on the eMMC, `0x1c` on the card). A 16-block write at sector `0x162` printed `16 blocks written: OK`, and the read-back matched all 512 bytes. Sector `0x181` differed (`0x5c` on the eMMC, `0xa4` on the card). A 16-block write at sector `0x172` printed `count 16 ...` and then a prompt, with no `blocks written` line. The read-back of sector `0x181` then matched all 512 bytes. The sector 0 splice printed `1 blocks written: OK`, and the read-back of the first 444 bytes matched. Two eMMC cold boots looped at `SIG CHK : 231` after the BL30 load. A later SD boot reached `=>`. Sector `0xAD` differs in 16 bytes, from byte `0x142` through `0x15f`. Sectors `0xAE` through `0xEB` matched all 31744 bytes. A one-block write of sector `0xAD` printed `1 blocks written: OK`, and the read-back matched all 512 bytes. A compare of sectors `0x81` through `0xEB` after that write printed `Total of 54784 byte(s) were the same`. Two later eMMC cold boots loaded BL30 and then BL31 from eMMC at `0x20200` to `0x05100000`, and printed `SIG CHK : 231 for address 0x05100000` and `reset...`. A later SD boot reached `=>`. A compare of BL31 sectors `0x101` through `0x1C2` stopped at offset `0x1942`: eMMC `0x89`, card `0xdc`, `6466` bytes the same. That offset is sector `0x10D`, byte `0x142`. The dumps of sector `0x10D` differ in 16 bytes, from byte `0x142` through `0x15f`. A compare of sectors `0x10E` through `0x1C2` stopped at offset `0x2782`: eMMC `0x00`, card `0x35`, `10114` bytes the same. That offset is sector `0x121`, byte `0x182`. The dumps of sector `0x121` differ in 16 bytes, from byte `0x182` through `0x19f`. Those 16 eMMC bytes are `0x00`. Sectors `0x122` through `0x1C2` matched all 82432 bytes. One-block writes of sectors `0x10D` and `0x121` each printed `1 blocks written: OK`, and each read-back matched all 512 bytes. A compare of sectors `0x101` through `0x1C2` after those writes printed `Total of 99328 byte(s) were the same`. A compare of FIP header sectors `0x61` through `0x80` printed `Total of 16384 byte(s) were the same`. The gap sectors `0x1C3` through `0x1E0` matched all 15360 bytes. The BL33 compare of sectors `0x2A1` through `0x360` stopped at offset `0x9942`: eMMC `0xb4`, card `0x2c`, `39234` bytes the same. That offset is sector `0x2ED`, byte `0x142`. Sectors `0x1E1` through `0x2A0` and `0x361` through `0x790` matched their compare lengths. The dumps of sector `0x2ED` differ in 16 bytes, from byte `0x142` through `0x15f`. A compare of sectors `0x2EE` through `0x360` stopped at offset `0x5F42`: eMMC `0x94`, card `0xd2`, `24386` bytes the same. That offset is sector `0x31D`, byte `0x142`. The dumps of sector `0x31D` differ in 16 bytes, from byte `0x142` through `0x15f`. A compare of sectors `0x31E` through `0x360` stopped at offset `0x7F83`: eMMC `0x28`, card `0xd0`, `32643` bytes the same. That offset is sector `0x35D`, byte `0x183`. The dumps of sector `0x35D` differ in 15 bytes, from byte `0x183` through `0x19f`. Byte `0x182` matches. Sectors `0x35E` through `0x360` matched all 1536 bytes. Sectors `1` through `0x60` matched all 49152 bytes. Sectors `0x791` through `0x7A0` matched all 8192 bytes. Sectors `0xEC` through `0x100` matched all 10752 bytes. One-block writes of sectors `0x2ED`, `0x31D`, and `0x35D` each printed `1 blocks written: OK`, and each read-back matched all 512 bytes. A compare of sectors `0x2A1` through `0x360` after those writes printed `Total of 98304 byte(s) were the same`. Three eMMC boots, with the card removed and the pin 9 wire connected to nothing, each printed `EMMC:0` and loaded BL30, BL31, and BL33 from eMMC. BL33 size was `0x000b6000`. No `SIG CHK` line. The first boot stopped after mark `0b`. The second boot printed marks `16` and `17`, then `D`, then a synchronous abort: `esr 0x96000210`, `far 0x8`, `elr 0x10295f8`, `x0` `0`. The handler printed `System reset not supported`. The third boot printed the `p212` banner, `1 GiB`, `Hit any key to stop autoboot`, and `=>`. At that prompt, `mmc dev 2` selected `mmc2`, `mmc info` printed `mmc@74000`, name `8WPD3R`, user capacity `7.3 GiB`, `bootcmd=run distro_bootcmd`, and `boot_targets=mmc2 mmc1`. The pin 9 wire was still on the pad and connected to nothing. `part list mmc 2` printed `Partition Type: DOS`. Partition 1 starts at sector `8192`, size `524288`, type `0c Boot`. Partition 2 is extended. Logical partitions 5 through 9 are type `83`. The UUID prefix is `dad6aa39`. No partition name is printed. `ls mmc 2:1` printed `cmdline-a.txt`, `cmdline-b.txt`, `cmdline.txt`, `extlinux/`, `extlinux.conf`, `initrd`, `initrd-b`, `meson-gxl-s905x-p212.dtb`, `slot`, `vmlinuz`, and `vmlinuz-b`. The count was `10 file(s), 1 dir(s)`. `ls mmc 2:1 extlinux` printed `./`, `../`, and `extlinux.conf` of 589 bytes. The count was `1 file(s), 2 dir(s)`. `test -e mmc 2:1 /extlinux/extlinux.conf` returned 0. The `/boot` copy returned 1. Both `extlinux.conf` copies matched all 589 bytes. The default label is `slot-a`. The console is `ttyAML0,115200n8`. The FDT line is `/meson-gxl-s905x-p212.dtb`. `slot` is `a` followed by a newline. `fstype` of partitions 5 through 9 printed no type name. `mmc dev 1` printed `Card did not respond to voltage select! : -110`. The following `mmc dev 2` printed no result line. A later eMMC boot with no key printed `Scanning mmc 2:1...`, `Found /extlinux/extlinux.conf`, `1: slot-a`, and `Retrieving file: /vmlinuz`, then a new ROM banner. Board id printed 8, then 6. `sysboot mmc 2:1 any 08000000 /extlinux/extlinux.conf` then printed `Moving Image from 0x8080000 to 0x8200000, end=0xb330000`. `Loading Ramdisk` and `Starting kernel` are absent. A later boot set `kernel_addr_r` to `08200000`. `sysboot` printed no `Moving Image` line. It printed `## Flattened Device Tree blob at 08008000`, `Booting using the fdt blob at 0x8008000`, and `Loading Ramdisk to 3b430000, end 3cf2d137 ...`. The `OK` after that line is absent. A later boot kept `kernel_addr_r` at `08200000` and set `initrd_high` to 16 `f` digits. `Loading Ramdisk` was absent. `sysboot` printed `Loading Device Tree to 000000003cf21000, end 000000003cf2de62 ... OK`, then `fdt_find_or_add_subnode: memory: FDT_ERR_BADSTRUCTURE`, `ERROR: arch-specific fdt fixup failed`, `FDT creation failed!`, and `resetting ...`. `Starting kernel` is absent. The ramdisk line in that log is followed on the same line by a new ROM banner. Later eMMC boots reset at different places. Two printed the model line and the next line is a new ROM banner. One printed `Retrieving file: /extlinux/extlinux.conf` and the next line is a new ROM banner. One aborted after mark `34`: `esr 0x02000000`, relocated `elr 0x3ff7dff0`, code word `e906027f`, then `Resetting CPU`. Two stopped after mark `0b` and the next line is a new ROM banner. Two stopped at `[BL31]: GXL CPU setup!` and the next line is a new ROM banner. One printed the model line, then a PC alignment abort at `0x500d430690b9bce5`, then `System reset not supported`. One reached `=>`, accepted `setenv kernel_addr_r 08200000`, and the next line is a new ROM banner. One stopped during `Loading Environment from nowhere...` and the next line is a new ROM banner. Boots that reached `N` printed `N 00000000`. The mark image has no `amlogic_wdt` driver. A later boot printed `Using Device Tree in place at 0000000008008000` and `Starting kernel ...`. No kernel line and no new ROM banner follow. A later prompt printed `c11098d0: 00000000`. One `sysboot` then printed `bad MBR sector signature 0x0e30` 124 times, then read the config, `/vmlinuz`, `/initrd`, and the DTB. Every printed signature was `0x0e30`. A valid DOS signature is `55 aa`. That boot printed `Starting kernel ...`, then a synchronous abort: `esr 0x96000004`, `far 0x8b4e0000c206dd08`, relocated `elr 0x3ff7eb38`, `x20 0x8b4e0000c206dc90`, instruction `f9403e81`. The load is `ldr x1, [x20, #0x78]`. Offset `0x78` is `sibling_node` in `struct udevice`. `Starting kernel` is printed before `dm_remove_devices_active`. U-Boot then printed `Resetting CPU`, `bl31 reboot reason: 0xd`, and a new ROM banner. The following boot scanned without a key and the log ends at `Retrieving file: /vmlinuz`. A later prompt read eMMC sector 0. `mmc read` printed `1 blocks read: OK`. Bytes `0x1fe` and `0x1ff` are `55 aa`. A later read of sector `532480` printed `1 blocks read: OK`, and bytes `0x1fe` and `0x1ff` of that sector are `55 aa`. A later read of sector `796673` printed `1 blocks read: OK`, and those two bytes are `55 aa`. Later reads of sectors `6039554`, `6303747`, and `11546628` each printed `1 blocks read: OK`, and bytes `0x1fe` and `0x1ff` of those sectors are `55 aa`. The same prompt printed `c11098d0: 00000000`. `sysboot` with `kernel_addr_r` at `08200000` and both high addresses set to 16 `f` digits printed no `bad MBR` line, printed `Using Device Tree in place at 0000000008008000`, and printed `Starting kernel ...`. No abort line, no kernel line, and no new ROM banner follow. The next line is a new `GXL:BL1`. No `Resetting CPU` line and no `bl31 reboot reason` line are between them. The following boot printed `N 00000000`, marks through `34`, board id 7, and `=>`. Four later `load` commands printed no byte count, and the next line of each was a new `GXL:BL1`. One of them was the DTB. The file ends on `load mmc 2:1 08200000 /vmlinuz` with no result line. The operator power-cycled those ROM banners. A later prompt printed `out of memory` twice, `Adding partition for mmc@74000.blk:1 failed`, and `Card did not respond to voltage select! : -110`. Pin 9 was then unsoldered. A later prompt printed `Bus Speed: 40000000`, `Mode: MMC High Speed (52MHz)`, and `Bus Width: 8-bit`. `load` of the DTB printed `40547 bytes read`. `load` of `/initrd` printed `28299575 bytes read in 794 ms (34 MiB/s)`. The file ends on `load mmc 2:1 08200000 /vmlinuz` with no result line. Do not
   rewrite `tmp/p212-792-cl.sd.bin` or any earlier card. The command
   list in step 4 has been run. The following `mmc dev 2` printed
   no result line. Sectors `0`, `532480`, `796673`, `6039554`,
   `6303747`, and `11546628` end in `55 aa`.
   The kernel handoff in step 4 printed `Starting kernel ...` and then stopped.

   ```text
   01 setup_mon_len
   02 initf_malloc
   03 fdtdec_setup
   04 initf_upl
   05 log_init
   06 initf_bootstage
   07 event_init
   08 setup_spl_handoff
   09 EVT_FSP_INIT_F
   0a arch_cpu_init
   0b mach_cpu_init
   0c initf_dm
   0d timer_init
   0e env_init
   0f init_baud_rate
   10 serial_init
   11 console_init_f
   12 display_options
   13 display_text_info
   14 checkcpu
   15 print_resetinfo
   16 show_board_info
   17 EVT_MISC_INIT_F
   18 announce_dram_init
   19 dram_init
   1a setup_ram_base
   1b dram_init_banksize
   1c setup_ram_config
   1d setup_dest_addr
   1e reserve_round_4k
   1f setup_relocaddr_from_bloblist
   20 arch_reserve_mmu
   21 reserve_video
   22 reserve_trace
   23 reserve_uboot
   24 reserve_malloc
   25 reserve_board
   26 reserve_global_data
   27 reserve_fdt
   28 reserve_bootstage
   29 reserve_bloblist
   2a reserve_arch
   2b reserve_stacks
   2c show_dram_config
   2d setup_bdinfo
   2e display_new_sp
   2f reloc_fdt
   30 reloc_bootstage
   31 reloc_bloblist
   32 setup_reloc
   33 clear_bss
   34 cyclic_unregister_all
   ```

   ```sh
   dd if=tmp/p212-792-mk.sd.bin of=/dev/sdX bs=512 status=progress
   ```

   `tmp/p212-792-ddr.sd.bin` is that mark image with the 92 signed BL2
   bytes of the stock DDR set (T-0168). The file is 999936 bytes, 1953
   sectors. Write it the same way, with no seek. Hold pin 9 through
   the ROM read. One SD boot printed `EMMC:800`, `CHK:0`, board id 6,
   `vcck` 1120 mV, `vddee` 1000 mV, the three `STICKY_REG` lines,
   `DDR3 chl: Rank0 @ 792MHz`, `1024MB(auto)-2T-11`, and
   `DataBus test pass!`. The next line was a new ROM banner. There
   was no `AddrBus` line. The same stop repeated. The mark card
   printed `AddrBus test pass!` after that DataBus line. That copy
   also covers the first 24 bytes of the p212 `ddrt` set. Do not copy
   this image onto the eMMC.

   `tmp/p212-792-vdd.sd.bin` is the card that copied the stock DDR
   slot and set the four rail moves to 1070 mV (T-0169). Three SD
   boots printed `EMMC:800`, `CHK:0`, `vcck` 1070 mV, `vddee` 1070 mV,
   board id 6, `DDR3 chl: Rank0 @ 792MHz` with no `PASS` suffix,
   `1024MB(auto)-2T-11`, and `DataBus test pass!`. The next line was
   a new ROM banner. No `AddrBus` line. Do not copy this image onto
   the eMMC.

   `tmp/p212-792-v1070.sd.bin` is the next card (T-0170). The DDR set
   stays the mark set, including `0f 0f`. Only the four `bl21.bin`
   rail moves are 1070 mV. Bytes `0` through `0xc1ff` are that BL2.
   Bytes from `0xc200` are the mark image. Write it the same way,
   with no seek. Hold pin 9 through the ROM read. Do not copy it
   onto the eMMC until that boot prints `AddrBus test pass!`.
   Two SD boots printed `1070` mV, board id 7, rank 0+1 FAIL, rank 0
   PASS, `AddrBus test pass!`, `1 GiB`, and `=>`. `load mmc 2:1
   08200000 /vmlinuz` printed no byte count. The next line was a new
   ROM banner. The operator power-cycled that hang. The second boot
   reached `=>` again. A later USB `sysboot` retrieved `/vmlinuz`,
   `/initrd`, and the DTB, printed `Starting kernel ...`, and aborted:
   `esr 0x02000000`, `elr 0x0a5630f0`. The code dump at that address
   is Image offset `0x19430f0`, inside `kallsyms_offsets`. U-Boot
   printed `Resetting CPU`. The next boot was the eMMC image,
   `EMMC:0`, `1120` mV and `1000` mV. A later SD boot of the mark card restored
   sector 2 and sector `0x52`. Both writes printed `1 blocks written: OK`,
   and both compares printed `Total of 512 byte(s) were the same`.
   The prompt stayed at `=>`. The first eMMC boot after that restore
   printed `CHK:0` and `AddrBus test pass!`, then aborted while the
   model line was starting: `esr 0x96000210`, `far 0x68`, `elr 0x103ba14`,
   `x1 0`, instruction `f9403435`. The next power cycle printed
   `CHK:0`, `AddrBus test pass!`, board id 7, `1 GiB`, and `=>`.
   On that prompt `echo ok` printed `ok` and `md.b` printed a byte
   line. `load` of the DTB printed `40547 bytes read`. `load` of
   `/initrd` printed no byte count. The next line is a new ROM banner.
   Two later boots stopped after mark `0b`. One boot printed the model
   line and stopped. A later boot reached `=>`, and `echo` and `md.b`
   returned again. The prompt stayed at `=>`.
   A later prompt printed `echo` and `md.b` three times, then
   `mmc dev 2` printed no result line. The next line is a new ROM
   banner. One boot with no key printed the environment line, the
   autoboot countdown, `switch to partitions #0, OK`, and
   `Retrieving file: /extlinux/extlinux.conf`, then stopped at
   `Retrieving file: /vmlinuz`. A later boot reached `=>`.
   `mmc dev 2` printed `mmc2(part 0) is current device`, and
   `mmc read 01080000 2000 10` printed `16 blocks read: OK`.
   The earlier `CHK:171` was because those two sectors had been
   written one sector too high.

   `/dev/sdX` is the whole card. Hold pin 9 through the ROM read. After
   `u` the marks are `D` and a driver name, `5` and four hex digits,
   `7`, then `G`. `I` with no `W` means `gd->dm_root` is NULL. `W` is
   the live-uclass walk, and each `H` is one id. `8` means the find
   returned. `9` and `J` start a new uclass. `K` and eight hex digits
   are the driver count, and each `L` is one uclass driver name. `A`
   and a name is the driver that matched. `B` is before the calloc,
   `Y` means the calloc returned NULL, and `E` is after it. `O` and
   `Q` bracket `uc_drv->init`. `R` means `uclass_add` is about to
   return. Then `v` and four hex digits. For `psci`, `2` and a driver
   name precede the compare. `s` follows that name. `c` means the
   compare returned. `!` and sixteen hex digits after `L` or
   `2`, on the following line, means that pointer was outside
   `0x01000000`..`0x01100000` and was not loaded. `!` then `0008`
   means that compatible list passed 8 entries and that driver was
   skipped. A `!` before `u`, or
   between the driver name and `5`, is `x18`. Those sixteen digits are
   the bad pointer, and the saved `gd` is put back. A `P` after the
   first one means the stack pointer left `0x03000000`..`0x04000000`.
   It is printed and left in place. A name leaves the
   walk running. An entry address on that same `!` line ends the
   walk. `3` and a driver name, then `t`, means a match bound.
   `o`, then `h`, then `4` means the node has no `bootph-all` property
   and was not bound. `b` means the
   bind returned. `!` and eight hex digits after `b` means the next
   offset is not a node with a name, and that level ends. After `k`,
   `p` and eight hex digits are the node offset. `z` means that node
   has no `compatible`. `C` means the string was found. `l` follows
   that read. `q` then `r` means the status read returned and the node
   is enabled. `!` between `q` and the next name means that read saw a
   bad length and the node was skipped. The last mark is the stop.
   `S` is the UART probe. The
   ` p212` banner follows `display_options`.
   `initcall ... failed` is a returned error.
   On an older card, `<debug_uart>` without `F` means it stopped before
   `board_init_f`. `tmp/p212-792-cl.sd.bin` does not print `F`. On that
   card `N` is the first mark after `<debug_uart>`.
   `tmp/p212-792-mk.sd.bin` then prints `R` and the initcall numbers.
   `Wrong chip c0` means the card is still `tmp/p212-792.sd.bin`.
   A later cold boot with the probe off and no card should return to
   `EMMC:0`, `CHK:0`, and `gxl gc3c9a84` until step 3 has replaced the
   eMMC. `EMMC:800` with nothing held means stop.

2. Insert the card. Power on while the eMMC clock is held so the ROM
   cannot read the user area. Keep that hold until the `=>` prompt.
   Releasing it for the next power-on loads `gxl gc3c9a84` from the
   eMMC again. If the line stays at 912 MHz, the probe is on another
   pad.

   The clock pad is on the shared footprint. Silk `NAND` and the
   larger outline are the 48-pin package. The Samsung eMMC is the
   smaller body on that site and uses the balls under the body. The
   left row, with the white triangle toward the LEDs, is pins 1–24 of
   that package. Pin 9, the ninth pad counting from the triangle
   toward the DDR, is `CE0`. On this SoC `CE0` is ball `BOOT_8`, the
   same ball as the eMMC clock (`pinctrl-meson-gxl.c`, groups
   `emmc_clk` and `nand_ce0`). Hold that pad to ground for the ROM
   read. Pin 18 on the same row is the NAND clock, ball `BOOT_13`.
   Pins 12 and 13 are supply. The right row is pins 48–25. The `4R7`
   beside the row is the supply inductor.

3. The countdown is about two seconds. Press a key. The prompt is
   `=>`. On `tmp/p212-792-mk.sd.bin` one boot with a key printed
   `=>`, and a later boot took `mmc dev`, `mmc read`, and `mmc dev 2`
   before the write stopped returning (T-0167). At the prompt, take
   the wire off pin 9 and keep it off the pad. A hold through the ROM
   read can leave the eMMC unread in that same power cycle. If
   `mmc dev 2` fails, ground pin 9 again before powering off. A boot
   with the pad released now loads whatever is in eMMC sectors 1 and
   up, and one write of those sectors did not finish. Numbers below
   are hex. `mmc 1` is the SD slot and `mmc 2` is the eMMC.

   Those three compares have been run. Sector 2 matched and is shared
   padding: 510 zero bytes, with `98 02` at offset 104. Sector `100`
   started `d1` on the eMMC and `61` in the mark image. Sector `7A0`
   started `bb` on the eMMC and `34` in the mark image. Do not repeat
   `mmc write 08000200 1 7A0`. A one-block write of SD sector 1 onto
   eMMC sector 1 printed `1 blocks written: OK`, and the read-back
   matched all 512 bytes. Sector 0 is still unwritten. Sectors `100`
   and `7A0` were not in that one-block write. A two-block write at
   sector `100` printed `2 blocks written: OK`, and the read-back of
   that sector matched all 512 bytes. A `10`-block write from sector
   `791` through `7A0` printed `16 blocks written: OK`, and the
   read-back of sector `7A0` matched all 512 bytes. The `40`-block
   write from `102` through `141` printed `64 blocks written: OK`.
   Sector `141` differed before that write (`5f` on the eMMC,
   `9b` on the card) and matched all 512 bytes after it.    A
   write of `80` blocks from `142` through `1C1` printed no result
   line. Sector `1C1` differed before it (`ac` on the eMMC, `32` on
   the card). The next SD boot aborted once after `0f` at `0x3ffbe00`,
   then a later boot reached `=>`. Sector `142` then differed (`f8`
   on the eMMC, `7e` on the card), so that write did not replace its
   first sector. Sector `1C1` still differed after that (`ac` on the
   eMMC, `32` on the card). A following write of `40` blocks at `142`
   printed no result line. The earlier `40`-block write at `102` did
   return. Do not repeat a count of `40` at `142`. Four later SD
   boots stopped during `Loading Environment from nowhere`, after
   `0b`, after `0f`, and during `GXL CPU setup`. The boot that reached
   `=>` still read sector `142` as `f8` against the card's `7e`. A
   `10`-block write there printed `16 blocks written: OK`, and the
   read-back of sector `151` matched all 512 bytes. Sector `161`
   differed (`49` on the eMMC, `9f` on the card). A `10`-block write
   from `152` through `161` printed `16 blocks written: OK`, and the
   read-back matched all 512 bytes. Sector `171` differed (`43` on the
   eMMC, `1c` on the card). A `10`-block write from `162` through `171`
   printed `16 blocks written: OK`, and the read-back matched all 512
   bytes. Sector `181` differed (`5c` on the eMMC, `a4` on the card).
   The following `10`-block write at `172` printed `count 16 ...` and
   then a prompt, with no `blocks written` line. The read-back of
   sector `181` then matched all 512 bytes.    Sector `191` differed
   (`69` on the eMMC, `5` on the card). A `10`-block write from `182`
   through `191` printed `16 blocks written: OK`, and the read-back
   matched all 512 bytes. Sector `1A1` differed (`3d` on the eMMC,
   `8e` on the card). A `10`-block write from `192` through `1A1`
   printed `16 blocks written: OK`, and the read-back matched all 512
   bytes. Sector `1B1` differed (`ad` on the eMMC, `1d` on the card).
   A `10`-block write from `1A2` through `1B1` printed `16 blocks
   written: OK`, and the read-back matched all 512 bytes. Sector
   `1C1` differed (`ac` on the eMMC, `32` on the card),
   the same first bytes as before the hung writes at `142`. A
   `10`-block write from `1B2` through `1C1` printed `16 blocks
   written: OK`, and the read-back of sector `1C1` matched all 512
   bytes. Sector `1D1` differed (`ad` on the eMMC, `3a` on the card).
   A `10`-block write from `1C2` through `1D1` printed `16 blocks
   written: OK`, and the read-back matched all 512 bytes. Sector
   `1E1` matched the card for 32 bytes and then
   differed (`5e` on the eMMC, `ab` on the card, at offset `20`). A
   `10`-block write from `1D2` through `1E1` printed `16 blocks
   written: OK`, and the read-back matched all 512 bytes. Sector `1F1` differed (`fe` on the eMMC, `fd` on the card).
   A `10`-block write from `1E2` through `1F1` printed `16 blocks
   written: OK`, and the read-back matched all 512 bytes. Both 32-write pastes are in one log. Every `10`-block write
   from `2F2` through `6F1` printed `16 blocks written: OK`. Sectors
   `2F2`, `4F1`, `4F2`, and `6F1` matched all 512 bytes. A paste glitch
   read sector `672` from the eMMC; that buffer was not written. The
   group was read again from the card and the write printed `16 blocks
   written: OK`. That paste is in the same log. Nine writes of `10` from `6F2`
   printed `16 blocks written: OK`. The write of `F` at `782` printed
   `15 blocks written: OK`. Fifteen writes of `10` from sector `2`
   printed `16 blocks written: OK`. The write of `E` at `F2` printed
   `14 blocks written: OK`. Sectors `6F2`, `790`, `2`, and `FF` matched
   all 512 bytes. A later rewrite of the already-copied group at `672`
   printed `16 blocks written: OK`. Sectors `2` through `7A0` are the
   SD image. The sector 0 splice then printed `1 blocks written: OK`,
   and `cmp.b` of `1BC` bytes printed `Total of 444 byte(s) were the
   same`. The DOS partition table was left in place. The eMMC cold
   boot then looped at the BL30 signature check. It is step 4.


4. Power off, remove the card, release pin 9, power on. Two such
   boots looped. Each printed `gxl gc3c9a84`, `792MHz`, and
   `AddrBus test pass!`, loaded BL30 from eMMC at `0x10200`, then
   printed `SIG CHK : 231` and `reset...`. A later SD boot reached
   `=>`. From that prompt, release pin 9 and compare the BL30
   sectors before another eMMC boot:

   The compare of sectors `81` through `EB` stopped at offset `5942`:
   eMMC byte `3b`, card byte `8c`, `22850` bytes the same. That is
   sector `AD`, byte `142`. `cmp.b` stops at the first difference.
   The next compare is the rest of the BL30 load, sectors `AE`
   through `EB`:

   The dumps of sector `AD` differ in 16 bytes, from byte `142`
   through `15F`. The rest of that sector matches. Sectors `AE`
   through `EB` matched all 31744 bytes. A one-block write of
   sector `AD` from the card printed `1 blocks written: OK`, and
   the read-back matched all 512 bytes. The compare of sectors
   `81` through `EB` was before that write. A later compare of
   those same sectors printed `Total of 54784 byte(s) were the
   same`. Two later eMMC cold boots loaded BL30 and then
   `Load bl31 from eMMC, src: 0x00020200, des: 0x05100000, size: 0x00018400`,
   then printed `SIG CHK : 231 for address 0x05100000` and
   `reset...`. The SD boot of the same card loaded BL31 from SD to
   that same address and size, then loaded BL33 and reached U-Boot.
   BL31 is sectors `101` through `1C2`. From an SD prompt, with
   pin 9 off the pad, compare those sectors:

   ```text
   mmc dev 2
   mmc read 09000000 101 C2
   mmc dev 1
   mmc read 0A000000 101 C2
   cmp.b 09000000 0A000000 18400
   ```

   `C2` is 194 blocks. `18400` is 99328 bytes. The compare stopped
   at offset `1942`: eMMC byte `89`, card byte `dc`, `6466` bytes
   the same. That is sector `10D`, byte `142`. `cmp.b` stops at the
   first difference. Dump sector `10D` before any new read. The
   194-block buffers are still at `09000000` and `0A000000` only
   until the next `mmc read` overwrites them:

   ```text
   md.b 09001800 200
   md.b 0A001800 200
   mmc dev 2
   mmc read 09000000 10E B5
   mmc dev 1
   mmc read 0A000000 10E B5
   cmp.b 09000000 0A000000 16A00
   ```

   `B5` is 181 blocks. `16A00` is 92672 bytes. The dumps of sector
   `10D` differ in 16 bytes, from byte `142` through `15F`. The
   rest of that sector matches. The compare of sectors `10E`
   through `1C2` stopped at offset `2782`: eMMC byte `0`, card byte
   `35`, `10114` bytes the same. That is sector `121`, byte `182`.
   Dump sector `121` before any new read. The 181-block buffers are
   still at `09000000` and `0A000000` only until the next `mmc read`
   overwrites them:

   ```text
   md.b 09002600 200
   md.b 0A002600 200
   mmc dev 2
   mmc read 09000000 122 A1
   mmc dev 1
   mmc read 0A000000 122 A1
   cmp.b 09000000 0A000000 14200
   ```

   `A1` is 161 blocks. `14200` is 82432 bytes. The dumps of sector
   `121` differ in 16 bytes, from byte `182` through `19F`. Those
   16 eMMC bytes are `00`. The rest of that sector matches. Sectors
   `122` through `1C2` matched all 82432 bytes. The next writes
   replace sector `10D` and sector `121` from the card:

   ```text
   mmc dev 1
   mmc read 08000000 10D 1
   mmc dev 2
   mmc write 08000000 10D 1
   mmc read 09000000 10D 1
   mmc dev 1
   mmc read 0A000000 10D 1
   cmp.b 09000000 0A000000 200
   mmc dev 1
   mmc read 08000000 121 1
   mmc dev 2
   mmc write 08000000 121 1
   mmc read 09000000 121 1
   mmc dev 1
   mmc read 0A000000 121 1
   cmp.b 09000000 0A000000 200
   ```

   `200` is 512 bytes. Both writes printed `1 blocks written: OK`,
   and both read-backs matched all 512 bytes. The BL31 compare of
   sectors `101` through `1C2` was before those writes. The next
   compare is those same sectors again:

   ```text
   mmc dev 2
   mmc read 09000000 101 C2
   mmc dev 1
   mmc read 0A000000 101 C2
   cmp.b 09000000 0A000000 18400
   ```

   `C2` is 194 blocks. `18400` is 99328 bytes. The compare after
   the two rewrites printed `Total of 99328 byte(s) were the same`.
   The next compare is the FIP header, sectors `61` through `80`:

   ```text
   mmc dev 2
   mmc read 09000000 61 20
   mmc dev 1
   mmc read 0A000000 61 20
   cmp.b 09000000 0A000000 4000
   ```

   `20` is 32 blocks. `4000` is 16384 bytes. The header compare
   printed `Total of 16384 byte(s) were the same`. The next
   compares are the gap, sectors `1C3` through `1E0`, and BL33,
   sectors `1E1` through `790`. Each BL33 read stays at `C0`
   blocks, except the last read of `70` blocks:

   ```text
   mmc dev 2
   mmc read 09000000 1C3 1E
   mmc dev 1
   mmc read 0A000000 1C3 1E
   cmp.b 09000000 0A000000 3C00
   mmc dev 2
   mmc read 09000000 1E1 C0
   mmc dev 1
   mmc read 0A000000 1E1 C0
   cmp.b 09000000 0A000000 18000
   mmc dev 2
   mmc read 09000000 2A1 C0
   mmc dev 1
   mmc read 0A000000 2A1 C0
   cmp.b 09000000 0A000000 18000
   mmc dev 2
   mmc read 09000000 361 C0
   mmc dev 1
   mmc read 0A000000 361 C0
   cmp.b 09000000 0A000000 18000
   mmc dev 2
   mmc read 09000000 421 C0
   mmc dev 1
   mmc read 0A000000 421 C0
   cmp.b 09000000 0A000000 18000
   mmc dev 2
   mmc read 09000000 4E1 C0
   mmc dev 1
   mmc read 0A000000 4E1 C0
   cmp.b 09000000 0A000000 18000
   mmc dev 2
   mmc read 09000000 5A1 C0
   mmc dev 1
   mmc read 0A000000 5A1 C0
   cmp.b 09000000 0A000000 18000
   mmc dev 2
   mmc read 09000000 661 C0
   mmc dev 1
   mmc read 0A000000 661 C0
   cmp.b 09000000 0A000000 18000
   mmc dev 2
   mmc read 09000000 721 70
   mmc dev 1
   mmc read 0A000000 721 70
   cmp.b 09000000 0A000000 E000
   ```

   `1E` is 30 blocks. `3C00` is 15360 bytes. `C0` is 192 blocks.
   `18000` is 98304 bytes. `70` is 112 blocks. `E000` is 57344
   bytes. The gap matched all 15360 bytes. The compare of sectors
   `2A1` through `360` stopped at offset `9942`: eMMC byte `b4`,
   card byte `2c`, `39234` bytes the same. That is sector `2ED`,
   byte `142`. The other BL33 chunks matched their full lengths.
   Dump sector `2ED`, then compare sectors `2EE` through `360`:

   ```text
   mmc dev 2
   mmc read 09000000 2ED 1
   mmc dev 1
   mmc read 0A000000 2ED 1
   md.b 09000000 200
   md.b 0A000000 200
   mmc dev 2
   mmc read 09000000 2EE 73
   mmc dev 1
   mmc read 0A000000 2EE 73
   cmp.b 09000000 0A000000 E600
   ```

   `73` is 115 blocks. `E600` is 58880 bytes. The dumps of sector
   `2ED` differ in 16 bytes, from byte `142` through `15F`. The
   rest of that sector matches. The compare of sectors `2EE`
   through `360` stopped at offset `5F42`: eMMC byte `94`, card
   byte `d2`, `24386` bytes the same. That is sector `31D`, byte
   `142`. Dump sector `31D` before any new read. The 115-block
   buffers are still at `09000000` and `0A000000` only until the
   next `mmc read` overwrites them:

   ```text
   md.b 09005E00 200
   md.b 0A005E00 200
   mmc dev 2
   mmc read 09000000 31E 43
   mmc dev 1
   mmc read 0A000000 31E 43
   cmp.b 09000000 0A000000 8600
   ```

   `43` is 67 blocks. `8600` is 34304 bytes. The dumps of sector
   `31D` differ in 16 bytes, from byte `142` through `15F`. The
   rest of that sector matches. The compare of sectors `31E`
   through `360` stopped at offset `7F83`: eMMC byte `28`, card
   byte `d0`, `32643` bytes the same. That is sector `35D`, byte
   `183`. Dump sector `35D` before any new read. The 67-block
   buffers are still at `09000000` and `0A000000` only until the
   next `mmc read` overwrites them:

   ```text
   md.b 09007E00 200
   md.b 0A007E00 200
   mmc dev 2
   mmc read 09000000 35E 3
   mmc dev 1
   mmc read 0A000000 35E 3
   cmp.b 09000000 0A000000 600
   ```

   `3` is 3 blocks. `600` is 1536 bytes. The dumps of sector
   `35D` differ in 15 bytes, from byte `183` through `19F`. Byte
   `182` matches. The rest of that sector matches. Sectors `35E`
   through `360` matched all 1536 bytes. The next compares are
   sectors `1` through `60` and sectors `791` through `7A0`:

   ```text
   mmc dev 2
   mmc read 09000000 1 60
   mmc dev 1
   mmc read 0A000000 1 60
   cmp.b 09000000 0A000000 C000
   mmc dev 2
   mmc read 09000000 791 10
   mmc dev 1
   mmc read 0A000000 791 10
   cmp.b 09000000 0A000000 2000
   ```

   `60` is 96 blocks. `C000` is 49152 bytes. `10` is 16 blocks.
   `2000` is 8192 bytes. Sectors `1` through `60` matched all
   49152 bytes. Sectors `791` through `7A0` matched all 8192
   bytes. Sectors `EC` through `100` have not been compared as a
   whole range. Sector `ED` is the twelfth sector of the 16-block
   write at `E2`, which printed `16 blocks written: OK`. The next
   compare is sectors `EC` through `100`:

   ```text
   mmc dev 2
   mmc read 09000000 EC 15
   mmc dev 1
   mmc read 0A000000 EC 15
   cmp.b 09000000 0A000000 2A00
   ```

   `15` is 21 blocks. `2A00` is 10752 bytes. Sectors `EC` through
   `100` matched all 10752 bytes. The unrepaired holes are sectors
   `2ED`, `31D`, and `35D`. The next writes replace those three
   sectors from the card:

   ```text
   mmc dev 1
   mmc read 08000000 2ED 1
   mmc dev 2
   mmc write 08000000 2ED 1
   mmc read 09000000 2ED 1
   mmc dev 1
   mmc read 0A000000 2ED 1
   cmp.b 09000000 0A000000 200
   mmc dev 1
   mmc read 08000000 31D 1
   mmc dev 2
   mmc write 08000000 31D 1
   mmc read 09000000 31D 1
   mmc dev 1
   mmc read 0A000000 31D 1
   cmp.b 09000000 0A000000 200
   mmc dev 1
   mmc read 08000000 35D 1
   mmc dev 2
   mmc write 08000000 35D 1
   mmc read 09000000 35D 1
   mmc dev 1
   mmc read 0A000000 35D 1
   cmp.b 09000000 0A000000 200
   ```

   `200` is 512 bytes. The three writes each printed `1 blocks
   written: OK`, and each read-back matched all 512 bytes. The
   next compare is sectors `2A1` through `360`:

   ```text
   mmc dev 2
   mmc read 09000000 2A1 C0
   mmc dev 1
   mmc read 0A000000 2A1 C0
   cmp.b 09000000 0A000000 18000
   ```

   `C0` is 192 blocks. `18000` is 98304 bytes. The compare after
   the three rewrites printed `Total of 98304 byte(s) were the
   same`. Sectors `1` through `7A0` have matched their compare
   lengths. The first 444 bytes of sector 0 matched. Three eMMC
   boots, with the card removed and the pin 9 wire connected to
   nothing, each printed `EMMC:0` and loaded BL30, BL31, and BL33
   from eMMC. BL33 size was `0x000b6000`. No `SIG CHK` line. The
   first boot stopped after mark `0b`. The second boot printed
   marks `16` and `17`, then `D`, then a synchronous abort:
   `esr 0x96000210`, `far 0x8`, `elr 0x10295f8`, `x0` `0`. The
   handler printed `System reset not supported`. The third boot
   printed the `p212` banner, `1 GiB`, `Hit any key to stop
   autoboot`, and `=>`. The next commands at that prompt are
   read-only:

   ```text
   mmc dev 2
   mmc info
   printenv bootcmd
   printenv boot_targets
   ```

   `mmc dev 2` printed `mmc2(part 0) is current device`. `mmc info`
   printed `mmc@74000`, name `8WPD3R`, and user capacity `7.3 GiB`.
   `bootcmd` is `run distro_bootcmd`. `boot_targets` is `mmc2 mmc1`.
   The pin 9 wire was still on the pad and connected to nothing. `part list mmc 2` printed `Partition Type: DOS`. Partition 1 starts at sector `8192`, size `524288`, type `0c Boot`. Partition 2 is extended. Logical partitions 5 through 9 are type `83`. The UUID prefix is `dad6aa39`. No partition name is printed. `ls mmc 2:1` printed `cmdline-a.txt`, `cmdline-b.txt`, `cmdline.txt`, `extlinux/`, `extlinux.conf`, `initrd`, `initrd-b`, `meson-gxl-s905x-p212.dtb`, `slot`, `vmlinuz`, and `vmlinuz-b`. The count was `10 file(s), 1 dir(s)`.
   The next command is read-only:

   ```text
   part list mmc 2
   ```

   `part list mmc 2` printed `Partition Type: DOS`. Partition 1
   starts at sector `8192`, size `524288`, type `0c Boot`. Partition
   2 is extended. Logical partitions 5 through 9 are type `83`. The
   UUID prefix is `dad6aa39`. No partition name is printed. `ls mmc 2:1` printed `cmdline-a.txt`, `cmdline-b.txt`, `cmdline.txt`, `extlinux/`, `extlinux.conf`, `initrd`, `initrd-b`, `meson-gxl-s905x-p212.dtb`, `slot`, `vmlinuz`, and `vmlinuz-b`. The count was `10 file(s), 1 dir(s)`. The
   splice left this DOS table in place. The next command is
   read-only:

   ```text
   ls mmc 2:1
   ```

   `ls mmc 2:1` printed `cmdline-a.txt`, `cmdline-b.txt`,
   `cmdline.txt`, `extlinux/`, `extlinux.conf`, `initrd`,
   `initrd-b`, `meson-gxl-s905x-p212.dtb`, `slot`, `vmlinuz`, and
   `vmlinuz-b`. The count was `10 file(s), 1 dir(s)`. The distro
   scan looks for `extlinux/extlinux.conf`. `ls mmc 2:1 extlinux`
   printed `./`, `../`, and `extlinux.conf` of 589 bytes. The count
   was `1 file(s), 2 dir(s)`. The config text has not been read.
   The next commands are read-only. Run them one at a time and
   paste the log. Load the files at `0x08000000`. The default
   `loadaddr` is `0x01000000`, the U-Boot text base.

   ```text
   printenv
   part list mmc 2 -bootable devplist
   printenv devplist
   fstype mmc 2:1
   fstype mmc 2:1 bootfstype
   printenv bootfstype
   ls mmc 2:1 /boot
   test -e mmc 2:1 /extlinux/extlinux.conf
   echo $?
   test -e mmc 2:1 /boot/extlinux/extlinux.conf
   echo $?
   size mmc 2:1 extlinux/extlinux.conf
   printenv filesize
   load mmc 2:1 08000000 extlinux/extlinux.conf
   printenv filesize
   md.b 08000000 24d
   size mmc 2:1 extlinux.conf
   load mmc 2:1 08001000 extlinux.conf
   printenv filesize
   md.b 08001000 24d
   cmp.b 08000000 08001000 24d
   load mmc 2:1 08000000 cmdline.txt
   printenv filesize
   md.b 08000000 c5
   load mmc 2:1 08000000 cmdline-a.txt
   printenv filesize
   md.b 08000000 c5
   load mmc 2:1 08000000 cmdline-b.txt
   printenv filesize
   md.b 08000000 c5
   load mmc 2:1 08000000 slot
   printenv filesize
   md.b 08000000 2
   fstype mmc 2:5
   fstype mmc 2:6
   fstype mmc 2:7
   fstype mmc 2:8
   fstype mmc 2:9
   mmc list
   mmc dev 1
   mmc dev 2
   ```

   Those commands have been run. `devplist=1`. `fstype mmc 2:1`
   printed `fat`. `test -e` of `/extlinux/extlinux.conf` returned 0.
   The `/boot` copy returned 1. Both copies matched all 589 bytes.
   The default label is `slot-a`. The console is
   `ttyAML0,115200n8`. The FDT line is
   `/meson-gxl-s905x-p212.dtb`. `slot` is `a` and a newline.
   `fstype` of partitions 5 through 9 printed no type name.
   `mmc dev 1` printed `Card did not respond to voltage select!
   : -110`. The following `mmc dev 2` printed no result line.
   `mmc dev` prints `switch to partitions` only after `mmc_init`
   returns. A later eMMC boot with no key printed
   `Scanning mmc 2:1...`, `Found /extlinux/extlinux.conf`,
   `1: slot-a`, and `Retrieving file: /vmlinuz`, then a new ROM
   banner. Board id printed 8, then 6. The next boot stopped for
   a key. `sysboot mmc 2:1 any 08000000 /extlinux/extlinux.conf`
   retrieved `/vmlinuz`, `/initrd`, and
   `/meson-gxl-s905x-p212.dtb`, printed the append line, and
   printed `Moving Image from 0x8080000 to 0x8200000, end=0xb330000`.
   `Loading Ramdisk` and `Starting kernel` are absent. A later boot set `kernel_addr_r` to `08200000`. `sysboot` printed no `Moving Image` line. It printed `## Flattened Device Tree blob at 08008000`, `Booting using the fdt blob at 0x8008000`, and `Loading Ramdisk to 3b430000, end 3cf2d137 ...`. The `OK` after that line is absent. A later boot kept `kernel_addr_r` at `08200000` and set `initrd_high` to 16 `f` digits. `Loading Ramdisk` was absent. `sysboot` printed `Loading Device Tree to 000000003cf21000, end 000000003cf2de62 ... OK`, then `fdt_find_or_add_subnode: memory: FDT_ERR_BADSTRUCTURE`, `ERROR: arch-specific fdt fixup failed`, `FDT creation failed!`, and `resetting ...`. `Starting kernel` is absent. The ramdisk line in that log is followed on the same line by a new ROM banner. Later eMMC boots reset at different places. Two printed the model line and the next line is a new ROM banner. One printed `Retrieving file: /extlinux/extlinux.conf` and the next line is a new ROM banner. One aborted after mark `34`: `esr 0x02000000`, relocated `elr 0x3ff7dff0`, code word `e906027f`, then `Resetting CPU`. Two stopped after mark `0b` and the next line is a new ROM banner. Two stopped at `[BL31]: GXL CPU setup!` and the next line is a new ROM banner. One printed the model line, then a PC alignment abort at `0x500d430690b9bce5`, then `System reset not supported`. One reached `=>`, accepted `setenv kernel_addr_r 08200000`, and the next line is a new ROM banner. One stopped during `Loading Environment from nowhere...` and the next line is a new ROM banner. Boots that reached `N` printed `N 00000000`. The mark image has no `amlogic_wdt` driver. A later boot printed `Using Device Tree in place at 0000000008008000` and `Starting kernel ...`. No kernel line and no new ROM banner follow. A later prompt printed `c11098d0: 00000000`. One `sysboot` then printed `bad MBR sector signature 0x0e30` 124 times, then read the config, `/vmlinuz`, `/initrd`, and the DTB. Every printed signature was `0x0e30`. A valid DOS signature is `55 aa`. That boot printed `Starting kernel ...`, then a synchronous abort: `esr 0x96000004`, `far 0x8b4e0000c206dd08`, relocated `elr 0x3ff7eb38`, `x20 0x8b4e0000c206dc90`, instruction `f9403e81`. The load is `ldr x1, [x20, #0x78]`. Offset `0x78` is `sibling_node` in `struct udevice`. `Starting kernel` is printed before `dm_remove_devices_active`. U-Boot then printed `Resetting CPU`, `bl31 reboot reason: 0xd`, and a new ROM banner. The following boot scanned without a key and the log ends at `Retrieving file: /vmlinuz`. A later prompt read eMMC sector 0. `mmc read` printed `1 blocks read: OK`. Bytes `0x1fe` and `0x1ff` are `55 aa`. A later read of sector `532480` printed `1 blocks read: OK`, and bytes `0x1fe` and `0x1ff` of that sector are `55 aa`. A later read of sector `796673` printed `1 blocks read: OK`, and those two bytes are `55 aa`. Later reads of sectors `6039554`, `6303747`, and `11546628` each printed `1 blocks read: OK`, and bytes `0x1fe` and `0x1ff` of those sectors are `55 aa`. The same prompt printed `c11098d0: 00000000`. `sysboot` with `kernel_addr_r` at `08200000` and both high addresses set to 16 `f` digits printed no `bad MBR` line, printed `Using Device Tree in place at 0000000008008000`, and printed `Starting kernel ...`. No abort line, no kernel line, and no new ROM banner follow. The next line is a new `GXL:BL1`. No `Resetting CPU` line and no `bl31 reboot reason` line are between them. The following boot printed `N 00000000`, marks through `34`, board id 7, and `=>`. Four later `load` commands printed no byte count, and the next line of each was a new `GXL:BL1`. One of them was the DTB. The file ends on `load mmc 2:1 08200000 /vmlinuz` with no result line. The operator power-cycled those ROM banners. A later prompt printed `out of memory` twice, `Adding partition for mmc@74000.blk:1 failed`, and `Card did not respond to voltage select! : -110`. Pin 9 was then unsoldered. A later prompt printed `Bus Speed: 40000000`, `Mode: MMC High Speed (52MHz)`, and `Bus Width: 8-bit`. `load` of the DTB printed `40547 bytes read`. `load` of `/initrd` printed `28299575 bytes read in 794 ms (34 MiB/s)`. The file ends on `load mmc 2:1 08200000 /vmlinuz` with no result line. `0x08080000` is not on a 2 MiB boundary. The device tree copy
   to `0x3cf21000` returned `OK`, and the memory-node fixup then
   failed. The next boot presses a key. At `=>`, do not run
   `mmc dev 1`. Sectors `0`, `532480`, `796673`, `6039554`,
   `6303747`, and `11546628` end in `55 aa`. Those commands
   have been run. The prompt printed `c11098d0: 00000000`.
   `sysboot` printed no `bad MBR` line. It printed `Using Device
   Tree in place at 0000000008008000` and `Starting kernel ...`.
   No abort line, no kernel line, and no new ROM banner follow. The next line is a new `GXL:BL1`. No `Resetting CPU` line and no `bl31 reboot reason` line are between them. The following boot printed `N 00000000`, marks through `34`, board id 7, and `=>`. Four later `load` commands printed no byte count, and the next line of each was a new `GXL:BL1`. One of them was the DTB. The file ends on `load mmc 2:1 08200000 /vmlinuz` with no result line. The operator power-cycled those ROM banners. A later prompt printed `out of memory` twice, `Adding partition for mmc@74000.blk:1 failed`, and `Card did not respond to voltage select! : -110`. Pin 9 was then unsoldered. A later prompt printed `Bus Speed: 40000000`, `Mode: MMC High Speed (52MHz)`, and `Bus Width: 8-bit`. `load` of the DTB printed `40547 bytes read`. `load` of `/initrd` printed `28299575 bytes read in 794 ms (34 MiB/s)`. The file ends on `load mmc 2:1 08200000 /vmlinuz` with no result line.
   The next line is a new `GXL:BL1`. The following boot reached
   `=>`. Four `load` commands then printed no byte count, and
   the next line of each was a new `GXL:BL1`. One of them loaded
   the DTB at `0x08008000`. The file ends on
   `load mmc 2:1 08200000 /vmlinuz` with no result line. The
   operator power-cycled those ROM banners. A later prompt
   printed `1 GiB` and `177 devices`. `load` of the DTB printed
   `out of memory` twice and `Adding partition for mmc@74000.blk:1
   failed`. `mmc info` printed `Card did not respond to voltage
   select! : -110`. `mmc dev 2` printed `switch to partitions #0,
   ERROR`. Pin 9 was then unsoldered. A later prompt printed
   `Bus Speed: 40000000` and `Mode: MMC High Speed (52MHz)`.
   The DTB load printed `40547 bytes read`. The initrd load
   printed `28299575 bytes read`. The file ends on
   `load mmc 2:1 08200000 /vmlinuz` with no result line. A later
   prompt loaded the DTB again (`40547 bytes read` in 3 ms).
   `load mmc 2:1 13000000 /initrd` printed no byte count. Later
   boots stopped at `[BL31]: GXL CPU setup!` and after mark
   `0b`. A later prompt printed `Bus Speed: 40000000` again.
   `size mmc 2:1 /vmlinux` left `filesize` unset.
   `size mmc 2:1 /vmlinuz` set `filesize=2f26a00`.
   `size mmc 2:1 /initrd` set `filesize=1afd137`. Those are the
   `ls` sizes. `mmc read` of 1, 16, 256, and 2048 blocks at
   sector `0x2000` each printed `blocks read: OK`.
   `load mmc 2:1 13000000 /initrd 100000 0` printed
   `1048576 bytes read in 29 ms (34.5 MiB/s)`. The DTB then
   printed `40547 bytes read`. Ten more 1 MiB loads of
   `/initrd`, from offset `0x100000` through `0x900000`,
   printed `1048576 bytes read`. The file ends on
   `load mmc 2:1 13a00000 /initrd 100000 a00000` with no
   byte count. Do not type into that line. Do not continue
   the chunk list. One earlier prompt already read the whole
   `/initrd`.    The stall also happens before `=>`. The stock dump's used
   DDR set is already 792 MHz. See T-0168. Do not write the
   stock BL2 over this FIP.

   A later SD boot of `tmp/p212-792-v1070.sd.bin` printed
   `EMMC:800`, `CHK:0`, `vcck` 1070 mV, `vddee` 1070 mV, board id
   7, rank 0+1 FAIL, rank 0 PASS, `AddrBus test pass!`, `1 GiB`,
   and `=>`. `usb start` found the SanDisk stick and one storage
   device. `load usb 0:1 08200000 /vmlinuz` printed
   `49441280 bytes read in 1304 ms`. That count is the file size.
   `crc32 08200000 2f26a00` printed `e69e10b9`. The file CRC is
   `29802e81`. `md.l 08200000 4` matched the file head.
   `md.l 09b430f0 4` matched Image offset `0x19430f0`.
   `md.l 0a5630f0 8` printed the Image bytes at offset
   `0x21830f0`, not the `primary_entry` bytes at `0x23630f0`.
   The prompt stayed at `=>`. The four quarter CRCs were
   `4e05dfc9`, `33f479b2`, `c5ee9598`, and `1ca69942`. The file
   quarters are `cde9c1a8`, `8254397c`, `51672035`, and
   `cc51592d`.    `md.l 0a3830f0 8` matched Image offset
   `0x21830f0`. A second `md.l 0a5630f0 8` matched that window.
   A later `crc32` of the same buffer again printed `e69e10b9`.
   `md.l 083e0000 4` and `md.l 09d230f0 4` matched the file.
   `md.l 0a7430f0 4` printed the same string window. Writes of
   `a5a5a5a5` at `0x0c000000` and `5a5a5a5a` at `0x0c1e0000`
   read back as written. The USB stick copy in
   `tmp/usb-boot-on-disk` matches `tmp/usb-boot`, and `vmlinuz`
   CRC is `29802e81`. `md.l 0a1a30f0 8` matched the file.
   `0a3830f0`, `0a5630f0`, `0a7430f0`, `0a9230f0`, and
   `0ab030f0` each printed the same eight words.    See T-0172.
   Do not `booti` or `sysboot` that buffer. The next command,
   `load mmc 2:1 08200000 /vmlinuz`, printed no byte count. The
   operator power-cycled that hang. See T-0173 and
   `misc/tv-boxes/gxl-tv-ram-check.md`.

   The next SD boot printed `EMMC:800`, `CHK:0`, `1070` mV,
   board id 8, `AddrBus test pass!`, and loaded the FIP from SD.
   After `[BL31]: GXL CPU setup!` it printed `sha fail.` twice.
   `mpu_config_enable` was absent. The next line is a new ROM
   banner. The following SD boot printed `mpu_config_enable:ok`
   and reached `=>`. See T-0174. That SHA failure happened on
   the SD boot. It is not a measured eMMC mismatch.

   The host files `tmp/p212-792-mk.sd.bin` and
   `tmp/p212-792-v1070.sd.bin` differ in 565 bytes. The suffix
   from `0xc200` is the same. Sector 1 differs in 48 bytes.
   Sector `0x5c` differs in the four 1070 mV immediates. Sector 0
   differs across the signed header. The live eMMC is not that
   host file until a compare says so. Compare first. Do not write
   from this prompt until that compare returns.

   Release pin 9 at `=>` so the eMMC can answer. The card stays
   in the slot. Numbers are hex. If a command prints no result
   line and no `=>`, stop.

```text
mmc dev 1
mmc read 02000000 0 1
mmc dev 2
mmc read 03000000 0 1
cmp.b 02000000 03000000 1bc
mmc dev 1
mmc read 02000000 1 7a0
mmc dev 2
mmc read 03000000 1 7a0
cmp.b 02000000 03000000 f4000
```

   `cmp.b` stops at the first difference. Paste that log before
   any write. Do not write sector 0 past byte `0x1BB`. Do not
   write a count above `0x10`.

   That compare has returned. Sector 0 stopped at byte 0: SD
   `0x14`, eMMC `0x54`. Sectors `1` through `0x7A0` stopped at
   byte 0: SD `0xd3`, eMMC `0x78`. The SD bytes match
   `tmp/p212-792-v1070.sd.bin`. The eMMC bytes match
   `tmp/p212-792-mk.sd.bin`. The later bytes are still
   unmeasured. The body buffers at `0x02000000` and `0x03000000`
   still hold that read if the prompt has run nothing since.
   Continue from sector 2. If that compare stops, paste the
   address before the next write.

   That continuation has returned. The 16-byte dumps match the
   two host files. The compare from sector `2` matched 46096
   bytes and stopped at `0x0200b610`: SD `0xc0`, eMMC `0x00`.
   That is sector `0x5c`, byte `0x10`. The sector 0 dumps match
   the same two files. eMMC sector 0 ends `55 aa`. SD sector 0
   ends `ff b2`. The sector 0 re-read overwrote the body
   buffers. The tail compare then re-read the body.

   That tail compare has returned. Sector 0 CRCs of the first
   `0x1BC` bytes were SD `1a41c466` and eMMC `7090978f`. Sector 1
   CRCs were SD `5144f574` and eMMC `3632eb49`. Sector `0x5c`
   CRCs were SD `d11e21ba` and eMMC `c05e6373`. The sector `0x5c`
   dumps show `c08580d2`, `c1858052`, `c08580d2`, and
   `c1858052` on SD, and `008c80d2`, `018c8052`, `007d80d2`, and
   `017d8052` on eMMC. The compare of sectors `0x5D` through
   `0x7A0` printed `Total of 952320 byte(s) were the same`.
   Those CRCs match the two host files. The live FIP body
   differs in sector 1 and sector `0x5c`. Sector 0 differs in
   the signed header. The DOS table is still on the eMMC.

   Release pin 9 at `=>` so the eMMC can answer. The card stays
   in the slot. Write one block at a time. `cp.b` returns to
   `=>` with no other line. The following `crc32` is the check
   that the copy happened. If a write prints no
   `blocks written: OK`, stop. If a compare is short of the
   full equal count, stop and do not run the rest of the paste.
   Do not write sector 0 past byte `0x1BB`. Do not reboot in
   this batch.

```text
mmc dev 1
mmc read 02000000 1 1
mmc dev 2
mmc write 02000000 1 1
mmc read 03000000 1 1
mmc dev 1
mmc read 01080000 1 1
cmp.b 03000000 01080000 200
crc32 03000000 200
mmc dev 1
mmc read 02000000 5c 1
mmc dev 2
mmc write 02000000 5c 1
mmc read 03000000 5c 1
mmc dev 1
mmc read 01080000 5c 1
cmp.b 03000000 01080000 200
crc32 03000000 200
mmc dev 1
mmc read 02000000 1 7a0
mmc dev 2
mmc read 03000000 1 7a0
cmp.b 02000000 03000000 f4000
mmc dev 2
mmc read 03000000 0 1
md.b 030001bc 44
crc32 030001bc 44
mmc dev 1
mmc read 02000000 0 1
crc32 02000000 1bc
cp.b 02000000 03000000 1bc
crc32 03000000 1bc
crc32 030001bc 44
md.b 030001f0 10
mmc dev 2
mmc write 03000000 0 1
mmc read 01080000 0 1
cmp.b 03000000 01080000 200
crc32 01080000 1bc
crc32 010801bc 44
md.b 010801f0 10
mmc dev 1
mmc read 02000000 0 1
cmp.b 02000000 01080000 1bc
```

   Each one-block write should print `1 blocks written: OK`.
   Sector 1 read-back CRC should be `5144f574`. Sector `0x5c`
   read-back CRC should be `d11e21ba`. The body compare should
   print `Total of 999424 byte(s) were the same`. The SD sector 0
   CRC of `0x1BC` bytes should be `1a41c466`. After `cp.b`, that
   same CRC should be on the splice buffer, and the tail CRC
   should match the pre-copy tail CRC. The mark-file tail CRC is
   `b02fa4cd`. Keep the live tail if that CRC differs and the
   tail still ends `55 aa`. If the tail does not end `55 aa`,
   stop before the sector 0 write. After the sector 0 write, the
   read-back should match all 512 splice-buffer bytes, the first
   444 bytes should match the card, and the tail should still
   end `55 aa`. Paste that log. The board id on this unit has
   printed 6, 7, and 8.
   `Wrong chip c0` means step 3 wrote the older card.
   `AddrBus test failed!!!` means step 3 did not replace the BL2.

   That write log has returned. Sector 1 and sector `0x5c` each
   printed `1 blocks written: OK`. Both read-backs matched 512
   bytes. The CRCs were `5144f574` and `d11e21ba`. Sectors `1`
   through `0x7A0` then matched all 999424 bytes. The live tail
   dump is the DOS table: partition 1 type `0c` at sector `8192`,
   size `524288`, and partition 2 type `0f` at sector `532480`.
   The tail CRC was `d68c688b`, and the tail ended `55 aa`.
   `cp.b` returned to `=>`. The splice-buffer CRC became
   `1a41c466`, and the tail CRC stayed `d68c688b`. The sector 0
   write printed `1 blocks written: OK`. One pasted line was cut
   to `cmp.b 03000000 0108`. U-Boot printed the `cmp` usage and
   returned to `=>`. The next compare matched 512 bytes. The
   read-back CRC of the first 444 bytes was `1a41c466`. Those
   444 bytes matched the card. The tail CRC stayed `d68c688b`,
   and the tail still ended `55 aa`.

   The next boot is from the eMMC. Power off. Leave pin 9 off
   the pad. The card may stay in the slot. Power on and press a
   key before autoboot. Paste the log from the ROM banner
   through `=>`, or through the last line if the prompt is
   absent. Do not run `sysboot`, `booti`, or
   `load mmc 2:1 08200000 /vmlinuz`. If the boot loops, power
   off, hold pin 9 to ground, and boot the SD card.

`stock-user.img` is the way back to the vendor disk. Restoring it is
a different write from the four commands above, and this section has
not done it. The S65 stock BL2 is `gxl gd63f2e8`. This recovery file
has not been written to the S65.
