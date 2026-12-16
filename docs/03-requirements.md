# 03 — Software Requirements Specification

| Field | Value |
|-------|-------|
| Status | Draft |
| Version | 0.1.0 |
| Last updated | 2026-12-16 |

Key words MUST / SHOULD / MAY follow RFC 2119. Priority: **P1** required for
1.0, **P2** planned, **P3** desirable.

## 1. Configuration (CFG)

| ID | Requirement | Prio |
|----|-------------|------|
| FR-CFG-001 | The system shape MUST be described by a NixOS configuration consumed by a Nix flake. Runtime files outside the Nix store are authoritative only for *data* (FR-OPS-003) and *hot overrides* (FR-OPS-007). | P1 |
| FR-CFG-002 | All Janus-specific options MUST live under the `janus.*` namespace and MUST use router vocabulary (WAN, LAN, VLAN, zone, proxy node, label, rule). | P1 |
| FR-CFG-003 | A user MUST be able to produce a working configuration by editing only values in the shipped example, without knowing the Nix language beyond literals, lists and attribute sets. | P1 |
| FR-CFG-004 | Every `janus.*` option MUST have a description, a type and, where sensible, a default and an example; the reference document MUST be generated from module definitions. | P1 |
| FR-CFG-005 | Physical ports MUST be referenced by stable, user-given names mapped to board-specific interface names; swapping WAN/LAN ports MUST be a configuration change only. | P1 |
| FR-CFG-006 | The configuration MAY be split across multiple files/modules; the flake MUST import them so that a single `nix build` produces the image. | P1 |
| FR-CFG-007 | Users MAY set arbitrary NixOS options alongside `janus.*` options; Janus MUST NOT silently override them and SHOULD emit an assertion on known conflicts. | P2 |
| FR-CFG-008 | The complete flake source tree used to build an image (`flake.nix`, `flake.lock`, `configuration.nix` and all imported modules, whether single-file or modular) MUST be embedded read-only in the image at `/etc/janus/source`, so the exact image can be rebuilt from the device alone. Sources outside the flake tree MUST produce an evaluation warning. Embedding MAY be disabled by the user. | P1 |
| FR-CFG-009 | Configuration MUST be validated at evaluation time with assertions producing actionable messages (e.g. overlapping subnets, unknown port name, node referenced by a rule but not defined). | P1 |
| FR-CFG-010 | The user's config project MUST be a local git repository, because flakes ignore uncommitted files. A remote git host is recommended and MUST NOT be required to build an image. | P1 |
| FR-CFG-011 | One private repo MUST be able to describe several routers (`nixosConfigurations.<host>`) and MUST be able to import shared modules (for example one proxy subscription used by two routers). The entry file MUST be named `configuration.nix`. | P1 |

## 2. Build and deployment (BLD)

| ID | Requirement | Prio |
|----|-------------|------|
| FR-BLD-001 | The flake MUST expose a flashable image per host (`images.<host>`), a system closure (`nixosConfigurations.<host>`) and a template (`templates.default`). | P1 |
| FR-BLD-002 | Building for aarch64 boards from an x86_64 build host MUST be supported (native builder, `binfmt` emulation or cross-compilation). | P1 |
| FR-BLD-003 | Build-time fetches that depend on unrestricted network access (subscriptions snapshot, Geo data, upstream sources) MUST happen on the build host only. | P1 |
| FR-BLD-004 | Any rebuild targeting the running Board that would require compiling or downloading on the Board MUST fail with a clear error. | P1 |
| FR-BLD-005 | Every supported Board MUST have an automated build test; Tier-1 boards MUST additionally have a boot/route test. | P2 |
| FR-BLD-006 | Images MUST be reproducible: two builds of the same flake revision with identical inputs MUST yield identical system closures. Subscription snapshots are excluded from this guarantee and MUST be pinned by hash when reproducibility is desired. | P2 |
| FR-BLD-007 | The image MUST NOT contain compilers, linkers, package managers' network fetchers or development headers. | P1 |

## 3. Storage (STO)

| ID | Requirement | Prio |
|----|-------------|------|
| FR-STO-001 | `/` and `/nix` MUST be mounted read-only. | P1 |
| FR-STO-002 | Each mounted file system MUST reside on its own partition; overlay-over-shared-partition designs MUST NOT be used. | P1 |
| FR-STO-003 | Default file system type MUST be f2fs for all partitions except those the Board firmware requires otherwise (e.g. FAT boot partition). | P1 |
| FR-STO-004 | Exactly one persistent read-write partition (the state partition) MUST exist, mounted at `/var`. `/run`, `/tmp` MUST be tmpfs. | P1 |
| FR-STO-005 | Users MAY override partition sizes, file system types and the mount table via `janus.storage.*`, within constraints enforced by assertions. | P2 |
| FR-STO-006 | The state partition MUST be checked and repaired automatically at boot. | P1 |
| FR-STO-007 | Persistent writes MUST be bounded (journal size caps, log rotation, flow-data retention) so the state partition cannot fill. | P1 |

## 4. Networking (NET)

| ID | Requirement | Prio |
|----|-------------|------|
| FR-NET-001 | WAN addressing modes MUST include `static`, `dhcp`, `pppoe`. | P1 |
| FR-NET-002 | WAN mode `wwan` (4G/5G peripheral) MUST be supported. | P2 |
| FR-NET-003 | Multiple concurrent WANs MUST be supported, each with a role: `default`, `backup`, `custom`, or `iptv`. Role `iptv` installs no default route. It is in the tree and stays off unless the operator writes it. A 1.0 image does not set it (D-0017). | P1 |
| FR-NET-004 | DHCP client WANs MUST allow custom options (vendor class, client ID, requested options) for carrier IPTV. | P1 |
| FR-NET-005 | WANs MUST be bindable to VLAN sub-interfaces of a physical port. This is the same VLAN mechanism as FR-NET-014, not an IPTV-only mode. The options are in the tree. A 1.0 image does not set a WAN VLAN (D-0017). | P2 |
| FR-NET-006 | PPPoE MUST support username/password, MTU/MRU, LCP echo tuning and IPv6CP. | P1 |
| FR-NET-007 | WAN health checks and failover between `default` and `backup` MUST be supported. | P2 |
| FR-NET-010 | Multiple LANs MUST be supported; each LAN is a bridge of ports and/or VLAN sub-interfaces with its own IPv4 subnet. | P1 |
| FR-NET-011 | Each LAN MUST offer a DHCPv4 server with range, lease time, DNS/gateway options and static leases (MAC → IP, optional hostname). | P1 |
| FR-NET-012 | Static leases MUST also register in local DNS as `<hostname>.<lan-domain>`. | P2 |
| FR-NET-013 | Bridging of Wi-Fi peripherals into a LAN (AP mode) MUST be supported where the peripheral supports AP mode. | P2 |
| FR-NET-014 | 802.1Q VLANs MUST be supported on LAN ports in 1.0, tagged and untagged. | P1 |
| FR-NET-015 | Source NAT (masquerade) from LANs to WANs MUST be enabled by default and be disableable per LAN/WAN pair. | P1 |
| FR-NET-016 | Hairpin NAT (NAT reflection) SHOULD be supported for port forwards. | P2 |
| FR-NET-017 | Port forwards (DNAT) MUST be declarable with protocol, external port/range, internal host/port, optional source restriction. | P1 |
| FR-NET-018 | A Wi-Fi peripheral whose profile lists `sta` MUST be usable as a WAN with `mode = "wifi"`: WPA2-PSK, DHCP after association, the SSID in the configuration, the passphrase in sops (FR-SEC-002). A requested `ap`, `sta`, or `concurrent` capability outside that profile MUST fail evaluation. Without `concurrent`, one peripheral MUST have one role. With `concurrent`, that peripheral MAY be the access point and the station together. Two peripherals that share a USB id MUST each set a distinct `match.usbPath` or a distinct `match.mac`. Open authentication, WPA-Enterprise, a network added on the router without a rebuild, and captive-portal completion are specified and deferred until after 1.0. | P2 |
| FR-NET-020 | IGMP proxying between a WAN and selected LANs MUST be supported. It stays off unless the operator writes it. A 1.0 image does not set it (D-0017). MLD proxying is not this proxy (Q-0086). | P2 |
| FR-NET-030 | IPv6 MUST be configurable per WAN: `disabled`, `dhcpv6-pd`, `slaac`, `static`, `passthrough` (PPPoE IPv6CP + PD). | P1 |
| FR-NET-031 | IPv6 on LAN MUST be configurable: `disabled`, `ula-only`, `delegated` (prefix from PD), with RA and DHCPv6 options. | P1 |
| FR-NET-032 | Stable-privacy (RFC 7217) and temporary addresses (RFC 8981) MUST be the default; EUI-64 MUST NOT be used by default. | P1 |
| FR-NET-033 | In `rule-based` and `proxy-all` modes, IPv6 flows MUST be subject to the same routing rules as IPv4 (no IPv6 bypass leak). | P1 |
| FR-NET-034 | Inbound IPv6 MUST be default-deny, with the same zone rule model as IPv4. | P1 |

## 5. Firewall (FW)

| ID | Requirement | Prio |
|----|-------------|------|
| FR-FW-001 | The firewall MUST be zone-based; every interface belongs to exactly one zone. | P1 |
| FR-FW-002 | Default policies MUST be: `lan → wan` accept, `wan → *` drop, `lan → router` accept limited to configured services, inter-LAN drop unless allowed. | P1 |
| FR-FW-003 | Rules MUST be expressible as zone-to-zone with protocol, ports, source/destination sets, action `accept`/`drop`/`reject`. | P1 |
| FR-FW-004 | Port forwards MUST automatically create the necessary accept rules. | P1 |
| FR-FW-005 | Users MAY inject raw nftables snippets at defined hook points. | P2 |
| FR-FW-006 | Connection tracking helpers and SYN-flood/rate limits SHOULD be configurable. | P3 |

## 6. Proxy / circumvention (PRX)

| ID | Requirement | Prio |
|----|-------------|------|
| FR-PRX-001 | Supported outbound protocols MUST include: VLESS (with XTLS-RPRX-Vision and REALITY), VMess, Trojan, Shadowsocks (AEAD; with `simple-obfs` and `v2ray-plugin` where the engine supports them). | P1 |
| FR-PRX-002 | The engine MUST be selectable: `sing-box` (default) or `xray`. A setting or a manual node the chosen engine cannot express MUST fail evaluation with a message. A subscription node whose protocol that engine cannot speak is omitted from that render and from the labels written with it (ADR-0029). A subscription node whose transport is `http`, `h2`, `h3`, or `quic` is omitted from an xray render the same way, and a manual node with one of those transports fails evaluation on xray (ADR-0031). sing-box renders `h2` as `http`. A subscription node whose transport is `h3` is omitted from a sing-box render, and a manual `h3` node fails evaluation (ADR-0032). sing-box renders `websocket` as `ws`. A subscription node whose transport is `xhttp`, `splithttp`, `kcp`, or `mkcp` is omitted from a sing-box render, and a manual node with one of those transports fails evaluation (ADR-0033). A subscription node whose `kcp` or `mkcp` transport sets a seed or a header other than `none` is omitted from an xray render, and a manual node that sets one fails evaluation (ADR-0034). A subscription node whose gRPC mode is `multi` is omitted from a sing-box render, and a manual node with that mode fails evaluation. xray writes `multiMode` (ADR-0035). A subscription node whose `quic` transport sets a key or a header other than `none` is omitted from a sing-box render, and a manual node that sets one fails evaluation. A plain `quic` node stays on sing-box (ADR-0036). xray writes an XHTTP `mode` of `auto`, `packet-up`, `stream-up`, or `stream-one`, and an `extra` JSON object. Any other mode, or an `extra` that is not a JSON object, is omitted from an xray render, and a manual node that sets one fails evaluation. sing-box still omits every `xhttp` node (ADR-0037). When the omitted nodes were the only members of a selector that model uses, the render MUST fail and the previous engine file MUST stay. A selector that is already empty on the full node list still warns and uses `direct`. An `ss://` link is Shadowsocks. | P1 |
| FR-PRX-003 | Subscriptions MUST be declared with name, URL, refresh schedule (interval in minutes/hours or cron expression) and optional user-agent/headers. | P1 |
| FR-PRX-004 | Supported subscription formats MUST include base64 share-link lists (`ss://`, `vless://`, `vmess://`, `trojan://`), Clash/Clash.Meta YAML and sing-box JSON. | P1 |
| FR-PRX-005 | The build MUST fetch each subscription on the build host and embed the snapshot in the image so the router is functional at first boot. | P1 |
| FR-PRX-006 | At runtime, a scheduled job MUST refresh subscriptions (through the active tunnel when necessary), validate, atomically replace the cache and reload the engine. Failed refreshes MUST keep the previous data. | P1 |
| FR-PRX-007 | Nodes originating from subscriptions MUST NOT be editable by the user; overrides are expressed as labels and routing rules. | P1 |
| FR-PRX-008 | Manually defined nodes MUST be supported with the full protocol option set. | P1 |
| FR-PRX-010 | `janus.proxy.groups` and `janus.proxy.groupsAuto` MUST NOT be options. Setting either MUST fail evaluation. The module MUST NOT migrate a group into a selector. Membership MUST be a label (*07* §11, FR-PRX-029). A LAN rule and a LAN `defaultTarget` MUST pass the same target check as the router. | P1 |
| FR-PRX-011 | Label values MUST be assigned by the ordered labeling rules in *07* §11. A string rule MAY use kind `regex`, `glob`, or `peg`. The operator MUST NOT scope membership with a named group. | P1 |
| FR-PRX-012 | A manual node MUST accept the labels written in its configuration. The operator MUST NOT assemble membership as a node list or a nested group. | P1 |
| FR-PRX-013 | The renderer MUST emit one sing-box `urltest` or one xray `leastPing` balancer per distinct selector (*07* §11.9). The operator MUST NOT set a selection strategy. `manual`, `load-balance`, and `fallback` are not options. | P1 |
| FR-PRX-014 | The example configuration MUST ship a `region` label whose name patterns cover `jp`, `us`, `hk`, `sg`, `gb`, `de`, `fr`, and `in`, and the commented usage rules named in *07* §10. `uk` MUST fail evaluation. The example MUST NOT ship a group. | P1 |
| FR-PRX-015 | A selector that is already empty on the full node list MUST warn and use `direct`. A selector that had members and is emptied only because the engine omitted nodes MUST fail the render and MUST keep the previous engine file. It MUST NOT crash the router (*07* §2.1, ADR-0029). | P1 |
| FR-PRX-020 | A traffic mode MUST be `bypass`, `rule-based`, or `proxy-all`. `janus.proxy.mode` is the default a LAN inherits. | P1 |
| FR-PRX-021 | Routing rules MUST be an ordered list of predicate → target, where predicates include domain (exact/suffix/keyword/regex), GeoSite category, IP CIDR, GeoIP country, destination port, source LAN, source IP, and transport protocol. A target MUST be `direct`, `block`, one label selector, or an ordered failover list of those. A target MUST NOT name a group. | P1 |
| FR-PRX-022 | Transparent interception MUST cover TCP and UDP from every LAN whose mode is `rule-based` or `proxy-all`, for IPv4 and IPv6. A `bypass` LAN MUST NOT be intercepted. | P1 |
| FR-PRX-023 | Each LAN MUST be able to set `proxy.mode`, `proxy.rules`, `proxy.defaultTarget`, and `proxy.exceptions`. Unset inherits the router value. A set rule list MUST replace the inherited list and MUST NOT be appended. Nodes, subscriptions, and `failMode` stay on the router. One engine applies every LAN. | P1 |
| FR-PRX-024 | Geo data MUST be embedded at build and refreshable at runtime as data. | P1 |
| FR-PRX-025 | Rule sets in the engine's native compiled format SHOULD be used for performance. | P2 |
| FR-PRX-026 | `janus.system.region` MUST be `cn` (default), `ru`, or `ir`. It selects the preset in *21*. Any other value MUST fail evaluation. The region MUST NOT be a hot override. | P1 |
| FR-PRX-027 | When `janus.proxy.rules` is unset, the rule list MUST be empty. The example MUST ship the three lists in *21* §4, with `cn` active and `ru` and `ir` commented. The module MUST NOT insert a list because `janus.system.region` is set. `blockQuic` MUST default to true for `ru` and false for `cn` and `ir`, unless set. | P1 |
| FR-PRX-028 | A Geo rule-set tag MUST be fetchable from a per-tag URL (`janus.proxy.geodata.sources.tags`) so one tag can leave the SagerNet base. The `ir` preset's domain set MUST be the Chocolate4U `geosite-ir` file named in *21* §4.3. | P1 |
| FR-PRX-029 | Labels are the operator model (*07* §11, ADR-0027, ADR-0028). Each key MUST declare one value type (`string`, `number`, `bool`, `enum`, `empty`, or `region`). `vendor`, `protocol`, and `latency` MUST be present on every node, as `string`, `enum`, and `number`. `region` is a type a user key MAY use. A `region` value MUST be officially assigned or user-assigned (`qm`–`qz`, `xa`–`xz`, `zz`), and `uk` MUST fail evaluation. An `empty` value MUST be the key written again, and any other value MUST fail evaluation. A GeoIP miss MUST leave that key absent. A `string` constraint MAY be a *07* §11.7 matcher. A rule target MUST be `direct`, `block`, one label selector, or an ordered failover list of those. A selector MUST be Nix attributes: key tests AND, `any` for OR, `not` for negation. The renderer MUST emit one engine group per distinct selector that a rule uses. The operator MUST NOT meet a group. `janus.proxy.groups` and `janus.proxy.groupsAuto` MUST be removed. A configuration that sets either MUST fail evaluation. The module MUST NOT migrate a group into a selector. The configuration, the maintenance page, the panel, and the CLI MUST NOT present a group. | P2 |

## 7. DNS (DNS)

| ID | Requirement | Prio |
|----|-------------|------|
| FR-DNS-001 | The router MUST be the only resolver advertised to LAN clients and MUST intercept outbound plaintext DNS to enforce policy (configurable). | P1 |
| FR-DNS-002 | Carrier-provided resolvers (from DHCP/PPPoE) MUST NOT be used by default. The policy option MUST accept `never`, `fallback-only`, and `domestic-only`. `never` MUST leave those addresses unused. `domestic-only` MUST place the first learned WAN address at the front of the domestic list and MUST use that address as the one domestic server. `fallback-only` MUST be accepted and logged as unavailable, and MUST NOT add the carrier addresses: one server per DNS rule means a second address is not tried. Learned addresses MUST be recorded for that policy and MUST NOT be installed into `resolv.conf`. | P1 |
| FR-DNS-003 | Split resolution MUST be supported: domestic domain sets → domestic resolver; everything else → remote resolver via tunnel or fake-IP. | P1 |
| FR-DNS-004 | Encrypted transports (DoH, DoT, DoQ) MUST be supported for both domestic and remote resolvers, with a policy `prefer` or `require`. | P1 |
| FR-DNS-005 | Fake-IP for names the router will proxy MUST be supported and be the default in `rule-based` and `proxy-all`. That set is a rule whose target is a label selector or a failover list, and the default target when that target is one of those. A `direct` rule uses the domestic resolver. A `block` rule is rejected and is not a fake-IP. An exclusion list MUST exist. `proxy-all` exceptions are not fake-IP. | P1 |
| FR-DNS-006 | A name that a LAN will proxy MUST NOT be sent to a domestic or carrier resolver. Answers from unexpected sources MUST be ignored. An optional bogus-address list MUST be supported. A `bypass` LAN is FR-DNS-014: it sends recursive names to its domestic resolvers on purpose. | P1 |
| FR-DNS-007 | Local overrides (hosts entries, per-domain forwarders) and static-lease hostnames MUST be supported. | P2 |
| FR-DNS-008 | EDNS Client Subnet handling MUST be configurable to protect privacy while allowing CDN accuracy for domestic resolvers. | P3 |
| FR-DNS-009 | DNS MUST be implemented by the selected proxy engine. A second DNS stack (mosdns, chinadns-ng, or a standalone forwarder that owns policy) MUST NOT be required. | P1 |
| FR-DNS-010 | Fake-IP MUST be a user-facing choice: `auto` (default), `true`, or `false`, independent of which engine is selected. | P1 |
| FR-DNS-011 | `janus dns check` MUST run on the router and MUST NOT impersonate a LAN client. It MAY report whether the plaintext port-53 redirect is installed. It MUST NOT claim that a LAN host cannot reach another resolver. It MUST apply the two-name probe to each LAN's effective policy. For `rule-based` and `proxy-all`, with fake-IP on, the domestic answer MUST be a real address outside the bogus list, and the foreign answer MUST be a fake-IP or a remote answer that is not bogus and was not taken from the domestic resolver. For `bypass`, both answers MUST be real addresses from that LAN's resolvers, and a foreign answer in the bogus list MUST fail. Under `strip-for-proxied` or `strip-all`, a proxied name MUST NOT have a globally routable AAAA. The command reports; it does not change policy. | P1 |
| FR-DNS-012 | Domestic resolvers, domestic domain sets, and fake-IP exclusions MUST follow the *21* preset unless that option is set. `region = "ir"` with an empty `domestic.resolvers` MUST fail evaluation when `janus.proxy.enable` is true, and MUST evaluate when the proxy is off. | P1 |
| FR-DNS-013 | `janus.dns.bootstrap` MUST be a list of IP addresses, used only to look up DoH and DoT hostnames. When unset, it MUST follow the *21* preset. The build MUST NOT resolve those hostnames, and no timer MUST refresh the list. An encrypted resolver whose host is a name, with an empty list, MUST fail evaluation. | P1 |
| FR-DNS-014 | Each LAN's DNS policy MUST inherit `janus.dns` when unset, and a set `dns` MUST have that same shape and override the inherited fields. The LAN's mode picks the unmatched path: `rule-based` is split, `proxy-all` answers a proxied name with fake-IP or the remote resolver, and `bypass` sends every recursive name to the domestic encrypted resolvers. `dns.recursive = false` MUST answer only hosts and static leases. A `bypass` LAN that sets `fakeIp.enable = true`, or sets `remote.resolvers`, MUST fail evaluation. A name the LAN will proxy MUST NOT be answered by the domestic resolver. | P1 |

## 8. Monitoring (MON)

| ID | Requirement | Prio |
|----|-------------|------|
| FR-MON-001 | Per-interface byte/packet counters MUST be available and persisted with bounded retention. | P1 |
| FR-MON-002 | The monitored interface set and scope (counters only, per-host accounting, flow export) MUST be configurable. | P1 |
| FR-MON-003 | Flow export (IPFIX/NetFlow v9) to a collector SHOULD be supported. | P2 |
| FR-MON-004 | A Prometheus-compatible metrics endpoint MAY be enabled on the management zone. | P3 |
| FR-MON-005 | Proxy engine health (latency probe, selected node, last subscription refresh, last Geo refresh, and the error of a failed refresh) MUST be observable via the CLI. | P1 |
| FR-MON-006 | A failed node, a failed refresh, and drift of hot overrides MUST be visible in `janus status` without reading logs. | P1 |
| FR-MON-007 | A connection audit log MUST be available as a configuration switch, default off. When the configuration includes it, `janus audit stop` MUST disable recording without a rebuild and `janus audit start` MUST be able to turn it back on. Records are connection metadata (5-tuple, bytes, times, domain or SNI when the router already sees it), never payloads, one JSON object per line. Retention MUST be bounded and storage MUST be on the state partition. Reading and analysing the log happens off the board. | P2 |

## 9. Remote access (RA)

| ID | Requirement | Prio |
|----|-------------|------|
| FR-RA-001 | An outbound-initiated remote-access tunnel MUST be supported so the router is reachable from behind upstream NAT. | P1 |
| FR-RA-002 | The remote-access backend MUST be Tailscale. The router joins the tailnet and dials out. `loginServer` MAY point at a Headscale the operator runs. A WireGuard tunnel to a user-controlled endpoint MAY be configured in addition. Reverse SSH is not a backend. | P1 |
| FR-RA-003 | Remote-access interfaces MUST belong to the `mgmt` zone by default and expose only SSH unless configured otherwise. | P1 |
| FR-RA-004 | A tailnet peer MUST reach SSH on the router. It MUST NOT be forwarded into `lan`, `guest`, or `iot`, and the router MUST NOT be an exit node, unless the configuration sets `advertiseRoutes` or `exitNode`. | P1 |

## 10. Access and management (ACC)

| ID | Requirement | Prio |
|----|-------------|------|
| FR-ACC-001 | SSH MUST be the management interface; at least one authorized public key MUST be configured or evaluation fails. | P1 |
| FR-ACC-002 | Password authentication MUST be disabled by default; enabling it MUST require an explicit option and MUST NOT be possible without at least one key. | P1 |
| FR-ACC-003 | SSH MUST listen on LAN and `mgmt` zones only by default. | P1 |
| FR-ACC-004 | A `janus` CLI MUST exist on the router for status, the latency probe, data refresh and diagnostics. | P1 |
| FR-ACC-005 | A general configuration GUI is out of scope. A later maintenance page MAY expose status, maintenance actions, and the hot-override allowlist, and MUST NOT edit the rest of the configuration. | P3 |
| FR-ACC-006 | When `janus.access.web.enable` is set, the maintenance page MUST follow *20*. `janus web stop` MUST stop the listener without a rebuild, and `janus web start` MUST start it again. `janus web start` MUST exit 2 when the image was built with the option false. | P3 |
| FR-ACC-007 | After 1.0, pairing, connecting, disconnecting, and forgetting a Bluetooth audio device MUST be `janus bluetooth` and, when the maintenance page is in the image, a section of that page (*20*, D-0059). The page MUST listen only on `lan` and `mgmt` and MUST NOT listen on `wan`. It is not the Spotify Soloist WebSocket. | P3 |

## 11. Hardware (HW)

| ID | Requirement | Prio |
|----|-------------|------|
| FR-HW-001 | Boards MUST be selected by a single option; a board profile MUST provide kernel, firmware, boot layout, default port mapping. | P1 |
| FR-HW-002 | Peripherals MUST be declared by class (`wifi`, `nic`, `wwan`, `bluetooth`, `hmi`, `power`) and identified by USB/PCI ID, I²C address, or bus path. | P1 |
| FR-HW-003 | `wwan` peripherals MUST support Ethernet-mode (ECM/RNDIS/NCM) and QMI/MBIM operation and MAY expose an AT control channel for status (signal, operator, SMS). | P2 |
| FR-HW-004 | `hmi` peripherals MUST display the pages in *15* and MUST map their controls onto the capabilities in *15*. A key MAY be bound to `refresh`, `reboot-hold`, or `factory-reset`. A missing control MUST hide the action that needed it, not a second interface. | P3 |
| FR-HW-005 | Unsupported peripherals MUST be reported at evaluation with a pointer to the support matrix. | P2 |
| FR-HW-006 | Redistributable closed-source firmware blobs required by a supported board or peripheral (Raspberry Pi wireless firmware, board boot firmware) MUST be allowed. Out-of-tree kernel drivers and device-specific mode-switch hacks MUST NOT be added to make an unlisted device work. | P1 |
| FR-HW-007 | WWAN support MUST be an allowlist of known devices and modes. A dongle that needs an undocumented or fragile setup MUST be rejected with a pointer to the matrix rather than given a best-effort configuration. | P1 |
| FR-HW-008 | A `power` peripheral class MUST support a TI INA219 on I²C. The mcuzone profile at `0x40` MUST expose readings in `janus status` and MUST shut down on a sustained low cell while discharging, at the thresholds in *10* §4.5. A negative current on that profile means discharge. The Waveshare address `0x43` is reserved. It MUST NOT expose readings or arm shutdown until a discharge measurement exists. Janus MUST NOT shut down while charging, when the sensor has failed, or because a threshold was set below those defaults. | P2 |
| FR-HW-009 | After 1.0, shared playback and recording live in `janus.audio` (D-0061). `enable` defaults to false. Playback and recording are read only when it is true. Spotify Soloist (FR-SVC-001) MAY play through the board's own device, a USB audio interface, an HDMI sink, or a Bluetooth speaker. `embedded`, `usb`, and `hdmi` name that device with a non-blank PipeWire node. `hdmi` does not require `janus.video.enable`. The HDMI controller MUST still be built so the link can carry audio (Q-0084). `bluetooth` starts BlueZ as an A2DP source with AVRCP, and PipeWire, without waiting for Soloist. It does not start HFP or HSP. `recording.input = bluetooth` fails while those profiles stay off. Bluetooth playback needs a `bluetooth` peripheral or onboard Bluetooth on the Zero 2 W, the Pi 3, the Pi 4, or the ROCK Pi 4C. `compact` and `matched` may use that output. `embedded`, `usb`, and `hdmi` need `standard` or `matched`. `matched` includes that device's driver only when `enable` is true. The CSR dongle `0a12:0001` stays on the allowlist. Pairing is FR-ACC-007. That path is not a routing feature. | P3 |
| FR-HW-010 | After 1.0, an NXP Ara240 DNPU MAY be attached over PCIe or USB so another device can use an edge LLM of 0.5B to 3B parameters through FR-SVC-002. 1.0 has no accelerator peripheral class and no Ara240 USB or PCI ID. Declaring that hardware fails evaluation until an allowlist row exists. | P3 |
| FR-HW-011 | After 1.0, a Hailo-10H MAY be attached over PCIe (M.2) so another device can use an edge LLM of 0.5B to 3B parameters through FR-SVC-003. 1.0 has no Hailo PCI ID. Declaring that hardware fails evaluation until an allowlist row exists. Hailo-8 and Hailo-8L are not this row. | P3 |
| FR-HW-012 | After 1.0, the picture lives in `janus.video` (D-0085). `enable` defaults to false. There is no input. While `enable` is false, `output` MUST NOT be read, and `matched` MUST NOT add a scanout driver for this option. `janus.audio.playback.output = hdmi` MAY still build the HDMI controller (D-0061, Q-0084). `output` MUST be a connector name that board's profile lists. Any other name MUST fail evaluation. CVBS MUST NOT be a listed name. CEC MUST NOT be a switch. The form is *10* §3.10: `hdmi`, `vga`, or `dp`, plus a number starting at 0 only when that board has more than one connector of that type. A mini or micro plug MUST use that same type. A USB-C video port MUST be named `hdmi` or `dp`, the alt mode the profile records for that jack. `edp` and `dsi` MUST fail evaluation until a display peripheral carries a panel profile. The Pi 4 accepts `hdmi0` or `hdmi1`. A board with one HDMI accepts `hdmi`. The Yanyu accepts `vga`. `mode` MUST be unset or `WIDTHxHEIGHT@RATE` with `RATE` an integer hertz. Unset MUST follow EDID. A set value MUST replace that choice, and MUST fail evaluation while `output` is unset. There MUST NOT be a color-depth option. `compact` MUST fail while `enable` is true. `matched` MUST keep the scanout driver for that output, and EDID where that connector has it, only when `enable` is true and `output` is set. The picture MUST NOT play sound. `janus.audio.enable` is what plays sound. While that switch is false, the picture stays silent. Meson and Rockchip HDMI MUST leave `DRM_DW_HDMI_I2S_AUDIO` off unless `janus.audio.playback.output` is `hdmi`. The Pi HDMI driver depends on `SND` and selects the HDMI codec, so that connector turns the kernel sound tree on and still MUST start no player when playback is not `hdmi`. With video off, `matched` MUST keep the current `DRM` cut (D-0052), unless playback is `hdmi`, which builds the HDMI controller (D-0061, Q-0084). The picture MUST work while `janus.audio` is absent. | P3 |
| FR-HW-013 | `intel-nuc-d54250wyk` MUST stay out of the 1.0 tier list (D-0046). The profile MUST NOT choose a RAM size, a disk size, or a PCI path. The kernel MUST take RAM from the firmware memory map, the same way NixOS does, and the profile MUST NOT set `mem=`. The image MUST install Limine for legacy BIOS and for UEFI (D-0092, T-0177). A closure deploy MUST replace `EFI/BOOT/BOOTX64.EFI` from that closure, and a rollback MUST put the previous file back (T-0183). A BIOS-only Yanyu image MUST NOT be this recipe (D-0029). Secure Boot MUST be off. The console MUST be `tty0`. `janus.video` MUST list `hdmi` and `dp`. Speech MUST fail evaluation, because the fitted RAM is not a model constant. The unit is in the lab. The image has not been booted (*10* §3.12, *24*). | P3 |
| FR-HW-014 | `khadas-vim1` MUST stay out of the 1.0 tier list (D-0046). The profile MUST NOT choose a RAM size, a CMA size, an eMMC size, or a DRAM frequency. The image MUST install the `khadas-vim` FIP and `meson-gxl-s905x-khadas-vim.dtb` (D-0091, T-0176). The FAT copy of that DTB MUST drop the 256 MiB `linux,cma` node and MUST disable the mainline `bluetooth` node. The eMMC HS200 advertisement MUST stay (T-0181). That ACS trains DDR3 at 768 MHz. The Le Potato FIP, the p212 FIP, and those boards' device trees MUST NOT be this recipe. The onboard radio MUST stay undeclared. `janus.video` MUST list `hdmi`. Recognition MUST fail evaluation. Synthesis MAY be enabled. The heartbeat switch MUST accept pins 13, 15, and 16, and MUST reject pins 7, 11, and 12. The unit is in the lab. The image has not been booted (*10* §3.13, *24*). | P3 |

## 12. Operations (OPS)

| ID | Requirement | Prio |
|----|-------------|------|
| FR-OPS-001 | Structural configuration MUST change only by rebuild-and-deploy from the build host. The board MUST NOT evaluate Nix or run `nixos-rebuild`. | P1 |
| FR-OPS-002 | Deployment methods MUST include full-image re-flash; SHOULD include remote closure deployment by `janus-build deploy` as in *09* §8.2 (`nix copy` or `nix-store --import`, with `/nix` remounted read-write for that session); MAY include A/B image slots. The board MUST NOT run `nixos-rebuild`. | P1/P2/P3 |
| FR-OPS-003 | *Data* (subscription cache, Geo data, leases, statistics) MUST live on the state partition and MUST be refreshable at runtime without rebuild. | P1 |
| FR-OPS-004 | The `janus` CLI MUST allow: `status`, `proxy refresh`, `proxy geodata refresh`, `proxy nodes`, `proxy probe`, `wan restart <name>`, `logs`. | P1 |
| FR-OPS-005 | Boot MUST succeed with an empty or corrupted state partition (re-initialize from embedded snapshots). | P1 |
| FR-OPS-006 | A factory-reset action (wipe state partition) MUST be available via CLI and MAY be bound to an HMI button. | P2 |
| FR-OPS-007 | Hot overrides MUST be limited to an allowlist: subscription URL of an existing subscription, static DHCP leases of an existing LAN, Wi-Fi passphrase of an existing AP. Adding a subscription, a LAN, a port forward, or a routing rule MUST NOT be a hot override. | P1 |
| FR-OPS-008 | Hot overrides MUST be stored on the state partition, applied by a runtime renderer, included in backup, and reported as drift against the embedded configuration. The board MUST present the current set (`janus override show`) with secret values redacted, and MUST NOT emit Nix for it. There MUST NOT be a `janus override export`. `janus-build fleet pull` on the build host MUST write non-secret overrides into `hosts/<host>/overrides.nix`. It MUST name secret overrides without fetching them unless `--with-secrets` is given, in which case the router decrypts and the build host re-encrypts into the existing secret files. | P1 |
| FR-OPS-009 | Maintenance actions (refresh, the latency probe, WAN restart, DNS check) MUST be available from the CLI and MUST NOT require a rebuild. | P1 |
| FR-OPS-010 | The board MUST NOT store credentials for the config repo's git remote, MUST NOT push hot overrides itself, and MUST NOT fetch that repo to apply it. Pull runs on the build host over SSH. | P1 |
| FR-OPS-011 | `janus backup` is not a copy of the declarative configuration. It MUST contain the age private key and hot overrides not yet pulled. It SHOULD contain traffic statistics. Subscription cache, Geo cache, and logs MAY be included and MUST be recoverable without that archive by refresh or by a new boot. | P1 |
| FR-OPS-012 | `janus-build fleet apply` on the build host MUST push the committed hot-override projection over SSH and refresh a subscription whose URL changed. Secret values MUST be sent as ciphertext; the router MUST decrypt them with its own age key. Static leases in `hosts/<name>/overrides.nix` are not secrets. The build host MUST NOT decrypt. If the repo since the running image contains any other change, the command MUST change nothing unless `--only-overrides` is given, and that flag MUST still apply only the projection. An unreachable host MUST be reported and left unchanged. The board MUST NOT fetch the repo, and one board MUST NOT distribute values to another. | P2 |

## 13. Security (SEC)

| ID | Requirement | Prio |
|----|-------------|------|
| FR-SEC-001 | No services other than SSH (and configured remote-access) MUST listen on WAN. | P1 |
| FR-SEC-002 | Secrets MUST be managed with sops-nix and age (ADR-0014, ADR-0022, ADR-0023): PPPoE password, Wi-Fi passphrase, subscription URL, manual node credentials, WireGuard private key, remote-access auth key, maintenance page passphrase. Each router MUST have its own age key. The build host MUST retain only the public keys and MUST NOT decrypt. One credential MUST be one file under `secrets/` as in *08* §11. Wi-Fi SSID and hostnames are not secrets. Plaintext in the Nix store MUST require `janus.security.allowInlineSecrets`. The age private key MUST NOT be produced by the image derivation. Secrets created only on the board MAY use `janus secrets put` instead of sops. | P1 |
| FR-SEC-003 | The system MUST run with a read-only root and store, no setuid helpers beyond what NixOS requires, and systemd hardening on Janus services. | P1 |
| FR-SEC-010 | IPv6 privacy controls (FR-NET-032/033) MUST be enabled by default. | P1 |
| FR-SEC-011 | Outbound telemetry from any bundled component MUST be disabled. | P1 |
| FR-SEC-012 | When Spotify Soloist is configured, its API key MUST follow FR-SEC-002: one sops file under `secrets/`, encrypted to that host, plaintext only in `/run/secrets`. The key MUST NOT be inline, MUST NOT be committed in the OS repository, and MUST NOT be shared between operators. The file path is chosen with the option. This credential is not part of the 1.0 secret set. Deferred until after 1.0. | P3 |
| FR-SEC-013 | When `janus.edge.api.enable` is set, its token MUST follow FR-SEC-002: one sops file under `secrets/edge-api/<host>.yaml`, encrypted to that host, plaintext only in `/run/secrets`. It MUST NOT be the maintenance page passphrase, MUST NOT be inline, and MUST NOT be a hot override. A call MUST send it as `Authorization: Bearer`. The listener MUST NOT log it. This credential is not part of the 1.0 secret set. Deferred until after 1.0. | P3 |

## 14. Non-functional requirements

| ID | Requirement | Target |
|----|-------------|--------|
| NFR-001 | Image size (compressed) | ≤ 400 MiB for Tier-1 boards |
| NFR-002 | Boot to routing (power-on → first NAT'd packet) | ≤ 45 s on NanoPi R4S |
| NFR-003 | Idle RAM footprint | ≤ 256 MiB including the engine with 500 proxy nodes, on boards with at least 2 GiB RAM. Zero 2 W and Le Potato are not 500-node targets. |
| NFR-004 | NAT throughput | Line rate for 1 GbE on NanoPi R4S |
| NFR-005 | Engine throughput (VLESS+Vision) | ≥ 300 Mbit/s on NanoPi R4S |
| NFR-006 | Documentation | Every option documented; every board in the matrix has a tested image |
| NFR-007 | Supported architectures | `aarch64-linux`, `x86_64-linux`, `armv7l-linux`, and `riscv64-linux` for every Tier 1, Tier 2, and Tier 3 board in *10*. 1.0 includes those boards (D-0046). `x86_64-test` stays a CI image. Tier is a per-board test obligation (*10*), not a property of the architecture, and not a promise that every Tier 1 board meets the NanoPi R4S throughput numbers. |
| NFR-008 | Power-loss robustness | 100 random power cuts without re-flash |
| NFR-009 | Subscription refresh failure tolerance | Router remains functional with last good data indefinitely |

## 15. Later services (SVC)

These requirements are after 1.0 (D-0056). A 1.0 image leaves
`janus.soloist.enable`, `janus.edge.api.enable`, and both speech switches
false. `janus.edge` is the namespace and has no switch. Ara240 and Hailo-10H still have no option. The later name is `janus.edge.llm`.
Soloist on `compact` or `matched` waits on D-0057. Ara240 and Hailo-10H
still wait on D-0058. The accelerator model in FR-SVC-002 and FR-SVC-003 is an LLM of
0.5B to 3B parameters. A vision model is out of those two requirements
(D-0060).

| ID | Requirement | Prio |
|----|-------------|------|
| FR-SVC-001 | After 1.0, the router MAY run Spotify Soloist as a Spotify Connect playback device. The account that creates the API key has Premium. The key is FR-SEC-012. Janus MUST NOT store or publish the Soloist archive. An enabled image installs the build pinned in `flake.lock` for `x86_64`, `aarch64`, or `armv7l` and starts it. Any other architecture fails evaluation (D-0058). The WebSocket stays off. If a later option enables it, it MUST bind to loopback only. Playback audio leaves through `janus.audio` (FR-HW-009). BlueZ starts from `janus.audio` bluetooth, without Soloist (D-0061). | P3 |
| FR-SVC-002 | After 1.0, the router MAY run the NXP Ara240 runtime (AraRT) so another device can use an edge LLM of 0.5B to 3B parameters (D-0060). The HTTP face is the vendor Chat Completions service (eIQ AAF Connector) or a later program that speaks that shape, on the shared listener `janus.edge.api` (D-0062). Zones, the port, and the token are that listener. `wan` fails evaluation. AraRT's own socket stays on the board and MUST NOT be published to the LAN. Vision models are out. Speech stays on the CPU (D-0062). The NXP runtime is not redistributed by this repository until D-0058 records a license and the architectures it covers. | P3 |
| FR-SVC-003 | After 1.0, the router MAY run HailoRT GenAI for a Hailo-10H so another device can use an edge LLM of 0.5B to 3B parameters (D-0060). The HTTP face is HailoRT GenAI, compatible with OpenAI and Ollama, on `janus.edge.api` (D-0062). `wan` fails evaluation. The HailoRT library socket stays on the board. Vision models are out. Speech stays on the CPU (D-0062). Hailo-8 and Hailo-8L fail this requirement. The Hailo-10H firmware and library are not redistributed until D-0058 records the license. | P3 |
| FR-SVC-004 | After 1.0, the router MAY run CPU speech recognition and speech synthesis (D-0062). Recognition is a released `whisper.cpp` and the released multilingual `base` weights. Synthesis is a released Piper from <https://github.com/OHF-Voice/piper1-gpl>. The pins live in `flake.lock`. A commit that is not a release MUST NOT be pinned. `janus.edge.speech.asr.enable` and `janus.edge.speech.tts.enable` default to false and MAY be set separately. Either MUST fail evaluation while `janus.edge.api.enable` is false, and on a board that cannot run that program. The two services MUST share `janus.edge.api`: one port, one sops token, one listener. That listener is not the maintenance page. A call MUST present the bearer token. Recognition MUST accept network audio or the configured microphone and MUST return text. Synthesis MUST accept text and MUST return audio on the network or play the configured playback device. The voice id MUST be chosen in the configuration and MUST be a locked Piper voice. Audio and transcripts MUST NOT be stored. The accelerator MUST NOT run these programs until an accelerator option exists. | P3 |

## 16. Set-top playback (STB)

These requirements are after 1.0 (D-0082). A 1.0 image leaves the player
off. The image is `lib.mkRouter`. The option contract is *08* §1i.
The player boards are *10* §3.10. The router IPTV role stays FR-NET-005
and FR-NET-020.

| ID | Requirement | Prio |
|----|-------------|------|
| FR-STB-001 | After 1.0, `janus.setTop.player.enable` MAY be true on a player board (*10* §3.10). The same image MAY route, NAT, serve DHCP, run an access point, proxy, and play. The player MUST fail evaluation on a deployment board §3.10 marks no. `x86_64-test` MAY enable the player for evaluation and a boot check. That check MUST NOT be treated as a picture or as SoC decode. `bestv-r3300-l` and `jiesai-s65` are board ids. The bootloader and the device tree are FR-STB-007. The profile does not choose a RAM size or a CMA size. `toybrick-tb-rk3399prod` is a board id and does not choose a bootloader or a device tree (FR-STB-008). Those three stay out of the 1.0 tier list (D-0046). The image MUST follow C-001, C-003, and C-005. The root and the store stay read-only. The board MUST NOT evaluate Nix. SSH stays on LAN and `mgmt` when a LAN exists. With the player on and no LAN, SSH MUST be accepted on the `default` WAN. The `iptv` WAN MUST NOT accept management. | P3 |
| FR-STB-002 | The player MUST NOT add a network object. Uplink, LAN, VLAN, and DHCP stay `janus.network`. One Ethernet MAY carry an untagged LAN and a tagged uplink. The host MUST NOT read a DHCP offer to create a WAN, to set a VLAN id, to copy option 60, or to install option 121 or option 249. An `iptv` WAN MUST NOT install a default route. | P3 |
| FR-STB-003 | Multicast for the player MUST be a join on the board (D-0086). `enable` MUST default to false. True MUST require IGMP `v2` or `v3` and a WAN name. The multicast VLAN MUST be a `janus.network.vlans` name or unset. Unset MUST mean that WAN's tag. The multicast VLAN MUST NOT be a further WAN. A distinct tag MUST NOT be assigned the upstream WAN address (T-0113). While that address exists, filter postrouting after the nat hook MUST set source `0.0.0.0` on the tag to it on every packet. Source NAT MUST NOT be used (T-0114). When the address is gone, that set MUST be removed and source `0.0.0.0` to `224.0.0.0/4` on the join interface MUST be dropped in that same hook. A distinct tag's `224.0.0.0/4` MUST be table `3000 + index`, selected by `to 224.0.0.0/4 oif <tag>` at priority `8000 + index`, and MUST be installed only while the upstream address exists (T-0112, T-0113). The WAN table MUST hold `224.0.0.0/4` via the WAN interface, so an IGMP proxy on that source stays on the WAN. Neither route MUST be installed in the main table. `ppp-<name>` is not a networkd link; the service MAY install `224.0.0.0/4 dev ppp-<name>` in the WAN table only while that address exists. The service MUST set the IGMP version and MUST retry until the interface and an address exist. No group MUST be a configuration field. The stream membership is the program that opens the group. Input MUST accept IGMP, and UDP to `224.0.0.0/4` except `224.0.0.0/24` and `239.255.255.250`, on the join interface. IGMP proxy toward other hosts MAY be enabled beside this join (UC-02). | P3 |
| FR-STB-004 | `registration.protocol` MUST default to `none`. `none` MUST send nothing. `eds` MUST require an authentication URL, a service account, and a sops password, and MUST fail evaluation until the HTTP exchange is written (D-0083). A field MUST NOT be filled from a DHCP offer or from a regional default. Registration MUST NOT choose a VLAN or install a route. The player MUST NOT contact a carrier management server, MUST NOT send a heartbeat, and MUST NOT upload a viewing log. The channel list MUST NOT be a configuration option and MUST NOT be a built-in catalog. When `eds` is specified, the rows come from that exchange (D-0084). Janus MUST NOT ship a carrier portal or an EPG page. | P3 |
| FR-STB-005 | The player MUST default to off. Off MUST add no package. The program MUST be `kodi-gbm` from `oh-my-nix-channel` branch `main`: Kodi 22.0rc2 on the KMS device, GLES, no X11 session and no desktop, linked to FFmpeg 9.0.2 (D-0082). `flake.lock` records the commit. `nix flake update` moves it (T-0136). True MUST play a generated local file with video and a tone. A carrier address MUST NOT be invented (Q-0089). The picture is `janus.video` (FR-HW-012, D-0085). `player.enable` MUST fail while `janus.video.enable` is false or `output` is unset. The player MUST NOT name a connector of its own. CVBS MUST NOT be a listed connector. CEC MUST NOT be a switch in this revision. The picture option MUST work while `janus.audio` is absent. The player MUST play the clip's tone through ALSA when the connector has an HDMI PCM, and it MUST NOT turn `janus.audio` on (T-0116). The Yanyu VGA port has no audio. Sound on that board MUST use `janus.audio` bluetooth, and with no dongle the picture stays silent. `kernelProfile = "compact"` MUST fail while `janus.video.enable` is true. `matched` MUST keep the scanout driver for `janus.video.output` only while video is enabled and `output` is set. With video off, `matched` MUST keep the current `DRM` cut unless `janus.audio.playback.output` is `hdmi`, which MAY build the HDMI controller (D-0052, Q-0084). This tree MUST NOT carry the LibreELEC v4l2-request patch or the Amlogic FFmpeg fork. The channel package applies those. The StarFive OMX plugins MUST NOT be applied. | P3 |
| FR-STB-006 | Redistributable firmware a mainline driver requests MUST be allowed (FR-HW-006, D-0010). An out-of-tree driver MUST NOT be added for the R3300-L radio or for any other device for this player. The image MUST NOT depend on Wi-Fi. The S65 profile MUST NOT assume a radio. | P3 |
| FR-STB-007 | `bestv-r3300-l` and `jiesai-s65` MUST stay out of the 1.0 tier list (D-0046). The profile MUST NOT choose a RAM size or a CMA size. It MUST install one shared boot recipe (D-0088): U-Boot `p212_defconfig`, the `p212` FIP from `LibreELEC/amlogic-boot-fip` commit `4369a138ca24c5ab932b8cbd1af4504570b709df` written as `u-boot.gxl.sd.bin` at sector 1, the device tree `meson-gxl-s905x-p212.dtb`, `console=ttyAML0,115200n8`, and the D-0055 disk layout with `firmwareOffsetMiB` 3. The image MUST delete `mmc-hs200-1_8v` from that tree, cap the eMMC clock at 50 MHz, keep `mmc-ddr-1_8v`, leave `VDDIO_BOOT` at 1.8 V, and delete the p212 `linux,cma` node (T-0134). The mainline register window of that host is size `0x800`. The Le Potato FIP, `ubootLibreTechCC`, and `meson-gxl-s905x-libretech-cc.dtb` MUST NOT be this recipe. No byte from an eMMC dump is an input. `dram_init` MUST read the trained size from `GX_AO_SEC_GP_CFG0` and MUST NOT read the 2 GiB `/memory` node (T-0132). SPL and `DRAM_SIZE` MUST stay off. The slot layout MUST fit the measured 7456 MiB user area. U-Boot MUST wait 2 seconds, MUST stop for any key, and MUST run `run distro_bootcmd`. `AUTOBOOT_KEYED` MUST stay off (T-0135). The S905L profile MUST NOT treat a VP9 capability reported by `meson-vdec` as this chip. The radio MUST stay undeclared. The image this tree builds MUST NOT be written to the Bestv or Jiesai eMMC (D-0089, T-0175). The published p212 BL2 trains DDR3 at 912 MHz, that clock fails AddrBus on the Bestv R3300-L, and a failed BL2 on the soldered eMMC loops, so the write bricks the unit. The Jiesai S65 uses the same image. This tree MUST keep the D-0088 recipe. The later bootloader is <https://github.com/oemaix/gxl-tv-boot>, taken once the faults still open in that repository are closed. The measured bootloader stays on branch `hw/s65-r3300l-boot`. *24* stays "not tested" until a Janus userspace has booted. | P3 |
| FR-STB-008 | `toybrick-tb-rk3399prod` MUST stay out of the 1.0 tier list (D-0046). The profile MUST NOT choose a RAM size, a CMA size, a bootloader, a device tree file, a flash procedure, or an eMMC size in this revision. The ROCK Pi 4C U-Boot and `rk3399-rock-pi-4c.dtb` MUST NOT be this recipe (T-0115). The lab unit marked `T331040232D` is 6 GiB RAM, 4 GiB usable and 2 GiB reserved for the NPU, and 32 GiB eMMC (*10* §3.11, *24*). Other variants exist. That measurement MUST NOT be written as `mem=`, a CMA size, or an eMMC size. The onboard USB Wi-Fi MUST stay undeclared. The NPU MUST NOT be treated as `janus.edge.llm`. | P3 |
