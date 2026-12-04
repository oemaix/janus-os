# 06 — Networking Design

| Field | Value |
|-------|-------|
| Status | Draft |
| Version | 0.1.0 |
| Last updated | 2026-12-03 |

## 1. Substrate

Janus lowers its router vocabulary into **systemd-networkd** (links, netdevs,
networks), **pppd** (PPPoE), **nftables** (firewall/NAT/interception) and a
DHCP/RA server. NetworkManager is not used: it targets interactive hosts,
carries D-Bus/policy machinery a headless router does not need, and its
NixOS options are host-oriented rather than router-oriented (ADR-0004).

Users who need something Janus does not express can set raw
`systemd.network.*` or `networking.nftables.*` options; Janus merges rather
than replaces, and asserts on known conflicts (FR-CFG-007).

## 2. Ports and interface naming

Board profiles declare physical Ethernet ports with stable kernel names
(via `.link` files matching by path/MAC) and human labels:

```
janus.network.ports = {
  wan  = { device = "eth0"; };        # board default; user can remap
  lan1 = { device = "eth1"; };
  usb0 = { device = "enp1s0u1"; match.usbVendorProduct = "0bda:8153"; };
};
```

All other objects refer to ports by name (`wan`, `lan1`). Swapping WAN and
LAN is editing two strings (FR-CFG-005). Peripherals of class `nic` and
`wwan` register additional ports.

## 3. VLANs and service bridges

A VLAN is IEEE 802.1Q, one tag, id 1–4094. Untagged means the frame has no
tag. Id 0 is not a member. A tag the router creates carries an 802.1p
priority, an integer 0–7, default 0. A tag the router forwards unchanged
keeps the priority it arrived with. The drop eligible indicator stays 0.
An outer 802.1ad tag is not a member of this model.

```
janus.network.vlans.<name> = { port = "lan1"; id = 100; priority = 0; };
```

This creates a `vlan` netdev `lan1.100`. `priority` is the 802.1p value on
tags that netdev transmits. VLANs are referenced like ports anywhere a link
is expected (WAN uplink, LAN member). The model is general. Carrier IPTV
is one use (UC-02). The same objects can carry any other single-tagged
service the operator places on an Ethernet port.

These objects lower into networkd. A service bridge is §3.1. Role
`iptv`, raw DHCP options, and IGMPv2 are §4 and §10. No carrier VLAN
id, priority, or DHCP value is built in (D-0078).

### 3.1 Service bridge

A service bridge is a Linux bridge with no IPv4 address and no IPv6
address. It runs no DHCP server, installs no route, does no NAT, and is
not a firewall zone. Frames that cross it are bridged. They are not
forwarded, masqueraded, or intercepted by the proxy. Spanning tree is off.
The router does not source IP traffic on the bridge, so the MAC the
upstream service sees is the attached device's MAC.

```
janus.network.serviceBridges.<name> = {
  wan = "wan";                         # an Ethernet port
  wanUntagged = false;                 # true: no tags, and vlans is empty
  vlans = [
    { id = 100; priority = 0; egress = true; }
    { id = 200; }                      # accepted from the WAN, not pushed
  ];
  ports = [
    { port = "lan2"; mode = "untagged"; }
    { port = "lan1"; mode = "tagged"; }
  ];
};
```

`wan` is a port name. It is not a VLAN, a Wi-Fi interface, or a WWAN
interface. `wanUntagged` defaults to false. True bridges the untagged
frames on that port and requires `vlans` to be empty. False requires one
or more VLAN entries.

Each VLAN entry is an id and an optional `priority` (0–7, default 0).
`egress` defaults to true when the list has one entry. A longer list has
exactly one entry with `egress = true`. That entry is the tag the router
pushes. Its `priority` is the 802.1p value on that tag. A non-egress
priority is not used. Every id in the list is accepted from the WAN.

`ports` names LAN-side ports. `mode` is `untagged` or `tagged`, and
`untagged` is the default.

* **Untagged port.** The port leaves every LAN. Toward the device, tags
  are popped. A frame from the device is untagged. Toward the WAN, the
  router pushes the egress tag, or sends the frame untagged when
  `wanUntagged` is true. That frame is not copied onto the other member
  ids. A bridge that enslaves every VLAN netdev looks connected and then
  emits the device's DHCP and IGMP on every member id (T-0070). An
  untagged port that is still a LAN member fails evaluation. Two service
  bridges do not both take the same port as untagged.
* **Tagged port.** The port may stay in its LAN. Untagged frames stay on
  that LAN. A frame the device sends with one of the member ids is bridged
  to the WAN with that tag and its original priority. A tagged frame that
  arrives from the WAN is delivered to the port with its tag. The router
  does not push a tag for a frame that already has one.

An untagged device therefore sees one network, whether the WAN contributed
one tag or several. Joins and other untagged frames leave on the egress
tag. A stream that arrives on another member id is popped and delivered on
the same port. A tagged device sees each member id as its own tag, which
is the form used when one device keeps the LAN for one plane and a tag
for the other. The LAN DHCP server can attach the raw options that plane
needs (§6).

A VLAN id on a port is a WAN uplink or a member of a service bridge on
that port. It is not both. Evaluation fails on the overlap. An untagged
WAN on that same port is not a member id. The service bridge does not
take those frames. The physical port is the bridge member, and the
untagged WAN is the interface `natv-<port>`, which egresses untagged
(T-0072). `wanUntagged` together with an untagged WAN on that port
fails evaluation: both would own the untagged frames.

IGMP snooping is on. The version is IGMPv2. The WAN member is the
multicast router port, so reports are sent upstream and a group is
forwarded only to members that asked. Snooping without that router port
drops the reports (T-0069). The kernel cannot turn MLD snooping off while
IGMPv2 snooping stays on, so IPv6 multicast on this bridge is still
snooped (D-0081, T-0075).

The bridge is the path for a device that has to be present on the service:
a carrier television box is the case in UC-02. The same bridge is how an
operator hands any other single-tagged, or untagged, L2 service to a
chosen port. Janus does not ship VLAN ids, priorities, or DHCP bytes for
a carrier. Those values are the operator's configuration.

## 4. WAN

```
janus.network.wans.<name> = {
  uplink   = "wan" | "wan.35" | "lte" | "cafe0";  # port, vlan, wwan or wifi peripheral
  mode     = "dhcp" | "static" | "pppoe" | "wwan" | "wifi";
  role     = "default" | "iptv" | "backup" | "custom";
  metric   = 100;
  dhcp     = { vendorClass, vendorClassHex, clientId, clientIdHex,
               rawOptions, requestOptions, hostname, sendRelease };
  nat      = false;                               # role iptv only; default false
  static   = { address, prefixLength, gateway, dns };
  pppoe    = { username, passwordFile|password|passwordSecret, serviceName, mtu, mru,
               lcpEchoInterval, lcpEchoFailure, ipv6 };
  wwan     = { peripheral, apn, pin, auth };
  wifi     = { networks = [ { ssid; passphraseFile|passphrase|passphraseSecret;
                              priority; } ]; };
  ipv6     = { mode = "disabled"|"slaac"|"dhcpv6-pd"|"static"|"passthrough";
               prefixDelegationHint; };
  healthCheck = { enable; targets; interval; failures; };
  macAddress = null;                              # clone for carrier lock
};
```

Semantics:

* **`default`** WAN installs the default route (metric ordering when several
  `default`s exist). **`backup`** installs a higher-metric default route and
  becomes active when health checks of all lower-metric defaults fail.
  An unset metric is 100 plus the WAN index, or 1100 plus the index for
  a backup, so a backup stays above every default (D-0036).
  **`iptv`** installs no default route in the main table, from DHCPv4,
  from PPPoE, or from an IPv6 router advertisement. Classless DHCP routes
  are installed. The gateway is installed only in this WAN's routing table.
  `rp_filter` is off on the interface, so a multicast source that is not
  on-link is accepted (D-0079, T-0074). `ipv6.mode` defaults to `disabled`
  on this role. A health check does not promote it. `mode` is `dhcp`,
  `pppoe`, or `static`. `wwan` and `wifi` fail evaluation. The WAN is
  masqueraded only when `nat` is true, and `nat` defaults to false.
  `igmpProxy` may name it as upstream (§10). This role is how the router
  itself joins a service subnet. A device that must sit on the service
  uses a service bridge (§3.1). Carrier IPTV uses either form, and a line
  can use both on different VLAN ids. **`custom`** installs only what
  `routes` says (policy routing table per WAN for advanced users).
* Every WAN gets its own routing table (`table = 100 + n`) with a rule
  `from <wan-address> lookup <table>` so replies leave the way they came.
  The table holds that WAN's gateway even when the main table does not.
* PPPoE runs as `pppd` in a hardened systemd unit; interface name is
  `ppp-<name>`. IPv6CP + DHCPv6-PD on the ppp interface is the `passthrough`
  IPv6 mode.
* WAN DNS servers learned via DHCP/PPPoE are recorded to
  `/run/janus/wan/<name>/dns` for the DNS policy layer but are **not**
  installed into `resolv.conf` (FR-DNS-002).
* **`wifi`** associates with `wpa_supplicant` and then takes DHCP, the
  same client path as `dhcp` (D-0063, FR-NET-018). `uplink` is a `wifi`
  peripheral whose profile lists `sta`. That peripheral is not also an
  access point. Each entry in `wifi.networks` is one known WPA2-PSK
  network. The SSID is configuration. The passphrase is a sops file, the
  same shape as an access-point passphrase (§11). `priority` is an
  integer; a higher value is tried first; an unset value is 0. The
  station uses the dongle's permanent MAC. The interface name is
  `wifi-<uplink>`. Health targets stay the existing option: an upstream
  that does not route `1.1.1.1` and `9.9.9.9` needs targets it does
  route. On a portable board the
  Ethernet WAN is `default` and this WAN is `backup`, so a cable with a
  lease keeps the default route (D-0036).

## 5. LAN

```
janus.network.lans.<name> = {
  members  = [ "lan1" "lan2" "lan1.20" "wifi0" ];  # ports, vlans, wifi APs
  address  = "192.168.10.1"; prefixLength = 24;
  domain   = "lan";
  dhcp     = { enable = true; rangeStart; rangeEnd; leaseTime;
               options = { dns = "router"|[..]; gateway = "router"; ntp; };
               staticLeases = { "<hostname>" = { mac; ip; }; }; };
  ipv6     = { mode = "disabled"|"ula-only"|"delegated";
               ula = "fd00:..."|"auto"; ra = { managed; other; rdnss = "router"; };
               dhcpv6 = { enable; }; subnetId = 1; };
  zone     = "lan";              # firewall zone (default = lan name)
  proxy    = { mode, rules, defaultTarget, exceptions };  # unset inherits; D-0042
  dns      = { ... };           # same shape as janus.dns; unset inherits
  nat      = { enable = true; hairpin = true; };
  isolation = false;             # bridge port isolation inside this LAN
};
```

Each LAN is a Linux bridge `br-<name>`. Bridging a Wi-Fi AP means the
`hostapd` interface is a bridge member. Static leases feed both DHCP and
local DNS (FR-NET-012).

`proxy.mode` is `bypass`, `rule-based`, or `proxy-all`. Unset, it is
`janus.proxy.mode`. Unset `proxy.rules`, `defaultTarget`, and `exceptions`
inherit the router values. A set rule list replaces them. `dns` inherits
`janus.dns` the same way. `dns.recursive = false` answers hosts and leases
only. `isolation` is bridge port isolation inside one LAN. It is not the
firewall rule between zones (D-0039, D-0042). A Wi-Fi access point is
not enslaved by networkd, so isolation on that port is the access-point
start script (*10* §4.4, §4.7). With isolation off, that script sets
the bridge-port flag `hairpin on` after `hostapd` has set `ap_isolate=1`
and the port line shows `master br-<lan>` (D-0076, T-0064). That flag
is not `nat.hairpin`. Two stations on the same access point then reach
each other through the bridge. `bypass` is not intercepted.
`rule-based` and `proxy-all` are.

## 6. DHCP server and RA

dnsmasq serves DHCP only (ADR-0009). It is not a DNS policy engine.
Per-LAN scopes, static leases, custom options, and a lease file on `/var`
are its job. Lease hostnames are exported for DNS. RA is provided by
networkd (`IPv6SendRA=`) with the prefix from PD or ULA. A LAN in
`janus.dns.listen.lans` is told to use the router: DHCPv4 option 6 carries
the LAN's IPv4 address, `ula-only` names the ULA, and `delegated` names
the router's IPv6 link-local (`DNS=_link_local`). The delegated address
itself is assigned at runtime, and an IPv4 literal is not an RDNSS address.

`dhcp.rawOptions` is a list of `{ code, hex }`. `code` is 1–254. `hex` is
an even-length string of hexadecimal octets, with no separators. The
server sends each option in its offers and acknowledgements. This is how
a tagged service port, which stays on the LAN, receives an option the
device reads before it opens a tag. Option 125 is one such option. A code
the LAN server already owns, including option 3 and option 6, fails
evaluation when it also appears here. The option bytes are configuration.
Janus does not supply a carrier's value. A service bridge does not run
this server. On that bridge, DHCP is bridged with every other frame.

## 7. NAT and port forwarding

* Masquerade: for every `(lan, wan)` pair where `lan.nat.enable` and wan is
  `default|backup|custom`, `oifname <wan> ip saddr <lan-subnet> masquerade`.
  `<wan>` is the link. A WAN with `mode = "wwan"` is `wwan-<peripheral>`,
  the name networkd matches, not the peripheral name (T-0065). A WAN with
  `role = "iptv"` masquerades only when that WAN sets `nat = true`.
* Port forwards:

```
janus.firewall.portForwards.<name> = {
  wan = "main"|null(all default WANs); protocol = "tcp"|"udp"|"tcp+udp";
  externalPort = 443 | "60000-61000"; to = { host = "192.168.10.20"; port = 8443; };
  sourceAllow = [ "203.0.113.0/24" ]; hairpin = true;
};
```

generates DNAT in `prerouting`, the accept rule in `forward`, and, if
`hairpin`, the SNAT for LAN-origin hits.

## 8. Firewall (zone model)

```
janus.firewall = {
  zones = { wan = { interfaces = auto(all WANs); input = "drop"; forward = "drop"; };
            lan = { interfaces = auto(LANs with zone=lan); input = "accept"; forward = "accept"; };
            guest = { ... input = "drop" (except dhcp/dns); forward = "drop"; };
            mgmt = { interfaces = [ "tailscale0" ]; input = "ssh"; }; };
  policies = [ { from = "lan";   to = "wan"; action = "accept"; }
               { from = "guest"; to = "wan"; action = "accept"; }
               { from = "guest"; to = "lan"; action = "drop"; } ];
  rules = [ { name = "allow-iot-mqtt"; from = "iot"; to = "lan";
              protocol = "tcp"; dport = 1883; dest = "192.168.10.5"; action = "accept"; } ];
  services = { ssh = { zones = [ "lan" "mgmt" ]; port = 22; protocol = "tcp"; };
               dns = { zones = [ "lan" "guest" ]; }; dhcp = {...}; icmp = { zones = ["*"]; }; };
  hooks = { preroutingRaw = ""; forwardExtra = ""; inputExtra = ""; };
  rateLimits = { sshNew = "10/minute"; };
};
```

Rendering produces a single `inet` table with chains `input`, `forward`,
`prerouting` (DNAT, DNS redirect, TPROXY), `postrouting` (SNAT), plus sets
for zones' interfaces and address lists. Stateful defaults: `ct state
established,related accept`, `ct state invalid drop`. IPv6 follows identical
zone semantics; ICMPv6 essentials (RA/NS/NA/PMTU) are always allowed.

The default policy list is `lan → wan` accept (FR-FW-002). The
`guest → wan` row above is an extra policy, so a guest LAN can use the
Internet without reaching `lan`. A zone with no policy to `wan`, such as
`iot`, has no WAN path. There is no implicit forward between LAN zones.
`wan → *` stays drop. Assigning `policies` replaces this default list, so
a written list that should keep the owner's Internet includes the
`lan → wan` row.

A service may set `protocol` to `tcp` or `udp`. Unset keeps that
service's historical protocol. A service may set `confine = true`. The
port is then accepted on the named zones and dropped on every other
interface, before a zone whose `input` is `accept` can open it. Prometheus uses this, so
`prometheus.zones` is the only path to port 9100. The DNS service
defaults to the `lan` zone. A guest or IoT zone queries the router only
after that zone is added to `services.dns.zones`.

## 9. IPv6 policy

The carrier and its regulator can observe far more from IPv6 than from
NAT'd IPv4: every LAN host gets a globally routable address that may encode
its MAC (EUI-64), and hosts will happily bypass an IPv4-only tunnel via
IPv6. Janus therefore treats IPv6 as a *policy*, not a checkbox:

| Mode (per LAN) | Behavior |
|----------------|----------|
| `disabled` | No RA, no DHCPv6, RA-guard on the bridge, IPv6 forward drop. Hosts have link-local only. Safest default when a tunnel is used and the user does not need IPv6. |
| `ula-only` | RA with ULA prefix, no default route advertised. Hosts talk IPv6 internally; Internet is IPv4-only (through tunnel). |
| `delegated` | Global prefix from WAN PD is advertised. Requires **tunnel-aware** handling: (a) IPv6 flows from proxied LANs are intercepted and subject to the same rules as IPv4 (FR-NET-033); (b) AAAA handling follows DNS policy (fake-IP or remote resolution); (c) RA advertises stable-privacy + temporary addresses (`IPv6PrivacyExtensions=kernel` on the router; RA flags do not control hosts, so the docs state the host-side expectation) ; (d) optional `npt66` (network prefix translation) to hide the delegated prefix's stability. |

Default LAN IPv6 mode follows that LAN's `proxy.mode`: `delegated` when
it is `bypass`; `disabled` when it is `rule-based` or `proxy-all`. An
assertion warns when `delegated` is combined with `rule-based` or
`proxy-all` and IPv6 interception is not enabled. `direct` is a rule
target, not a traffic mode.

Router-side addresses always use RFC 7217 stable-privacy
(`IPv6StableSecretAddress`), never EUI-64 (FR-NET-032). Inbound IPv6 is
zone-filtered like IPv4 (FR-NET-034).

## 10. IGMP

A service bridge snoops IGMPv2 on its own (§3.1). It does not use the proxy
in this section.

```
janus.network.igmpProxy = {
  enable = false;
  upstream = "iptv";            # a WAN whose role is iptv
  downstream = [ "lan" ];       # LAN names
};
```

`enable` defaults to false. True runs `igmpproxy` at IGMPv2. `upstream`
is a WAN of role `iptv`. `downstream` names LANs. The proxy forwards IGMP
reports from those LANs toward the upstream and forwards the joined groups
back. The firewall accepts IGMP and UDP to `224.0.0.0/4` on that path.
Static group lists and MLD are not this proxy. The upstream VLAN is not
also a member of a service bridge.

On a WAN of role `iptv`, the DHCP client sends the configured options.
`vendorClass` is option 60 as text. `vendorClassHex` is option 60 as raw
octets, the same `hex` form as §6. At most one of that pair is set.
`clientId` and `clientIdHex` are option 61. At most one of that pair is
set. networkd always sends its own client identifier, so a set value is
sent by udhcpc and is the only option 61. The text is hex-encoded on the
command line, so a colon stays inside the option (D-0080, T-0076). The
mode is `dhcp`, `wwan`, or `wifi`. `requestOptions` are option numbers
when a client id is set. An unset pair leaves option 61 to networkd.
`hostname` is option 12. `rawOptions` adds further options, including
option 125, and fails evaluation for a code that `vendorClass`,
`clientId`, `hostname`, or the DHCP client already owns (53, 54, 50, 51,
52). `requestOptions` is otherwise unchanged. `macAddress`, when set, is
the MAC the DHCP client uses.

## 11. Wi-Fi

Peripherals of class `wifi` with AP capability produce `hostapd` instances:

```
janus.network.wifi.<name> = { peripheral = "wifi0"; ssid; passphraseFile|passphrase;
                              band = "2g"|"5g"; channel = "auto"; security = "wpa2"|"wpa3"|"wpa2+3";
                              lan = "lan"; hidden = false; };
```

The Zero 2 W onboard radio is the same kind of access point, declared
with `match.onboard = true`. It is 2.4 GHz WPA2 (D-0043, *10* §4.7).
The ROCK Pi 4C radio is the same declaration. It is the AP6256, WPA2,
2.4 GHz or 5 GHz, HT20 (*10* §4.10, D-0053). The Pi 3 profile is the
same declaration, 2.4 GHz WPA2 (*10* §4.12, D-0064). A Pi 2 v1.2 uses
that profile and leaves `match.onboard` unset. The Pi 4 profile is
2.4 GHz or 5 GHz, WPA2, HT20. A Compute Module 4 without the wireless
chip leaves `match.onboard` unset.

`janus.network.wifiCountry` is one ISO 3166-1 alpha-2 code for every
access point. Unset, it follows `janus.system.region`: `cn` is `CN`,
`ru` is `RU`, and `ir` is `IR`. The region stays the censorship
environment. `hostapd` sets `country_code` and `ieee80211d`. A channel
the country disallows fails when the access point starts (D-0054).

A peripheral whose profile lists `sta` can instead be a WAN uplink
(D-0063, FR-NET-018, *10* §4.11). The shape below is that decision:

```
janus.hardware.peripherals.cafe0 = {
  class = "wifi";
  match.usbVendorProduct = "0bda:8176";
  match.usbPath = "1-1.3";
};
janus.hardware.peripherals.ap0 = {
  class = "wifi";
  match.usbVendorProduct = "0bda:818b";
  match.usbPath = "1-1.2";
};
janus.network.wifi.room = {
  peripheral = "ap0"; ssid = "janus"; passphraseSecret = "wifi-potato-room"; lan = "lan";
};
janus.network.wans.cable = { uplink = "wan"; mode = "dhcp"; role = "default"; };
janus.network.wans.cafe = {
  uplink = "cafe0"; mode = "wifi"; role = "backup";
  wifi.networks = [
    { ssid = "Cafeteria"; passphraseSecret = "wifi-potato-cafeteria"; priority = 10; }
  ];
};
```

The profile lists `ap`, `sta`, and `concurrent` when the in-tree driver
advertises that pair on one radio (D-0066). `ap` and `sta` without
`concurrent` mean either role, and that peripheral has one role.
`concurrent` lets the same peripheral be the access point and the
station. MT7612U and MT7921AU list it. RTL8188CUS (`0bda:8176`) and
RTL8188EUS (`0bda:8179`) list `sta` only. RTL8192EU (`0bda:818b`),
RTL8188FU (`0bda:f179`), and RTL8188GU (`0bda:b711`) list `ap` and
`sta`, so each of those sticks has one role. Those access points are
2.4 GHz WPA2 HT20. RTL8188GU is configured as `0bda:b711`. A cold plug
shows `0bda:1a2b`. Naming that id fails evaluation. The image ejects it when the configuration names `b711` (D-0074, *10* §4.4).
Evaluation fails for `5g`, for a channel outside 1–13, and for
`security` other than `wpa2`. `channel = "auto"` is 6, and the access
point keeps it (*10* §4.4). The ids in the example differ, so the
port is optional.
Two peripherals that share a USB id set a distinct `match.usbPath`
(the socket, such as `1-1.2`) or a distinct `match.mac` (D-0071).
Evaluation fails when an
access point names a peripheral whose profile lacks `ap`, when a
`mode = "wifi"` WAN names one whose profile lacks `sta`, or when one
peripheral is used both ways without `concurrent`.

`wpa_supplicant` renders `wifi.networks` and networkd runs DHCP on the
station interface. The interface joins the `wan` zone. The passphrase
file is one line under `value`, at `secrets/wifi/<host>/<network>.yaml`,
encrypted to that host.

1.0 joins known WPA2-PSK networks that route when the handshake
finishes. Four cases stay after 1.0. An open network has no passphrase.
WPA-Enterprise asks for an identity. A network typed in at the hotel is
a new block on the state partition, written by a later router command,
and it is not a hot override of an existing passphrase (FR-OPS-007) and
not a fleet file. A captive portal is the page a public network shows
after association, before it routes (airports and many cafés). NAT
presents the station MAC for every LAN client, so the page is completed
on the router (Q-0056). A cafeteria whose WPA2 password still leads to
that page is this later case.

## 12. Interaction with the proxy layer

The network layer provides two hooks used by *07 — Proxy and DNS*:

* an nftables set `janus_proxied_src` of LAN subnets whose `proxy.mode` is
  `rule-based` or `proxy-all`;
* a fwmark (`0x4a`) and routing table reserved for engine egress so that
  tunnel packets bypass the interception path and honor the WAN routing
  tables above.
