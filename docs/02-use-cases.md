# 02 — Use Cases

| Field | Value |
|-------|-------|
| Status | Draft |
| Version | 0.1.0 |
| Last updated | 2026-12-21 |

## 1. Personas

| Persona | Description | Nix skill | Network skill |
|---------|-------------|-----------|---------------|
| **Mei** — home user in mainland China | Wants stable circumvention for the whole household, IPTV from the carrier must keep working, minimal maintenance. Builds on a laptop that has a working tunnel. | Low: copies and edits the example | Medium: knows PPPoE, VLAN for IPTV |
| **Kirill** — home user in Russia | Same shape as Mei. Domestic services (banks, government, local names) stay direct. The example's China lists would send those the wrong way. | Low | Medium |
| **Niloofar** — home user in Iran | Same shape as Kirill. Inland names stay direct. She sets a domestic encrypted resolver herself. Anti-filter DNS is not that resolver. | Low | Medium |
| **Jonas** — NixOS enthusiast | Runs a home lab, wants the router in the same flake as everything else, expects escape hatches to raw NixOS. | High | Medium |
| **Priya** — small-office operator | Router sits behind a carrier NAT she cannot configure; needs remote access, traffic visibility per VLAN. | Low | High |
| **Builder** — the project developer | Maintains board profiles, modules, tests, release images. | High | High |

## 2. Use cases

Each use case lists its primary actor, precondition, main flow and the
requirements it drives (see *03 — Requirements*).

### UC-01 First build and flash

* **Actor:** Mei, Jonas
* **Precondition:** Build host with Nix (flakes enabled) and unrestricted
  network; target Board and SD card/eMMC.
* **Flow:**
  1. `nix run github:oemaix/janus-os#janus-build -- init ./fleet`, then
     `nix develop` in that directory (*16* §0). This does not clone Janus OS
     and does not add a router.
  2. `janus-build host add <host>`. Edit `hosts/<host>/configuration.nix`:
     board, WAN mode, LAN subnet, SSH public key. Commit.
     `janus-build secret keygen <host>` and `janus-build secret set` for
     each credential.
  3. `janus-build build <host>`; obtain the printed image.
  4. Flash to media; insert; power on.
  5. SSH into the router at the configured LAN address with the private key.
* **Drives:** FR-CFG-*, FR-BLD-*, FR-ACC-001

### UC-02 PPPoE data + DHCP IPTV on one uplink

* **Actor:** Mei
* **Release:** after 1.0 (WAN VLAN, `iptv` role, IGMP)
* **Precondition:** Carrier delivers Internet via PPPoE on untagged/VLAN X
  and IPTV via DHCP with vendor-class option on VLAN Y.
* **Flow:** Two WAN definitions on the same physical port with different
  VLAN tags; IPTV WAN is marked `role = "iptv"` and bound to a LAN or a set of
  LAN ports; IGMP proxy enabled between them; default route stays on PPPoE.
  The VLAN model is general; IPTV is one use of it, not a separate feature.
  The player joins on that same `iptv` role (UC-27). This use case stays
  the router, including IGMP proxy toward a LAN.
* **Drives:** FR-NET-005, FR-NET-020

### UC-03 Multiple LANs with different trust levels

* **Actor:** Priya
* **Flow:** Define `lan`, `guest`, `iot` LANs on VLANs of one trunk port;
  each gets its own subnet, DHCP range, static leases and firewall zone.
  Zones do not forward to each other. The zone named `lan` accepts to WAN
  by default. Guest reaches WAN only when a policy accepts `guest → wan`,
  which the example comments in so guests use the Internet and still cannot
  see `lan`. IoT has no such policy, so it has no WAN path. `lan` inherits
  `rule-based` and the household DNS policy. `guest` sets
  `proxy.mode = "bypass"`: every recursive name from the domestic encrypted
  resolvers, not the carrier and not the tunnel. `iot` sets `bypass` and
  `dns.recursive = false`. An `ai` LAN sets `proxy-all` and reuses the
  same rules. Nodes and subscriptions stay on the router. A LAN's rules replace
  the inherited list when set.
* **Drives:** FR-NET-010..016, FR-FW-*, FR-DNS-014

### UC-04 Publish an internal service

* **Actor:** Priya
* **Flow:** Add a port-forward from WAN TCP 443 to an internal host; Janus
  emits NAT rule and matching firewall accept.
* **Drives:** FR-NET-017, FR-FW-004

### UC-05 Subscription-based circumvention with automatic refresh

* **Actor:** Mei
* **Flow:** Configure two subscriptions with names and refresh intervals.
  At build time, the build host fetches the node lists and embeds a snapshot
  in the image. At runtime, a timer refreshes the lists through the current
  tunnel and restarts the Engine. A failed refresh keeps the last good
  list, and the router stays up on it (NFR-009). Nodes from subscriptions
  are read-only in the configuration.
* **Drives:** FR-PRX-001..008, NFR-009

### UC-06 Label nodes and constrain them from a rule

* **Actor:** Mei, Jonas
* **Flow:** `labels.region` is a region label. Name patterns fill `jp`,
  `us`, `hk`, `sg`, and the other codes in *07* §10. Commented usage
  rules constrain a label or walk a failover list: Telegram, Gemini,
  Claude, Netflix. Uncommenting one rule enables that use. There is no
  group.
* **Drives:** FR-PRX-010..015, FR-PRX-029

### UC-07 Rule-based routing with domestic bypass

* **Actor:** Mei
* **Flow:** Set traffic mode `rule-based` and write the rules. The
  example's `cn` list sends `geosite:cn`, `geosite:geolocation-cn`, and
  `geoip:cn` → `direct`, and `geosite:category-ads-all` → `block`.
  `geosite:netflix` is a commented usage template that constrains a
  label. The default target is `{}`, every node, unless the user set a
  selector. `janus.system.region` does not write this list.
* **Drives:** FR-PRX-020..025

### UC-08 DNS that does not trust the carrier

* **Actor:** Mei
* **Flow:** On the owner's `rule-based` LAN, domestic domains resolve via
  a domestic public encrypted resolver (CDN-friendly). A name that LAN will
  proxy, including one that follows a selector default target, is a fake-IP or
  resolves through the tunnel. A guest `bypass` LAN resolves every recursive
  name on the domestic encrypted resolvers and does not use the tunnel. A
  `proxy-all` LAN fake-IPs the names it will proxy. The carrier's
  DHCP/PPPoE resolvers are ignored (or used only as an explicit fallback).
  A proxied name does not receive a globally routable AAAA.
* **Drives:** FR-DNS-*

### UC-09 Change WAN and LAN port assignment

* **Actor:** Jonas
* **Flow:** Edit the interface mapping in `configuration.nix`, rebuild the
  image (or system closure) on the build host, deploy. No on-device build.
* **Drives:** FR-CFG-005, FR-BLD-004, FR-OPS-001

### UC-10 Survive power loss

* **Actor:** all
* **Flow:** Power is cut at an arbitrary moment. On next boot, read-only file
  systems mount unchanged; the state partition is fsck'd and mounted;
  services start with the last successfully written data.
* **Drives:** FR-STO-*, NFR-008

### UC-11 Remote access from behind carrier NAT

* **Actor:** Priya
* **Flow:** Join the tailnet (Tailscale, or a Headscale named by
  `loginServer`). The router dials out at boot, and SSH is reachable
  through that tunnel. A WireGuard peer to an endpoint the operator
  controls MAY be added. It is not the backend.
* **Drives:** FR-RA-*

### UC-12 Watch traffic per interface

* **Actor:** Priya
* **Flow:** Enable monitoring on `wan0`, `lan`, `guest`; view per-interface
  counters and top talkers via SSH tools; optionally export IPFIX to a
  collector.
* **Drives:** FR-MON-*

### UC-13 Add a 4G dongle as a backup uplink

* **Actor:** Jonas
* **Flow:** Declare a `wwan` Peripheral by USB ID; declare a WAN with
  `mode = "wwan"` and `role = "backup"`; Janus performs mode switch, brings
  up the link, and fails over when the primary WAN's health check fails.
* **Drives:** FR-HW-003, FR-NET-007

### UC-14 Bring up a new Board

* **Actor:** Builder
* **Flow:** Add a board profile module (kernel, firmware, boot partition
  layout, default interface names), add it to the support matrix, add a
  build-and-boot test.
* **Drives:** FR-HW-001, FR-BLD-005

### UC-15 IPv6 without leaks

* **Actor:** Mei
* **Flow:** Choose a LAN IPv6 mode: `disabled`, `ula-only`, or `delegated`.
  In `delegated`, the LAN receives the WAN prefix, and Janus intercepts
  IPv6 flows and AAAA answers with the same rules as IPv4. Stable-privacy
  addressing is enforced on the router. In `disabled`, LAN hosts stay on
  link-local only.
* **Drives:** FR-NET-030..034, FR-SEC-010

### UC-16 Vendor rotates the subscription URL

* **Actor:** Mei
* **Flow:** The vendor replaces the URL. On the router, `janus override set
  proxy.subscriptions.providerA.url <new>`. The refresh runs with the new
  URL. `janus status` shows drift. Later, on the laptop,
  `janus-build fleet pull --with-secrets` asks the router to decrypt that
  URL, writes the ciphertext file, and warns that the session carried
  plaintext. The next image has no drift. A pull without that flag names
  the changed credential and leaves the file unchanged.
* **Drives:** FR-OPS-007, FR-OPS-008, FR-SEC-002

### UC-17 Add a printer lease without rebuilding

* **Actor:** Mei
* **Flow:** `janus override set network.lans.home.dhcp.staticLeases.printer
  '{"mac":"…","ip":"192.168.10.6"}'`. The DHCP renderer reloads. The lease
  is in the override file and in the next backup.
* **Drives:** FR-OPS-007, FR-OPS-008

### UC-18 Check that DNS is not poisoned

* **Actor:** Mei
* **Flow:** `janus dns check` runs on the router. For each LAN it probes
  one domestic name from the region and one foreign name. It reports where
  each query went and whether the answer is usable. It does not pretend to
  be a phone on that LAN. Mei switches `fakeIp.enable` only if an
  application breaks, not as a debugging guess.
* **Drives:** FR-DNS-010, FR-DNS-011, D-0041

### UC-19 Several routers, one subscription

* **Actor:** Jonas
* **Flow:** One private git repo defines `potato` and `zero`. Both import
  `common/proxy.nix`, which holds the shared subscription. Each host file
  sets only the board, ports, and LAN. `git init` on the laptop is enough
  to build; pushing the repo to a remote is how the laptop can be replaced.
  When the vendor rotates the URL, Jonas runs `janus-build secret set` on
  `secrets/subscription/<vendor>.yaml`, commits, and runs
  `janus-build fleet apply`. The laptop sends ciphertext. Both reachable
  routers decrypt it and refresh. He does not paste the URL into each
  router. An override made on one router comes back with
  `janus-build fleet pull` for leases, or with `--with-secrets` when the
  URL itself should be written into that shared file.
* **Drives:** FR-CFG-010, FR-CFG-011, FR-OPS-012, ADR-0021

### UC-22 One fleet, a subset of the subscriptions

* **Actor:** Jonas
* **Flow:** `common/default.nix` declares subscriptions A, B, and C, each
  with a `urlSecret`. Every host imports that file, so each ciphertext
  stays encrypted to every router. `hosts/one` sets
  `subscriptions.C.enable = false`. `hosts/two` sets
  `subscriptions.B.enable = false`. Router one refreshes A and B. Router
  two refreshes A and C. A router that sets neither uses all three.
  Disabling a subscription leaves its nodes out. A selector with no
  members on the full list warns and uses `direct`. A refresh
  of `0 4 * * 2,4,6` runs at 04:00 on Tuesday, Thursday, and Saturday.
* **Drives:** D-0044, FR-CFG-011

### UC-20 Log a LAN device for a few days

* **Actor:** Mei
* **Precondition:** `janus.monitoring.audit.enable = true` in the image.
* **Flow:** A device on the LAN may be reporting to a network the owner
  wants to see. `janus audit start` records connection metadata. After a
  few days, `janus audit stop` ends it without a rebuild. Mei copies the
  log off the router and reads it elsewhere. Payloads are not recorded.
* **Drives:** FR-MON-007

### UC-21 Select Russia or Iran

* **Actor:** Kirill, Niloofar
* **Flow:** Set `janus.system.region` to `ru` or `ir` and replace the rule list
  with the matching template in the example. For `ir`, set
  `janus.dns.domestic.resolvers` to an encrypted resolver that answers
  inland names. Rebuild on the build host and deploy.
* **Drives:** FR-PRX-026, FR-PRX-027, FR-PRX-028, FR-DNS-012

### UC-23 Play Spotify on a Bluetooth speaker

* **Actor:** Mei
* **Release:** after 1.0 (D-0056)
* **Precondition:** A Spotify account with Premium, a Soloist API key
  created for that account, and a Bluetooth speaker. The router declares
  a `bluetooth` peripheral, or the board is a Zero 2 W, a Pi 3, a Pi 4,
  or a ROCK Pi 4C. `janus.audio.enable` is true and `playback.output`
  is `bluetooth`. `compact` and `matched` may be used: A2DP does not
  need kernel sound (D-0061).
* **Flow:**
  1. Mei stores the API key with `janus-build secret set`. The key is one
     sops file for that router. It is not written into the OS repository
     and not shared.
  2. The image runs Spotify Soloist. The phone selects the router
     as a Spotify Connect device. Soloist plays on the router. Bluetooth
     sends that audio to the paired speaker. This is not a routing rule.
  3. Mei discovers the speaker, then pairs, connects, disconnects, or
     removes it with `janus bluetooth`, or from the maintenance page on
     `lan` or `mgmt`. A name is accepted when only one device has it.
     A code is entered only when the speaker asks for one.
     The last connected speaker connects again after a reboot, and again
     when it comes back, unless she disconnected it during this boot.
     Soloist's own control socket stays off.
* **Drives:** FR-SVC-001, FR-HW-009, FR-ACC-007, FR-SEC-012

### UC-24 Another device uses an edge LLM

* **Actor:** Jonas
* **Release:** after 1.0 (D-0056)
* **Precondition:** An NXP Ara240 is attached over PCIe or USB, or a
  Hailo-10H is attached over PCIe (M.2). Another device on the LAN needs
  a local language model of 0.5B to 3B parameters (D-0060). A vision
  model is not this case. The image uses `standard` until D-0057 is
  decided, because `compact` drops compute accelerators. No USB or PCI
  ID is on the allowlist yet.
* **Flow:** The later image runs AraRT or HailoRT GenAI on the router.
  The other device sends language work to `janus.edge.api` (D-0062). The
  router still routes. The listener is reachable on `lan` and `mgmt`.
  It is not on `wan`, and `guest` and `iot` are not accepted unless
  the configuration names them. The runtime's own local socket is not
  published to the LAN. Speech stays on the CPU.
* **Drives:** FR-HW-010, FR-HW-011, FR-SVC-002, FR-SVC-003, D-0060

### UC-25 Another device uses speech on the router

* **Actor:** Mei
* **Release:** after 1.0 (D-0056, D-0062)
* **Precondition:** `janus.edge.api.enable` is true and the token is a sops
  file for this router. Recognition, synthesis, or both are on. The
  board can run the program that is on. A microphone or a speaker is
  optional: a call may bring its own audio and take audio back.
* **Flow:**
  1. Mei stores the token with `janus-build secret set`. It is one line
     in `secrets/edge-api/<host>.yaml`. It is not the maintenance page
     passphrase.
  2. Another device on `lan` or `mgmt` calls `POST /speech/recognize`
     or `POST /speech/synthesize` with `Authorization: Bearer`.
     Recognition returns text. Synthesis returns WAV, or plays
     `janus.audio.playback` when the call asks for that and the device
     is set.
  3. A board that cannot run the enabled program fails evaluation, so
     the image is not built. Recognition fails on the Zero 2 W, the
     Pi 1, the Pi 2, the Pi 3, Le Potato, the VisionFive 2, the Bestv
     R3300-L, the Jiesai S65, the Intel NUC D54250WYK, and the Khadas
     VIM1. Synthesis fails on the Zero 2 W, the Pi 1, the VisionFive 2,
     and the Intel NUC D54250WYK. The Pi 2, the Pi 3, Le Potato, the Bestv R3300-L,
     the Jiesai S65, and the Khadas VIM1 may enable synthesis only.
     The Toybrick TB-RK3399ProD may enable either. The lab unit leaves
     4 GiB usable, and the profile does not name that SKU.
* **Drives:** FR-SVC-004, FR-SEC-013, FR-HW-009, D-0062

### UC-26 Carry a Le Potato between a café and a hotel

* **Actor:** Jonas
* **Precondition:** Le Potato, Ethernet in the hotel, no cable in the café. RTL8192EU (`0bda:818b`) in USB port `1-1.2` is the access point. RTL8188CUS (`0bda:8176`) in `1-1.3` is the station. The café is WPA2-PSK and routes when the handshake finishes.
* **Flow:** The LAN access point stays up in both places, so the laptop keeps the Janus SSID. `wans.cable` is Ethernet `dhcp` with `role = "default"`. `wans.cafe` is `mode = "wifi"` with `role = "backup"`, the café SSID in the configuration, and the passphrase in `secrets/wifi/<host>/cafeteria.yaml`. In the café the cable has no lease and the station becomes the default route. In the hotel the cable has a lease and keeps it (D-0036). The access point keeps its own channel. Unset, that is 6. It does not move when the café changes channel. An open network, a password typed in at the desk, or a captive portal waits until after 1.0.
* **Drives:** FR-NET-018, FR-NET-007, D-0063

### UC-27 Play on the board beside the television

* **Actor:** Mei
* **Release:** after 1.0 (D-0082)
* **Precondition:** The board is one listed in *10* §3.10. The image is
  `lib.mkRouter`. `janus.setTop.player.enable` is true. The proxy may
  be on or off. The board may be the household router, or a second
  Janus on the household LAN.
* **Flow:**
  1. On a Jiesai S65, or on a Pi 4, Mei serves the household on the
     untagged Ethernet and puts the uplink on a tagged VLAN. LAN, DHCP,
     NAT, and the proxy stay the router options. Kodi plays on the
     board's connector at the same time.
  2. Where the board only sits on a LAN that another router serves, Mei
     writes `janus.network.wans.home` as untagged DHCP with `role =
     "default"`. The box takes a lease and Kodi plays. Registration
     stays `none`. On the Shanghai Unicom line measured 2026-12-05
     this public path played with that lease alone.
  3. Where the carrier also offers a private subscriber network, Mei
     adds `janus.network.vlans.iptv` and `janus.network.wans.carrier`
     with `role = "iptv"`: the VLAN id the box transmits, DHCP on that
     tag, and any option 60, option 12, option 61, or client-sent
     option 125 she copied from her own line. That WAN installs no
     default route. She sets the multicast VLAN and the IGMP version
     on `janus.setTop.multicast`. The box does not read option 125 on
     the internet offer, and it does not create `carrier` because that
     offer arrived. On that measured line the box transmits VLAN 85,
     the ONT rewrites 85 to WAN 44, and the multicast tag is 40.
     Those numbers are that line. They are not defaults. IGMP proxy
     toward other hosts stays UC-02 and may be on beside this join.
  4. Subscriber authentication is `registration.protocol = "eds"`: the
     URL, the service account, and the service password from the
     carrier screen (D-0083). The HTTP exchange is not written yet, so
     that setting waits. The channel list is not a configuration
     field. It comes back in that same exchange. `none` still plays
     one address she already knows. The box does not start the
     carrier management agent, the heartbeat, or the viewing log.
     Live multicast does not wait. A household access point with an
     untagged LAN, a guest VLAN, and an IoT VLAN is UC-03 and may run
     on this same board.
* **Drives:** FR-STB-001..007, D-0082, D-0083, D-0084

### UC-28 Share a USB printer with the household

* **Actor:** Mei
* **Release:** after 1.0 (D-0093)
* **Precondition:** The printer is a model in *10* §4.15. It is plugged
  into USB. `janus.print.enable` is true. A queue names that peripheral.
* **Flow:**
  1. Mei declares `janus.hardware.peripherals.study` with
     `class = "printer"` and `model = "brother-hl-l2320d"`. She sets
     `janus.print.printers.study.peripheral = "study"`. Phones on the
     household LAN see the queue. `guest` and `iot` do not.
  2. For an HP LaserJet P1007 she runs `./getweb P1007` on the build
     host. That writes `sihpP1005.img`. `arm2hpdl` writes
     `sihpP1005.dl`. She puts that `.dl` in the fleet and commits it.
     The peripheral sets `firmware.file` to that path. The image loads
     those bytes each time the printer powers on. The queue is
     published when the device id contains `FWVER`.      The Janus
     repository does not contain the file. The other `foo2xqx` files
     and the rows that take no file are *10* §4.15.
  3. A second printer of the same model, or one that shares that model's
     device-id text, gets its own peripheral. Each sets `match.usbPath`
     or `match.serial`. A printer of a different model may omit both
     when its device-id text is different. That match reads the USB
     device-id field, the fourth quoted field of the CUPS discovery
     line (T-0237), or for a driverless queue the service name or
     `usb_MDL`. A URI serial and a UUID do not count (T-0191).
     A location does not count (T-0237).
     `lenovo-m7605d` shares `MDL:DCP-7080;` with `brother-dcp-7080`,
     so those two each set a match. A unit that reports a different
     string does not bind when both are omitted. A driverless model
     with `match.usbPath` is the printer at that kernel port.
  4. On a board with one Ethernet jack that only sits on an existing
     LAN, that jack is a LAN. The default share list already includes
     it. Where that jack is the WAN, she sets `share.zones = [ "wan" ]`.
     The image does not open the WAN until she writes that.
* **Drives:** FR-HW-015, FR-SVC-005, D-0093
