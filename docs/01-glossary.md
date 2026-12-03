# 01 — Glossary

| Field | Value |
|-------|-------|
| Status | Draft |
| Version | 0.1.0 |
| Last updated | 2026-12-03 |

Terms are listed alphabetically. Where an informal word is easy to confuse
with the canonical one, the informal word is marked *avoid*.

In this suite the words **node** and **subscription** mean a proxy node
and a proxy subscription. A different kind keeps its qualifier: a
Tailscale exit node, Prometheus `node-exporter`.

---

**Activation** — The NixOS step that switches a booted system to a system
closure (creating `/etc`, starting units). In Janus, activation happens once
at boot from the read-only store; it never fetches or builds.

**Ara240** — An NXP neural processor (DNPU) attached over PCIe or USB.
After 1.0 the router may run its runtime and an HTTP service so another
device can use an edge LLM of 0.5B to 3B parameters (D-0056, D-0060).
Vision models are not in that plan. Not a routing feature, and not a
peripheral class in 1.0.
*Avoid:* treating the router as an i.MX board because the vendor guide
is written for one.

**Board** — A supported single-board computer that runs Janus OS (e.g.
Raspberry Pi 4, NanoPi R4S, VisionFive 2). *Avoid:* "device", "the
hardware". Selected via `janus.hardware.board`.

**Board profile** — The Nix module that encodes kernel, firmware, boot
layout, default interface names and quirks for one Board.

**Build host** — The machine on which the flake is evaluated and the image is
built. Usually an x86_64 workstation with unrestricted network access. Never
the Board itself.

**Circumvention** — Collective term for techniques that route traffic through
relay nodes to defeat network censorship. Used in prose; the configuration
namespace is `janus.proxy`.

**Data refresh** — A runtime action that updates mutable data (proxy
subscription node lists, Geo data) without changing the system closure.
Contrast with *Rebuild*.

**Drift** — A hot override whose value differs from the configuration
embedded in the running image. Drift is expected and must be visible.

**Edge** — The `janus.edge` namespace. It has no `enable` switch. `janus.edge.api` is the listener another device calls. `janus.edge.speech` is CPU recognition and synthesis on that listener. `janus.edge.llm` is reserved for a later language-model service and is not an option yet. An edge LLM remains the 0.5B to 3B model on an Ara240 or a Hailo-10H (D-0060). Soloist, `janus.audio`, and Bluetooth stay outside the namespace.

**Engine** — The proxy core executing tunnels on the Board: `sing-box`
(default) or `xray`. Exactly one engine is active per system.

**Geo data** — Databases mapping IPs to countries (GeoIP) and domains to
categories (GeoSite), used by routing rules and DNS policy. Mutable data,
refreshed at runtime.

**Group** — A named set of proxy nodes used as a routing target. Groups are
formed by a proxy subscription (implicit), by a *matcher* (regex, glob, PEG
over node names) or by a *manual list*. A group has a *selection strategy*.
`manual` and `url-test` work on both engines. `load-balance` is xray
only. `fallback` fails evaluation on both (FR-PRX-013). `groupsAuto`
(default true) adds `Auto` and one `sub:<name>` group per enabled
subscription. `false` is sing-box only and leaves the groups the fleet
names (ADR-0026). A later operator model uses a Label and does not ask
the operator to name a group (ADR-0027, *07* §11). Until that work in
*13*, a group remains the routing target.

**Hailo-10H** — A Hailo M.2 accelerator with its own DRAM. After 1.0 the
router may run HailoRT GenAI so another device can use an edge LLM of
0.5B to 3B parameters (D-0056, D-0060). Vision models are not in that
plan. Not a peripheral class in 1.0. *Avoid:* "Hailo-8", "Hailo-8L".

**Hairpin** — Two switches. `nat.hairpin` is NAT reflection for a port
forward (FR-NET-016, *06* §7). Bridge-port hairpin (`hairpin on`) sends
a frame back out the access-point port it arrived on, so two stations
on that access point reach each other when `isolation` is off (D-0076,
*06* §5). *Avoid:* treating one as the other.

**Hot override** — A value from a fixed allowlist (proxy subscription URL,
static DHCP lease, Wi-Fi passphrase) changed on the board, stored as
declarative data on the state partition, and applied by a runtime renderer.
It does not change the system closure. *Avoid:* calling this `nixos-rebuild`.

**Image** — The complete, flashable disk image produced by the build: all
partitions, boot firmware, populated file systems. The unit of deployment.

**Janet** — A small Lisp-family scripting language with built-in PEG support.
Janus uses Janet for the PEG matcher and for build-time helper scripts where
a full language is warranted.

**Label** — A key on a proxy node, and a value unless the type is
`empty`. The value types are `string`, `number`, `bool`, `enum`,
`empty`, and `region`. `empty` is set and tested by writing the key
again (`gemini = "gemini"`). `region` is a built-in type. A value
evaluates when it is an officially assigned ISO 3166-1 alpha-2 code, or
a user-assigned code in `qm`–`qz`, `xa`–`xz`, or `zz`. `uk` fails
evaluation. The United Kingdom is `gb`. A missing label is absent.
Predefined keys, present on every node, are `vendor` (`string`),
`protocol` (`enum`), and `latency` (`number`). The operator may add keys. A routing rule
constrains keys. sing-box and xray still receive a generated group. Not
implemented; the current routing target remains a Group (ADR-0027, ADR-0028, *07* §11, *13*). *Avoid:* calling the
current group a label. *Avoid:* "symbol", "keyword".

**LAN** — A downstream network segment served by the router (DHCP server,
NAT source, firewall zone). Janus supports multiple LANs, each with its own
bridge, subnet and policy.

**Service bridge** — An L2 bridge from one Ethernet WAN port to selected
ports. It has no address, no DHCP server, and no NAT. The WAN side is
untagged or a list of 802.1Q ids with one egress id and an 802.1p
priority. An untagged port leaves every LAN. A tagged port may stay in a
LAN. IGMPv2 snooping is on. Carrier IPTV is the use (UC-02). The same
bridge can carry another single-tagged service. It is not a WAN of role
`iptv`, and it is not the proxy exception tag `iptv`. After 1.0
(*06* §3.1, D-0078).

**Maintenance action** — A runtime operation that does not change
configuration or hot overrides: refresh proxy subscriptions, refresh Geo
data, select a proxy node temporarily, restart a WAN, run a DNS self-test.

**Maintenance page** — The optional browser surface in *20*. It calls the
CLI for status, maintenance actions, and the hot-override allowlist. It
is not a configuration editor.

**Matcher** — A predicate over a proxy node's name (and optionally other
attributes) that assigns it to a Group. Kinds: `regex`, `glob`, `peg`.
The later labeling rules use the same kinds, plus GeoIP of the node
server, to set a Label (*07* §11, ADR-0028).

**Mode (traffic mode)** — How one LAN's traffic is handled by the proxy
layer: `bypass` (nothing tunneled), `rule-based` (routing rules decide),
`proxy-all` (everything except explicit exceptions is tunneled).
`janus.proxy.mode` is the value a LAN inherits when it does not set its
own (D-0042). *Avoid:* "global".

**Peripheral** — A supported add-on device attached to a Board: Wi-Fi
dongle, USB NIC, WWAN (4G/5G) dongle, Bluetooth dongle, HMI (LCD/e-ink with
optional buttons), or a `power` sensor such as an INA219 UPS. *Avoid:*
"add-on", "dangle". Declared under `janus.hardware.peripherals`.

**Policy change** — A change to the router's behavior expressed by editing
`configuration.nix` (e.g. swapping WAN/LAN ports, adding a proxy
subscription). Requires a *Rebuild*.

**Proxy node** — One relay endpoint: protocol, address, credentials, and
transport. Proxy nodes come from a proxy subscription (immutable at
runtime, not user-editable) or from a manual definition in
`configuration.nix`. The option is `janus.proxy.nodes`. *Avoid:* using
"node" for an exit node or for `node-exporter`.

**Proxy subscription** — A URL that yields a list of proxy nodes in a known
format (Clash YAML, a base64 share-link list, sing-box JSON). It has a
name, an update schedule, and yields an implicit Group. Later, that
name is the node's `vendor` label (ADR-0027). The option is
`janus.proxy.subscriptions`. *Avoid:* "relay subscription". The relay is
the proxy node. The subscription is the list.

**Reference region** — `cn`, `ru`, or `ir`: the censorship network this
router is built for. It selects domestic DNS and the `blockQuic` default
in *21*. Routing rules stay empty until written. It is not a language
and not an exit-node country. The option is `janus.system.region`.

**Rebuild** — Producing a new system closure or Image from the flake and
deploying it to the Board. Rebuilds happen on the Build host. A rebuild that
would need to compile or download on the Board is an error.

**Routing rule** — An ordered predicate → target mapping (domain set, IP set,
GeoSite/GeoIP category, port, source LAN, protocol → Group, `direct`,
`block`) evaluated by the Engine in `rule-based` mode. A later target
may be a label selector instead of a Group (ADR-0027, *07* §11).

**Spotify Soloist** — A later playback program that makes the router a
Spotify Connect device. The API key is a sops secret. The program binary
is not part of this repository. Audio leaves over Bluetooth. Not in the
1.0 image (D-0056). *Avoid:* "spotifyd", "librespot".

**State partition** — The single read-write f2fs partition, mounted at
`/var`, that holds all persistent mutable data (proxy subscription cache,
Geo data, DHCP leases, persisted journal, flow statistics).

**System closure** — The set of Nix store paths that make up one bootable
system generation. Immutable; identified by hash.

**Tarpit** — A failure that looks like progress until a later build or
boot. The list is *22*. The number is `T-nnnn` and is not reused.
*Avoid:* treating the row as a second copy of the decision it cites.

**Uplink** — A physical or logical link that carries traffic to the
Internet: an Ethernet port, a VLAN of that port, a PPPoE session, a WWAN
dongle. One WAN definition binds to one uplink. A service bridge binds to
the port, not to a WAN.

**WAN** — An upstream connection definition: uplink, addressing mode
(`static`, `dhcp`, `pppoe`, `wwan`, `wifi`), routing role (`default`,
`iptv`, `backup`, `custom`). Role `iptv` installs no default route. Janus
supports multiple WANs simultaneously. A service bridge is not a WAN.

**WWAN** — Wireless wide area network uplink via a 4G/5G Peripheral. A WWAN
peripheral may present itself as an Ethernet NIC (ECM/RNDIS/NCM mode) or as a
QMI/MBIM modem; in both cases it is modeled as a Peripheral of class `wwan`
with an optional AT control channel. udev names the netdev
`wwan-<peripheral>`. That is the name networkd matches and nftables uses
(T-0065).

**Zone** — A firewall zone grouping interfaces with identical trust level
(`wan`, `lan`, `guest`, `iot`, `mgmt`). Rules are written between zones.
