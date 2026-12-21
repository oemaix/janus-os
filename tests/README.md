# Tests

Phase 1 checks:

* `checks.<system>.eval-*` — configurations evaluate, including the
  phase 1 board profiles (`eval-boards`), and known-bad configurations
  do not.
* `packages.<system>.docs-options` — the `janus.*` option reference.
* `checks.x86_64-linux.vm-x86_64-debug` — the serial console logs in as
  root and reaches multi-user. The real recover script opens the initrd
  shell, with `fsck.f2fs` on its path, when `fsck.f2fs` exits 126. A
  recover that exits before that stamp does not reach multi-user. A
  failed grow still reaches multi-user.
* `checks.x86_64-linux.vm-x86_64-test` — the image boots. `/` and `/nix`
  are read-only, `/var` is read-write, `machine-id` is bind-mounted, and
  the seed stamp matches the embedded hash. A disk 256 MiB larger grows
  the state filesystem. A wiped state partition is reformatted and still
  boots. `extlinux.conf` and `cmdline.txt` name `init=`.
* `checks.x86_64-linux.vm-x86_64-net` — a second guest on the LAN takes a
  DHCPv4 lease, reaches the host through NAT, resolves `vm.test`, and
  sees SSH open on the LAN and closed on the WAN. The router installs
  `from <wan-address> lookup 100`, looks up an on-link neighbour from
  the WAN address, and expects the connected route on `eth0`.

CI runs the eval checks and the options document
(`.github/workflows/eval.yml`). The VM check builds a system image.

`limine-bios` runs the image builder's Limine scripts on a GPT disk with
FAT32, checks that QEMU BIOS loads the kernel file, and checks that OVMF
loads that same disk through `EFI/BOOT/BOOTX64.EFI`. `eval-router` checks the generated nftables masquerade, the LAN
forward accept, LAN DNS on port 53, the DNS engine while the proxy is
off, the DNS catcher limited to the LAN bridge, no DNS on the WAN, the
DHCP client, dnsmasq, OpenSSH, and vnstat.
`eval-dns-guest` checks that a guest LAN is told to use the router and
that port 53 is accepted on `br-guest`. `eval-dns-zones-lan` checks
that `services.dns.zones = [ "lan" ]` leaves the guest LAN untold and
closed on port 53. `eval-dns-port` checks that setting
`services.dns.port` keeps the default `dns` and `icmp` zones.
`eval-icmp-zones` checks that `icmp.zones = [ "lan" ]` accepts
echo-request on the LAN and leaves error ICMP unscoped.
`eval-zone-forward` checks `lan.forward` `reject` and `drop`, two
LANs that share the `lan` zone, a household LAN named `home` in that
zone, a LAN whose zone is its own name, an extra rule before the zone
default, isolation before that default, a port-forward accept before
an extra `wan → lan` drop, a port-forward accept limited to the WAN
interface, a `guest → lan` drop that still sits after that accept, and
`nft -c` on the generated table.
A syntax error fails that parse. The Nix sandbox may then refuse
netlink (T-0220).
Setting `zones.lan.forward` keeps `wan` and `mgmt`. `lan.input`
defaults to `drop`. `eval-lan-zone-wan` and `eval-lan-zone-mgmt`
reject those LAN zone names. `eval-print-home-zone` rejects
`share.zones = [ "home" ]` after the household LAN sets `zone = "lan"`.
Those three checks also require the assertion text.
`eval-wan-policy` checks that the WAN
table gets the connected IPv4 and IPv6 prefixes, installs a from-address
rule for a global IPv6 address, leaves an address outside `2000::/3`
off that rule, drops a prefix or a from-address rule
this script installed on the previous pass, and drops those prefixes,
those rules, and the WAN-table default when the WAN interface is gone. `eval-web` checks the maintenance page model, the TLS listener, LAN DNS
on port 53, and the runtime pause. `eval-hmi` checks the panel model, the
Waveshare binding, and `janus reset --state` without `--yes`. It compiles
the panel and the SPI overlay for the machine running the check. `eval-boot-slot` checks that a Raspberry Pi `config.txt` follows slot B
onto `initrd-b` and back, that `kernel` and `initrd` symlinks are read
from the inactive slot store for both slots, and that a link leaving that
store is refused. `eval-deploy-slots` checks that a slot deploy
mounts the inactive store on `/run/janus-slot-nix` and remounts `/boot`
read-only when that step fails. `eval-power` checks the cell
cutoff and compiles the Raspberry Pi overlay with that machine's `dtc`.
`eval-power-x86` keeps the INA219 on `x86_64-test` and does not install a
device-tree overlay. `eval-monitoring` checks IPFIX and NetFlow export, resolution of
configured interface names, the Prometheus endpoint confined to its
zones, and the engine metrics text. `eval-rpi2-mbr` checks the hybrid
MBR type byte and the LBA fields. `eval-le-potato-sd` checks that the Le Potato sector layout keeps `@AML` at sector 1, a DOS table a larger card can read, and a backup GPT that moves to the end of that card while sector 1 stays unchanged. It runs `pkgs/amlogic-disk.sh`, the same script the image builder runs, and builds the aarch64 `janus-gpt-fix` when the check itself is x86_64 or aarch64. A torn backup header still rebuilds after `JANUS_STATE` has grown to the last usable sector. `eval-tier3-boot` checks that the
VisionFive boot files name the QSPI SPL and ITB and the QSPI size limits, that the Pi 2,
VisionFive, and NanoPi R4S device-tree names exist in the kernel source, that the VisionFive YT8531 receive-clock patch applies to that source with the flag in both init conditions, and that the compiled R4S SD node drops `sd-uhs-sdr104` and sets `no-1-8-v`, and that the compiled SYS LED uses the heartbeat trigger. `eval-kernel-profile` checks that `standard` adds no kernel patch and that `compact` turns off sound, a desktop GPU, cameras, industrial I/O, InfiniBand, and the NVMe target, while virtio, NVMe host, f2fs, and the R4S netdev and heartbeat triggers stay in the Nix list. `eval-kernel-profile-matched` checks that each board keeps its own Ethernet and storage drivers and drops the others, and that a declared USB NIC, USB Wi-Fi stick, onboard radio, WWAN mode, Bluetooth dongle, INA219, or Waveshare panel turns that driver on. `eval-kernel-config` builds the compact config for x86_64, aarch64, armv7, and riscv64, and a matched config for every board. The matched NanoPi R4S file keeps `R8169` and drops `E1000E`, virtio, and `USB_RTL8152` until that NIC is declared. Le Potato keeps `MMC_MESON_GX` built in. The Zero 2 W keeps `MMC_BCM2835` built in and builds `MMC_SDHCI_IPROC` only with the onboard radio. The Pi 3 keeps `MMC_BCM2835` built in and leaves `MMC_SDHCI_IPROC` off. The boot files are `bcm2837-rpi-3-b.dtb` and `bcm2837-rpi-3-b-plus.dtb`. Huawei `12d1:1506` in `ncm` builds `huawei_cdc_ncm`. Sound, desktop GPUs, cameras, industrial I/O, InfiniBand, and the NVMe target are off in the compact file. Rockchip and Meson scanout stay in compact. The Pi VC4 driver is absent because it depends on ALSA. `eval-soloist-off` leaves the switch off and checks that a named key, a sops file, a `wan` zone, and `compact` add no Soloist unit, package, secret, PipeWire, BlueZ, Connect-port helper, or `janus_soloist_port` set. `eval-soloist-on` checks the key path, the Connect name, the embedded PipeWire node passed as `-d`, the `lan` zone, mDNS on `br-lan`, the live Connect TCP set confined to `br-lan`, the port helper, runs `soloist --version`, and checks that the wrapper lets the process load `libpipewire-0.3.so.0` and `libpulse.so.0`. The helper parser keeps a non-loopback Soloist TCP port and drops a loopback bind. `eval-soloist-wan` accepts UDP 5353 and that TCP set on `eth0` and does not open them on `br-lan`. `eval-soloist-arm64` and `eval-soloist-arm32` build the patched aarch64 and armv7l binaries. `eval-soloist-arch` fails on the VisionFive 2. `eval-soloist-secret`, `eval-soloist-sops`, `eval-soloist-compact`, `eval-soloist-matched`, `eval-soloist-usb`, `eval-soloist-blank`, `eval-soloist-blank-usb`, `eval-soloist-zones`, and `eval-soloist-guest` fail evaluation. `eval-soloist-bluetooth` checks that bluetooth playback starts BlueZ as an A2DP source, installs the reconnect unit, and leaves Soloist without a `-d` node. `eval-soloist-usb-node` checks a named USB PipeWire node and that BlueZ stays off. `eval-nuc` checks that the NUC profile names `eth0`, installs Limine for legacy BIOS and for UEFI, sets `firmwareOffsetMiB` to 1, uses `console=tty0`, sets no `mem=` or `cma=`, and keeps the matched Ethernet and storage drivers. `eval-nuc-limine` fails when the NUC image drops the UEFI Limine stage. `eval-nuc-offset` fails a firmware offset of 0. `eval-vim1` checks that the VIM1 profile names `eth0`, installs the `khadas-vim` FIP and `meson-gxl-s905x-khadas-vim.dtb`, drops the 256 MiB CMA node, disables the mainline Bluetooth node, leaves eMMC HS200, sets `firmwareOffsetMiB` to 3, uses `console=ttyAML0,115200n8` and `gpt`, sets no `mem=` or `cma=`, and keeps `MMC_MESON_GX` built in. `eval-vim1-dtb` fails when the VIM1 image names the Le Potato device tree. `eval-speech-asr-nuc`, `eval-speech-tts-nuc`, and `eval-speech-asr-vim1` fail when speech is switched on. `eval-speech-tts-vim1` accepts synthesis. `eval-video-nuc`, `eval-video-nuc-dp`, and `eval-video-vim1` accept those connectors. `eval-video-nuc-vga` fails. `eval-player-nuc` and `eval-player-vim1` accept the player. `limine-bios` also checks that the hybrid scripts write `EFI/BOOT/BOOTX64.EFI` and that OVMF reaches `Loading kernel`. `uboot-khadas-vim` builds the VIM1 FIP, checks `@AML`, `distro_bootcmd`, `mmc0 mmc1 mmc2`, the 768 MHz ACS clock, and applies the FAT device-tree edit. `eval-boards` includes the Raspberry
Pi 2, Raspberry Pi 4, and VisionFive 2 profiles. It checks that Pi 1
`sops` and `tailscale` use `GOARM=6`, and that `buildGoModule.override`
still injects `GOARM=6`. `eval-rpi1-goarm`
builds the Pi 1 `sops`, `sops-install-secrets`, and `tailscaled` binaries
and checks that they record `GOARM=6`.
`eval-state-boot` checks that grow, recover, and the full fsck wait up
to 60 s for the state partuuid, including after the table is published
again and when the node disappears. `eval-slots` checks that a slotted
Le Potato grow and a slotted GPT grow wait up to 60 s for the slot links. `eval-proxy-local` fetches a page through the
rendered Shadowsocks outbound and a server on `127.0.0.1`. `eval-soloist-on` checks the Soloist wrapper, reads `client.conf` from the directory `PIPEWIRE_CONFIG_DIR` names, loads `libpipewire-0.3.so.0` and `libpulse.so.0` on that library path, and starts Soloist far enough to show the loader found its libraries. The running process name is `.soloist-wrappe`. The Connect port parser reads that name from live `ss` output and from fixtures for `soloist`, `.soloist-wrappe`, and `.soloist-wrapped`. Playback itself is not in that check. `eval-fakeip-persist` resolves a proxied name, restarts sing-box, and checks that a connection to the fake-IP from before the restart still reaches that name. It also checks the IPv6 mapping, that an unmapped address fails, and that a fake-IP range change clears the table. `eval-preserve-state` feeds a preserve-state archive through `janus restore`, checks that `cache.db` and the rest of that set land, checks that restore then remounts `machine-id`, restarts sops, reloads DHCP hosts, restarts the restored access point, restarts prepare, starts or restarts the engine, and restarts sshd, checks that a DHCP helper failure still finishes those later steps, and checks that restore rejects a member outside that set. `cli-usage`
covers a missing command, `--help`, and `--usage`. `cli-init` covers the phase 1 commands. Golden files for the engines
are still absent.
