# Janus OS

Janus OS does not ship a router system. You build your own: an image
on one computer, flashed to a small board. The image is NixOS. The
board does not build software and does not evaluate Nix. The computer
that builds the image needs Nix with flakes. It does not have to run
NixOS.

The project is public and licensed under the Apache License, Version 2.0.

## What you can do today

The router image boots in a VM. Image profiles exist for the NanoPi R4S,
the ROCK Pi 4C, the Le Potato, the Raspberry Pi Zero 2 W, the Raspberry Pi 3 / 3+, the
Raspberry Pi 4 and Compute Module 4, the Raspberry Pi 2 v1.1, the
StarFive VisionFive 2, and the Yanyu STX-R19F
(Limine on legacy BIOS). Profiles also exist for the Intel NUC
D54250WYK, the Khadas VIM1, and the Raspberry Pi 1 Model B. The NUC
image installs Limine for legacy BIOS and for UEFI. The VIM1 image
installs the Khadas VIM1 firmware. The Pi 1 image is armv6l. Rev 1
and rev 2 share it. This bench has not booted the NUC or the VIM1.
The Pi 1 first boot reached login. `janus` and `janus-build`
implement the phase 1 commands, plus proxy, DNS, fleet, status, backup,
deploy, and the connection audit. `janus --help` and `janus-build --help`
print that command list. `--usage` prints the same text.
With `janus.access.web.enable` and a
passphrase file, the image serves a maintenance page on port 8443. On the board, `janus deploy` exits 2
and names `janus-build`. A Waveshare 1.3" OLED HAT on a Raspberry Pi
Zero 2 W, a Raspberry Pi 3, or a Raspberry Pi 4 shows status. From the
panel you can refresh the proxy, reboot, or wipe state.
A mcuzone UPS on that
board can power it off while the cell is discharging. The Zero 2 W
onboard Wi-Fi is a 2.4 GHz WPA2 access point: set `match.onboard = true`
and add that access point to a LAN. It does not do 5 GHz or WPA3.
The Raspberry Pi 3 profile is a 2.4 GHz WPA2 access point when
`match.onboard = true`. A Pi 2 v1.2 uses that profile and leaves
`match.onboard` unset, because that board has no radio. The Raspberry
Pi 4, and a Compute Module 4 that has the wireless chip, are a WPA2
access point at 2.4 GHz or 5 GHz, 20 MHz. A Compute Module 4 without
the chip leaves `match.onboard` unset.

A profile on that list is not a lab result. What this bench has tried,
and what it has not, is
[docs/24-lab-reference.md](../../docs/24-lab-reference.md).

A development shell exists for people working on the source: from a
clone of this repository, run `nix develop`. Operating a router does
not need that clone.

## Nix on the build machine

This project is a Nix flake. `nix run` and `nix flake` stay unavailable
until Nix is configured to allow them.

On a machine that is not NixOS, install Nix first:
<https://nixos.org/download/>.

A standard install still leaves the Nix command and flakes off. Add
this line to `/etc/nix/nix.conf`. A single-user install uses
`~/.config/nix/nix.conf` instead:

```
experimental-features = nix-command flakes
```

After editing `/etc/nix/nix.conf`, restart the daemon with
`sudo systemctl restart nix-daemon`. On NixOS, set the same switch in
the system configuration and rebuild:

```nix
nix.settings.experimental-features = [ "nix-command" "flakes" ];
```

When `nix flake --help` prints usage, this step is already done.

## Create the fleet repository

`janus-build` is not installed on its own. The first command names the
Janus flake and creates the private directory:

```
nix run github:oemaix/janus-os#janus-build -- init ./fleet
```

A local clone is the same command with a directory in place of the
GitHub flake:

```
nix run ./janus-os#janus-build -- init ./fleet
```

`init` takes the new directory, `./fleet`. It does not take a flake
address. That address is the `nix run` target, and the new repository
pins the same Janus: a branch in `inputs.janus.url` (`main`, or a
release train such as `1.3`) and a commit in `flake.lock`.
`janus-build update` follows that branch. Another train is
`janus-build update --train 1.3`. Continue inside the fleet repository:

```
cd fleet
nix develop
```

`janus-build` is then on `PATH`.

## Build and flash

In that shell:

1. `janus-build host add <host>` names one board.
2. The host file sets the board, the WAN, and at least one LAN. Ports
   come from the board profile. Commit that host.
3. `janus-build secret keygen <host>` creates this router's age key.
   It writes the public key to `secrets/keys/<host>.pub` and prints the
   private key once. Store that private key in a password manager, such
   as KeePass. The build machine does not keep a copy, and the key does
   not go into git. Do this after the host exists and before the build.
4. `janus-build secret set <path>` encrypts each credential this host
   needs: a PPPoE password, a Wi-Fi passphrase, a subscription URL, a
   manual node, a Tailscale auth key, or the maintenance-page passphrase. The public key from
   the previous step must already exist.
5. `janus-build build <host>` links the output directory at `result/<host>` and prints the store path. The image file in that directory is `janus-<hostName>.img`. `janus.system.hostName` defaults to the host name. The image
   contains that ciphertext. It does not contain the private key.
6. Flash that image. The state partition starts empty.
7. SSH in as root with the key from the host configuration. There is no
   password login.
8. Install the private key from the password manager, once, with
   `janus-build deploy --age-key <host>` on the build machine.
   (`janus secrets install-age-key` on the router does the same thing.)
   On a terminal, after the router answers SSH, the command prints:
   paste the age private key, then press Enter and Ctrl-D. If that line
   does not appear, the address is wrong. Leave the key unpasted.
   A pipe stays quiet. Input with no `AGE-SECRET-KEY-1` line is refused.
   SSH uses `janus.access.deploy.address` from this repo. `mkRouter`
   sets it to the host's attribute name. Set the LAN address, such as
   `192.168.10.1`, when that name does not resolve. After Tailscale is
   up, set a MagicDNS name, the Tailscale IPv4, or an IPv6 literal.
   `deploy`, `status`, `backup`, and `fleet pull` read that edit
   immediately. `fleet apply` needs a clean git tree. None of these
   build or install an image.
   PPPoE, Wi-Fi, a subscription URL that is a secret, Tailscale, and the
   maintenance-page passphrase stay unavailable until this step.
9. `janus proxy refresh` fills a subscription that came from `urlSecret`.
    Until the key is installed and that refresh runs, the snapshot is empty.

A host with no encrypted credential can skip the key, `secret set`, and
the install. LAN and SSH do not need the age key.

Option names are in
[docs/08-configuration-reference.md](../../docs/08-configuration-reference.md).
`janus-build check <host>` evaluates the configuration without building
the image. `janus.system.kernelProfile` defaults to `standard`, the
NixOS kernel, so aarch64 and x86_64 can use the binary cache. `compact`
is that kernel on every board with sound, desktop and 3D graphics,
cameras, industrial sensors, InfiniBand, and storage-network adapters
left out. Network cards, Wi-Fi, USB, cellular modems, SD, NVMe, and
virtio stay, and the serial console stays. Use `compact` when a kernel
patch forces a rebuild. `matched` starts from that cut and then keeps
a driver only for this board and the peripherals the configuration
names. An undeclared network device, Wi-Fi radio, cellular modem, or
Bluetooth dongle is left out, and so are NVMe and virtio on a board
that does not use them. Other SoC vendors are left out. A Rockchip
board still includes that vendor's other chips. Display drivers stay
out except the test VM, which keeps the virtio display, and except a
connector `janus.video` names while that switch is on. A Waveshare
or SSD1306 panel is SPI or I²C, not a DRM panel. The test VM keeps virtio. `compact` leaves
sound out. `matched` includes a board or USB audio driver only when
`janus.audio.enable` is true. `janus.video.enable` defaults to false.
Setting `output` or `mode` while it is false fails the check. `output`
is `hdmi` on one HDMI port, `hdmi0` or `hdmi1` on the Pi 4, `vga`
on the Yanyu, and `hdmi` or `dp` on the Intel NUC D54250WYK. The
Khadas VIM1 accepts `hdmi`. `compact` fails while the switch is on. With the switch
on and `output` set, `matched` keeps that connector's driver and the
picture comes up without Kodi and without sound. Sound is
`janus.audio.enable`. The Yanyu VGA port has no audio jack. `mode` unset follows the
display's EDID. A set mode is `WIDTHxHEIGHT@RATE` and needs `output`.

Spotify Soloist stays out of the image unless `janus.soloist.enable` is
set. The API key is one line in `secrets/soloist/<host>.yaml`, encrypted
to that router. A Connect client finds the player on
`janus.soloist.zones`, which defaults to `lan`. UDP 5353 and the
Connect TCP port Soloist is listening on are accepted on those zones
and dropped on every other interface. A player whose
only Ethernet port is the WAN sets `zones = [ "wan" ]`. Leaving the
switch off adds no unit or secret. Turning
it on installs the build pinned in `flake.lock` for x86_64, aarch64, or
armv7, and starts playback. The device is `janus.audio`, and that
switch defaults to off. Playback and recording are read only when it
is on. The board's own audio is
`janus.audio.playback.output = "embedded"`. A USB audio interface is
`"usb"`. An HDMI sink is `"hdmi"`. It does not need the picture switch.
The HDMI link still comes up, and the screen may light. These three need
`janus.audio.playback.node`, the PipeWire node.
A blank node fails the check. Bluetooth is
`"bluetooth"`. That starts Bluetooth and PipeWire without Soloist,
plays to a speaker, and does not need `playback.node`. Discover lists nearby
speakers. Pair, connect, disconnect, and remove one with
`janus bluetooth`, by address or by a unique name, or on the maintenance
page when that page is in the image. Enter a code only when the speaker
asks for one. The last connected speaker
connects again after a reboot.
`nix flake update` moves that pin. Any other architecture fails the check.

Speech recognition and speech synthesis are two switches on
`janus.edge.speech`, on the listener `janus.edge.api`. Both stay off
until they are set, so a 1.0 image does not start them (D-0062).
The token is one line in `secrets/edge-api/<host>.yaml`.
Recognition is
whisper.cpp with the multilingual base weights. Synthesis is Piper.
A board that cannot run the program that is switched on fails the
check. The Zero 2 W, the Pi 1, the Pi 2, the Pi 3, Le Potato, the
VisionFive 2, the Bestv R3300-L, the Jiesai S65, the Intel NUC
D54250WYK, and the Khadas VIM1 cannot run recognition. The Zero 2 W,
the Pi 1, the VisionFive 2, and the Intel NUC D54250WYK cannot run
synthesis.
The Pi 2, the Pi 3, Le Potato, the Bestv R3300-L, the Jiesai S65,
and the Khadas VIM1 can run synthesis alone.

`janus.system.region` is `cn` (the default), `ru`, or `ir`. It chooses the
domestic resolver. For `ru`, `janus.proxy.blockQuic` defaults to true
and rejects QUIC that did not match a direct rule. Set it to false to
keep QUIC. Routing rules stay empty until the configuration writes
them. The example has the `cn` list, with `ru` and `ir` commented
beside it. `ir` has no built-in domestic resolver: set
`janus.dns.domestic.resolvers` to an encrypted resolver for inland
names when the proxy is on or a LAN exists. Changing the region is a
rebuild, not a hot override.

Each LAN inherits `janus.proxy.mode`, the rule list, and `janus.dns`. It
overrides any of them. A set rule list replaces the inherited one. Nodes
and labels stay shared. `bypass` is not sent into the tunnel: every
recursive name uses the domestic encrypted resolvers. `rule-based` follows
that LAN's rules. `proxy-all` tunnels everything except its exceptions. A
name that LAN will proxy gets a fake-IP, including a name that matches no
rule and follows a default target that is a selector. On sing-box that
address stays with the name across an engine restart. xray 26 keeps
FakeDNS in memory, so a restart drops that mapping. A direct name uses the
domestic resolver. `ipv6Answers` defaults to `strip-for-proxied`: a proxied
name does not get a globally routable IPv6 address. An address in the
fake-IP IPv6 range is not a leak. `dns.recursive = false` answers only
hosts and leases, for a LAN with no path to the WAN. DoH and DoT hostnames
are resolved from `janus.dns.bootstrap`, a list of addresses. When unset,
the region supplies it: China `223.5.5.5` and `223.6.6.6`, Russia
`77.88.8.8` and `77.88.8.1`, Iran empty. The image does not look these
names up at build time. `janus dns check` asks one domestic name and one
foreign name per LAN, on the router. It does not pretend to be a LAN
device. sing-box does this per LAN. xray routes each LAN by source and
uses one shared DNS policy. Every LAN is told to use the router unless
`listen.lans` names a smaller set, and only when that LAN's zone is in
`services.dns.zones`. The engine answers LAN DNS even while
`janus.proxy.enable` is false. `encryption` defaults to `prefer`.
The engine queries the first address in each resolver list. sing-box has
one server per DNS rule and no failover group. xray does not stably match
one name on two servers. Neither engine attaches a client subnet: sing-box
would disable its DNS cache, and xray has no such field. The cache holds
4096 answers, and sing-box sets each answer's TTL to 60 seconds. xray has
no cache size or minimum TTL. A blocked name is a DNS reject on sing-box.
xray has no reject code, so the lookup fails on the router. The client
does not receive `127.0.0.1` as the address of that name.

## Which engine

`janus.proxy.engine` defaults to `sing-box`. Leave it there unless you
have a reason below.

Stay on sing-box when:

- Your LANs do not share one DNS policy. A guest LAN on `bypass` and a
  home LAN on `rule-based` is that case. xray has one DNS module, and
  evaluation fails.
- You use Hysteria2, TUIC, a node with `tls.insecure`, or a Shadowsocks
  plugin.
- The DNS cache must differ from 4096 entries and a 60-second TTL.
- A fake-IP must stay with its name across an engine restart.

Use xray when:

- Your nodes are written for xray, and every LAN can share one DNS
  policy.

sing-box picks a node with urltest. xray picks with leastPing. The
operator does not choose a node by hand. A second resolver address is
not a failover on either engine. `carrierResolvers = "fallback-only"`
does not add one.

## Day to day

`janus status` on the board reports the running system. Subscription
refresh, node labels, and DNS checks are `janus proxy` and `janus dns`.

These changes do not need a new image:

- the URL of a subscription that is already in the image
- a static lease on a LAN that is already in the image, including a new
  hostname
- the passphrase of a Wi-Fi network that is already in the image

`janus override show` lists them. `janus-build fleet pull` writes leases
back into the private repository. `janus-build fleet apply` pushes the
committed subscription URL, Wi-Fi passphrase, and leases. Anything else
in that commit is left for a deploy.

A shared subscription stays in `common/`. On one router,
`janus.proxy.subscriptions.<name>.enable = false` keeps the secret and
drops the nodes. A refresh schedule may end with a day list:
`0 4 * * 2,4,6` is 04:00 on Tuesday, Thursday, and Saturday. `0` and `7`
are Sunday.

## Install a new system

Reflash `janus-<host>.img` when the partition layout changes.
`janus-build deploy --preserve-state <host>` copies the state set to the
build machine first, including the fake-IP table. It does not flash.
After the new image boots, `janus restore` puts that archive back and
starts the restored secrets, DHCP leases, Wi-Fi access points, engine
render, and SSH host keys.

`janus-build deploy <host>` copies a new system closure and updates the
boot entry, then reboots. When the board is up, run
`janus-build deploy --confirm <host>`. Without that confirmation, the
next boot restores the previous boot entry.

A/B slots are off unless the image was built with
`janus.storage.slots.enable = true`. Flash that image once. Later
deploys write the other root and store slot, then change the boot entry.
The state partition is shared, so overrides and the age key stay. Confirm
the same way. If the new Nix image does not fit the Nix partition from
the flash, deploy names that partition and asks for a new flash. Each
Nix partition is the closure plus 15%, one 4 KiB block per file, and
128 MiB, and at least 2.5 GiB. `JANUS_NIX.size` may name a smaller size.
Without A/B slots, 4 GiB of storage is enough while each Nix partition
stays at 2.5 GiB; that image is about 3.3 GiB. 8 GiB or more is
recommended. With A/B slots the image is about 5.9 GiB, so 8 GiB is the
minimum and 16 GiB or more is recommended. A larger closure needs a
larger card. A disk flashed without the option
has no second slot; deploy says so.

## State partition

The flashed state partition is 512 MiB. The first boot grows it until it
reaches 4 GiB or the end of the card, whichever comes first.
`janus.storage.state.maximumSize` sets a larger or smaller cap. The cap
does not shrink a partition that is already bigger.

Each boot runs `fsck.f2fs -a` on that partition and does not read the
whole volume. A check that is only slow does not erase it. If the
filesystem still cannot be mounted, the default is to format it and
continue. The journal records that format.

A maintenance reboot is off. Set `janus.system.reboot.schedule` to
`monthly`, `yearly`, or a five-field cron whose last field is `*`.
`monthly` is 04:00 on day 1. `yearly` is 04:00 on 1 January.
`janus.system.reboot.fsck = true` runs a full check of the state
partition on that reboot. That unit stops after 30 minutes, including
the wait for the state partition. Reaching that limit fails the boot
and does not format the partition. The request is removed before the
check starts, so a check that does not finish is not repeated.

## Bench

`janus.debug` stays off unless the image turns a switch on. Each switch
is a rebuild. Turn the set off before an image leaves the bench.

`janus.debug.serialAutologin` logs in as root, with no password, on each
serial port named by `console=`. Another console keeps a login prompt.
SSH stays key-only.

`janus.debug.initrdShell` opens a root shell on the console only when
the state check fails. A state device that never appears does not open
it. A failed grow still reaches the check. `fsck.f2fs` is on that
shell's path. The boot does not wait for Enter.

`janus.debug.kernelLogLevel` is an integer from 0 to 7. `7` prints
kernel debug. Leaving it unset keeps loglevel 4.

`janus.debug.tools` installs `tcpdump`, `ethtool`, `iw`, `conntrack`,
and `strace`.

`janus.debug.engineLog` writes the proxy engine log at debug.

`janus.debug.closedFailLog` names packets the closed path drops. With
sing-box that path is the blackhole default in table 2022. With xray
it is mark `0x4a02` while the process is down. The packets are still
dropped.

A journal that survives reboot stays `janus.system.journal.persistent`.
It is not one of these switches.

## Connection audit

The audit is off unless the image sets `janus.monitoring.audit.enable =
true`. After that image boots, recording is on. `janus audit stop` pauses
it without a rebuild. `janus audit start` turns it back on. If the image
was built without the switch, `janus audit start` exits 2.

`janus audit status` prints whether recording is on, the path, the size,
and the oldest record. `janus audit export` prints the log. Each line is
one JSON object: protocol, source, destination, ports, byte count, start,
end, and a domain when the router already knows it. The file is
`/var/lib/janus/audit/connections.jsonl` on the state partition. The
default retention is 7 days. Copy the log off the board to read it.
Payloads are not stored, and the board does not analyse the log.

An empty interface list audits the proxied LANs. `audit.interfaces` names
LANs to audit instead.

## Maintenance page

The page is off unless the image sets `janus.access.web.enable = true`
and `janus.access.web.passphraseSecret`. That secret is one line in
`secrets/web/<host>.yaml`, encrypted to this router only.
`passphraseFile` remains for a file placed on the board with
`janus secrets put`. After that image boots, the page listens on port
8443, TLS only, on the `lan` and `mgmt`
zones. `janus web stop` pauses it without a rebuild. `janus web start`
turns it back on. If the image was built without the switch, `janus web
start` exits 2. An empty passphrase file makes `janus web start` exit 1.
When the passphrase is a sops secret, that command installs secrets first. If that install fails, the command says so and exits 1. An empty file still exits 1.

Open `https://<lan-address>:8443/`. The certificate is self-signed.
Compare the fingerprint on the page with `janus web fingerprint` before
typing the passphrase. The passphrase is not the root password, and SSH
stays key-only.

The page shows status, tunnel actions, WAN and leases, the hot-override
allowlist, traffic and DNS, and reboot. It does not edit the rest of the
configuration. It does not factory-reset, and it does not show a secret
that is already stored.

## Status panel

A Waveshare 1.3" OLED HAT on a Raspberry Pi Zero 2 W, a Raspberry Pi 3,
or a Raspberry Pi 4 shows status. Name the peripheral in the host file:

```
janus.hardware.peripherals.panel = {
  class = "hmi";
  hmi.profile = "waveshare-1.3-oled-hat";
};
```

The joystick changes page and row. The centre press opens the focused
page. On the tunnel page it does not choose a node. KEY1 runs
`janus proxy refresh`. Holding KEY3 for three seconds
runs `janus reboot`. `hmi.keys.KEY1`, `hmi.keys.KEY2`, and `hmi.keys.KEY3`
may be `refresh`, `reboot-hold`, `factory-reset`, or `unbound`.
`factory-reset` runs `janus reset --state --yes`, which wipes the state
partition and reboots. The panel does not change the configuration, hot
overrides, or secrets. After a minute with no input the screen sleeps;
the next press wakes the same page.

## Header heartbeat

The LED is off unless the host file sets
`janus.hardware.heartbeat.enable = true`. The kernel then blinks it.
The default pin is 7 on the 40-pin header. Pin 1 on that header is
3.3 V. The other pins are 11, 12, 13, 15, and 16, and only when that
board wires the pin as a GPIO. Le Potato pin 11 is rejected when
the switch is on. The NanoPi R4S, the Yanyu, the Intel NUC D54250WYK,
and the test VM have no such header, and turning the switch on there
is rejected. The Raspberry Pi 1 Model B header is 26-pin, and turning
the switch on there is rejected. On the Khadas VIM1, pins 7, 11, and 12 are not GPIOs, so
the default pin 7 is rejected. Pins 13, 15, and 16 are accepted.

```
janus.hardware.heartbeat.enable = true;
janus.hardware.heartbeat.pin = 7;
```

The boards are the ROCK Pi 4C, the Raspberry Pi 2, 3, and 4, the
Raspberry Pi Zero 2 W, Le Potato, the Khadas VIM1, and the
VisionFive 2.

## Battery

A mcuzone Pi Zero UPS at I²C `0x40` shows the cell in `janus status`.
While the cell is discharging, the router powers off if the voltage stays
at or below 3.50 V for 60 seconds, or at or below 3.30 V for 10 seconds.
At boot, a discharging cell already below 3.55 V powers off before the
network starts. Charging, a current within 5 mA of zero, a missing
sensor, and `power.shutdown.enable = false` leave the router running.
The Waveshare address `0x43` stays unarmed and shows no readings.

## Le Potato

The Libre Computer AML-S905X-CC (`le-potato`) profile boots from the SD
card or the eMMC user area. The mask ROM reads the firmware at sector 1
from `u-boot.gxl.sd.bin`. The bytes `@AML` sit at offset 16 of that
sector. The first 444 bytes of the file replace the start of sector 0.
The console is `ttyAML0` at 115200. There is one Ethernet jack, `eth0`.
The profile does not choose a WAN.

Sector 1 stays the firmware, so the image has no primary GPT. Another
computer reads a DOS partition table on a card of any size, including
one larger than the image, before the first boot. The board mounts by
the backup GPT. The kernel command line includes `gpt`. The first boot
moves that backup to the last sector of the card and leaves sector 1
unchanged. Growing the state partition edits that backup and the DOS
state entry only.

## ROCK Pi 4C

The ROCK Pi 4C (`rockpi-4c`) profile is the v1.2 board. The image is
GPT. Mainline U-Boot is written at sector 64. The console is `ttyS2`
at 1500000. There is one Ethernet jack, `eth0`. The profile does not
choose a WAN. A second port is a USB peripheral. The M.2 slot is NVMe.

The boot ROM tries the SPI NOR before the eMMC and the SD card. This
image does not program the SPI. A bootloader left in that flash is
what the board starts, and the U-Boot at sector 64 never runs. Clear
the SPI, or hold the maskrom button while power is applied. U-Boot
then starts from the eMMC when a module is fitted, and from the SD
card when the eMMC is absent.

The serial console shows a menu for two seconds. With no key pressed
it tries the eMMC and, when that medium has no Janus image, the SD
card. The other line boots the SD card. An image on the eMMC is used
even when a bootable SD card is inserted, unless that line is selected.

The onboard radio is a WPA2 access point when `match.onboard = true`.
It is the AP6256: 2.4 GHz or 5 GHz, 20 MHz. Add that access point to a
LAN, the same way as the Zero 2 W radio. The regulatory country follows
the region (`cn`, `ru`, or `ir`) unless `janus.network.wifiCountry` is
set. Bluetooth on the board stays unused until
`janus.audio.enable` is true and `janus.audio.playback.output` is `bluetooth`. A USB Bluetooth dongle still uses `btusb`. The ROCK 4C+ is a
different board and does not use this profile.

## Intel NUC D54250WYK

The Intel NUC Kit D54250WYK (`intel-nuc-d54250wyk`) profile is a GPT
image. Limine is installed for legacy BIOS and for UEFI, because
Visual BIOS can present either. Leave Secure Boot off: the UEFI file
is unsigned. A later closure install replaces that file from the new
system. A rolled-back install puts the previous file back. The console
is the local display. There is one Ethernet
jack, `eth0`. The profile does not choose a WAN. The kernel takes the
RAM size from the firmware, the same way a normal NixOS image does.
The picture names are `hdmi` for Mini HDMI and `dp` for Mini
DisplayPort. This bench has not booted the image.

## Khadas VIM1

The Khadas VIM1 (`khadas-vim1`) profile boots from the SD card or the
eMMC user area. Original VIM1 is PCB V1.2. VIM1 V14 is a different
PCB. Both use this one image. The mask ROM reads the firmware at
sector 1 from `u-boot.gxl.sd.bin`. The bytes `@AML` sit at offset 16
of that sector. The first 444 bytes of the file replace the start of
sector 0. The console is `ttyAML0` at 115200. There is one Ethernet
jack, `eth0`. The profile does not choose a WAN. The published memory
is 2 GB. The published eMMC is 8 GB or 16 GB. The profile does not
write those sizes into the image.

Sector 1 stays the firmware, so the image has no primary GPT. Another
computer reads a DOS partition table on a card of any size, including
one larger than the image, before the first boot. The board mounts by
the backup GPT. The kernel command line includes `gpt`. The first boot
moves that backup to the last sector of the card and leaves sector 1
unchanged.

The onboard Wi-Fi is AP6212 or AP6255. Mainline Linux has the driver.
This image does not declare that radio, because one board name covers
both chips and the firmware package has no Basic board file. The device
tree the board boots drops the mainline 256 MiB CMA pool and disables
the onboard Bluetooth node. The eMMC high-speed mode stays the one that
tree names. A USB Wi-Fi stick is a peripheral. The heartbeat LED accepts header pins 13,
15, and 16. Pins 7, 11, and 12 are not GPIOs. The picture name is
`hdmi`. This bench has not booted the image.

## Raspberry Pi 1 Model B

The Raspberry Pi 1 Model B (`rpi1`) profile is after 1.0. Rev 1 and
rev 2 share one image. Model A, A+, B+, Zero, and Compute Module 1
are other boards. The system is armv6l. Every build uses
`-march=armv6kz` and VFPv2, including an emulated build and a native
build. An armv7l image does not boot this board.
The boot partition is the FAT filesystem the GPU firmware reads. The
image writes a hybrid MBR. `config.txt` does not pin one device tree.
The loader picks `bcm2835-rpi-b.dtb` or `bcm2835-rpi-b-rev2.dtb`.
Both trees say 256 MiB. The loader rewrites that node. The profile
does not set a RAM size. The console is `ttyAMA0` at 115200. There is
one Ethernet jack, `eth0`. The profile does not choose a WAN. The
header is 26-pin, so the heartbeat switch is rejected. There is no
onboard radio. Speech and the player fail the check. The first boot
reached login. The state partition stayed at the flashed size, and
installing the age key failed. A later image is the one to flash again.

## Tier 3 boards

The Raspberry Pi 2 v1.1 (BCM2836) and the StarFive VisionFive 2 are Tier
3 profiles. A Raspberry Pi 2 v1.2 is a BCM2837 and uses the Raspberry Pi
3 profile. These two images are cross-compiled. There is no binary
cache, so the first build takes a long time. `janus.build.strategy` is
`cross` for them. The fleet flake passes `buildSystem` to `mkRouter`.
A pure evaluation has no current system, so the fallback is
`x86_64-linux`. `janus-build` on another machine evaluates with that
machine's system, and stops when the image is still set to build
somewhere else. Set `emulated` only when the build machine can run that
architecture.

The Pi 2 image is 32-bit. Its boot partition is the FAT filesystem the
board firmware reads. The Raspberry Pi 1 Model B, Pi 2, Pi 3, Zero 2 W, and Pi 4
images write a hybrid MBR so that firmware finds the same FAT partition.

The VisionFive 2 disk image is the same file for the SD card, eMMC, and
NVMe. It boots when the QSPI flash already holds U-Boot 2026.04. Leave
both boot pins low. Janus does not write the QSPI, and older firmware is
not a boot path for this image. Update the flash with the procedure in
the U-Boot board document for that release:
<https://docs.u-boot.org/en/v2026.04/board/starfive/jh7110_common.html>.
The FAT partition holds the two files that procedure writes,
`u-boot-spl.bin.normal.out` and `u-boot.itb`.

This U-Boot reads `extlinux.conf`. It tries the eMMC first, then the SD
card, then NVMe. An image on the eMMC is used even when a bootable SD
card is inserted. U-Boot picks the device tree for that board revision.
Neither profile chooses which jack is the WAN.

## Flows and metrics

Flow export is off until `janus.monitoring.flows.export.collector` is a
hostname or an IPv4 address. The protocol is `ipfix` (the default, port
4739) or `netflow9`. Janus sends flows for every WAN and every LAN
bridge. `janus.monitoring.interfaces` names a smaller set of WAN, LAN,
port, VLAN, or Wi-Fi names from the configuration. Janus resolves those
names to kernel interfaces such as `eth0`, `ppp-<wan>`, and `br-<lan>`.
The collector is usually on `mgmt` or a LAN. The export keeps a ring of
8192 flows in memory. It is not a packet capture.

`janus.monitoring.prometheus.enable = true` listens on port 9100 for
IPv4 and IPv6. The default zone list is `mgmt`. Traffic to that port is
accepted on those zones and dropped on every other interface, including
a LAN whose input policy is accept. `prometheus.zones` changes the
zones. The endpoint is node exporter plus
engine metrics: whether the engine is up, the selected node, the last
delay of that node, the last successful subscription refresh, the last
Geo refresh, and whether that refresh failed.

`janus.monitoring.scope = "flows"` does not by itself name a collector.
Set `flows.export.collector` as well.

## What the board does not do

The board does not run `nixos-rebuild` and does not evaluate Nix. Structural
changes are a new image or a deploy from the build machine. Command lists
are [docs/14-cli.md](../../docs/14-cli.md) on the router and
[docs/16-build-host-cli.md](../../docs/16-build-host-cli.md) on the build
machine. Hardware and the phased plan are in [docs/](../../docs/README.md).

An NXP Ara240 accelerator and a Hailo-10H accelerator are later work.
They are not in this image. Spotify playback is `janus.soloist`. The
plan is [docs/13-roadmap.md](../../docs/13-roadmap.md).

## Languages

1. English, this file.
2. [Russian](../ru/README.md).
3. [Persian](../fa/README.md).
