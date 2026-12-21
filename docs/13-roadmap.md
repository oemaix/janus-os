# 13 — Roadmap

| Field | Value |
|-------|-------|
| Status | Draft |
| Version | 0.1.0 |
| Last updated | 2026-12-22 |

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

The board profiles are in the tree. The open note on the boot rows is the boot the lab sees (*10* §3.9, §3.11, §3.12, §3.13, §3.14, *24*). `janus.video` is in the tree and stays off. The network part of the second row is in the tree and stays off unless the operator writes it. The player package and the embed have landed and stay off unless the operator turns them on, so a 1.0 image does not start them (D-0046, D-0082). The contract stays *02* UC-27, FR-STB-001..007, D-0082, and D-0085.

* How `bestv-r3300-l` and `jiesai-s65` boot on the bench (*10* §3.9, *24*). The profiles are in the tree and `mkRouter` accepts them. Each names `eth0` and does not choose a WAN or add a second port. An untagged WAN uses the existing DHCP WAN, and SSH is the existing key login. The image is one p212 FIP at sector 1, `meson-gxl-s905x-p212.dtb`, and the D-0055 layout (D-0088, FR-STB-007). That tree is not booted raw: HS200 is removed, the eMMC clock is 50 MHz, 1.8 V DDR and `VDDIO_BOOT` at 1.8 V stay, and the 256 MiB `linux,cma` node is removed (T-0134). `le-potato` is not that FIP. The profile does not choose a RAM size or a CMA size. The slot layout has to fit the measured 7456 MiB user area. U-Boot waits 2 seconds for any key and then runs `distro_bootcmd` (T-0135). The image this tree builds bricks the soldered eMMC: the DRAM frequency is still the published 912 MHz p212 clock, and that clock fails AddrBus on the Bestv R3300-L (D-0089, T-0175). The later bootloader is <https://github.com/oemaix/gxl-tv-boot>, taken once the faults still open there are closed. The measured work stays on branch `hw/s65-r3300l-boot`. A `p212` BL2 that does not train DDR on one unit is that boot, not a second profile.
* How `toybrick-tb-rk3399prod` boots (*10* §3.11, *24*). The profile is in the tree and `mkRouter` accepts it. It names `eth0` and does not choose a WAN or add a second port. It does not choose a RAM size, a CMA size, a bootloader, a device tree, a flash procedure, or an eMMC size (FR-STB-008, D-0087). The ROCK Pi 4C U-Boot and `rk3399-rock-pi-4c.dtb` are not this recipe (T-0115). The lab unit marked `T331040232D` is 6 GiB RAM, 4 GiB usable and 2 GiB reserved for the NPU, and 32 GiB eMMC. Other variants exist, so the profile sets none of those sizes (*24*). The open note is the boot the lab actually sees.
* How `rpi1` boots (*10* §3.14, *24*). The profile is in the tree and `mkRouter` accepts it. It names `eth0` and does not choose a WAN or a RAM size. The system is `armv6l-linux`. The host platform is `armv6kz` with VFPv2 on every strategy. The FAT partition carries `bcm2835-rpi-b.dtb` and `bcm2835-rpi-b-rev2.dtb` and does not pin `device_tree=` (FR-HW-016, D-0095, T-0194). The first lab boot reached login. The state partition stayed 512 MiB because the partuuid wait was 5 s (T-0207), and the Go secrets binaries were `GOARM=7` (T-0208). The open note is the boot of the fixed image.
* How `intel-nuc-d54250wyk` and `khadas-vim1` boot (*10* §3.12, §3.13, *24*). Both profiles are in the tree and `mkRouter` accepts them. Each names `eth0` and does not choose a WAN. The NUC image installs Limine for legacy BIOS and for UEFI. The kernel takes RAM from the firmware memory map. The Yanyu BIOS-only Limine path is not this recipe (FR-HW-013, D-0090, D-0092, T-0177). The VIM1 image installs the `khadas-vim` FIP and `meson-gxl-s905x-khadas-vim.dtb`. That ACS trains DDR3 at 768 MHz. The FAT copy drops the 256 MiB `linux,cma` node and disables the mainline Bluetooth node. eMMC HS200 stays (T-0181). The profile sets no DRAM frequency (FR-HW-014, D-0091, T-0176). A NUC closure deploy replaces `EFI/BOOT/BOOTX64.EFI` (T-0183). The open note is the boot the lab actually sees.
* Network, on a board that already boots and on the new profiles (*06* §3, FR-NET-003, FR-NET-020). A VLAN may be a WAN uplink or a LAN member. One port may carry several VLANs. Untagged and tagged are independent: a guest LAN may be untagged while `default` and `iptv` are tagged, or the two WANs may be two ports. WAN VLAN and `role = "iptv"` install no default route. The operator writes the VLAN id, the client-sent DHCP options 60, 12, 61, and 125, and the multicast VLAN. A DHCP offer does not create a WAN. The player join is that interface, the IGMP version, and `224.0.0.0/4` on the WAN interface in that WAN's table. A distinct tag is not given the WAN address; source `0.0.0.0` there is set on every packet while the address exists, not by source NAT, and its route is table `3000 + index` only for that time (D-0086, T-0114). A stream group is not configuration. MLD is not the IGMP proxy (Q-0086). IGMP proxy toward LANs may run beside that join. `registration.protocol` stays `none`. `eds` stays closed until a capture of this S65 writes the HTTP exchange (D-0084). One known address does not wait on that exchange. `janus.video` is in the tree. It lights `hdmi` without Kodi and without sound, and `matched` keeps that scanout only while video is enabled. This row has landed except `eds`. The player opens a generated local file, not a carrier address (Q-0089).
* One known multicast address, then `eds` after D-0084. The connector and a generated local file have landed (Q-0089). `x86_64-test` checks evaluation. That check is not a picture (*24*).

### Future

* A known multicast address in the player, then `eds` after D-0084. `toybrick-tb-rk3399prod` still has no boot recipe. `intel-nuc-d54250wyk` and `khadas-vim1` have a boot recipe, and *24* stays not tested until a Janus image has booted. `rpi1` has booted to login; *24* stays partial until the fixed image is rebooted. `bestv-r3300-l` and `jiesai-s65` keep the D-0088 recipe. Writing the image this tree builds bricks the eMMC (D-0089, T-0175). The later bootloader is <https://github.com/oemaix/gxl-tv-boot>, once the faults still open there are closed.
* A carrier STB behind the router, including a PON stick in place of the ONT. Option 125 in a DHCP offer is how that box learns the VLAN. This host does not read that offer and does not put it in a LAN lease (Q-0075). Client-sent options 60, 12, 61, and 125 are the WAN discover fields in *06* §4. They are not this trigger.
* Optional local configuration wizard, a front end for the build-host commands in *16*. No hosted build service.
* A check that a destination refuses the exit because the address is in Iran, China, or Russia, for example Gemini. A country guessed from the node name, and a connect check (ping, TCP, or a handshake), do not show that refusal.
* The maintenance page (*20*) is in the image. The retro console in *20* §7 is the design: no radius, no shadow, no gradient. The column is centered, fields are framed, and a short list is a choice of segments. Later work keeps that console. `janus --json status` is still the flat counter object, so the rich status rows appear when that payload has them.
* Spotify Soloist as a playback device (*02* UC-23, FR-SVC-001). `janus.soloist.enable` defaults to false. False adds no unit, secret, or package, and the checks are not evaluated. True needs `janus.audio.enable`, a playback device, the API key as a sops secret for that router (FR-SEC-012), and a board architecture of `x86_64`, `aarch64`, or `armv7l`. Playback is `janus.audio` (D-0061). The image installs the locked official build and starts Soloist with system-wide PipeWire when playback needs a local device. The Soloist program loads PipeWire and Pulse at playback time (T-0233). The wrapper points Soloist at PipeWire `client.conf` so playback uses the native driver (D-0106, T-0240). UDP 5353 and the live Connect TCP port are accepted on `janus.soloist.zones` (default `lan`) and dropped elsewhere. `wan` is legal when the list names it (D-0094, T-0231, T-0239). The WebSocket stays off. Pairing is `janus bluetooth` and the maintenance page (D-0059). The archives are flake inputs (D-0058, T-0010). A 1.0 image leaves the switch false.
* Shared audio (`janus.audio`, D-0061). `enable` defaults to false. Playback and recording are read only when it is true. `embedded`, `usb`, and `hdmi` need a non-blank PipeWire node and `kernelProfile` `standard` or `matched`. `compact` still rejects them (D-0057). `matched` includes that device's driver only when `enable` is true. `hdmi` is the sink on a board that lists an HDMI connector. That choice does not need `janus.video.enable`, and it builds the HDMI controller so the link can carry audio (Q-0084). `SOUND` stays off unless the device is `embedded`, `usb`, or `hdmi`. The Pi picture driver also turns the kernel sound tree on, and still starts no player when playback is not `hdmi` (D-0085). `recording.input = bluetooth` fails while HFP and HSP stay off. PipeWire starts for Soloist, for speech on a local device, and for bluetooth playback or recording. BlueZ starts when playback or recording is `bluetooth`, without Soloist.
* Bluetooth audio output of that playback (*02* UC-23, FR-HW-009). The router is the Spotify Connect device. `janus.audio.enable` and `janus.audio.playback.output = bluetooth` start BlueZ as an A2DP source with AVRCP, without Soloist (D-0061). HFP and HSP stay off. The last connected speaker connects again after boot, and again when it returns, unless it was disconnected during this boot. `janus bluetooth` discovers nearby devices, then lists, pairs, connects, disconnects, and removes them by address or by a unique name. A pairing code is optional. The maintenance page discovers, then pairs, and has the same later actions when that page is in the image (FR-ACC-007, D-0059). The CSR dongle `0a12:0001` stays allowlisted. Onboard Bluetooth on the Zero 2 W, the Pi 3, the Pi 4, and the ROCK Pi 4C is included for `compact` and `matched` when this playback is set. `hci_uart` on the ROCK Pi 4C stays blacklisted until then.
* Shared HTTP listener and CPU speech (*02* UC-25, FR-SVC-004, D-0062). `janus.edge.api.enable` defaults to false. False adds no listener, certificate, or token. Recognition and synthesis are separate switches and share that listener, its port `8473`, and its sops token. Either fails evaluation while the listener is off. Recognition is released `whisper.cpp` and the multilingual `base` weights. Synthesis is released Piper from <https://github.com/OHF-Voice/piper1-gpl>, with `tts.voice` a locked id `ll_CC-name-quality`. Pins are release tags in `flake.lock` (T-0020). Recognition fails on the Zero 2 W, the Pi 1, the Pi 2, the Pi 3, Le Potato, the VisionFive 2, the Bestv R3300-L, the Jiesai S65, the Intel NUC D54250WYK, and the Khadas VIM1. Synthesis fails on the Zero 2 W, the Pi 1, the VisionFive 2, and the Intel NUC D54250WYK. The Pi 2, the Pi 3, Le Potato, the Bestv R3300-L, the Jiesai S65, and the Khadas VIM1 may enable synthesis only. The Toybrick TB-RK3399ProD may enable either. The lab unit leaves 4 GiB usable, and the profile does not name that SKU. The switches are in the image and default off, so a 1.0 image does not start them. `janus.edge` is the namespace and has no switch. `janus.edge.llm` is the later name for the language-model service and is not an option yet.
* NXP Ara240 runtime (*02* UC-24, FR-HW-010, FR-SVC-002). Another device calls `janus.edge.api` on the router when it needs an edge LLM of 0.5B to 3B parameters (D-0060, D-0062). The HTTP face is the vendor Chat Completions service (eIQ AAF Connector) in front of AraRT. Zones default to `lan` and `mgmt`. `wan` is refused. AraRT's own socket stays on the board. No board and no USB or PCI ID is accepted yet. The published client library name is `libaraclient_aarch64.so`. Other architectures are not assumed (D-0058). Vision models are out. Speech stays on the CPU.
* Hailo-10H runtime (*02* UC-24, FR-HW-011, FR-SVC-003, D-0060). Same role and the same model size as the Ara240 row. The module is PCIe, M.2, with its own DRAM. HailoRT is the `master` branch. The HTTP face is HailoRT GenAI, compatible with OpenAI and Ollama, on `janus.edge.api` (D-0062). Hailo-8 and Hailo-8L are not this row. No PCI ID is accepted yet. Vision models are out. Speech stays on the CPU. Hailo's published example is about 2B parameters. 3B is the top of this plan and is not that example.
* USB print server (*02* UC-28, FR-HW-015, FR-SVC-005, D-0093). `janus.print.enable` defaults to false. False adds no CUPS, `ipp-usb`, Ghostscript, `brlaser`, or `foo2zjs`. The USB device is `janus.hardware.peripherals.<name>` with `class = "printer"` and a model from *10* §4.15. A queue names that peripheral. Share zones default to every LAN zone except `guest`, `iot`, and `wan`. `wan` is accepted only when written. A `foo2xqx` row that names a fleet file takes that `sihp` file from the private fleet. The module is in the tree. A `foo2xqx` queue does not pull the compiler in through `foo2zjs` (T-0204). Avahi publishes the queues on the share-zone interfaces and on loopback (T-0189). The unit starts on the immutable `/etc` (T-0238). A queue that omits `usbPath` and `serial` reads the CUPS device-id field (T-0237). Soloist cannot be on at the same time (T-0186). A 1.0 image leaves the switch false. The bench has not printed (*24*).
* Open Wi-Fi, WPA-Enterprise, a station network added on the router without a rebuild, and captive-portal completion (*06* §11, FR-NET-018, D-0063).
* Candidate: when Ethernet, a Wi-Fi station, and WWAN are up together, prefer Ethernet, then the station, then WWAN (D-0065). The order today is role and metric (D-0036). The health check promotes one backup (FR-NET-007). The cable stays `default` and the station stays `backup` (D-0063).
* Operator-facing node labels (ADR-0027, ADR-0028, *07* §11, FR-PRX-029). Implemented; see Progress.

## 2. Progress

The definition suite still describes the system to build. A file in the
tree does not mean that behavior exists. Stubs are not finished features.

### Done

* `kodi-gbm` on `janus.setTop.player` (D-0082, FR-STB-005, Q-0089). `enable` defaults to false. False adds no package. True uses `oh-my-nix-channel` branch `main`. `flake.lock` records the commit and `nix flake update` moves it (T-0136): Kodi 22.0rc2, GBM, GLES, no X11, FFmpeg 9.0.2. This tree does not carry the LibreELEC v4l2-request patch or the Amlogic FFmpeg fork. `kodi-gbm-amlogic` is Le Potato, the Bestv R3300-L, the Jiesai S65, and the Khadas VIM1. `kodi-gbm-request` is the Pi boards, the ROCK Pi 4C, and the Toybrick. `kodi-gbm-vaapi` is the Yanyu, the Intel NUC D54250WYK, and `x86_64-test`. The service plays a generated local file, bars and a 440 Hz tone, on the connector `janus.video.output` names. No carrier address is configured. On Meson and Rockchip HDMI, `matched` builds the I2S codec so ALSA can play the tone on the HDMI playback PCM for that connector. `hdmi` and `hdmi0` use the first, and `hdmi1` uses the second. The match ignores case, and a missing index does not use another device (T-0116, T-0117). It does not turn `janus.audio` or PipeWire on. `matched` enables `VIDEO_MESON_VDEC` and the GXL firmware it requests. S905L still has no VP9 block. The Yanyu VGA port has no HDMI PCM, so that picture stays silent unless `janus.audio` bluetooth is used, and Kodi does not attach the dongle. The lab has not seen the picture (*24*).
* `janus.video` (D-0085, FR-HW-012). `enable` defaults to false. False adds no scanout driver for this option. Setting `output` or `mode` while it is false fails evaluation. `enable` may be true with `output` unset, and then no scanout driver is added. `output` must be a name *10* §3.10 lists for that board. `compact` fails while `enable` is true. `matched` keeps that connector's scanout driver only when `enable` is true and `output` is set. While `janus.audio.enable` is false, the picture option plays with no sound. Meson and Rockchip HDMI leave the HDMI codec off unless playback is `hdmi` or the player is on (T-0116). The Pi HDMI driver depends on the kernel sound tree and still starts no player when playback is not `hdmi`. With video off, `matched` keeps the current `DRM` cut unless playback is `hdmi`, which builds the HDMI controller (Q-0084). `x86_64-test` keeps virtio and bochs either way. `mode` unset follows EDID. A set mode is `WIDTHxHEIGHT@RATE` and replaces that choice, including a dummy plug. A set mode while `output` is unset fails evaluation. The picture does not start Kodi. The Yanyu VGA port has no audio.
* One header LED with the kernel `heartbeat` trigger (D-0075, *10* §3.8). `janus.hardware.heartbeat.enable` defaults to false. `pin` defaults to header pin 7 and may be 11, 12, 13, 15, or 16 when that board wires the pin as a GPIO. Le Potato pin 11 fails evaluation when the switch is on. On the Khadas VIM1 the default pin 7 fails, and pins 13, 15, and 16 are GPIOs (T-0178). A board without this header fails the same way. On the VisionFive 2 the default boot still uses U-Boot's tree. The switch adds `FDTDIR /` and the overlaid files under `starfive/` (T-0061). True rebuilds the kernel.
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
  The full state check unit stops after 30 minutes, including the partuuid waits (D-0049).
* Apache-2.0 license at the repository root.
* Flake with `nixosModules.janus`, `nixosModules.boards`, `lib.mkRouter`,
  `templates.default`, and `devShells.default` (`nix develop`).
* `lib.mkRouter` reads `janus.hardware.board` and returns a NixOS
  configuration, including `system.build.janusImage`. Implemented boards
  are `x86_64-test`, `yanyu-stx-r19f`, `nanopi-r4s`, `rockpi-4c`, `le-potato`,
  `bestv-r3300-l`, `jiesai-s65`, `toybrick-tb-rk3399prod`, `khadas-vim1`, `rpi-zero-2w`, `rpi3`, `rpi4`, `rpi2`, `rpi1`, `visionfive2`, and `intel-nuc-d54250wyk`. The two television boards install the p212 FIP and `meson-gxl-s905x-p212.dtb` (FR-STB-007, D-0088). Writing that image bricks the eMMC (D-0089). The Toybrick profile does not choose a bootloader or a device tree (FR-STB-008). The NUC image installs Limine for legacy BIOS and for UEFI (FR-HW-013, D-0092). The VIM1 image installs the `khadas-vim` FIP (FR-HW-014, D-0091). The Pi 1 image is `armv6l` and copies both Model B device trees (FR-HW-016, D-0095). `mkRouter`
  does not return an empty configuration. `armv6l`, `armv7l`, and `riscv64` default
  to a cross build (`janus.build.strategy`).
* `janus.*` option types, defaults, and the structural assertions in
  *08* §12. Storage is lowered: partition labels, read-only `/` and
  `/nix`, one read-write `/var`, and `system.etc.overlay` with
  `mutable = false` (ADR-0039). `JANUS_STATE` grows to at most `state.maximumSize`
  (default 4 GiB). Boot runs `fsck.f2fs -a --no-kernel-check`. A full
  check runs only on the maintenance reboot with `janus.system.reboot.fsck`.
  That unit stops after 30 minutes, including the partuuid waits (D-0049).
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
  uses `rpi3`), Raspberry Pi 1 Model B (`rpi1`, armv6l, hybrid MBR, one
  `eth0`; rev 1 and rev 2 share the image, D-0095), and StarFive VisionFive 2 (U-Boot from QSPI, one GPT
  image for SD, eMMC, and NVMe, boot order eMMC then SD then NVMe,
  `eth0`/`eth1`, no WAN chosen, D-0047), and ROCK Pi 4C (`rockpi-4c`,
  v1.2, U-Boot at sector 64, one `eth0`, no WAN chosen, serial menu
  for eMMC then SD, onboard AP6256 access point when `match.onboard`
  is set, D-0053). The regulatory country follows the region unless
  `janus.network.wifiCountry` is set (D-0054). The ROCK Pi 4C image has not been booted on the lab unit.
  Yanyu names `lan1`–`lan4` by PCI path and installs Limine
  (D-0029). That image has booted on the lab AMI board. The VisionFive 2
  image has booted in the lab. The Pi 2 image has not. The Pi 1 Model B
  first boot reached login. The fixed image has not been rebooted. The lab record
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
  proxy on or a LAN exists, `ir` requires `janus.dns.domestic.resolvers`.
* The selected engine answers LAN DNS when `janus.proxy.enable` is true
  or a LAN exists. Plaintext LAN DNS is redirected to the engine while a
  LAN exists. `janus.proxy.enable` intercepts proxied LAN traffic.
  sing-box marks proxied LAN traffic into table 2022 (D-0030). Xray
  tproxies that traffic to port 12345 (D-0031).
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
  cannot open SSH on the WAN. The router installs
  `from <wan-address> lookup 100` and looks up an on-link neighbour from
  the WAN address on the connected route of `eth0`. The mount check
  remains `vm-x86_64-test`.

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
  bootstrap addresses, and `janus dns check` once per LAN. The cache
  file stores that fake-IP table, so a mapping survives an engine
  restart (*07* §7.3, D-0102, T-0232). Preserve-state copies that
  file, and restore after boot activates the restored set (D-0103,
  T-0234, T-0235, T-0236). xray 26 keeps FakeDNS in memory (D-0104) and routes
  each LAN by source and uses the same DNS decision for one shared policy.
  A household whose LANs do not share that DNS policy fails evaluation.
  `listen.lans` defaults to `all` and is DHCP option 6 plus RA DNS when
  that LAN's zone is in `services.dns.zones`.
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
| NixOS read-only `/etc` overlay still maturing | boot issues on some releases | pin release; VM test; keep `mutable = false` and bind persistent files from `/var/lib/janus/etc` (ADR-0039) |
| f2fs population without root in Nix sandbox (`sload.f2fs`) has edge cases (xattrs, symlinks) | broken images | golden tests mounting images in VM; the builder populates f2fs (D-0035) |
| Emulated aarch64 builds are slow for user changes | poor UX | rely on binary cache; document native/cross options; keep Janus-specific packages tiny |
| Engine upstream churn (sing-box config format) | renderer breakage | pin engine version per release; golden tests |
| Subscription providers' formats vary wildly | parse failures | normalizer test corpus; `format` override; permissive parsing with warnings |
| armv7l/riscv64 without cache | hours-long builds | Tier 3, clearly labelled |
| Closed Soloist binary, Ara240 runtime, and Hailo-10H firmware | license, redistribution, image size | Soloist is downloaded for three architectures when enabled, and the pin expires (D-0058, T-0010). Ara240 and Hailo-10H are not vendored |
