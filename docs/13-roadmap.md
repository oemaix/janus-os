# 13 — Roadmap

| Field | Value |
|-------|-------|
| Status | Draft |
| Version | 0.1.0 |
| Last updated | 2026-12-12 |

This file is the implementation plan, the progress of the code, and the
notes for work that is specified but not started. What the lab has
tried is *24*. Choices are *18*.
Explanations are *19*. Implementation tarpits are *22*. Accepted ADRs
are `docs/adr/`.

## 1. Phased roadmap

1.0 is every Tier 1, Tier 2, and Tier 3 board in *10* and every
peripheral marked supported there (D-0046). Phases 0–4 are the
order the work landed. Phase 5 has not landed. Tier 1 remains the release-blocking boot and
power-cut. Tier 3 ships the profile. The Future list stays after 1.0.

### Phase 0 — Foundations (repo skeleton)

* Flake, `mkRouter`, `x86_64-test` board, module skeleton with option
  types and assertions, options-doc generation, CI for eval tests.
* CLI specified in *14* and *16* before the commands are implemented.
* Storage: partition model, read-only root via `/etc` overlay, image
  builder with f2fs + FAT, VM boot test.

### Phase 1 — Router core (MVP, no proxy)

* LAN VLANs, WAN `dhcp`/`static`/`pppoe`, multi-WAN roles `default` /
  `backup` / `custom`, LANs with DHCPv4 + static leases, zone firewall,
  NAT, port forwards, IPv6 modes `disabled`/`ula-only`/`delegated`.
* SSH key-only, `janus` CLI as specified in *14*.
* `janus-build init`, `secret`, `check`, `build`, and `update` (*16*).
* sops-nix and age for every credential in FR-SEC-002: PPPoE, Wi-Fi, a subscription URL, a manual node, WireGuard, the Tailscale auth key, and the maintenance-page passphrase.
* Boards (Tier 1): NanoPi R4S, Raspberry Pi Zero 2 W, Le Potato,
  Yanyu STX-R19F. 
* Monitoring: counters + vnstat. The connection audit is FR-MON-007.

### Phase 2 — Circumvention

* Canonical node model, Janet normalizer (share links, Clash, sing-box),
  matchers (regex, glob, PEG), labels, rules, traffic modes.
* sing-box renderer, TUN interception v4+v6, fail-closed.
* DNS policy layer (split, encrypted, fake-IP, carrier-resolver policy,
  plaintext interception).
* Build-time snapshot, runtime refresh with rollback, Geo data pipeline.
* Example configuration templates (regions, usages).
* VMess in the canonical model. Hot override for an existing subscription URL.
* `janus-build fleet`, `status`, and `backup` (*16*, FR-OPS-012).
* `janus dns check`.

### Phase 3 — Breadth

* Xray renderer with capability assertions.
* WWAN peripherals (ECM/NCM/RNDIS, QMI/MBIM), backup WAN failover.
* Wi-Fi AP peripherals.
* Remote access: Tailscale into the `mgmt` zone. Optional WireGuard to a user endpoint. No reverse SSH.
* Boards: RPi 3 (Tier 2).
* Hot overrides for static leases and Wi-Fi passphrase.
* Remote closure deployment (`janus-build deploy`).

### Phase 4 — Polish

* HMI daemon. The interaction model is *15*. The first profile is the Waveshare 1.3" OLED HAT (*10* §4.6). Implemented; see Progress.
* Flow export (IPFIX) and a Prometheus endpoint. Implemented; see Progress.
* VisionFive 2, RPi 2 (Tier 3). Implemented; see Progress.
* A/B image slots. Implemented; see Progress.
* Maintenance page limited to status, maintenance actions, and hot overrides (*20*). Implemented; see Progress.
* Operator manual in English, Russian, and Persian: build, flash, deploy, audit, A/B slots, the status panel, the maintenance page, Tier 3 boards, flow export, and the Prometheus endpoint. Implemented; see Progress.

### Phase 5 — Set-top

The board profiles are in the tree. The open note on the boot rows is the boot the lab sees (*10* §3.9, §3.11, *24*). `janus.video` is in the tree and stays off. The network part of the second row is in the tree and stays off unless the operator writes it. The player package and the embed have landed and stay off unless the operator turns them on, so a 1.0 image does not start them (D-0046, D-0082). The contract stays *02* UC-27, FR-STB-001..007, D-0082, and D-0085.

* How `bestv-r3300-l` and `jiesai-s65` boot on the bench (*10* §3.9, *24*). The profiles are in the tree and `mkRouter` accepts them. Each names `eth0` and does not choose a WAN or add a second port. An untagged WAN uses the existing DHCP WAN, and SSH is the existing key login. The image is one FIP at sector 1, `meson-gxl-s905x-p212.dtb`, and the D-0055 layout (D-0088, FR-STB-007). The signed BL2 is the p212 BL2 at an ACS DDR clock of 792 MHz, and BL30 accepts chip id `0xc0` (T-0137, T-0138). That tree is not booted raw: HS200 is removed, the eMMC clock is 50 MHz, 1.8 V DDR and `VDDIO_BOOT` at 1.8 V stay, and the 256 MiB `linux,cma` node is removed (T-0134). `le-potato` is not that FIP. The profile does not choose a RAM size or a CMA size. The slot layout has to fit the measured 7456 MiB user area. U-Boot waits 2 seconds for any key and then runs `distro_bootcmd` (T-0135). An unmodified ACS clock of 912 MHz failed AddrBus on the Bestv unit. The 792 MHz BL2 passed AddrBus and then BL30 reset on `Wrong chip c0` (T-0137, T-0138). With the chip check, U-Boot printed `<debug_uart>`, `F`, and `fdtdec_setup` through `d8` and `initf_upl`. The header words matched the file. The scan inside `initf_dm` printed `A rsa_mod_exp` and `chosen` at offset `00000290` with `z`, `l`, and `b`. On the card that writes 0 to the GX watchdog, `board_init_f` printed `P 00000000 03ff7e30`, `W 01205dbf`, `M 00205dbf`, and `N 00000000`. The addresses were `01098b80 010a2dc8 010acd40`. The BL33 log size was `0x000b7e00`. Board id printed 6 and 7. One boot aborted after `w` on `root_driver` (`esr 0x96000000`, `far 0xccfb0000a82b0000`). The other aborted after `s` on `fixed_factor_clock` (`esr 0x96000010`, `far 0x79f912c8`). Both then printed `System reset not supported` (T-0139, T-0140, T-0141, T-0142, T-0143, T-0144, T-0145, T-0146, T-0147, T-0148, T-0149, T-0150, T-0151, T-0152, T-0153, T-0154, T-0155, T-0156, T-0157, T-0158, T-0159, T-0160, T-0161, T-0162, T-0163, T-0164, T-0165, T-0166). The clean card printed `N 00000000` and then stopped. Both boots were board id 6. The BL33 log size was `0x000b5e00`. There was no abort, no reset, and no banner. The mark card printed `01` through `34`, the `p212` banner, and `1 GiB`. One boot with a key printed `=>`. Two boots without a key stopped at `Card did not respond to voltage select! : -110`. Later boots of that card stopped after `0b`, after the model line, and in an abort at `0x3ffe970` (`esr 0x02000000`, T-0167). One prompt read 1953 SD blocks, selected `mmc2`, and did not return from `mmc write` of 1952 blocks at eMMC sector 1. Sector 0 was not written. Two eMMC reads of sector 1 match: `7a168382deeba2c064f26e72296c6569` then `@AML`. The mark image starts `786ff96c80a76a159fb47bf1e68df111`. The stock dump starts `bcd959ea63597ceabe6f959f145e9d48`. The mark write did not replace sector 1. Sector 2 compared equal and is shared padding. Sector `0x100` starts `0xd1` on the eMMC and `0x61` in the mark image. Sector `0x7A0` starts `0xbb` on the eMMC and `0x34` in the mark image. A one-block write of sector 1 then printed `1 blocks written: OK`, and the read-back matched all 512 bytes. A two-block write at sector `0x100` printed `2 blocks written: OK`, and the read-back of that sector matched all 512 bytes. A 16-block write at sector `0x791` printed `16 blocks written: OK`, and the read-back of sector `0x7A0` matched all 512 bytes. Sector `0x141` differed (`0x5f` on the eMMC, `0x9b` on the card). A 64-block write at sector `0x102` printed `64 blocks written: OK`, and the read-back matched all 512 bytes. Sector `0x1C1` differed (`0xac` on the eMMC, `0x32` on the card). A 128-block write at sector `0x142` printed no result line. The next SD boot aborted once after `0f` at `0x3ffbe00` (`esr 0x02000000`). A later boot reached `=>`. Sector `0x142` then differed: eMMC `0xf8`, card `0x7e`. Sector `0x1C1` still differed (`0xac` on the eMMC, `0x32` on the card). A following 64-block write at sector `0x142` printed no result line. Four later SD boots stopped during environment load, after `0b`, after `0f`, and during `GXL CPU setup`. The boot that reached `=>` still read sector `0x142` as `0xf8` against `0x7e`. A 16-block write there printed `16 blocks written: OK`, and the read-back of sector `0x151` matched all 512 bytes. Sector `0x161` differed (`0x49` on the eMMC, `0x9f` on the card). A 16-block write at sector `0x152` printed `16 blocks written: OK`, and the read-back matched all 512 bytes. Sector `0x171` differed (`0x43` on the eMMC, `0x1c` on the card). A 16-block write at sector `0x162` printed `16 blocks written: OK`, and the read-back matched all 512 bytes. Sector `0x181` differed (`0x5c` on the eMMC, `0xa4` on the card). A 16-block write at sector `0x172` printed `count 16 ...` and then a prompt, with no `blocks written` line. The read-back of sector `0x181` then matched all 512 bytes. The sector 0 splice printed `1 blocks written: OK`, and the read-back of the first 444 bytes matched. Two eMMC cold boots looped at `SIG CHK : 231` after the BL30 load. A later SD boot reached `=>`. Sector `0xAD` differs in 16 bytes, from byte `0x142` through `0x15f`. Sectors `0xAE` through `0xEB` matched all 31744 bytes. A one-block write of sector `0xAD` printed `1 blocks written: OK`, and the read-back matched all 512 bytes. A compare of sectors `0x81` through `0xEB` after that write printed `Total of 54784 byte(s) were the same`. Two later eMMC cold boots loaded BL30 and then BL31 from eMMC at `0x20200` to `0x05100000`, and printed `SIG CHK : 231 for address 0x05100000` and `reset...`. A later SD boot reached `=>`. A compare of BL31 sectors `0x101` through `0x1C2` stopped at offset `0x1942`: eMMC `0x89`, card `0xdc`, `6466` bytes the same. That offset is sector `0x10D`, byte `0x142`. The dumps of sector `0x10D` differ in 16 bytes, from byte `0x142` through `0x15f`. A compare of sectors `0x10E` through `0x1C2` stopped at offset `0x2782`: eMMC `0x00`, card `0x35`, `10114` bytes the same. That offset is sector `0x121`, byte `0x182`. The dumps of sector `0x121` differ in 16 bytes, from byte `0x182` through `0x19f`. Those 16 eMMC bytes are `0x00`. Sectors `0x122` through `0x1C2` matched all 82432 bytes. One-block writes of sectors `0x10D` and `0x121` each printed `1 blocks written: OK`, and each read-back matched all 512 bytes. A compare of sectors `0x101` through `0x1C2` after those writes printed `Total of 99328 byte(s) were the same`. A compare of FIP header sectors `0x61` through `0x80` printed `Total of 16384 byte(s) were the same`. The gap sectors `0x1C3` through `0x1E0` matched all 15360 bytes. The BL33 compare of sectors `0x2A1` through `0x360` stopped at offset `0x9942`: eMMC `0xb4`, card `0x2c`, `39234` bytes the same. That offset is sector `0x2ED`, byte `0x142`. Sectors `0x1E1` through `0x2A0` and `0x361` through `0x790` matched their compare lengths. The dumps of sector `0x2ED` differ in 16 bytes, from byte `0x142` through `0x15f`. A compare of sectors `0x2EE` through `0x360` stopped at offset `0x5F42`: eMMC `0x94`, card `0xd2`, `24386` bytes the same. That offset is sector `0x31D`, byte `0x142`. The dumps of sector `0x31D` differ in 16 bytes, from byte `0x142` through `0x15f`. A compare of sectors `0x31E` through `0x360` stopped at offset `0x7F83`: eMMC `0x28`, card `0xd0`, `32643` bytes the same. That offset is sector `0x35D`, byte `0x183`. The dumps of sector `0x35D` differ in 15 bytes, from byte `0x183` through `0x19f`. Byte `0x182` matches. Sectors `0x35E` through `0x360` matched all 1536 bytes. Sectors `1` through `0x60` matched all 49152 bytes. Sectors `0x791` through `0x7A0` matched all 8192 bytes. Sectors `0xEC` through `0x100` matched all 10752 bytes. One-block writes of sectors `0x2ED`, `0x31D`, and `0x35D` each printed `1 blocks written: OK`, and each read-back matched all 512 bytes. A compare of sectors `0x2A1` through `0x360` after those writes printed `Total of 98304 byte(s) were the same`. Three eMMC boots, with the card removed and the pin 9 wire connected to nothing, each printed `EMMC:0` and loaded BL30, BL31, and BL33 from eMMC. BL33 size was `0x000b6000`. No `SIG CHK` line. The first boot stopped after mark `0b`. The second boot printed marks `16` and `17`, then `D`, then a synchronous abort: `esr 0x96000210`, `far 0x8`, `elr 0x10295f8`, `x0` `0`. The handler printed `System reset not supported`. The third boot printed the `p212` banner, `1 GiB`, `Hit any key to stop autoboot`, and `=>`. At that prompt, `mmc dev 2` selected `mmc2`, `mmc info` printed `mmc@74000`, name `8WPD3R`, user capacity `7.3 GiB`, `bootcmd=run distro_bootcmd`, and `boot_targets=mmc2 mmc1`. The pin 9 wire was still on the pad and connected to nothing. `part list mmc 2` printed `Partition Type: DOS`. Partition 1 starts at sector `8192`, size `524288`, type `0c Boot`. Partition 2 is extended. Logical partitions 5 through 9 are type `83`. The UUID prefix is `dad6aa39`. No partition name is printed. `ls mmc 2:1` printed `cmdline-a.txt`, `cmdline-b.txt`, `cmdline.txt`, `extlinux/`, `extlinux.conf`, `initrd`, `initrd-b`, `meson-gxl-s905x-p212.dtb`, `slot`, `vmlinuz`, and `vmlinuz-b`. The count was `10 file(s), 1 dir(s)`. `ls mmc 2:1 extlinux` printed `./`, `../`, and `extlinux.conf` of 589 bytes. The count was `1 file(s), 2 dir(s)`. `test -e mmc 2:1 /extlinux/extlinux.conf` returned 0. The `/boot` copy returned 1. Both `extlinux.conf` copies matched all 589 bytes. The default label is `slot-a`. The console is `ttyAML0,115200n8`. The FDT line is `/meson-gxl-s905x-p212.dtb`. `slot` is `a` followed by a newline. `fstype` of partitions 5 through 9 printed no type name. `mmc dev 1` printed `Card did not respond to voltage select! : -110`. The following `mmc dev 2` printed no result line. A later eMMC boot with no key printed `Scanning mmc 2:1...`, `Found /extlinux/extlinux.conf`, `1: slot-a`, and `Retrieving file: /vmlinuz`, then a new ROM banner. Board id printed 8, then 6. `sysboot mmc 2:1 any 08000000 /extlinux/extlinux.conf` then printed `Moving Image from 0x8080000 to 0x8200000, end=0xb330000`. `Loading Ramdisk` and `Starting kernel` are absent. A later boot set `kernel_addr_r` to `08200000`. `sysboot` printed no `Moving Image` line. It printed `## Flattened Device Tree blob at 08008000`, `Booting using the fdt blob at 0x8008000`, and `Loading Ramdisk to 3b430000, end 3cf2d137 ...`. The `OK` after that line is absent. A later boot kept `kernel_addr_r` at `08200000` and set `initrd_high` to 16 `f` digits. `Loading Ramdisk` was absent. `sysboot` printed `Loading Device Tree to 000000003cf21000, end 000000003cf2de62 ... OK`, then `fdt_find_or_add_subnode: memory: FDT_ERR_BADSTRUCTURE`, `ERROR: arch-specific fdt fixup failed`, `FDT creation failed!`, and `resetting ...`. `Starting kernel` is absent. The ramdisk line in that log is followed on the same line by a new ROM banner. Later eMMC boots reset at different places. Two printed the model line and the next line is a new ROM banner. One printed `Retrieving file: /extlinux/extlinux.conf` and the next line is a new ROM banner. One aborted after mark `34`: `esr 0x02000000`, relocated `elr 0x3ff7dff0`, code word `e906027f`, then `Resetting CPU`. Two stopped after mark `0b` and the next line is a new ROM banner. Two stopped at `[BL31]: GXL CPU setup!` and the next line is a new ROM banner. One printed the model line, then a PC alignment abort at `0x500d430690b9bce5`, then `System reset not supported`. One reached `=>`, accepted `setenv kernel_addr_r 08200000`, and the next line is a new ROM banner. One stopped during `Loading Environment from nowhere...` and the next line is a new ROM banner. Boots that reached `N` printed `N 00000000`. The mark image has no `amlogic_wdt` driver. A later boot printed `Using Device Tree in place at 0000000008008000` and `Starting kernel ...`. No kernel line and no new ROM banner follow. A later prompt printed `c11098d0: 00000000`. One `sysboot` then printed `bad MBR sector signature 0x0e30` 124 times, then read the config, `/vmlinuz`, `/initrd`, and the DTB. Every printed signature was `0x0e30`. A valid DOS signature is `55 aa`. That boot printed `Starting kernel ...`, then a synchronous abort: `esr 0x96000004`, `far 0x8b4e0000c206dd08`, relocated `elr 0x3ff7eb38`, `x20 0x8b4e0000c206dc90`, instruction `f9403e81`. The load is `ldr x1, [x20, #0x78]`. Offset `0x78` is `sibling_node` in `struct udevice`. `Starting kernel` is printed before `dm_remove_devices_active`. U-Boot then printed `Resetting CPU`, `bl31 reboot reason: 0xd`, and a new ROM banner. The following boot scanned without a key and the log ends at `Retrieving file: /vmlinuz`. A later prompt read eMMC sector 0. `mmc read` printed `1 blocks read: OK`. Bytes `0x1fe` and `0x1ff` are `55 aa`. A later read of sector `532480` printed `1 blocks read: OK`, and bytes `0x1fe` and `0x1ff` of that sector are `55 aa`. A later read of sector `796673` printed `1 blocks read: OK`, and those two bytes are `55 aa`. Later reads of sectors `6039554`, `6303747`, and `11546628` each printed `1 blocks read: OK`, and bytes `0x1fe` and `0x1ff` of those sectors are `55 aa`. The same prompt printed `c11098d0: 00000000`. `sysboot` with `kernel_addr_r` at `08200000` and both high addresses set to 16 `f` digits printed no `bad MBR` line, printed `Using Device Tree in place at 0000000008008000`, and printed `Starting kernel ...`. No abort line, no kernel line, and no new ROM banner follow. The next line is a new `GXL:BL1`. No `Resetting CPU` line and no `bl31 reboot reason` line are between them. The following boot printed `N 00000000`, marks through `34`, board id 7, and `=>`. Four later `load` commands printed no byte count, and the next line of each was a new `GXL:BL1`. One of them was the DTB. The file ends on `load mmc 2:1 08200000 /vmlinuz` with no result line. The operator power-cycled those ROM banners. A later prompt printed `out of memory` twice, `Adding partition for mmc@74000.blk:1 failed`, and `Card did not respond to voltage select! : -110`. Pin 9 was then unsoldered. A later prompt printed `Bus Speed: 40000000`, `Mode: MMC High Speed (52MHz)`, and `Bus Width: 8-bit`. `load` of the DTB printed `40547 bytes read`. `load` of `/initrd` printed `28299575 bytes read in 794 ms (34 MiB/s)`. The earlier file ended on `load mmc 2:1 08200000 /vmlinuz` with no result line. A later prompt loaded the DTB (`40547 bytes read` in 3 ms). `load mmc 2:1 13000000 /initrd` printed no byte count. Later boots stopped at `[BL31]: GXL CPU setup!` and after mark `0b`. A later prompt printed `Bus Speed: 40000000` again. `size mmc 2:1 /vmlinux` left `filesize` unset. `size mmc 2:1 /vmlinuz` set `filesize=2f26a00`. `size mmc 2:1 /initrd` set `filesize=1afd137`. Those are the `ls` sizes. `mmc read` of 1, 16, 256, and 2048 blocks at sector `0x2000` each printed `blocks read: OK`. `load` of 1 MiB of `/initrd` printed `1048576 bytes read in 29 ms (34.5 MiB/s)`. Ten more 1 MiB loads returned. The file ends on `load mmc 2:1 13a00000 /initrd 100000 a00000` with no byte count. Do not type into that line. That stop is not a second profile. No Janus userspace has booted.
* How `toybrick-tb-rk3399prod` boots (*10* §3.11, *24*). The profile is in the tree and `mkRouter` accepts it. It names `eth0` and does not choose a WAN or add a second port. It does not choose a RAM size, a CMA size, a bootloader, a device tree, a flash procedure, or an eMMC size (FR-STB-008, D-0087). The ROCK Pi 4C U-Boot and `rk3399-rock-pi-4c.dtb` are not this recipe (T-0115). The lab unit marked `T331040232D` is 6 GiB RAM, 4 GiB usable and 2 GiB reserved for the NPU, and 32 GiB eMMC. Other variants exist, so the profile sets none of those sizes (*24*). The open note is the boot the lab actually sees.
* Network, on a board that already boots and on the new profiles (*06* §3, FR-NET-003, FR-NET-020). A VLAN may be a WAN uplink or a LAN member. One port may carry several VLANs. Untagged and tagged are independent: a guest LAN may be untagged while `default` and `iptv` are tagged, or the two WANs may be two ports. WAN VLAN and `role = "iptv"` install no default route. The operator writes the VLAN id, the client-sent DHCP options 60, 12, 61, and 125, and the multicast VLAN. A DHCP offer does not create a WAN. The player join is that interface, the IGMP version, and `224.0.0.0/4` on the WAN interface in that WAN's table. A distinct tag is not given the WAN address; source `0.0.0.0` there is set on every packet while the address exists, not by source NAT, and its route is table `3000 + index` only for that time (D-0086, T-0114). A stream group is not configuration. MLD is not the IGMP proxy (Q-0086). IGMP proxy toward LANs may run beside that join. `registration.protocol` stays `none`. `eds` stays closed until a capture of this S65 writes the HTTP exchange (D-0084). One known address does not wait on that exchange. `janus.video` is in the tree. It lights `hdmi` without Kodi and without sound, and `matched` keeps that scanout only while video is enabled. This row has landed except `eds`. The player opens a generated local file, not a carrier address (Q-0089).
* One known multicast address, then `eds` after D-0084. The connector and a generated local file have landed (Q-0089). `x86_64-test` checks evaluation. That check is not a picture (*24*).

### Future

* A known multicast address in the player, then `eds` after D-0084. `toybrick-tb-rk3399prod` still has no boot recipe. `bestv-r3300-l` and `jiesai-s65` have a recipe that has not been booted (D-0088, *24*).
* A carrier STB behind the router, including a PON stick in place of the ONT. Option 125 in a DHCP offer is how that box learns the VLAN. This host does not read that offer and does not put it in a LAN lease (Q-0075). Client-sent options 60, 12, 61, and 125 are the WAN discover fields in *06* §4. They are not this trigger.
* Optional local configuration wizard, a front end for the build-host commands in *16*. No hosted build service.
* A check that a destination refuses the exit because the address is in Iran, China, or Russia, for example Gemini. A country guessed from the node name, and a connect check (ping, TCP, or a handshake), do not show that refusal.
* The maintenance page (*20*) is in the image. The retro console in *20* §7 is the design: no radius, no shadow, no gradient. The column is centered, fields are framed, and a short list is a choice of segments. Later work keeps that console. `janus --json status` is still the flat counter object, so the rich status rows appear when that payload has them.
* Spotify Soloist as a playback device (*02* UC-23, FR-SVC-001). `janus.soloist.enable` defaults to false. False adds no unit, secret, or package, and the checks are not evaluated. True needs `janus.audio.enable`, a playback device, the API key as a sops secret for that router (FR-SEC-012), and a board architecture of `x86_64`, `aarch64`, or `armv7l`. Playback is `janus.audio` (D-0061). The image installs the locked official build and starts Soloist with system-wide PipeWire when playback needs a local device. UDP 5353 is accepted on `janus.soloist.zones` (default `lan`) and dropped elsewhere. The WebSocket stays off. Pairing is `janus bluetooth` and the maintenance page (D-0059). The archives are flake inputs (D-0058, T-0010). A 1.0 image leaves the switch false.
* Shared audio (`janus.audio`, D-0061). `enable` defaults to false. Playback and recording are read only when it is true. `embedded`, `usb`, and `hdmi` need a non-blank PipeWire node and `kernelProfile` `standard` or `matched`. `compact` still rejects them (D-0057). `matched` includes that device's driver only when `enable` is true. `hdmi` is the sink on a board that lists an HDMI connector. That choice does not need `janus.video.enable`, and it builds the HDMI controller so the link can carry audio (Q-0084). `SOUND` stays off unless the device is `embedded`, `usb`, or `hdmi`. The Pi picture driver also turns the kernel sound tree on, and still starts no player when playback is not `hdmi` (D-0085). `recording.input = bluetooth` fails while HFP and HSP stay off. PipeWire starts for Soloist, for speech on a local device, and for bluetooth playback or recording. BlueZ starts when playback or recording is `bluetooth`, without Soloist.
* Bluetooth audio output of that playback (*02* UC-23, FR-HW-009). The router is the Spotify Connect device. `janus.audio.enable` and `janus.audio.playback.output = bluetooth` start BlueZ as an A2DP source with AVRCP, without Soloist (D-0061). HFP and HSP stay off. The last connected speaker connects again after boot, and again when it returns, unless it was disconnected during this boot. `janus bluetooth` discovers nearby devices, then lists, pairs, connects, disconnects, and removes them by address or by a unique name. A pairing code is optional. The maintenance page discovers, then pairs, and has the same later actions when that page is in the image (FR-ACC-007, D-0059). The CSR dongle `0a12:0001` stays allowlisted. Onboard Bluetooth on the Zero 2 W, the Pi 3, the Pi 4, and the ROCK Pi 4C is included for `compact` and `matched` when this playback is set. `hci_uart` on the ROCK Pi 4C stays blacklisted until then.
* Shared HTTP listener and CPU speech (*02* UC-25, FR-SVC-004, D-0062). `janus.edge.api.enable` defaults to false. False adds no listener, certificate, or token. Recognition and synthesis are separate switches and share that listener, its port `8473`, and its sops token. Either fails evaluation while the listener is off. Recognition is released `whisper.cpp` and the multilingual `base` weights. Synthesis is released Piper from <https://github.com/OHF-Voice/piper1-gpl>, with `tts.voice` a locked id `ll_CC-name-quality`. Pins are release tags in `flake.lock` (T-0020). Recognition fails on the Zero 2 W, the Pi 2, the Pi 3, Le Potato, the VisionFive 2, the Bestv R3300-L, and the Jiesai S65. Synthesis fails on the Zero 2 W and the VisionFive 2. The Pi 2, the Pi 3, Le Potato, the Bestv R3300-L, and the Jiesai S65 may enable synthesis only. The Toybrick TB-RK3399ProD may enable either. The lab unit leaves 4 GiB usable, and the profile does not name that SKU. The switches are in the image and default off, so a 1.0 image does not start them. `janus.edge` is the namespace and has no switch. `janus.edge.llm` is the later name for the language-model service and is not an option yet.
* NXP Ara240 runtime (*02* UC-24, FR-HW-010, FR-SVC-002). Another device calls `janus.edge.api` on the router when it needs an edge LLM of 0.5B to 3B parameters (D-0060, D-0062). The HTTP face is the vendor Chat Completions service (eIQ AAF Connector) in front of AraRT. Zones default to `lan` and `mgmt`. `wan` is refused. AraRT's own socket stays on the board. No board and no USB or PCI ID is accepted yet. The published client library name is `libaraclient_aarch64.so`. Other architectures are not assumed (D-0058). Vision models are out. Speech stays on the CPU.
* Hailo-10H runtime (*02* UC-24, FR-HW-011, FR-SVC-003, D-0060). Same role and the same model size as the Ara240 row. The module is PCIe, M.2, with its own DRAM. HailoRT is the `master` branch. The HTTP face is HailoRT GenAI, compatible with OpenAI and Ollama, on `janus.edge.api` (D-0062). Hailo-8 and Hailo-8L are not this row. No PCI ID is accepted yet. Vision models are out. Speech stays on the CPU. Hailo's published example is about 2B parameters. 3B is the top of this plan and is not that example.
* Open Wi-Fi, WPA-Enterprise, a station network added on the router without a rebuild, and captive-portal completion (*06* §11, FR-NET-018, D-0063).
* Candidate: when Ethernet, a Wi-Fi station, and WWAN are up together, prefer Ethernet, then the station, then WWAN (D-0065). The order today is role and metric (D-0036). The health check promotes one backup (FR-NET-007). The cable stays `default` and the station stays `backup` (D-0063).
* Operator-facing node labels (ADR-0027, ADR-0028, *07* §11, FR-PRX-029). Implemented; see Progress.

## 2. Progress

The definition suite still describes the system to build. A file in the
tree does not mean that behavior exists. Stubs are not finished features.

### Done

* `kodi-gbm` on `janus.setTop.player` (D-0082, FR-STB-005, Q-0089). `enable` defaults to false. False adds no package. True uses `oh-my-nix-channel` branch `main`. `flake.lock` records the commit and `nix flake update` moves it (T-0136): Kodi 22.0rc2, GBM, GLES, no X11, FFmpeg 9.0.2. This tree does not carry the LibreELEC v4l2-request patch or the Amlogic FFmpeg fork. `kodi-gbm-amlogic` is Le Potato, the Bestv R3300-L, and the Jiesai S65. `kodi-gbm-request` is the Pi boards, the ROCK Pi 4C, and the Toybrick. `kodi-gbm-vaapi` is the Yanyu and `x86_64-test`. The service plays a generated local file, bars and a 440 Hz tone, on the connector `janus.video.output` names. No carrier address is configured. On Meson and Rockchip HDMI, `matched` builds the I2S codec so ALSA can play the tone on the HDMI playback PCM for that connector. `hdmi` and `hdmi0` use the first, and `hdmi1` uses the second. The match ignores case, and a missing index does not use another device (T-0116, T-0117). It does not turn `janus.audio` or PipeWire on. `matched` enables `VIDEO_MESON_VDEC` and the GXL firmware it requests. S905L still has no VP9 block. The Yanyu VGA port has no HDMI PCM, so that picture stays silent unless `janus.audio` bluetooth is used, and Kodi does not attach the dongle. The lab has not seen the picture (*24*).
* `janus.video` (D-0085, FR-HW-012). `enable` defaults to false. False adds no scanout driver for this option. Setting `output` or `mode` while it is false fails evaluation. `enable` may be true with `output` unset, and then no scanout driver is added. `output` must be a name *10* §3.10 lists for that board. `compact` fails while `enable` is true. `matched` keeps that connector's scanout driver only when `enable` is true and `output` is set. While `janus.audio.enable` is false, the picture option plays with no sound. Meson and Rockchip HDMI leave the HDMI codec off unless playback is `hdmi` or the player is on (T-0116). The Pi HDMI driver depends on the kernel sound tree and still starts no player when playback is not `hdmi`. With video off, `matched` keeps the current `DRM` cut unless playback is `hdmi`, which builds the HDMI controller (Q-0084). `x86_64-test` keeps virtio and bochs either way. `mode` unset follows EDID. A set mode is `WIDTHxHEIGHT@RATE` and replaces that choice, including a dummy plug. A set mode while `output` is unset fails evaluation. The picture does not start Kodi. The Yanyu VGA port has no audio.
* One header LED with the kernel `heartbeat` trigger (D-0075, *10* §3.8). `janus.hardware.heartbeat.enable` defaults to false. `pin` defaults to header pin 7 and may be 11, 12, 13, 15, or 16 when that board wires the pin as a GPIO. Le Potato pin 11 fails evaluation when the switch is on. A board without this header fails the same way. On the VisionFive 2 the default boot still uses U-Boot's tree. The switch adds `FDTDIR /` and the overlaid files under `starfive/` (T-0061). True rebuilds the kernel.
* Operator-facing node labels (ADR-0027, ADR-0028, *07* §11, FR-PRX-029). A key has a type. `region` is opt-in. `empty` is the key written again. `vendor`, `protocol`, and `latency` are on every node. A routing rule uses one selector, `direct`, `block`, or an ordered `failover`. `janus.proxy.groups` and `janus.proxy.groupsAuto` are not options. The configuration, the maintenance page, the panel, and the CLI do not present a group.
* `janus.system.kernelProfile` is `standard` (default, the NixOS kernel),
  `compact`, or `matched` (D-0051, D-0052). `compact` is one config for
  every board. `matched` includes that cut, then keeps a driver only
  when this board or a declared peripheral uses it, and keeps one SoC
  vendor for that board. An MMC host the
  initrd does not list stays built in, including the Pi 3 and Pi 3+
  SD card.
* `janus.debug` defaults to off (D-0067, D-0068, D-0069): serial root
  login on each serial `console=` device, an initrd shell only after a
  failed state check (`fsck.f2fs` on its path; a missing device does not
  open it), a kernel console loglevel, `tcpdump`/`ethtool`/`iw`/
  `conntrack`/`strace`, engine debug logs, and a closed-fail log for the
  sing-box blackhole and for the xray mark `0x4a02` while that process is down.
  `janus.system.journal.persistent` stays the capped journal (ADR-0013).
  The full state check stops after 30 minutes (D-0049).
* Apache-2.0 license at the repository root.
* Flake with `nixosModules.janus`, `nixosModules.boards`, `lib.mkRouter`,
  `templates.default`, and `devShells.default` (`nix develop`).
* `lib.mkRouter` reads `janus.hardware.board` and returns a NixOS
  configuration, including `system.build.janusImage`. Implemented boards
  are `x86_64-test`, `yanyu-stx-r19f`, `nanopi-r4s`, `rockpi-4c`, `le-potato`,
  `bestv-r3300-l`, `jiesai-s65`, `toybrick-tb-rk3399prod`, `rpi-zero-2w`, `rpi3`, `rpi4`, `rpi2`, and `visionfive2`. The two television boards install `meson-gxl-s905x-p212.dtb` and the p212 BL2 at an ACS DDR clock of 792 MHz (FR-STB-007, D-0088, T-0137, T-0138). The Toybrick profile does not choose a bootloader or a device tree (FR-STB-008). `mkRouter`
  does not return an empty configuration. `armv7l` and `riscv64` default
  to a cross build (`janus.build.strategy`).
* `janus.*` option types, defaults, and the structural assertions in
  *08* §12. Storage is lowered: partition labels, read-only `/` and
  `/nix`, one read-write `/var`, and `system.etc.overlay` with
  `mutable = false`. `JANUS_STATE` grows to at most `state.maximumSize`
  (default 4 GiB). Boot runs `fsck.f2fs -a --no-kernel-check`. A full
  check runs only on the maintenance reboot with `janus.system.reboot.fsck`
  and stops after 30 minutes (D-0049).
* `janus.network` lowers ports, LAN VLANs, WAN `dhcp`/`static`/`pppoe`,
  LAN bridges, DHCPv4, and the IPv6 modes into networkd, pppd, and
  dnsmasq. `janus.firewall` lowers zones, NAT, and port forwards into
  nftables. OpenSSH is key-only. vnstat keeps interface counters.
* `janus` and `janus-build` implement the phase 1 commands in *14* and
  *16* (`init`, `host add`, `secret keygen`, `secret set`, `check`,
  `build`, `update`, and the router status commands). `--help` and
  `--usage` print that command list and exit 0. The age private
  key path is `/var/lib/janus/secrets/age.key`. sops-nix decrypts to
  `/run/secrets` at activation. Every credential in FR-SEC-002 is one
  sops file from `janus-build secret set`: one-line credentials under
  the `value` key, and a PPPoE file or a node file as YAML. Wi-Fi,
  the maintenance page, Tailscale, a subscription URL, and PPPoE name
  that secret, and the module sets its key. `janus-wifi-secret-<name>`
  waits for `sops-install-secrets` and passes when that file or the hot
  override `/var/lib/janus/secrets/wifi-<name>` is non-empty. A failed
  sops unit does not hide the override. `janus-hostapd-<name>` waits for
  that check and uses the override when it is present. A subscription
  refresh reads the hot override, then the sops URL, then the saved URL.
  `janus-web-secret` checks the page passphrase and waits for
  `sops-install-secrets`. `janus web start` runs that
  install before it tests the file. A PPPoE password file, a WireGuard
  private-key file, or a manual-node password file that is a sops path
  waits for the same install. The module sets `key` to `value` for that
  PPPoE file, the WireGuard key, and a page passphrase file, and to `""`
  for the node file. A key set in the fleet wins. WireGuard stays a file
  path. A missing WireGuard key does not fail `systemd-networkd`. That
  interface stays down until `install-age-key` reconfigures `wg-<name>`.
  `secret rewrap` is not implemented.
* Board profiles: `x86_64-test` (virtio, no raw firmware), NanoPi R4S
  (U-Boot at sector 64, `eth0`/`eth1`, no WAN chosen, port LEDs follow
  the case print (D-0081), the SYS LED heartbeats, *10* §3.2), Le Potato (U-Boot
  FIP from `u-boot.gxl.sd.bin` at sector 1, DOS table and backup GPT,
  D-0055, one `eth0`),   Raspberry Pi Zero 2 W (FAT `config.txt`, no Ethernet
  port, micro-USB host, D-0072), Raspberry Pi 3 / 3+ (`rpi3`, FAT `config.txt`, hybrid MBR, one `eth0`,
  onboard access point when `match.onboard` is set, 2.4 GHz WPA2,
  D-0064),
  Raspberry Pi 4 and Compute Module 4 (`rpi4`, FAT `config.txt`, hybrid
  MBR, one `eth0`, onboard access point when `match.onboard` is set,
  2.4 GHz or 5 GHz WPA2, D-0064; a CM4 without the chip leaves it unset;
  the Pi 400 is not a board),
  Raspberry Pi 2 v1.1 (`rpi2`, 32-bit, hybrid MBR, one `eth0`; a v1.2
  uses `rpi3`), and StarFive VisionFive 2 (U-Boot from QSPI, one GPT
  image for SD, eMMC, and NVMe, boot order eMMC then SD then NVMe,
  `eth0`/`eth1`, no WAN chosen, D-0047), and ROCK Pi 4C (`rockpi-4c`,
  v1.2, U-Boot at sector 64, one `eth0`, no WAN chosen, serial menu
  for eMMC then SD, onboard AP6256 access point when `match.onboard`
  is set, D-0053). The regulatory country follows the region unless
  `janus.network.wifiCountry` is set (D-0054). The ROCK Pi 4C image has not been booted on the lab unit.
  Yanyu names `lan1`–`lan4` by PCI path and installs Limine
  (D-0029). That image has booted on the lab AMI board. The VisionFive 2
  image has booted in the lab. The Pi 2 image has not. The lab record
  is *24*.
* The Raspberry Pi Zero 2 W onboard radio is a 2.4 GHz WPA2 access
  point (D-0043). `match.onboard = true`. `hostapd` uses in-tree
  `brcmfmac` and `raspberrypiWirelessFirmware`. The NixOS arm64 config
  answers `MMC_SDHCI_IPROC=m`. A Zero 2 W or Pi 3 access point keeps
  that module. The Pi 3 profile pins `n` until `match.onboard` declares
  the access point. The Pi 4 profile pins `y`, because the initrd does
  not list `sdhci_iproc`.
  The boot tree is mainline `bcm2837-rpi-zero-2-w.dtb`. The 43436s
  CLM names are copies of the 43436 blob that package already ships.
  The Pi 3 and Pi 4 radios are the same access point (D-0064, *10*
  §4.12). Pi 3 is 2.4 GHz. Pi 4 is 2.4 GHz or 5 GHz. A Pi 2 v1.2 leaves
  `match.onboard` unset. The Pi 3 boot trees are mainline
  `bcm2837-rpi-3-b.dtb` and `bcm2837-rpi-3-b-plus.dtb`.
* A WPA2 station uplink is `janus.network.wans.<name>.mode = "wifi"`
  (D-0063, FR-NET-018). `0bda:8176` and `0bda:8179` are stations on
  `rtl8xxxu`. `0bda:818b`, `0bda:f179`, and `0bda:b711` are an access
  point or a station on that driver. `0bda:b711` is RTL8188GU. The
  image ejects the cold-plug id `0bda:1a2b` (D-0074). The image does
  not blacklist `rtl8xxxu`.
  `0bda:8176` blacklists `rtl8192cu` (D-0070, T-0040). Two sticks of
  one USB id use `match.usbPath` or `match.mac` (D-0071). `concurrent`
  is both roles on one radio for MT7612U and MT7921AU (D-0066).
  `wpa_supplicant`
  associates and networkd takes DHCP on `wifi-<uplink>` in the wan
  zone. Open networks, WPA-Enterprise, a network added without a
  rebuild, and captive-portal completion stay after 1.0.
* Image builder: GPT, FAT boot, f2fs root, f2fs store, f2fs state.
  `nix build .#checks.x86_64-linux.vm-x86_64-test` boots that image.
* Options reference: `nix build .#docs-options`.
* Eval checks under `checks.<system>.eval-*`, and CI for those checks
  plus the options document.
* `janus-build` and `janus` binaries in the dev shell.
* User-facing text: root `README.md` and `manual/` in English, Russian,
  and Persian, in that order, plus `manual/llms.txt` and `manual/ai.md`.
* `janet/janus.janet` normalizes share links, Clash, and sing-box, matches
  with regex, glob, and PEG, and renders sing-box or Xray. The image
  build runs `sing-box check` or `xray run -test`.
* `janus.system.region` is `cn` (default), `ru`, or `ir` (*21*, D-0034). It
  selects domestic DNS and the `blockQuic` default. `janus.proxy.rules`
  stays empty until written. The example has the three lists. With the
  proxy enabled, `ir` requires `janus.dns.domestic.resolvers`.
* `janus.proxy.enable` installs the selected engine and redirects LAN DNS
  to it. sing-box marks proxied LAN traffic into table 2022 (D-0030).
  Xray tproxies that traffic to port 12345 (D-0031).
* Subscription refresh, Geo data download, and hot overrides for an
  existing subscription URL, a static lease on an existing LAN, and an
  existing Wi-Fi passphrase. `janus dns check` reports and does not
  change policy. `janus-build fleet`, `status`, `backup`, and `deploy`
  are the build-host commands in *16*.
* WWAN Ethernet modes are DHCP clients. QMI and MBIM run `qmicli` or
  `mbimcli` before networkd (ADR-0015). The Dell DW5550 row sends
  `AT+CGDCONT` and `AT*ENAP` before DHCP and holds the ACM port
  (ADR-0038). A set SIM PIN is entered when the SIM asks (*10* §4.14).
  A backup WAN can fail over when its health targets fail.
* Tailscale and optional WireGuard join the `mgmt` zone. There is no
  reverse SSH.
* Connection audit (FR-MON-007) records metadata as JSON Lines on the
  state partition when `janus.monitoring.audit.enable` is set. `janus audit`
  starts and stops recording without a rebuild.
* `janus.storage.slots.enable` duplicates `ROOT` and `NIX`. `janus-build
  deploy` then writes the inactive slot and toggles the boot entry (*09* §8.4).
* The Waveshare 1.3" OLED HAT on `rpi-zero-2w`, `rpi3`, or `rpi4` is a status
  panel (*15*, *10* §4.6). It runs `janus proxy refresh`, `janus reboot`,
  and `janus reset --state --yes`. It does not choose a node, and there
  is no `janus proxy select`. It does not edit configuration, hot
  overrides, or secrets.
* `janus.access.web.enable` includes the maintenance page (*20*). It is
  off unless set. `janus web stop` pauses the listener without a rebuild.
  Login is a per-host sops passphrase (`secrets/web/<host>.yaml`), not the root password. The page calls the
  allowlisted `janus` commands and does not edit the rest of the configuration.
  The console in *20* §7 is centered, with framed fields and choice segments. `janus --json status` is still the flat counter object.
* `janus.edge.api.enable` is the shared listener on port 8473. Recognition and
  synthesis are separate switches on that listener (D-0062). Both default
  off. `janus.audio.playback.output = bluetooth` starts BlueZ and PipeWire
  without Soloist (D-0061).
* A mcuzone INA219 at `0x40` reports the cell in `janus status` and powers
  the router off while the cell is discharging, at the thresholds in *10*
  §4.5. The Waveshare address `0x43` stays unarmed.
* `janus.monitoring.flows.export.collector` runs softflowd. `ipfix` is
  NetFlow version 10 and `netflow9` is version 9. The in-memory ring holds
  8192 flows. `janus.monitoring.interfaces` names WANs, LANs, ports, VLANs,
  or Wi-Fi networks, and flow export resolves them to kernel interfaces.
  `janus.monitoring.prometheus.enable` serves node exporter on port 9100
  for IPv4 and IPv6, plus engine metrics in the textfile collector. That
  port is accepted only on `prometheus.zones` (default `mgmt`) and dropped
  on every other interface.
* `eval-proxy-local` fetches a page on `127.0.0.1` through the rendered
  sing-box Shadowsocks outbound. The fixture server speaks the same method
  and password. The router's firewall mark is not applied on that hop.
* `vm-x86_64-net` boots the `x86_64-test` image with a WAN and a LAN. A
  second guest takes a DHCPv4 lease, reaches a host service through NAT,
  receives `vm.test` from the engine, reads the SSH banner on the LAN, and
  cannot open SSH on the WAN. The mount check remains `vm-x86_64-test`.

## 3. Notes for later implementation

* Accepted ADRs bind. They are listed in `docs/adr/` and are not restated here.
* Undecided choices, if any, are *18* §2. Do not invent an answer for one.
  D-0045 asks whether every remaining plaintext credential goes, so a credential arrives only as a sops name. That includes the board-local file path and an inline subscription `url`. The `url` path has not been tried on hardware. The current options stay until that row is decided.
  D-0048 asks whether an existing PPPoE username and password join the
  hot-override allowlist.
  D-0057 stays open for `compact` embedded, USB, and HDMI audio, and for Ara240 and Hailo-10H. `matched` includes the embedded, USB, or HDMI driver when `janus.audio.enable` is true (D-0061). Bluetooth A2DP is D-0061.
  D-0073 asks whether `compact` is removed or deprecated, leaving `standard` and `matched`. Not decided. D-0051 and D-0052 stay until then.
  D-0058 records the Soloist download and still asks how Ara240 and Hailo-10H reach an operator image.
  D-0065 asks whether Ethernet, then a Wi-Fi station, then WWAN, becomes the uplink order. Role and metric stay the order until that row is decided (D-0036).
  D-0083 names `eds` and leaves the HTTP exchange unwritten. `none`, the WANs, and multicast do not wait on that exchange (D-0082).
* sing-box renders D-0037 through D-0042: fake-IP for names that LAN
  will proxy, `strip-for-proxied` per name, one policy per LAN, region
  bootstrap addresses, and `janus dns check` once per LAN. xray 26 routes
  each LAN by source and uses the same DNS decision for one shared policy.
  A household whose LANs do not share that DNS policy fails evaluation.
  `listen.lans` defaults to `all` and is DHCP option 6 plus RA DNS.
  `encryption` defaults to `prefer`; `require` accepts only DoH, DoT, and
  DoQ for client resolvers.   `domestic.ecs` defaults to `allow` and `remote.ecs` to `strip`. Neither
  engine attaches a client subnet. sing-box 1.13 disables the DNS cache
  for any query that carries one, and xray 26 has no client-subnet field.
  `cache.size` defaults to 4096 and `cache.minTtl` to 60. sing-box uses
  those as capacity and as the TTL it writes. xray 26 has neither knob,
  so another value fails evaluation. Each resolver list queries its first
  address. sing-box has one server per DNS rule and no failover group.
  xray 26 does not stably match one name on two servers. `fallback-only`
  is that limit and does not add a carrier server. `domestic-only` puts
  the first learned WAN address in front of the domestic list. A delegated
  RA names the IPv6 link-local. Which engine to keep, including different
  DNS policies per LAN, is *07* §2.1.
* The Yanyu profile names `lan1`–`lan4` by PCI address (*10* §3.1). It
  does not pick which jack is WAN. Limine on that image has booted on
  the lab AMI board (*24*).
* Battery shutdown arms on the mcuzone `0x40` profile, where a
  negative current means discharge. The Waveshare `0x43` profile stays
  unarmed.
* The CSR Bluetooth dongle `0a12:0001` stays on the allowlist. The image
  starts BlueZ and PipeWire when `janus.audio.enable` is true and
  `janus.audio.playback.output` is `bluetooth`, without Soloist (D-0061).
  `recording.input = bluetooth` still fails while HFP and HSP stay off.
  Board audio and a USB interface are the other two playback devices.
  CPU speech is in the image when `janus.edge.api.enable` and
  `janus.edge.speech.asr.enable` or `janus.edge.speech.tts.enable` are set. Both
  speech switches default off (D-0062).
* `janus.system.kernelProfile` is `standard`, `compact`, or `matched`
  (D-0051, D-0052). `standard` and `compact` are one kernel for every
  board. `standard` is the default and is the NixOS kernel, so aarch64
  and x86_64 keep the binary cache. `compact` drops a subsystem only
  when no household router board, current or later, has a use for it.
  The symbols are `modules/janus/system/kernel-profile.nix` and
  `kernel-matched.nix`. How that cut is applied is *23*. Sound,
  desktop and 3D GPUs, compute accelerators, cameras and TV, HDMI-CEC
  and infrared remotes, industrial I/O and Comedi, InfiniBand, and SAN
  go. NIC drivers stay, including ones no current board uses. Wi-Fi,
  USB, WWAN, Bluetooth, MMC, the NVMe host, AHCI, f2fs, vfat, virtio,
  simpledrm, and SoC scanout that does not depend on ALSA stay.
  Raspberry Pi HDMI (VC4) depends on ALSA, so it is not in `compact`.
  `matched` turns `SOUND` back on only when `janus.audio.enable` selects
  `embedded`, `usb`, or `hdmi`, and then only that device's driver.
  `hdmi` also builds the HDMI controller when `janus.video.enable` is
  false (Q-0084). `janus.video` does not play sound. Meson and Rockchip
  picture leave `SOUND` off unless playback is `hdmi` or the player is
  on (T-0116). Yanyu VGA leaves `SOUND` off.
  The Pi HDMI driver depends on the kernel sound tree, so that connector
  turns `SOUND` on for the display driver and still starts no player
  when playback is not `hdmi`.
  `DRM_VC4` stays off unless that connector is the Pi HDMI port
  (D-0085, T-0018, T-0107). Bluetooth playback does not turn sound
  on (D-0061, T-0018).
  The board consoles are serial. On the
  riscv64 6.18.54 NixOS kernel the sound, GPU, camera, industrial I/O,
  SAN, and InfiniBand trees were 13 616 of 22 886 compiler invocations,
  about 59 %, and about half of a 64-minute build phase at `-j20`.
  `compact` keeps the small SoC scanout drivers inside the GPU tree, so
  that share is an upper bound. The flashed image already ships the
  shrunk module set, so current boards do not gain storage from
  `compact`. The compile-time cut matters while kernel patches still
  force a rebuild, and on riscv64 and armv7l, which have no cache.
  `matched` keeps a driver only when this board or a declared peripheral
  uses it (D-0052). It also turns foreign SoC platforms off, one vendor
  per board. A kept vendor still builds that vendor's other SoCs.
  `DRM` stays off except for the virtio display on `x86_64-test` and for a connector `janus.video` selects (D-0085). Spotify Soloist audio, the Ara240
  runtime, and the Hailo-10H need sound or a compute accelerator. `compact`
  drops both.
  Whether a later image that enables one of them must set `standard`, or
  whether `compact` keeps those subsystems when the service is on, stays
  open (D-0057). Until that row is decided, those services are not built.
  Whether `compact` itself stays is D-0073 and is not decided. Until
  then the three values remain (D-0051, D-0052).
* Spotify Soloist is the playback program documented at
  <https://developer.spotify.com/documentation/soloist>. The API key
  starts the daemon. The WebSocket has no authentication and stays on
  loopback. AraRT is the NXP runtime for the Ara240 DNPU (UM12562,
  UG10166). The HTTP face other devices call is the eIQ AAF Connector.
  The router does not have to be an i.MX board. The DNPU attaches over
  PCIe or USB. The Hailo device is the Hailo-10H (D-0060), PCIe M.2.
  HailoRT for it is the `master` branch of
  <https://github.com/hailo-ai/hailort>, which covers Hailo-10 and
  Hailo-15. The `hailo8` branch is not this plan. LLM deployment is
  <https://hailo.ai/blog/bringing-generative-ai-to-the-edge-llm-on-hailo-10h/>.
  The planned model on both accelerators is an LLM of 0.5B to 3B
  parameters. Vision models are not in the plan.   Speech recognition is
  published for the Hailo-10H (Whisper `base`, `tiny`, and `tiny.en`)
  and Optimum-Ara includes `whisper.py`. Neither is this workload.
  CPU recognition and synthesis are D-0062: released `whisper.cpp`
  with the multilingual `base` weights, and released Piper. Speech
  synthesis is not an accelerator model: Hailo runs Piper on the host
  CPU, and NXP's VITS TTS is documented for i.MX NPUs.
* The board image must not contain a compiler or `janus-build`. The `nix`
  binary stays for activation and for `nix-store --import` (*05*, *09*
  §8.2). `nix.enable = false`, nixpkgs sources are absent, and `/nix` is
  read-only except during that deploy, so the board does not evaluate.
  The dev shell is only for the build host.
* No MCP server is included. One would only repeat `janus-build` before
  that program exists, and a stub that returned invented data would be
  worse than no server.
* The maintenance page (*20*) listens, logs in, and runs the allowlisted
  commands. The retro console is the intended design: one centered
  column, one geometry for light and dark, and no radius, shadow,
  gradient, icon, or webfont. Fields have a square frame. A short list
  is a row of segments. The picked node is inverse. Later work keeps
  that console. It does not replace it with another style, and it does
  not add a control *20* leaves out. `janus --json status` is still the
  flat counter object, so the rich rows wait on that payload.

## 4. Risks

| Risk | Impact | Mitigation |
|------|--------|------------|
| NixOS read-only `/etc` overlay still maturing | boot issues on some releases | pin release; VM test; fallback to tmpfs `/etc` with copied tree |
| f2fs population without root in Nix sandbox (`sload.f2fs`) has edge cases (xattrs, symlinks) | broken images | golden tests mounting images in VM; erofs fallback for ro partitions |
| Emulated aarch64 builds are slow for user changes | poor UX | rely on binary cache; document native/cross options; keep Janus-specific packages tiny |
| Engine upstream churn (sing-box config format) | renderer breakage | pin engine version per release; golden tests |
| Subscription providers' formats vary wildly | parse failures | normalizer test corpus; `format` override; permissive parsing with warnings |
| armv7l/riscv64 without cache | hours-long builds | Tier 3, clearly labelled |
| Closed Soloist binary, Ara240 runtime, and Hailo-10H firmware | license, redistribution, image size | Soloist is downloaded for three architectures when enabled, and the pin expires (D-0058, T-0010). Ara240 and Hailo-10H are not vendored |
