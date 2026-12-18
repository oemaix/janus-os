# Flashing a Janus image onto the Bestv R3300-L and the Jiesai S65

| Field | Value |
|-------|-------|
| Status | Lab procedure, not yet performed |
| Date | 2026-12-11 |
| Boards | `bestv-r3300-l`, `jiesai-s65` |
| Measured hardware | `misc/tv-boxes/gxl-tv-board-spec.md` |
| Image decision | `misc/tv-boxes/gxl-tv-profile-gap.md` |

This file is how to write one finished raw image into the eMMC user
area of either lab unit. It is not part of the definition suite. It
adds no requirement. The image is the D-0088 disk: p212
`u-boot.gxl.sd.bin` at sector 1, `JANUS_BOOT` at 4 MiB, and a slot
layout that has to fit 7456 MiB (*10* §3.9, FR-STB-007). The flash
steps stay in this file. *24* records that flash as "won't work" until a Janus image
has booted.

No step below has been run as a flash. The commands and the disk map
come from the captures. Where a step depends on a tool the captures
never invoked, the step says so and stops.

The file to write is that image, called `disk.img` below. Sector 0 is
the DOS table. The FIP occupies the rest of the first 4 MiB. The
partitions start at 4 MiB. The published p212 BL2 is `gxl gc3c9a84`.
The Bestv dump runs `gxl g64082aa`. The S65 dump runs `gxl gd63f2e8`.
Both dumps carry an ACS `ddrs_` set of version 3 and length `0x338`.
The p212 set is version 2 and length `0x180`. A training miss never
prints U-Boot. That outcome has not been seen. It is not a measured
failure of the partitions.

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
None of the three results below has been seen with a Janus image.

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

If the mask ROM loops on `SD:` and `USB:` and never starts U-Boot, the
new BL2 did not finish. The published p212 BL2 has not trained DDR on
these units. The ramfs shell is gone, and `stock-user.img` is still
on the SD card. The ROM line in section 2 shows that the SD slot is
examined. This lab has no completed restore from that loop. That is
why step 6 exists before step 7, and why step 7 is the commit.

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
shell. The FIP inside `disk.img` is the p212 file. The Le Potato FIP
and an Amlogic burn package are not this procedure.
