# 08 — Configuration Reference

| Field | Value |
|-------|-------|
| Status | Draft |
| Version | 0.1.0 |
| Last updated | 2026-12-22 |

This document defines the **shape and semantics** of the `janus.*` option
tree. The final, exhaustive reference (every option with type, default,
example) is generated from the module definitions at build time
(`nix build .#docs.options`) and published alongside releases; this hand-
written document is the design contract the modules must implement.

It deliberately does **not** teach the Nix language. The example
configuration (`examples/configuration.example.nix`) is the intended
learning path: copy, edit values, build.

## 0. Conventions

* Every option path starts with `janus.`.
* Named collections are attribute sets keyed by a user-chosen name
  (`janus.network.lans.guest`), never lists, so that other options can
  refer to them by name.
* References to other objects use typed prefixes where ambiguity is
  possible: `port:`, `vlan:`, `node:`, `sub:`. Where the type is
  fixed by context (e.g. `lans.<n>.members`), plain names are accepted.
  A proxy target is not a `group:` name (*07* §4, §11).
* Secrets: prefer sops-nix (`urlSecret`, `passwordSecret`, …) naming a
  file under `secrets/` (§11). A `…File` sibling remains for a file
  created on the board with `janus secrets put`. Inline strings require
  `janus.security.allowInlineSecrets`. Wi-Fi SSID is a normal string.
  See *11 — Security*.
* Durations: `"30m"`, `"6h"`, `"1d"`, or a 5-field cron expression.
  For `janus.proxy.subscriptions.<name>.refresh` and
  `janus.proxy.geodata.refresh`, the day-of-month and the month are `*`.
  The day-of-week may be `*` or a list such as `2,4,6`. `0` and `7` are
  Sunday, and `1` is Monday (D-0044).

## 1. `janus.system`

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `hostName` | str | `"janus"` | Router host name. |
| `timeZone` | str | `"UTC"` | |
| `ntp.servers` | list str | pool | NTP servers; resolved through DNS policy. |
| `ntp.via` | `direct\|tunnel` | `direct` | Path for NTP when a tunnel exists. |
| `journal.persistent` | bool | `false` | Persist journal to state partition (capped). |
| `journal.maxUse` | str | `"64M"` | |
| `embedSource` | bool | `true` | Embed the whole flake source tree (`flake.nix`, `flake.lock`, all `.nix` modules) read-only at `/etc/janus/source` (FR-CFG-008). Disable only if the tree contains inline secrets you do not want readable on the device. |
| `reboot.schedule` | null or str | off | Maintenance reboot. `monthly` is 04:00 on the 1st, `yearly` is 04:00 on 1 January, or a five-field cron whose day-of-week is `*`. Further actions on this reboot are sibling options (D-0049). |
| `reboot.fsck` | bool | `false` | On that reboot, run a full state check. That unit stops after 30 minutes, including the partuuid waits, which end as soon as the node exists. Hitting that cap fails the boot and does not reformat. The request is removed before the check, so a check that does not finish is not repeated. A normal boot does not. Requires `reboot.schedule`. |
| `region` | `cn\|ru\|ir` | `cn` | Reference region. Selects domestic DNS and the `blockQuic` default in *21*. Routing rules stay empty until written. Not a hot override. |
| `kernelProfile` | `standard\|compact\|matched` | `standard` | `standard` is the NixOS kernel. `compact` is one config for every board and drops sound, desktop and 3D GPUs, compute accelerators, cameras and TV, HDMI-CEC and infrared remotes, industrial I/O and Comedi, InfiniBand, and SAN. NIC drivers, Wi-Fi, USB, WWAN, Bluetooth, MMC, the NVMe host, AHCI, simpledrm, SoC scanout that does not depend on ALSA, f2fs, vfat, and virtio stay. Raspberry Pi HDMI depends on ALSA and is not in `compact`. The board consoles are serial (D-0051). `matched` includes that cut, then keeps a driver only when this board or a declared peripheral uses it (D-0052). How the profiles are built is *23*. It also turns foreign SoC platforms off and keeps one vendor per board. A kept vendor still builds that vendor's other SoCs. `DRM` stays only on `x86_64-test` (T-0041), unless `janus.video.enable` selects a connector on `matched` (D-0085) or `janus.audio.playback.output` is `hdmi` (Q-0084). An MMC host the initrd does not list stays built in. Huawei NCM (`12d1:1506`) keeps `huawei_cdc_ncm`. Sound stays off unless `janus.audio.enable` selects an embedded, USB, or HDMI device, or `janus.setTop.player.enable` plays on Meson or Rockchip HDMI (T-0116). `hdmi` builds the HDMI controller even when `janus.video.enable` is false (Q-0084). The Pi picture driver also turns the kernel sound tree on and still starts no player when playback is not `hdmi`. `compact` still drops that sound and fails while video or HDMI playback is enabled. Compute accelerators stay off (D-0057). |

## 1a. `janus.soloist`

Off unless `enable` is set. A false setting adds no unit, secret, or
package, and the assertions below are not evaluated. True installs the
locked Linux build for `x86_64`, `aarch64`, or `armv7l` and starts it.
Any other architecture fails evaluation. The three archives are flake
inputs. `flake.lock` holds the narHash, and `nix flake update` moves it
(D-0058, T-0010). The repository does not store the archive. Pairing
is `janus bluetooth` and the maintenance page (D-0059).

| Option | Type | Default | Contract |
|---|---|---|---|
| `enable` | bool | `false` | Connect playback device (FR-SVC-001, D-0056). `true` needs `janus.audio.enable`, `janus.audio.playback.output`, and a board architecture of `x86_64`, `aarch64`, or `armv7l`. It starts Soloist and, when playback needs a local device, system-wide PipeWire. The Soloist program loads PipeWire and Pulse at playback time (D-0105, T-0233). Native PipeWire needs `client.conf`, which the wrapper names through `PIPEWIRE_CONFIG_DIR` (D-0106, T-0240). BlueZ follows `janus.audio`, not this switch (D-0061). |
| `apiKeySecret` | null or string | unset | sops name. One line, `value:`, in `sopsFile`. Plaintext only in `/run/secrets`. Required when `enable` is true (FR-SEC-012). |
| `sopsFile` | null or path | unset | sops document for `apiKeySecret`. The secret is installed only when `enable` is true. |
| `name` | null or string | the host name | Spotify Connect name. |
| `zones` | list of strings | `lan` | Where a Spotify Connect client may find this router. UDP 5353 and the live Connect TCP port are accepted there and dropped elsewhere. Soloist chooses that TCP port at start (D-0094, T-0231, T-0239). `wan` is legal when the list names it, and it is not the default. `guest` and `iot` only when the firewall defines them. An empty list fails evaluation (D-0094). |

## 1b. `janus.audio`

Off unless `enable` is set. Playback and recording are read only when
`enable` is true. Setting `output`, `input`, or `node` while `enable`
is false fails evaluation. Both devices stay unset until chosen.
Declaring a device does not start PipeWire or BlueZ. Soloist is the
only consumer until speech is enabled (D-0061, D-0062).

| Option | Type | Default | Contract |
|---|---|---|---|
| `enable` | bool | `false` | Shared audio devices. `false` adds no kernel sound from this option. The Pi picture driver can still turn the kernel sound tree on (D-0085). |
| `playback.output` | null or `embedded` \| `usb` \| `bluetooth` \| `hdmi` | unset | Where shared playback goes. `embedded` is the board's own device. `usb` is a USB audio interface. `bluetooth` is an A2DP speaker, with AVRCP. HFP and HSP stay off. Bluetooth needs a `bluetooth` peripheral or onboard Bluetooth on the Zero 2 W, the Pi 3, the Pi 4, or the ROCK Pi 4C. `hdmi` is the HDMI sink on a board that lists an HDMI connector. It does not need `janus.video.enable`. The controller still comes up so the link can carry audio (Q-0084). On the Pi 4 the PipeWire node selects `hdmi0` or `hdmi1`. |
| `playback.node` | null or string | unset | PipeWire sink for `embedded`, `usb`, and `hdmi`. A blank value fails evaluation. `bluetooth` does not use it. Soloist passes it as `-d` / `--audio-device`. That selection needs the native PipeWire driver (D-0106). |
| `recording.input` | null or `embedded` \| `usb` \| `bluetooth` | unset | Where shared recording comes from. `bluetooth` fails evaluation while HFP and HSP stay off. |
| `recording.node` | null or string | unset | PipeWire source for `embedded` and `usb`. |

The two node strings must differ. PipeWire's usual names carry the
direction: `alsa_input.` and `bluez_input.` are sources, and so is an
`alsa_output.` or `bluez_output.` name that ends in `.monitor`. The
other `alsa_output.` and `bluez_output.` names are sinks. A playback
node that names a source fails evaluation, and a recording node that
names a sink fails evaluation. A number or a custom name has no
direction in the string, so that check accepts it.

`embedded` and `usb` need `kernelProfile` `standard` or `matched`.
`compact` still drops kernel sound (D-0057). `matched` includes that
device's driver when `enable` is true. `SOUND` stays off unless that
device is `embedded`, `usb`, or `hdmi`. `hdmi` builds the HDMI
controller even when `janus.video.enable` is false (Q-0084). The Pi
picture driver also turns the kernel sound tree on, and still starts
no player when playback is not `hdmi` (D-0085).
Bluetooth playback does not turn kernel sound on. `embedded` is not a
device on the NanoPi R4S. `janus.soloist.enable` needs `enable` and a
playback device. Without playback, speech synthesis may still return
audio on the network. Without recording, speech recognition may still
accept network audio (D-0062).

PipeWire starts when Soloist, recognition, or synthesis needs a local
device, and when playback or recording is `bluetooth`. BlueZ starts
when playback or recording is `bluetooth`, without Soloist.
`recording.input = bluetooth` still fails while HFP and HSP stay off,
so that arm does not start them (D-0061).

## 1c. `janus.edge.api`

`janus.edge` is a namespace and has no `enable` switch. Audio, Soloist,
and Bluetooth stay outside it. `janus.edge.llm` is the future
language-model service and is not an option in this tree (§1e).

Off unless `enable` is set. This is the listener other devices call.
Speech uses it now. The Ara240 and Hailo-10H language-model faces use
it when those options exist (D-0062, FR-SVC-002, FR-SVC-003). It is
not the maintenance page (*20*).

| Option | Type | Default | Contract |
|---|---|---|---|
| `enable` | bool | `false` | Shared HTTP listener. `false` adds no unit, certificate, or token. |
| `port` | int | `8473` | TLS port. Not `janus.access.web.port`. |
| `zones` | list of strings | `lan`, `mgmt` | Where a client may open the port. `wan` fails evaluation. `guest` and `iot` only when the firewall defines them. An empty list fails evaluation. |
| `tokenSecret` | null or string | unset | sops name, such as `edge-api-<host>`. One line, `value:`, in `secrets/edge-api/<host>.yaml`. Plaintext only in `/run/secrets`. |
| `tokenFile` | null or path | unset | File from `janus secrets put`. |
| `sopsFile` | null or path | unset | `secrets/edge-api/<host>.yaml`. Installed only when `enable` is true. |

When `enable` is true, exactly one of `tokenSecret` and `tokenFile`
is set. Evaluation fails when neither is set, when both are set, and
when `tokenSecret` has no `sopsFile`. The token is not the maintenance
page passphrase (FR-SEC-013).

stunnel terminates TLS on `port` and forwards cleartext HTTP to a
Janet program on a root-only socket. Nothing accepts plaintext HTTP.
The certificate is created on first start under
`/var/lib/janus/http/`, self-signed, the same shape as *20* §2.
`janus edge api stop` pauses the listener without a rebuild. `janus edge api
start` exits 2 when the image was built with `enable = false`, and
exits 1 when the token file is missing or empty.

A call sends `Content-Length`. `Transfer-Encoding: chunked` is refused.
The bearer token is checked from the headers before the body is read.
Four calls may be in flight. A fifth is refused with `503` and `busy`.

## 1d. `janus.edge.speech`

Two switches, one listener. Either may be on alone. Both stay off in
a 1.0 image. The programs run on the CPU (D-0062).

| Option | Type | Default | Contract |
|---|---|---|---|
| `asr.enable` | bool | `false` | `whisper.cpp` with the locked multilingual `base` weights. `true` needs `janus.edge.api.enable`. A board that cannot run it fails evaluation. |
| `asr.language` | null or string | unset | Decode language of that `base` model. Unset detects it. Any other string fails evaluation. |
| `tts.enable` | bool | `false` | Released Piper. `true` needs `janus.edge.api.enable` and `tts.voice`. A board that cannot run it fails evaluation. |
| `tts.voice` | null or string | unset | Piper voice id `ll_CC-name-quality`. Required when `tts.enable` is true. The id is a locked voice input, and it is the language. |

`false` adds no package. The sources are flake inputs: a released
`whisper.cpp`, the released `base` weights, a released Piper from
<https://github.com/OHF-Voice/piper1-gpl>, and each locked voice.
`nix flake update` moves the lock. A pin that is not a release fails
the update (T-0020).

Recognition fails evaluation on the Zero 2 W, the Pi 1, the Pi 2, the Pi 3, Le
Potato, the VisionFive 2, the Bestv R3300-L, the Jiesai S65, the Intel
NUC D54250WYK, and the Khadas VIM1.
Synthesis fails evaluation on the Zero 2 W, the Pi 1, the VisionFive 2, and the
Intel NUC D54250WYK. The
Pi 2, the Pi 3, Le Potato, the Bestv R3300-L, the Jiesai S65, and the
Khadas VIM1 may enable synthesis only. The ROCK Pi 4C, the Pi 4, the NanoPi R4S, the Yanyu,
the Toybrick TB-RK3399ProD, and `x86_64-test` may enable either. The Pi 4 and the NanoPi R4S
profiles do not name a RAM SKU. The fit is the 4 GiB board. The Toybrick
lab unit leaves 4 GiB usable, and that profile does not name the SKU. The Yanyu
does not hold conversation pace. `x86_64-test` is the CI image.

A call names a channel. A channel that is not configured is an error
and the call does not run.

| Channel | Direction | Exists when |
|---|---|---|
| `network` | input or output | The call arrived on a zone `janus.edge.api.zones` serves. |
| `microphone` | input only | `janus.audio.recording` is set. `bluetooth` is not that device while HFP and HSP stay off. |
| `playback` | output only | `janus.audio.playback` is set. |

| Call | Request | Result |
|---|---|---|
| `POST /speech/recognize` | `input` is `network` or `microphone`. `network` carries WAV, or signed 16-bit little-endian PCM. PCM requires `X-Janus-Rate` (8000–48000) and `X-Janus-Channels` (`1` or `2`). The server resamples to 16 kHz mono and refuses more than 30 seconds. `microphone` requires `seconds`, an integer from 1 to 30, and records that many seconds. | `{"text":"…"}` |
| `POST /speech/synthesize` | `output` is `network` or `playback`. The text is the body field `text`. The voice is `tts.voice`. | WAV, or sound on `playback`. |

Every call sends `Authorization: Bearer` and the `janus.edge.api` token.
A missing or wrong token is `401` and `rejected`. The token is not a
query parameter and is not logged. A second call that takes
`microphone` or `playback` while the first holds it fails. `network`
may run beside it. Audio and text are not stored.

`microphone` and `playback` on `embedded` or `usb` need
`kernelProfile` `standard` or `matched` (D-0061). `compact` still
rejects those devices (D-0057). A call that uses only `network` does
not need kernel sound.

## 1e. `janus.edge.llm`

Not an option. The name is reserved for a later language-model service
on `janus.edge.api`. Ara240 and Hailo-10H are two runtimes for that
role (FR-SVC-002, FR-SVC-003, D-0060). The vendor choice stays under
`llm`. Vision models stay out. CPU speech stays `janus.edge.speech`.

## 1f. `janus.build`

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `strategy` | `native\|emulated\|cross` | `emulated` on aarch64 and x86_64; `cross` on armv6l, armv7l, and riscv64 | How `mkRouter` builds a board. `emulated` keeps the target's own packages, so an x86_64 host runs them through binfmt and the aarch64 binary cache still applies. `cross` sets `nixpkgs.buildPlatform` to the build machine and `nixpkgs.hostPlatform` to the board. The Pi 1 host platform is `armv6kz` with VFPv2 on every strategy. `emulated` and `native` keep the build platform on that same platform (D-0095). `native` is a build host of the same architecture as the board. *09* §4. |

## 1g. `janus.security`

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `allowInlineSecrets` | bool | `false` | Allow secret strings in the Nix store. Prefer sops files under `secrets/` (§11). |

## 1h. `janus.firmware`

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `extraUnfree` | list of str | `[]` | Package names allowed besides redistributable closed firmware. A name here is not itself a redistributable blob. Soloist adds `soloist` only while `janus.soloist.enable` is true. |

`janus.board.configTxt` and `janus.board.bootScript` are internal. Board profiles write them. `janus.network.internal.multipleDefaults`, `janus.network.lans.<name>.internal.intercept`, and `janus.dns.domestic.probe` are internal too. `domestic.probe` follows `janus.system.region`. An operator configuration does not set these.

## 1i. `janus.setTop`

In the module tree. After 1.0, on `lib.mkRouter`, and only on a
player board (*10* §3.10, D-0082, UC-27, FR-STB-001). The router
options stay. This section holds the player and the local join. It
does not name a network object. `player.enable` defaults to false.
False adds no package. True starts `kodi-gbm` on `janus.video.output`
and plays a generated local file, bars and a 440 Hz tone (Q-0089).
Multicast is off unless set. It does not start Kodi by itself.
`registration.protocol` defaults to `none`. `eds` is the
authentication URL, the service account, and the service password
(D-0083). The carrier management server is not an option.

| Option | Type | Default | Contract |
|---|---|---|---|
| `player.enable` | bool | `false` | `kodi-gbm` on the KMS device named by `janus.video.output`. Kodi 22.0rc2 from `oh-my-nix-channel` branch `main`, GBM, GLES, no X11 session and no desktop, FFmpeg 9.0.2. `flake.lock` records the commit. False adds no package. True plays a generated local file. Fails on a board *10* §3.10 does not list. Fails while `janus.video.enable` is false or `output` is unset (D-0085, Q-0089). |
| `player.program` | `kodi` | `kodi` | Read only when `player.enable` is true. Any other value fails evaluation. |
| `multicast.enable` | bool | `false` | False does not join. True requires `version` and `upstream`. A distinct tag is addressed as D-0086. |
| `multicast.version` | null or `v2` \| `v3` | unset | Required when `enable` is true. Not detected. |
| `multicast.upstream` | null or str | unset | A WAN name. Required when `enable` is true. `role = "iptv"` when that WAN exists, otherwise the `default` WAN. |
| `multicast.vlan` | null or str | `null` | A `janus.network.vlans` name for the stream tag. `null` uses that WAN's tag. The VLAN is not another WAN. |
| `registration.protocol` | `none` \| `eds` | `none` | `none` sends nothing. `eds` is subscriber authentication (D-0083). |
| `registration.url` | null or str | unset | Required for `eds`. The authentication URL the operator copied. No default. |
| `registration.account` | null or str | unset | Required for `eds`. The service account. |
| `registration.passwordSecret` | null or str | unset | Required for `eds`. sops name of the service password. |
| `registration.wan` | null or str | unset | WAN whose address `eds` uses. Required for `eds`. The `iptv` WAN when that WAN exists, otherwise `default`. |

`eds` fails evaluation in this revision because the HTTP request is not
specified. The player does not invent one. It also does not contact a
carrier management server. There is no channel-list option. The rows
arrive in the `eds` exchange (D-0084). The player does not name a
connector. The picture is `janus.video` (§1j, D-0085). While
`janus.audio.enable` is false, the picture option plays with no sound.
The player plays the clip's tone on the HDMI playback PCM for that
connector. `hdmi` and `hdmi0` use the first, and `hdmi1` uses the
second. `dp` uses the first HDMI-named PCM, because the NUC HDA codec
names DisplayPort audio as HDMI. The match ignores case, and a missing
index does not use another device (T-0116, T-0117). `vga` and `virtio`
have no HDMI PCM.
A distinct multicast tag does not take DHCP, does not take
link-local, and is not given the WAN address. Filter postrouting after
the nat hook sets source `0.0.0.0` on that tag to the current upstream
address on every packet, and drops that source when the address is gone
(D-0086, T-0114).
Source NAT is not used. The
tag's `224.0.0.0/4` is table `3000 + index` only while the address
exists. The WAN table's `224.0.0.0/4` uses the WAN interface, so the
IGMP proxy stays there. No group is a field. The stream
membership is the program that opens the address. Multicast and registration
do not read `janus.video`.

`kernelProfile` `compact` fails while `janus.video.enable` is true.
`matched` keeps the scanout driver for `janus.video.output` only while
that switch is on and `output` is set. With video off, `matched` keeps
the current `DRM` cut unless playback is `hdmi` (Q-0084, D-0052). `bestv-r3300-l` and
`jiesai-s65` are board ids. The profile names `eth0` and installs the
p212 FIP and `meson-gxl-s905x-p212.dtb` (*10* §3.9, D-0088, T-0134).
U-Boot waits 2 seconds for any key (T-0135). Both lab
units are 1 GiB RAM and a 7456 MiB eMMC user area (*24*). Other RAM
sizes exist, so the profile does not choose a RAM size. The image has
not been booted on them. Writing the image this tree builds to the
soldered eMMC bricks the unit (D-0089, T-0175).
`toybrick-tb-rk3399prod` is the same kind of board id (*10* §3.11,
D-0087). It names `eth0` and does not choose a RAM size, a bootloader, a device
tree, or an eMMC size. The lab unit is marked `T331040232D`: 6 GiB RAM,
4 GiB usable and 2 GiB reserved for the NPU, and 32 GiB eMMC. Other
variants exist. The image has not been booted on it.
`intel-nuc-d54250wyk` and `khadas-vim1` are board ids of that kind
(*10* §3.12, §3.13, D-0090, D-0091). Each names `eth0`. The NUC image
installs Limine for legacy BIOS and for UEFI (D-0092). The kernel
takes RAM from the firmware memory map. The VIM1 image installs the
`khadas-vim` FIP and `meson-gxl-s905x-khadas-vim.dtb`. That ACS trains
DDR3 at 768 MHz. The FAT copy drops the 256 MiB `linux,cma` node and
disables the mainline Bluetooth node. eMMC HS200 stays (T-0181).
Original VIM1 and VIM1 V14 share that image. The lab revision is unread.
The image has not been booted on either. A NUC closure deploy replaces
`EFI/BOOT/BOOTX64.EFI` from that closure (T-0183).

## 1j. `janus.video`

In the module tree. After 1.0 (D-0085, FR-HW-012). This is the
picture, the way `janus.audio` is the shared sound. `enable` defaults
to false. There is no input. Setting `output` or `mode` while `enable` is false
fails evaluation. `output` stays unset until chosen. `enable` may be
true while it is still unset, and then no scanout driver is added.
The picture comes up without Kodi.

| Option | Type | Default | Contract |
|---|---|---|---|
| `enable` | bool | `false` | Shared picture. `false` adds no scanout driver for this option. `playback.output = hdmi` may still build the HDMI controller (Q-0084). |
| `output` | null or str | unset | A name *10* §3.10 lists for that board. The form is `hdmi`, `vga`, or `dp`, plus a number starting at 0 only when that board has more than one connector of that type. `rpi4` accepts `hdmi0` or `hdmi1`. `yanyu-stx-r19f` accepts `vga`. `intel-nuc-d54250wyk` accepts `hdmi` and `dp`. A board with one HDMI accepts `hdmi`. A USB-C video port uses `hdmi` or `dp`, the alt mode the profile records. `edp` and `dsi` fail until a display peripheral carries a panel profile. Any other name fails. CVBS is not a listed name. CEC is not a switch. |
| `mode` | null or str | unset | Read only when `enable` is true. Unset follows EDID on `hdmi`, `vga`, and `dp`, and the panel profile on `edp` and `dsi`. A set value replaces that choice and fails evaluation while `output` is unset. The form is `WIDTHxHEIGHT@RATE`, and `RATE` is an integer hertz, such as `3840x2160@30`. Any other form fails evaluation. There is no color-depth option. |

`compact` fails while `enable` is true. `matched` keeps the scanout
driver for `output`, and EDID where that connector has it, only when
`enable` is true and `output` is set. With video off, `matched` keeps
the current `DRM` cut unless playback is `hdmi`, which builds the HDMI
controller (Q-0084). `x86_64-test` keeps virtio and bochs either way
(D-0052). The picture option works while `janus.audio` is absent, and then it
plays with no sound. Meson and Rockchip HDMI leave the HDMI codec off
unless playback is `hdmi` or the player is on (T-0116). The Pi HDMI driver depends on the kernel
sound tree and still starts no player when playback is not `hdmi`.
`playback.output = hdmi` builds the HDMI controller even when this
switch is false (Q-0084). The Yanyu VGA port has no audio; sound there is
`janus.audio` bluetooth. `mode` unset follows EDID. A set `mode`
replaces it and fails evaluation while `output` is unset. `janus.setTop.player.enable` needs `enable` and
`output`. It does not need `mode`. Multicast and registration do not.

## 1k. `janus.print`

In the module tree (D-0093, UC-28, FR-SVC-005).
After 1.0. A 1.0 image leaves `enable` false. False adds no package
and does not read `printers`. The USB device is a peripheral of class
`printer` (*10* §4.15). This section is the queue and where it is
reachable.

| Option | Type | Default | Contract |
|---|---|---|---|
| `enable` | bool | `false` | Publish the queues below. True needs at least one queue. |
| `share.zones` | null or list of strings | `null` | Null means every LAN zone except `guest`, `iot`, and `wan`. A set list replaces that. `wan` is legal only when the list names it. An empty list fails evaluation. TCP 631 and UDP 5353 are accepted on these zones and dropped elsewhere. No port forward is added. |
| `printers.<name>.peripheral` | string | — | Name of a `peripherals.<name>` whose class is `printer`. Two queues must not name one peripheral. |
| `printers.<name>.description` | null or string | the queue name | Name shown in the print dialog. Unicode is allowed. |
| `printers.<name>.media` | `A4` \| `Letter` \| `Legal` | `A4` | Default paper. |

The queue name is the attribute key: a letter, then letters, digits,
or hyphens, at most 32 characters. A client prints to
`ipp://<host>.<lan-domain>/printers/<name>`. The CUPS admin UI stays
on loopback. Adding a printer is a rebuild. Avahi publishes the queues
on the interfaces of `share.zones` and on loopback (T-0189). The unit
starts on the immutable `/etc` (T-0238).
`janus.soloist.enable` cannot be true at the same time, because both
want UDP 5353 (T-0186). `cups-browsed` stays off. `usblp` is blacklisted
(T-0185). `systemd-resolved` does not take that port (T-0035).

## 2. `janus.hardware`

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `board` | enum | — (required) | `rpi-zero-2w` `rpi1` `rpi2` `rpi3` `rpi4` `nanopi-r4s` `rockpi-4c` `le-potato` `bestv-r3300-l` `jiesai-s65` `toybrick-tb-rk3399prod` `khadas-vim1` `visionfive2` `yanyu-stx-r19f` `intel-nuc-d54250wyk` `x86_64-test` |
| `peripherals.<name>.class` | enum | — | `wifi` `nic` `wwan` `bluetooth` `hmi` `power`. A `bluetooth` row selects the dongle driver. BlueZ starts when `janus.audio.playback.output` or `janus.audio.recording.input` is `bluetooth` (D-0061). `recording.input = bluetooth` still fails while HFP and HSP stay off. An Ara240 or Hailo-10H class is later work (*13*, D-0056) and is not an option in this tree. `printer` is in the module tree and is after 1.0 (D-0093, §1k). |
| `peripherals.<name>.match` | attrs | — | `usbVendorProduct = "0bda:8153"`, `usbPath` (kernel USB port, such as `1-1.2`), `mac`, or `pciSlot`. Two Wi-Fi sticks of one USB id need a distinct `usbPath` or a distinct `mac` (*10* §4.4, D-0071). `serial` is the USB serial string of a printer (*10* §4.15). `onboard = true` is the radio soldered to the board (*10* §4.7, §4.10, §4.12). `i2cAddress` is the I²C address of a `power` peripheral, such as `"0x40"` (*10* §4.5). |
| `peripherals.<name>.wwan.mode` | enum | `auto` | `auto` uses the mode the allowlist records for that USB ID (*10* §4.2). Explicit values: `ecm` `ncm` `rndis` `qmi` `mbim`. |
| `peripherals.<name>.wwan.modeSwitch` | attrs | `{}` | usb_modeswitch parameters. Empty does not run usb_modeswitch. |
| `peripherals.<name>.wwan.atPort` | str/null | null | Serial device for AT. Null scans the CDC ACM ports on the Ericsson MBM row (`413c:818d`). QMI and MBIM keep their control device. |
| `peripherals.<name>.hmi.profile` | enum | — | `waveshare-1.3-oled-hat` sets the SH1106 panel, SPI pins, and the key map in *10* §4.6. Behaviour is *15*. |
| `peripherals.<name>.hmi.driver` | enum | from profile | `sh1106` `ssd1306` `st7789` `waveshare-epd-2in13` |
| `peripherals.<name>.hmi.keys.<name>` | enum | profile default | Replace one key's action: `refresh`, `reboot-hold`, `factory-reset`, `unbound`. The joystick stays navigation. |
| `peripherals.<name>.wifi.capabilities` | list | from db | `ap` `sta` `concurrent`. Empty uses the allowlist. A capability outside that list fails evaluation. `concurrent` is an access point and a station on one radio (D-0063, D-0066). |
| `peripherals.<name>.power.shutdown.enable` | bool | `true` if the profile knows the discharge sign | Early cutoff while the cell is discharging (*10* §4.5). |
| `peripherals.<name>.power.shutdown.warnVolts` | float | `3.60` | Must be ≥ the shutdown voltage. |
| `peripherals.<name>.power.shutdown.volts` | float | `3.50` | Sustained 60 s. MUST NOT be set below 3.50. |
| `peripherals.<name>.power.shutdown.criticalVolts` | float | `3.30` | Sustained 10 s. MUST NOT be set below 3.30. |
| `peripherals.<name>.model` | string | — | Printer allowlist key (*10* §4.15). Required when `class` is `printer`. Fails on any other class. An unknown key fails evaluation. | 
| `peripherals.<name>.firmware.file` | null or path | unset | Fleet path of the `foo2xqx` file *10* §4.15 names. Required for a row that names one. Fails on every other row. The basename is that name. The file is git-tracked in the fleet (FR-CFG-010). It is the `arm2hpdl` download: PJL `ENTER LANGUAGE=ACL`, then `00 ac c0 de`. It contains NUL, so evaluation does not read it (T-0195). A raw `.img` or a Windows installer fails evaluation. A `.dl` with a different header fails the image build, including when no queue names that peripheral and when print is off. Not `janus.firmware.extraUnfree`. |
| `heartbeat.enable` | bool | `false` | Kernel `heartbeat` trigger on one 40-pin header GPIO (*10* §3.8, D-0075). Off builds no overlay and leaves the kernel cache. True rebuilds the kernel so the trigger is built in. |
| `heartbeat.pin` | enum | `7` | Header pin `7`, `11`, `12`, `13`, `15`, or `16`. Pin 1 is 3.3 V. A pin outside that list fails the type. A listed pin this board does not wire as a GPIO fails evaluation when `enable` is true. |

## 3. `janus.storage`

See *05 — Storage* §8. Key options: `layout.partitions.<label>.{size,
fsType, mountPoint, readOnly, options, slack}`, `readOnlyFs`, `nix.minimumSize`, `state.minimumSize`,
`state.maximumSize` (default `4G`; growth stops there or at the end of the
media, and a smaller cap does not shrink), `state.onCorruption`,
`firmwareOffsetMiB` (board default),
`slots.enable` (default false; duplicate `ROOT` and `NIX`, *09* §8.4).
`slack` defaults to `0%`. The Nix partition uses `15%`, and the builder also reserves one 4 KiB node block per file plus 128 MiB.
A normal boot runs `fsck.f2fs -a --no-kernel-check` and does not scan the
volume. A missing block device is not corruption. Status 4 or 255 is
checked again before reformat (D-0049).

## 4. `janus.network`

### 4.1 `ports.<name>`

| Option | Type | Description |
|--------|------|-------------|
| `device` | str | Kernel interface name from the board profile (`eth0`) or peripheral. |
| `match` | attrs | Alternative stable matching (MAC, path, USB ID). |
| `mtu` | int | |
| `macAddress` | str/null | Override/clone. |

### 4.2 `vlans.<name>`

`port` (str), `id` (1–4094). One port may carry more than one id.
Untagged and tagged on that port are chosen separately. Untagged is a
LAN member or a WAN uplink. A tagged VLAN is a LAN member, a WAN
uplink, or the multicast stream tag (*06* §3, §13).

### 4.3 `wans.<name>`

See *06 — Networking* §4 for the full shape. Mandatory: `uplink`, `mode`.
`mode = "wifi"` is a WPA2 station on a peripheral whose profile lists
`sta` (D-0063, FR-NET-018). `wpa_supplicant` associates, then networkd
takes DHCP the same way as `dhcp`. The interface is `wifi-<uplink>`,
in the `wan` zone, and it keeps the dongle MAC. `wifi.networks` lists
`ssid`, one of `passphrase`, `passphraseFile`, or `passphraseSecret`,
and `priority` (default 0, higher first). Open networks, WPA-Enterprise,
a network added without a rebuild, and captive-portal completion are
after 1.0. The other modes are `dhcp`, `static`, `pppoe`, and `wwan`.

The SIM and the carrier profile are `janus.network.wans.<name>.wwan`,
read when `mode` is `wwan`. They are not
`janus.hardware.peripherals.<name>.wwan`. That set is `mode`,
`modeSwitch`, and `atPort` (§2). The peripheral names the modem. The
WAN names the subscription on that modem.

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `janus.network.wans.<name>.wwan.peripheral` | str/null | `null` | Name of a `peripherals.<name>` whose class is `wwan`. `mode = "wwan"` fails evaluation while this is unset or names no such peripheral. |
| `janus.network.wans.<name>.wwan.apn` | str/null | `null` | Access point name, alone. Sent for `qmi` (`qmicli --wds-start-network=apn=<apn>,ip-type=4`), for `mbim` (`mbimcli --connect=apn=<apn>`), and for the Ericsson row `413c:818d` (`AT+CGDCONT=1,"IP","<apn>"`, then `AT*ENAP=1,1`). On that row the value is letters, digits, `.`, `_`, and `-`; a quote fails evaluation; `null` is the empty APN. Other `ecm`, `ncm`, and `rndis` rows ignore it. The module already holds an APN (*10* §4.2, §4.14, ADR-0038). |
| `janus.network.wans.<name>.wwan.pin` | str/null | `null` | SIM PIN, 4 to 8 digits. `null` sends nothing, which is a SIM whose PIN check is off. A set value requires `janus.security.allowInlineSecrets`. The Ericsson row sends `AT+CPIN` only while `AT+CPIN?` answers `SIM PIN`. A `qmi` row sends `qmicli --uim-verify-pin=PIN1,<pin>` only while the `PIN1 state` line from `--uim-get-card-status` is `enabled-not-verified` (libqmi 1.38). `PIN2 state` uses the same words and is not that check. The card-status text, including the ICCID, is not written to the status file. The status file records the command name and not the digits. No allowlist row is `mbim`. A PIN with `mbim` fails evaluation (*10* §4.14, T-0124). |
| `janus.network.wans.<name>.wwan.auth` | str/null | `null` | Leave unset. Any set value fails evaluation (Q-0093). This is not the APN, and it is not a username and password. A carrier that requires PAP or CHAP beside the APN has no option in this tree. The connect path sends neither a username nor a password. |

`pppoe` takes one of `password`, `passwordFile`, or `passwordSecret` (*06* §4).
`pppd` keeps `nodefaultroute`. While `ppp-<name>` has an IPv4 address,
`janus-wan-policy` installs the metric default and the same on-link
default in table `100 + n` for `default` and `backup`, and removes
both IPv4 defaults plus metric 50 when that address is gone. Every
pass copies the connected IPv4 and IPv6 prefixes of that WAN into the
same table while the interface exists, including a PPPoE session that
has only IPv6. A DHCP or static WAN uses the same connected-prefix
copy. The policy unit is ordered after `systemd-networkd.service`
(*06* §4).
Unset `pppoe.lcpEchoInterval` and `pppoe.lcpEchoFailure` are 10 and 5.
`null` omits that line. rp-pppoe clamps the MRU to the parent MTU minus
8. A DHCP or static default that loses carrier stays installed and is
not selected. That outage is not a failed health probe and does not
keep metric 50 (*06* §4).
Defaults: `role = "default"`, `metric = 100 + index` (`1100 + index` when
`role` is `backup`), `ipv6.mode = "disabled"`, `healthCheck.enable =
(role == "backup" || >1 default WANs)`. The player uses these same
WANs (*06* §13). `dhcp.vendorClass`
and `dhcp.vendorClassHex` are exclusive. `dhcp.clientId` and
`dhcp.clientIdHex` are exclusive. `dhcp.hostname` is option 12.
`dhcp.vendorSpecificHex` is option 125 the client sends. Unset sends
none. An offer's option 125 is not applied. `nat` defaults to false
and is read when `role` is `iptv`. Other roles masquerade when the LAN
asks (*06* §7).

### 4.4 `lans.<name>`

See *06* §5. Mandatory: `members`, `address`, `prefixLength`. Defaults:
`dhcp.enable = true`, range = `.100`–`.199`, `zone = <name>` (the
household LAN sets `lan`; `wan` and `mgmt` fail evaluation),
`ipv6.mode` follows that LAN's traffic mode (*06* §9), `nat.enable = true`.
`nat.hairpin` defaults to true and is NAT reflection (*06* §7).
`isolation` defaults to false. Off, two stations on one access point
meet through bridge-port hairpin (D-0076). That flag is not `nat.hairpin`.
`proxy.mode`, `proxy.rules`, `proxy.defaultTarget`, and `proxy.exceptions`
inherit `janus.proxy` when unset (*07* §5, D-0042). `dns` inherits
`janus.dns`. `dns.recursive` defaults to `true`.

### 4.5 `wifi.<name>`, `wifiCountry`, `igmpProxy`

See *06* §10–11. An access point and a `mode = "wifi"` WAN are the two
roles. One peripheral takes one of them. `wifiCountry` is one ISO alpha-2
code for every access point. Unset, `cn` is `CN`, `ru` is `RU`, and `ir`
is `IR` (D-0054). An untagged household LAN, a tagged guest LAN, and a
tagged IoT LAN are §4.2 and §4.4 with the access point in one of those
LANs (UC-03). That shape may run on the same board as the player.

## 5. `janus.firewall`

See *06* §7–8: `zones`, `policies`, `rules`, `services`, `portForwards`,
`hooks`, `rateLimits`. `zones.<name>.input` is traffic to the router.
`zones.<name>.forward` is traffic that arrives on that zone and leaves
on that zone. `lan.input` defaults to `drop`, so LAN-to-router traffic
is the configured services. Port-forward accepts run before extra
`rules` and `hooks.forwardExtra`. Those accepts match the WAN
interfaces of that forward and the same `sourceAllow`. Those extra
rules run before the zone forward default and the policies, so a rule
can override a policy. Assigning one zone field keeps
the default `wan`, `lan`, and `mgmt` zones and the other fields of
that zone. Assigning one `services.<name>` keeps the default `ssh`,
`dns`, and `icmp` services (T-0225). `services.dns.zones` defaults to
the zones of the LANs named by `listen.lans`. A LAN is told to use the
router only when that list includes it and its zone is in that list
(D-0100). `services.icmp.zones` defaults to `["*"]` and opens
echo-request on those zones. `services.<name>.protocol` is
`tcp` or `udp`. Unset keeps that service's historical protocol.
`confine` drops the port on every interface outside `zones`. Defaults
implement FR-FW-002.

## 6. `janus.proxy`

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `enable` | bool | `false` | Traffic interception. The selected engine still answers LAN DNS when this is false and a LAN exists (D-0101). |
| `failMode` | `closed\|open` | `closed` | When the engine is down, `closed` drops proxied LAN traffic and `open` sends it out the WAN (ADR-0016). |
| `engine` | `sing-box\|xray` | `sing-box` | Keep sing-box when LANs need different DNS. The other reasons to switch are *07* §2.1. |
| `mode` | `bypass\|rule-based\|proxy-all` | `rule-based` | Default traffic mode. A LAN inherits it (*07* §5, D-0042). |
| `defaultTarget` | selector, `direct`, or `block` | `{}` | `{}` matches every node. *07* §11 |
| `subscriptions.<name>` | submodule | | *07* §3.2. `enable` defaults to true. Exactly one of `url` and `urlSecret`. `format` defaults to `auto`. `refresh` defaults to `6h`. `userAgent` and `headers` are optional. `via` is `tunnel` (default), `direct`, or `tunnel-then-direct`. `snapshot.hash` pins the build-time fetch. `minimumNodes` defaults to 1. `nameFilter` drops names that do not match. `nameExclude` drops names that match. Null or an empty string for either leaves that check off. `allowMissingAtBuild` defaults to false (*09* §5). |
| `nodes.<name>` | submodule | | Manual nodes; protocol-specific submodules `vless`, `trojan`, `shadowsocks`, `hysteria2`, `tuic`. `labels.<key>` sets a manual value. |
| `labels.<key>` | submodule | | One declaration per key: `type`, labeling `rules`, and for `enum` a `values` list. *07* §11 |
| `rules` | list | `[]` | Inherited by a LAN that does not set `proxy.rules`. A set LAN list replaces this one. Match fields: `domains`, `domainSuffix`, `geosite`, `geoip`, `ipCidr`, `port`, `protocol`, `sourceLan`, `sourceIp`. A rule sets exactly one of `target` (`direct` or `block`), `labels` (one selector), and `failover`. *07* §5 and §11, *21*. Empty until written. The example has the `cn`, `ru`, and `ir` lists. |
| `exceptions` | list | private, iptv | `proxy-all` exceptions. A LAN inherits this list. |
| `egressWan` | str/null | `null` | Pin engine egress to a WAN |
| `blockQuic` | bool | `false`; `true` when `janus.system.region` is `ru` | *21* |
| `geodata.refresh` | duration | `"weekly"` | `Nh`, `Nm`, `weekly`, `daily`, `hourly`, or a five-field cron. Day-of-week may be a list such as `2,4,6` (D-0044). |
| `geodata.sources` | attrs | community defaults | Base URLs, plus `tags.<file>` for one rule-set file (*21* §4.3). |
| `geodata.hashes` | attrs of sha256 | `{}` | Overrides the built-in pins. A referenced tag with no pin is left for the router |
| `engineSettings` | attrs | `{}` | Raw engine config merged last (escape hatch; unsupported) |
| `probe.workers` | int | `16` | How many latency and HTTP label probes are in flight. An integer from 1 to 64. Names are resolved before those tunnels open (D-0079, T-0192). |

`vendor`, `protocol`, and `latency` are present on every node. The
operator does not declare `vendor` or `protocol`. `protocol` is `vless`,
`vmess`, `trojan`, `shadowsocks`, `hysteria2`, `tuic`, or `anytls`
(ADR-0029). `anytls` is not a manual protocol. An xray render omits
`anytls`, `hysteria2`, and `tuic` subscription nodes, and a subscription
node whose transport is `http`, `h2`, `h3`, or `quic` (ADR-0031). sing-box renders `h2` as `http` and omits `h3` (ADR-0032). sing-box renders `websocket` as `ws` and omits `xhttp`, `splithttp`, `kcp`, and `mkcp` (ADR-0033). xray omits a `kcp` or `mkcp` subscription node that sets `transport.seed` or a `transport.headerType` other than `none`, and a manual node that sets one fails evaluation (ADR-0034). sing-box omits a subscription node whose gRPC `transport.mode` is `multi`, and a manual node with that mode fails evaluation. xray writes `multiMode` (ADR-0035). sing-box omits a `quic` subscription node that sets `transport.key`, `transport.path`, or a `transport.headerType` other than `none`, and a manual node that sets one fails evaluation. A plain `quic` node stays (ADR-0036). xray writes an XHTTP `transport.mode` of `auto`, `packet-up`, `stream-up`, or `stream-one`, and `transport.extra` when it is a JSON object. Any other mode, or an extra that is not an object, is omitted, and a manual node that sets one fails evaluation (ADR-0037). The render fails
when that omission would send a selector `direct` that still had members. `latency` accepts only
`timeout` and `interval`. Unset, the interval is `25m`. The timer waits that long after the previous full probe finishes. The sample is the HTTPS probe in *07* §11.4.
`janus.proxy.probe.workers` is how many of those probes are in flight. Unset is 16. The value is an integer from 1 to 64. Names are resolved before the tunnels open (D-0079, T-0192).
An unset `defaultTarget` is `{}`, so every node
is eligible. sing-box renders one `urltest` per distinct selector. xray
renders one `leastPing` balancer. The tag stays inside the renderer.
`groups` and `groupsAuto` are not options. Setting either fails
evaluation. There is no compatibility and no migration. The configuration
does not present a group.

### 6.1 Node submodule (manual) — common fields

`protocol`, `server`, `port`, `tls.{enable, serverName, alpn, utls,
insecure, reality.{publicKey, shortId}}`, `transport.{type, path, host,
serviceName, mode, headerType, seed, key, extra}`, `tags` (list of strings, matchable). Trojan, anytls, Hysteria2, and TUIC enable TLS even when `tls.enable` is false. A missing `serverName` is the server host (*07* §3.2). `mode` is the gRPC mode `gun` or `multi` (ADR-0035), or an XHTTP mode `auto`, `packet-up`, `stream-up`, or `stream-one` (ADR-0037). `key` is the QUIC key sing-box 1.14 cannot send (ADR-0036). `extra` is the XHTTP JSON object (ADR-0037). `headerType` and `seed` are the mKCP fields xray 26 removed (ADR-0034). Protocol-specific:

* `vmess.{uuid, security, alterId}` — `alterId` defaults to 0; new nodes should prefer VLESS
* `vless.{uuid, flow}` — `flow = "xtls-rprx-vision"|null`
* `trojan.{password|passwordFile}`
* `shadowsocks.{method, password|passwordFile, plugin.{name, options}}`
* `hysteria2.{password, up, down, obfs}` (sing-box only)
* `tuic.{uuid, password, congestion}` (sing-box only)

## 7. `janus.dns`

See *07* §7.2. Default set is the `cn` preset: carrier resolvers `never`,
encryption `prefer`, fake-IP `auto`, `ipv6Answers = "strip-for-proxied"`,
`interceptPlaintext = true`, `blockDoT = true`. `ru` and `ir` replace the
domestic fields (*21*). `ir` has no built-in domestic resolver. An empty
list fails evaluation when the proxy is on or a LAN exists.
On sing-box the render stores the fake-IP table in
`/var/lib/janus/engine/cache.db` (D-0102). That file is in the
preserve-state set (*09* §8.1, D-0103). xray 26 keeps FakeDNS in memory
(D-0104).

`bootstrap` is a list of IP addresses for DoH and DoT hostnames (D-0040).
Unset, it follows the region: `cn` is `223.5.5.5` and `223.6.6.6`, `ru` is
`77.88.8.8` and `77.88.8.1`, `ir` is empty. An explicit list replaces that.
The build does not look the hostnames up. A name with an empty list fails
evaluation. `recursive` defaults to `true`. A LAN's `dns` inherits the fields
on that submodule (*07* §7.2, D-0042): `recursive`, `bootstrap`,
`domestic.resolvers`, `domestic.domains`, `remote.resolvers`, `remote.via`,
`fakeIp`, `ipv6Answers`, `hosts`, and `forwarders`. `listen.lans`,
`encryption`, `domestic.ecs`, `remote.ecs`, `cache`, `carrierResolvers`,
`interceptPlaintext`, `blockDoT`, `blockKnownDoH`, and `bogusAnswers` stay
on the router.

`listen.lans` defaults to `all`: those LANs are told, by DHCP option 6 and
by RA, to use the router when their zone is in `services.dns.zones`. A
delegated RA names the IPv6 link-local. `encryption`
defaults to `prefer`. `require` accepts only DoH, DoT, and DoQ for a
resolver that answers a client. The engine queries the first address in
each resolver list. sing-box 1.13 has one server per DNS rule and no
failover group. xray 26 does not stably share one name across two servers.
`domestic.ecs` defaults to `allow` and `remote.ecs` to `strip`. Neither
value attaches a client subnet: sing-box 1.13 would disable the DNS cache,
and xray 26 has no such field. `cache.size` defaults to 4096 and
`cache.minTtl` to 60. sing-box uses them as the cache capacity and as the
TTL it writes on each routed answer. xray 26 has neither knob, so another
value fails evaluation. `carrierResolvers = "fallback-only"` is not
available for the same one-server limit. `domestic-only` uses the first
learned WAN address as the domestic server.

## 8. `janus.monitoring`

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `enable` | bool | `true` | Per-interface counters |
| `interfaces` | list/`"all"` | all WANs + LANs | WAN, LAN, port, VLAN, or Wi-Fi names. Flow export resolves them to kernel interfaces. |
| `scope` | enum | `counters` | `counters` `per-host` `flows` |
| `history.retentionDays` | int | 90 | vnstat retention |
| `flows.export.{collector, port, protocol}` | attrs | off | IPFIX/NetFlow v9 |
| `prometheus.{enable, zones}` | attrs | off | node-exporter + engine metrics. Port 9100 is IPv4 and IPv6, and is confined to `zones` (default `mgmt`). |
| `audit.enable` | bool | `false` | Include the connection audit log (FR-MON-007). One JSON object per line. Runtime start/stop does not change this. |
| `audit.retention` | duration | `"7d"` | Cap on the state partition. |
| `audit.interfaces` | list | proxied LANs | |

## 9. `janus.remoteAccess`

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `tailscale.enable` | bool | `false` | Router joins a tailnet. `tailscale0` joins the `mgmt` zone. When true, exactly one of `authKeySecret` and `authKeyFile` is set. |
| `tailscale.authKeySecret` | str | — | sops secret name. One line in `secrets/tailscale/<host>.yaml`, encrypted to that host. |
| `tailscale.authKeyFile` | path | — | File from `janus secrets put`. |
| `tailscale.loginServer` | str/null | `null` | Headscale URL. Unset uses Tailscale's coordination. |
| `tailscale.advertiseRoutes` | list | `[]` | LAN prefixes offered to the tailnet. Empty: peers reach the router only. |
| `tailscale.exitNode` | bool | `false` | Router may carry a peer's Internet traffic. |
| `wireguard.<name>.{privateKeyFile, address, peer.{publicKey, endpoint, allowedIPs, persistentKeepalive}}` | | | Optional tunnel to a user endpoint. Interface joins `mgmt`. |
| `wireguard.<name>.via` | `direct\|tunnel` | `direct` | |

## 10. `janus.access`

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `ssh.authorizedKeys` | list str | — (≥1 required) | FR-ACC-001 |
| `ssh.port` | int | 22 | |
| `ssh.zones` | list | `["lan" "mgmt"]` | Sets `janus.firewall.services.ssh` unless that service is set directly. |
| `ssh.passwordAuthentication` | bool | `false` | Requires ≥1 key and `ssh.rootPasswordFile`. |
| `ssh.rootPasswordFile` | path/null | `null` | Hash file on the state partition. Applied at boot. Not a plaintext password. |
| `cli.enable` | bool | `true` | `janus` CLI |
| `web.enable` | bool | `false` | Include the maintenance page (*20*). Runtime start and stop do not change this. |
| `web.port` | int | `8443` | TLS only. |
| `web.zones` | list | `["lan" "mgmt"]` | `wan` fails evaluation. |
| `web.passphraseSecret` | str | — | sops secret name. One line in `secrets/web/<host>.yaml`, encrypted to that host (ADR-0023). Not the SSH root password. |
| `web.passphraseFile` | path | — | File from `janus secrets put`. When `web.enable` is true, exactly one of this and `passphraseSecret` is set. |
| `deploy.address` | str | the `nixosConfigurations` attribute name | SSH destination for `janus-build deploy`, `fleet apply`, `fleet pull`, `status`, and `backup`. `janus-build` reads it from the fleet repo when the command runs. `fleet apply` still requires a clean git tree. A new image is not required (Q-0043). |

## 11. Secrets and hot overrides

One credential is one sops file (ADR-0022). The age private key for this
router is `/var/lib/janus/secrets/age.key` on the state partition. It is
not in git. Public keys are `secrets/keys/<host>.pub`.

```text
secrets/keys/potato.pub
secrets/wifi/potato/home.yaml
secrets/wifi/potato/cafeteria.yaml
secrets/pppoe/potato/main.yaml
secrets/tailscale/potato.yaml
secrets/wireguard/potato/uplink.yaml
secrets/subscription/vendor-a.yaml   # proxy subscription URL
secrets/nodes/manual-a.yaml          # manual proxy-node credential
secrets/web/potato.yaml              # maintenance page passphrase
secrets/soloist/potato.yaml          # Soloist API key, only when janus.soloist.enable
secrets/edge-api/potato.yaml         # janus.edge.api token, only when janus.edge.api.enable
```

`wifi`, `pppoe`, `tailscale`, `wireguard`, `web`, `soloist`, and `edge-api` are encrypted to
that host only. A Soloist file is installed only when `janus.soloist.enable`
is true. The module sets `sops.secrets.<apiKeySecret>.sopsFile` from
`janus.soloist.sopsFile` in that case. A false setting does not. The edge API
token is installed only when `janus.edge.api.enable` is true, from
`janus.edge.api.sopsFile`. A proxy subscription file and a manual proxy-node file
are encrypted to every host that references the file. A PPPoE file and a
manual node file hold the YAML document. The other files hold one value.

`janus-build secret set` writes a sops document encrypted to the
recipients of that path. sops-nix decrypts it into `/run/secrets`. A
one-line credential is the `value` key. A PPPoE file and a manual node
file are the YAML document. The module sets the key for an option that
names the secret: `value` for a Wi-Fi passphrase, a page passphrase, a
Tailscale auth key, a subscription URL, a Soloist API key, and the
`janus.edge.api` token, and the whole document for
PPPoE. The Soloist key is set only when `janus.soloist.enable` is true, from `janus.soloist.sopsFile`. The edge API token is set only when `janus.edge.api.enable` is true, from `janus.edge.api.sopsFile`. A page `passphraseFile`, a PPPoE `passwordFile`, or a WireGuard
`privateKeyFile` that is `/run/secrets/<name>` is one line, so the module
sets that secret's `key` to `value`. A node `passwordFile` on that path
is the YAML document, so the module sets `key` to `""`. Each of those is
`mkDefault`. A key the fleet sets stays. The fleet sets
`sops.secrets.<name>.sopsFile` and the janus option. It does not decrypt
the file in its own unit.

```nix
sops.age.keyFile = "/var/lib/janus/secrets/age.key";
sops.secrets.wifi-potato-home.sopsFile = ./secrets/wifi/potato/home.yaml;
janus.network.wifi.home.passphraseSecret = "wifi-potato-home";
sops.secrets.wifi-potato-cafeteria.sopsFile = ./secrets/wifi/potato/cafeteria.yaml;
janus.network.wans.cafe.wifi.networks = [{
  ssid = "Cafeteria";
  passphraseSecret = "wifi-potato-cafeteria";
}];
sops.secrets.pppoe-potato-main.sopsFile = ./secrets/pppoe/potato/main.yaml;
janus.network.wans.main.pppoe.passwordSecret = "pppoe-potato-main";
sops.secrets.subscription-vendor-a.sopsFile = ./secrets/subscription/vendor-a.yaml;
janus.proxy.subscriptions.providerA.urlSecret = "subscription-vendor-a";
sops.secrets.tailscale-potato.sopsFile = ./secrets/tailscale/potato.yaml;
janus.remoteAccess.tailscale.authKeySecret = "tailscale-potato";
sops.secrets.web-potato.sopsFile = ./secrets/web/potato.yaml;
janus.access.web.passphraseSecret = "web-potato";
janus.soloist.apiKeySecret = "soloist-potato";
janus.soloist.sopsFile = ./secrets/soloist/potato.yaml;
janus.soloist.enable = true;
janus.edge.api.enable = true;
janus.edge.api.tokenSecret = "edge-api-potato";
janus.edge.api.sopsFile = ./secrets/edge-api/potato.yaml;
```

`janus-build secret keygen` creates the keypair outside the image build.
The build host keeps the public key. Decryption runs at boot into
`/run/secrets` (tmpfs). The Nix store holds ciphertext only.

Hot overrides are not Nix options. They are keys in
`/var/lib/janus/overrides.json`, written by `janus override set` and read
by the runtime renderers:

| Key | Example |
|-----|---------|
| `proxy.subscriptions.<name>.url` | rotate a vendor URL without rebuilding |
| `network.lans.<name>.dhcp.staticLeases.<host>` | add a lease |
| `network.wifi.<name>.passphrase` | rotate a PSK; stored in the secrets directory, not in the JSON |

Anything else is rejected. `janus override diff` shows drift and redacts
secret values. The board does not emit Nix and has no `janus override
export`. `janus-build fleet pull` writes leases into
`hosts/<host>/overrides.nix`. Secret values are written only with
`--with-secrets` (*16* §5).

## 12. Validation rules (assertions) — non-exhaustive

* Every `uplink`/`members` entry resolves to a port, VLAN or peripheral.
* No two LANs overlap in IPv4 subnet; no LAN overlaps a WAN static subnet.
* Exactly one `role = "default"` WAN with the lowest metric, or explicit
  metrics for all defaults.
* A routing rule sets exactly one of `target`, `labels`, and `failover`. `target` is `direct` or `block`. `labels` is one selector (*07* §11). Setting `janus.proxy.groups` or `janus.proxy.groupsAuto` fails evaluation.
* A subscription sets exactly one of `url` and `urlSecret`.
* Engine capability check for every node protocol and feature.
* `janus.access.ssh.authorizedKeys != []`.
* `janus.storage`: `/` and `/nix` read-only; exactly one rw partition at `/var`.
* IPv6 `delegated` with traffic mode `rule-based` or `proxy-all` → warning
  unless IPv6 interception is enabled. `bypass` does not warn.
* `janus.hardware.board` is set and supports every declared peripheral class.
* `janus.hardware.heartbeat.enable` defaults to false. True fails on a board without this 40-pin header (`nanopi-r4s`, `yanyu-stx-r19f`, `intel-nuc-d54250wyk`, `x86_64-test`). `pin` is `7`, `11`, `12`, `13`, `15`, or `16`. Any other value fails the type. With `enable` true, a pin that board does not wire as a GPIO fails evaluation. Le Potato pin 11 is that case. On the Khadas VIM1, pins 7, 11, and 12 are not GPIOs, so the default pin 7 fails. Pins 13, 15, and 16 are GPIOs (*10* §3.8, D-0075, T-0178).
* A `wwan` peripheral whose USB ID is not on the allowlist fails evaluation.
* `janus.audio.enable` defaults to false. Playback and recording are read only then. `embedded`, `usb`, and `hdmi` need a non-blank node and `kernelProfile` `standard` or `matched`. `compact` rejects them. `hdmi` does not need `janus.video.enable` (Q-0084). `recording.input = bluetooth` fails while HFP and HSP stay off. `matched` includes the selected embedded, USB, or HDMI driver only when `enable` is true.
* `janus.soloist.enable` needs `janus.audio.enable`, a playback device, the API-key secret and its sops file, at least one zone, and a board architecture of `x86_64`, `aarch64`, or `armv7l`. `wan` is legal when `zones` names it, and it is not the default (D-0094). UDP 5353 and the live Connect TCP port follow those zones (T-0231, T-0239). The installed Soloist program loads PipeWire and Pulse at playback time (D-0105, T-0233). Native PipeWire needs `client.conf` (D-0106, T-0240). A false setting skips these checks and does not install the secret. BlueZ starts from `janus.audio` bluetooth, without Soloist (D-0061).
* `janus.edge.api.enable` defaults to false. True needs exactly one of `tokenSecret` and `tokenFile`, a non-empty zone list, and no `wan`. `janus.edge.speech.asr.enable` and `janus.edge.speech.tts.enable` fail while it is false. Recognition fails on the Zero 2 W, the Pi 1, the Pi 2, the Pi 3, Le Potato, the VisionFive 2, the Bestv R3300-L, the Jiesai S65, the Intel NUC D54250WYK, and the Khadas VIM1. Synthesis fails on the Zero 2 W, the Pi 1, the VisionFive 2, and the Intel NUC D54250WYK. The Pi 2, the Pi 3, Le Potato, the Bestv R3300-L, the Jiesai S65, and the Khadas VIM1 may enable synthesis only. The Toybrick TB-RK3399ProD may enable either. The lab unit leaves 4 GiB usable, and the profile does not name that SKU. `tts.voice` is a locked Piper id. `asr.language` is unset or a language id of the locked `base` model (D-0062).
* A Wi-Fi role outside the peripheral profile fails evaluation (D-0063). Without `concurrent`, one peripheral is an access point or a station WAN. With `concurrent`, it may be both (D-0066). A `mode = "wifi"` WAN names a profile that lists `sta`, and each network has one WPA2 passphrase. `0bda:8176` and `0bda:8179` are stations on `rtl8xxxu`. `0bda:818b`, `0bda:f179`, and `0bda:b711` are an access point or a station, 2.4 GHz WPA2 HT20. `channel = "auto"` is 6. The image loads `rtl8xxxu`. `0bda:8176` blacklists `rtl8192cu` (D-0070). `0bda:b711` is RTL8188GU. The configuration names that id. A cold plug is `0bda:1a2b`. Naming `1a2b` fails evaluation. Declaring `b711` ejects it and retries a failed eject without holding networkd (D-0074, T-0055).
* `janus.debug` warns when a switch is on. A `kernelLogLevel` outside 0–7 fails the type. None of them fails evaluation for being on.
* `janus.video.enable` defaults to false. There is no input. Setting `output` or `mode` while `enable` is false fails. `output` is `hdmi`, `vga`, or `dp`, with a number from 0 only when that board has more than one of that type (*10* §3.10). `edp` and `dsi` fail until a display peripheral carries a panel profile. `mode` unset follows EDID. A set `mode` is `WIDTHxHEIGHT@RATE`, replaces that choice, and fails evaluation while `output` is unset. `compact` fails while `enable` is true. `matched` keeps that output's scanout driver only when `enable` is true and `output` is set (D-0085).
* `janus.print` is in the module tree (D-0093, §1k). `enable` defaults to false. False adds no package and does not read `printers`. True needs at least one queue, and each `peripheral` names a `class = "printer"` peripheral. A printer peripheral that no queue names installs nothing. `model` is a *10* §4.15 key. `firmware.file` is required for a `foo2xqx` row that names a fleet file and fails on every other row. The basename is that file. The loader uses the row token. Evaluation does not read the file, because it contains NUL (T-0195). A raw `.img` or a Windows installer fails evaluation. A `.dl` with a different header fails the image build, including when no queue names that peripheral and when print is off. Two peripherals of one model, or of one USB id or one device-id text, each set `match.usbPath` or `match.serial`. A queue that omits both matches that model's device-id text and binds when exactly one such device is present (T-0190). The USB match is the fourth quoted field of the CUPS discovery line (T-0237). A URI serial does not count (T-0191). A location does not count (T-0237). A driverless match is the service name or `usb_MDL`, not a URI serial and not a UUID (T-0191). `lenovo-m7605d` uses `MDL:DCP-7080;`. A unit that reports a different string does not match when both match fields are omitted. A driverless `match.usbPath` is that port's `busnum` and `devnum` on `ipp-usb status` (T-0188). A `foo2xqx` row with a fleet file still waits when the CUPS USB backend exits non-zero, because that exit is the reset. That queue binds only when the device id contains `FWVER`. A `foo2xqx` row without a fleet file uses mode `all` (T-0188, T-0190). `share.zones` null means every LAN zone except `guest`, `iot`, and `wan`. `wan` is legal only when the list includes it. An empty list fails. Avahi publishes the queues on the interfaces of those zones and on loopback (T-0189). The unit starts on the immutable `/etc` (T-0238). `janus.soloist.enable` cannot be true at the same time (T-0186). `cups-browsed` stays off. `usblp` is blacklisted (T-0185). The bench has not printed (*24*).
* `janus.setTop` is evaluated (D-0082, §1i). `player.enable` starts `kodi-gbm` from the locked `oh-my-nix-channel` and plays a generated local file, and when it is on the board must be one *10* §3.10 lists, `janus.video.enable` must be true, and `janus.video.output` must be set. `x86_64-test` may enable it for evaluation. `compact` fails while video is enabled. `multicast.upstream` must name a WAN: the `iptv` WAN when one exists, otherwise `default`. `multicast.enable` without `version` fails. `multicast.vlan` is a `janus.network.vlans` name or unset, and it is not another WAN. A distinct tag is not given the upstream address and not link-local. Source `0.0.0.0` on that tag is set on every packet while the address exists and dropped when it is gone. Source NAT is not used (T-0114). Its `224.0.0.0/4` route is table `3000 + index` only while the address exists, and the WAN table's `224.0.0.0/4` uses the WAN interface (D-0086, T-0113). `eds` fails until the HTTP exchange is written (D-0084). A default route on an `iptv` WAN fails. Multicast and registration do not read `janus.video`. `bestv-r3300-l` and `jiesai-s65` are board ids. The bootloader and the device tree are D-0088. The booted tree drops HS200 and the p212 256 MiB CMA node, and it keeps 1.8 V DDR (T-0134). The profile does not choose a RAM size or a CMA size. The image has not been booted on them.

## 13. `janus.debug`

Bench switches. Each defaults to off. Turning one on is a rebuild.
A production image leaves the set off. `janus.system.journal.persistent`
stays under `janus.system` (ADR-0013, Q-0070). A capped journal on
`/var` is for a router that has left the bench.

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `serialAutologin` | bool | `false` | Log in as root, with no password, on each serial device named by `console=` (`ttyS0`, `ttyS2`, `ttyAMA0`, `ttyAML0`, and the same families). A drop-in inserts `--autologin root` into that instance's NixOS getty line. The template is not replaced. `--keep-baud` stays where NixOS puts it. `tty0` and any other UART keep a login prompt. An image with no serial `console=` warns and does not log in. SSH stays key-only. Anyone who can open that UART gets a root shell. Evaluation warns (D-0067). |
| `initrdShell` | bool | `false` | Root shell on the console when the state check fails. `janus-state-recover` and `janus-state-fsck-full` start `janus-debug-shell.service`, which runs `/bin/sh` only if `/run/janus/state-check-failed` exists. The scripts create that file before the mount probe and before `fsck.f2fs`, and remove it when the device is missing and after `resize.f2fs` returns, so a missing device does not open the shell. A failed resize does. `emergencyAccess` stays off. While this switch is on, a drop-in clears vendor `OnFailure=emergency.target` on `initrd.target` (T-0028). `fsck.f2fs` is on the shell's path. A failed `janus-grow-state` still continues into recover, because recover only wants grow (D-0049, D-0068). |
| `kernelLogLevel` | null or int 0–7 | unset | Kernel console `loglevel`. Unset leaves 4. `7` prints debug. A level above 4 warns (D-0068). |
| `tools` | bool | `false` | Install `tcpdump`, `ethtool`, `iw`, `conntrack`, and `strace`. The base image has none of them (D-0068). |
| `engineLog` | bool | `false` | Write `logLevel` `debug` into the proxy model. sing-box renders `log.level`. xray renders `log.loglevel`. A runtime render reads the same field. Off leaves sing-box at `info` and xray at `warning` (D-0068). |
| `closedFailLog` | bool | `false` | Log packets the closed-fail path drops, at most four lines a second, with the prefix `janus closed-fail `. sing-box keeps the blackhole default in table 2022 and logs `fib daddr . mark type blackhole`. xray logs mark `0x4a02` after the mangle hook, skipping port 53, only while the process is down. Installing the log deletes the table first. The route and the tproxy stay the drop (D-0069, Q-0071). |
