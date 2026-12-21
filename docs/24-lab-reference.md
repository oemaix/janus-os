# 24 — Lab reference

| Field | Value |
|-------|-------|
| Status | Draft |
| Version | 0.1.0 |
| Last updated | 2026-12-21 |

This file is a quick reference for the lab bench. Read it before
treating a board profile, or a finished item in *13*, as something the
bench has already seen. *10* is the hardware the image accepts, and the
test a release owes. *13* is what the code contains. A row here can say
"not tested" while the image still contains that feature. "won't work"
is a failure this bench has seen. This file adds no requirement.

Change a cell when a named board has an outcome. Leave "not tested"
until then. The Mark column is the same word, for a quick scan.

| Word | Mark | Meaning |
|------|------|---------|
| works | ✅ | The bench has seen this succeed. |
| partial | ⚠️ | It works in part, or only part of it was tried. The row names the limit. |
| won't work | ❌ | The bench has seen this fail. Do not try that again. The row names how. |
| not tested | ➖ | This bench has no result yet. |

`x86_64-test` is the CI guest. It is not a lab board.

## 1. Boards

| Mark | Board | Profile | Lab |
|------|-------|---------|-----|
| ✅ | Raspberry Pi Zero 2 W | `rpi-zero-2w` | works |
| ✅ | Libre Computer Le Potato | `le-potato` | works |
| ✅ | NanoPi R4S | `nanopi-r4s` | works |
| ✅ | Yanyu STX-R19F | `yanyu-stx-r19f` | works. Janus boots, including Limine. The jack map in *10* §3.1 was read on OpenWrt. |
| ✅ | StarFive VisionFive 2 | `visionfive2` | works |
| ➖ | ROCK Pi 4C v1.2 | `rockpi-4c` | not tested. The unit is in the lab. The Janus image has not been booted. |
| ❌ | Bestv R3300-L | `bestv-r3300-l` | won't work. The unit is in the lab: 1 GiB RAM and a 7456 MiB eMMC user area. Other RAM sizes exist. The profile names `eth0` and installs the p212 FIP and `meson-gxl-s905x-p212.dtb` (D-0088). The booted tree drops HS200 and the p212 256 MiB CMA node, and it keeps 1.8 V DDR (T-0134). It does not choose a RAM size. Writing the image this tree builds to the soldered eMMC does not boot and bricks the unit: the DRAM frequency is still the published p212 clock (D-0089, T-0175). No Janus userspace has been booted. The later bootloader is <https://github.com/oemaix/gxl-tv-boot>, once the faults still open there are closed (*10* §3.9, D-0082). |
| ❌ | Jiesai S65 | `jiesai-s65` | won't work. The unit is in the lab: 1 GiB RAM and a 7456 MiB eMMC user area. Other RAM sizes exist. The same image, including the T-0134 tree edit. This unit has no radio. Writing the image this tree builds to the soldered eMMC does not boot and bricks the unit (D-0089, T-0175, *10* §3.9, D-0082). No Janus userspace has been booted. |
| ➖ | Toybrick TB-RK3399ProD | `toybrick-tb-rk3399prod` | not tested. The unit is in the lab, marked `T331040232D`: 6 GiB RAM, 4 GiB usable and 2 GiB reserved for the NPU, and 32 GiB eMMC. Other variants exist. The profile names `eth0` and does not choose a RAM size, an eMMC size, a bootloader, or a device tree. No Janus image has been booted (*10* §3.11, D-0087). |
| ➖ | Intel NUC Kit D54250WYK | `intel-nuc-d54250wyk` | not tested. The unit is in the lab. RAM, disk, PCI path, and firmware mode are unread. The profile names `eth0`, takes RAM from the firmware memory map, and installs Limine for legacy BIOS and for UEFI (D-0090, D-0092, T-0177, *10* §3.12). A closure deploy replaces `EFI/BOOT/BOOTX64.EFI` from that closure (T-0183). The Yanyu BIOS-only Limine path is not this recipe. No Janus image has been booted. |
| ➖ | Khadas VIM1 | `khadas-vim1` | not tested. The unit is in the lab. The revision is unread. Original VIM1 is PCB V1.2. VIM1 V14 is a different PCB and is rated for DDR3 at 912 MHz. The profile names `eth0` and installs the `khadas-vim` FIP and `meson-gxl-s905x-khadas-vim.dtb`. That ACS trains DDR3 at 768 MHz. The profile does not choose a DRAM frequency (D-0091, T-0176, *10* §3.13). The FAT copy drops the 256 MiB CMA node and disables the mainline Bluetooth node. eMMC HS200 stays (T-0181). No Janus image has been booted. |
| ➖ | Raspberry Pi 4 / CM4 | `rpi4` | not tested |
| ➖ | Raspberry Pi 3 / 3+ | `rpi3` | not tested |
| ➖ | Raspberry Pi 2 v1.1 | `rpi2` | not tested |
| ⚠️ | Raspberry Pi 1 Model B | `rpi1` | partial. The unit is in the lab. Rev 1 and rev 2 share one image. The profile names `eth0` and does not choose a RAM size. The first boot reached login. `JANUS_STATE` stayed at the flashed 512 MiB, and `sops-install-secrets` died with `SIGILL`. The fixed image has not been rebooted (*10* §3.14, D-0095, T-0207, T-0208). |

## 2. Peripherals

| Mark | Peripheral | Board | Lab |
|------|------------|-------|-----|
| ✅ | Onboard radio, 2.4 GHz WPA2 access point | Zero 2 W | works |
| ✅ | RTL8188CUS (`0bda:8176`) station, backup beside Ethernet | Le Potato | works |
| ✅ | RTL8188GU (`0bda:b711`), FAST FW150US 免驱版 2.0 | Le Potato | works. Access point. The same retail name without 免驱版 2.0 is RTL8188EUS (`0bda:8179`), a station. |
| ✅ | RTL8188EUS (`0bda:8179`) station | NanoPi R4S | works |
| ⚠️ | RTL8192EU (`0bda:818b`) access point, 2.4 GHz | Le Potato | partial. Tried briefly. |
| ✅ | Fibocom NL668 (`05c6:90b6`), Ethernet mode | Le Potato | works. DHCP answers when the SIM and the antennas are fitted. Janus sends no APN. |
| ⚠️ | Dell DW5550 / 2XGNJ (`413c:818d`) | NixOS host, not a Janus board | partial. 2026-12-08, no SIM and no antennas. `lsusb` `413c:818d`, product Dell DW5550. The host netdev was `wwp0s20f0u2i6` and it was down. No Janus image. |
| ⚠️ | Quectel EC20CEFA-MINIPCIE-C (`2c7c:0125`) | NixOS host, not a Janus board | partial. 2026-12-08, no SIM and no antennas. `lsusb` names it EC25. The host netdev was `wwp0s20f0u2i4` and it was down. No Janus image. |
| ⚠️ | Quectel EC20CEHDLG-128-SNNS1 (`2c7c:0125`) | NixOS host, not a Janus board | partial. 2026-12-08, no SIM and no antennas. No GPS. Same USB ID, and `lsusb` names it EC25. The host netdev was `wwp0s20f0u2i4` and it was down. No Janus image. |
| ⚠️ | Quectel EC20CEA-MINIPCIE-C (`05c6:9215`) | NixOS host, not a Janus board | partial. 2026-12-08, no SIM and no antennas. `lsusb` prints Acer Gobi 2000 and Quectel EC20 LTE. The host netdev was `wwp0s20f0u2i4` and it was down. No Janus image. |
| ✅ | EigenComm (`19d1:0001`), Ethernet WWAN | Zero 2 W | works |
| ✅ | Waveshare 1.3" panel, SPI | Zero 2 W | works |
| ✅ | mcuzone INA219 (`0x40`) | Zero 2 W | works |
| ⚠️ | CSR dongle (`0a12:0001`) | Le Potato | partial. The dongle is present. Audio has not been tried. |

Every other peripheral marked supported in *10* §4.3 is not tested on
this bench. That includes the USB Ethernet adapters, the MediaTek
sticks, the Huawei modems, the Quectel EM12, and the Pi 3 and Pi 4
onboard radios. The EC20 and DW5550 rows above were enumerated on a
NixOS host. No Janus image has dialed them.

RTL8188CUS as an access point measured about 4 Mbit/s. Janus does not
offer that role.

## 3. Major features

| Mark | Feature | Lab |
|------|---------|-----|
| ✅ | Boot a Janus image | works on Zero 2 W, Le Potato, NanoPi R4S, Yanyu, and VisionFive 2. ROCK Pi 4C, Pi 4, Pi 3, and Pi 2 are not tested. The Pi 1 Model B first boot reached login. `JANUS_STATE` stayed 512 MiB and the Go secrets binaries died with `SIGILL`. The fixed image has not been rebooted (D-0095, T-0207, T-0208). The Bestv R3300-L and the Jiesai S65 will not boot this image. Writing it to the eMMC does not start and bricks the unit (D-0089). No Janus userspace has booted. The Toybrick TB-RK3399ProD is in the lab. That profile does not choose a bootloader or a device tree, and no Janus image has been booted on it. The Intel NUC D54250WYK and the Khadas VIM1 are in the lab. The NUC image installs Limine for legacy BIOS and for UEFI. The VIM1 image installs the `khadas-vim` FIP. No Janus image has been booted on either. The VIM1 revision is unread. |
| ➖ | Play on the board connector | not tested. The boards that may play are *10* §3.10. The image can start Kodi on a generated local file. This bench has not seen the picture. |
| ➖ | Soloist (music play) | not tested. Play on the board connector. |
| ➖ | Set-top and Kodi (video play) | not tested. The image can start Kodi on a generated local file, bars and a tone. This bench has not seen it. A carrier stream is not configured. |
| ➖ | LLM | not tested. |
| ⚠️ | Print server | partial. 2026-12-20, `rpi1`: a declared P1007 enumerated as `03f0:4817`, the CUPS USB backend saw it, the queue stayed unbound, and Avahi exited because `ConfigurationDirectory` wrote to read-only `/etc`. No page has been printed. The allowlist is *10* §4.15 (D-0093). The Epson ME 30 is not a row (Q-0099). |
| ✅ | Power cut | works. Repeated cuts in the lab. |
| ✅ | Ethernet WAN and LAN, DHCP, NAT, firewall | works on the boards that boot Janus. |
| ✅ | PPPoE | works |
| ✅ | Wi-Fi access point | works. Zero 2 W onboard radio, and Le Potato with RTL8188GU. Pi 3 and Pi 4 onboard radios are not tested. |
| ✅ | Wi-Fi station as a backup WAN | works. RTL8188CUS on Le Potato, beside Ethernet. |
| ✅ | WWAN | works. NL668 on Le Potato, and EigenComm on the Zero 2 W. |
| ✅ | A second WAN taking over | works |
| ✅ | Proxy carrying LAN traffic | works. An older image on wuxiao (2026-10-18) failed TCP on the sing-box system stack. This image uses the gvisor stack. |
| ✅ | Subscription refresh | works |
| ⚠️ | Maintenance page | partial. It does the job. It is still awkward to use. |
| ⚠️ | Status panel | partial. It does the job on the Zero 2 W. It is still awkward to use. |
| ✅ | Tailscale | works |
| ➖ | WireGuard | not tested |
| ✅ | A/B slot update | works. Writing the inactive slot and booting it works. A failed deploy rolls back: the next boot without `janus-build deploy --confirm` returns to the previous slot. |

Figures in *10* §5 are targets for a later bench. ROCK Pi 4C, the
Yanyu, the Intel NUC D54250WYK, and the Khadas VIM1 are marked
untested there.
