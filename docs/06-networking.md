# 06 — Networking Design

| Field | Value |
|-------|-------|
| Status | Draft |
| Version | 0.1.0 |
| Last updated | 2026-12-20 |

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

## 3. VLANs

`janus.network.vlans.<name> = { port = "lan1"; id = 100; }` creates a
`vlan` netdev `lan1.100`. VLANs are referenced like ports anywhere a link is
expected (WAN uplink, LAN member). The model is general: Janus does not
special-case an IPTV VLAN.

One port may carry more than one VLAN. The untagged network on that
port, when there is one, is a LAN member or a WAN uplink. A tagged
VLAN is a LAN member, a WAN uplink, or the multicast stream tag
(§13, D-0086). That tag is not a LAN member and not a WAN uplink.
Nothing requires
`role = "default"` to be untagged, or `role = "iptv"` to be a tag on
that same port. Two ports may carry the two WANs. A DHCP offer does
not create a WAN and does not set a tag.

These options are in the tree. A 1.0 image does not set a WAN VLAN,
`role = "iptv"`, or IGMP proxy (FR-NET-005, FR-NET-020, D-0017).

## 4. WAN

```
janus.network.wans.<name> = {
  uplink   = "wan" | "wan.35" | "lte" | "cafe0";  # port, vlan, wwan or wifi peripheral
  mode     = "dhcp" | "static" | "pppoe" | "wwan" | "wifi";
  role     = "default" | "iptv" | "backup" | "custom";
  metric   = 100;
  dhcp     = { vendorClass, vendorClassHex, clientId, clientIdHex,
               requestOptions, hostname, vendorSpecificHex, sendRelease };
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
  `default`s exist). **`backup`** installs a higher-metric default route.
  It carries traffic in two cases. Lookup skips a lower-metric default
  whose route is `linkdown`, so the next live default, or else this
  backup at its own metric, carries traffic with no promotion. Health
  promotes this backup to metric 50 when every lower-metric default
  still has carrier and its probes have reached the failure count.
  The promotion is `default via <gateway> dev <iface>` when that backup
  route has a gateway, and `default dev <iface>` when it is on-link.
  A `linkdown` default is not a failed probe. A health run that still
  sees it `linkdown` deletes metric 50 and resets that WAN's failure
  count, so the returning carrier is selected at its own metric
  (T-0075).
  An unset metric is 100 plus the WAN index, or 1100 plus the index for
  a backup, so a backup stays above every default (D-0036).
  **`iptv`** installs *no* default route; it exists to receive multicast and
  the carrier's IPTV subnet. `janus.network.igmpProxy` binds it to LANs.
  The player joins on that same role for its own screen (§13).
  `vendorClass` and `vendorClassHex` are exclusive. `vendorSpecificHex`
  is option 125 the client sends. Unset sends none. An offer's option
  125 is not applied. Option 121 and option 249 are not installed.
  **`custom`** installs no default route in the main table. There is no
  `routes` option. A static gateway is still installed in that WAN's
  table. DHCP and PPPoE install no default for this role.
* Every WAN gets its own routing table (`table = 100 + n`) with a rule
  `from <wan-address> lookup <table>` so replies leave the way they came.
  The rule is installed for each IPv4 address and each global IPv6
  address (`2000::/3`). That table holds the connected prefix of the
  WAN, IPv4 and IPv6, so a reply to an on-link neighbour leaves on the
  WAN interface.
  Link-local IPv6 stays on the local table.
* PPPoE runs as `pppd` in a systemd unit; interface name is
  `ppp-<name>`. The unit keeps `nodefaultroute`, so pppd does not install
  a metric-0 route. For `default` and `backup`, `janus-wan-policy` installs
  `default dev ppp-<name>` at this WAN's metric in the main table and the
  same on-link default in table `100 + n` while `ppp-<name>` has an IPv4
  address. `operstate` and an IPv6 address do not count. When that IPv4
  address is gone, the timer removes both routes and
  `default dev ppp-<name> metric 50`, and it does not copy a remaining
  default from that device into the WAN table. `iptv` and `custom` install
  neither. DHCP and static keep their routes in networkd. IPv6CP +
  DHCPv6-PD on the ppp interface is the `passthrough` IPv6 mode.
  `janus-wan-policy` is ordered after `systemd-networkd.service`.
  Its timer is `OnBootSec=10s` and `OnUnitActiveSec=15s`.
  `network-online.target` is not an ordering dependency of this unit.
  That target waits while a managed link with `RequiredForOnline=yes` is
  still in setup state `configuring`. The waiter has no `--any`, and its
  timeout is 120s. `OnUnitActiveSec` starts only after the oneshot has
  run, so a job queued behind the target does not get the 15s repeat.
  The same timer copies a DHCP or static default into the WAN table. A
  lease that arrives after the first pass is copied on the next pass.
  Every pass also copies each `proto kernel scope link` IPv4 prefix and
  each `proto kernel` IPv6 prefix of that WAN into the table, and drops
  a prefix this timer copied on the previous pass after the lease moved.
  `default` and `224.0.0.0/4` stay. A from-address rule whose address
  left is removed on that pass. A missing WAN interface drops the
  prefixes this timer copied, the from-address rules of the previous
  pass, and the default this timer kept in that WAN table (T-0219,
  T-0222). For `default` and `backup`, the
  same pass copies the IPv6 default into the WAN table. PPPoE installs
  that IPv6 default only while a global IPv6 address is present.
  The peer sets `lcp-echo-interval` and `lcp-echo-failure` unless that
  option is null. Unset, they are 10 and 5. Five missed echoes close
  the session, the IPv4 address leaves, and the next policy pass
  deletes the default. `persist` dials again. An interval with no
  failure count sends echoes and does not close the session (T-0076).
  rp-pppoe clamps the MRU to the parent MTU minus 8 before LCP, so an
  unset `mtu` on a 1500-byte parent negotiates 1492. A missing `mtu`
  line in the peer file is not a 1500-byte PPP interface.
  networkd has no `.network` file for `ppp-<name>`. `networkctl`
  reports setup `unmanaged` and operational `routable` while the
  session has a route. The parent has IPv6 link-local only, so its
  operational state is `degraded`. That split stays. `janus status`
  prints `operstate`, which stays `unknown` while the session has an
  IPv4 address, and `session=up`, `session=down`, or `session=absent`
  from that address and the link. A `.network` file for the PPP
  interface would let networkd take the address and the default
  (T-0071, T-0077).
* WAN DNS servers learned via DHCP/PPPoE are recorded to
  `/run/janus/wan/<name>/dns` for the DNS policy layer but are **not**
  installed into `resolv.conf` (FR-DNS-002).
* A DHCP or static default stays in the main table when the carrier
  drops. WAN `.network` files set `ConfigureWithoutCarrier=true`, so
  networkd keeps the lease and the kernel marks the route `linkdown`.
  `net.ipv4.conf.all.ignore_routes_with_linkdown`,
  `net.ipv4.conf.default.ignore_routes_with_linkdown`, and the IPv6
  `all` and `default` keys are 1. Lookup skips a linkdown route and
  leaves it installed. The next live default carries traffic: a
  higher-metric `default`, or else the `backup` at its own metric.
  When the carrier returns, the lower metric is selected again without
  a new lease. A health run that still sees that default `linkdown`
  does not install metric 50. It deletes a metric 50 that is still
  present and resets the failure count. Promotion starts again only
  after the restored link fails its probes while it has carrier
  (T-0075).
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
  route. On a portable board the Ethernet WAN is `default` and this WAN
  is `backup`. While that cable has carrier, its lease keeps the
  lower-metric default (D-0036). When the Ethernet route is `linkdown`,
  lookup skips it and this backup carries traffic.
* **`wwan`** is one `wwan` peripheral (*10* §4.2). The netdev is
  `wwan-<peripheral>`. `qmi` and `mbim` send `apn` before DHCP.
  The Ericsson MBM row `413c:818d` is `ncm` and still sends
  `AT+CGDCONT` and `AT*ENAP` before DHCP (ADR-0038, *10* §4.14).
  That `apn` is letters, digits, `.`, `_`, and `-`. Other `ecm`,
  `ncm`, and `rndis` rows ignore `apn`. `wwan.pin` is 4 to 8 digits.
  The Ericsson row sends it while `AT+CPIN?` answers `SIM PIN`. A
  `qmi` row sends it while the `PIN1 state` line is
  `enabled-not-verified`. `PIN2 state` is not that line (*10* §4.14).
  `wwan.auth` fails evaluation (Q-0093).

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
  zone     = "lan";              # firewall zone. Default is the LAN name.
                                 # The household LAN sets "lan" so it joins
                                 # the lan zone, lan → wan, and lan.forward.
                                 # wan and mgmt are reserved (FR-FW-001).
  proxy    = { mode, rules, defaultTarget, exceptions };  # unset inherits; D-0042
  dns      = { ... };           # same shape as janus.dns; unset inherits
  nat      = { enable = true; hairpin = true; };
  isolation = false;             # bridge port isolation inside this LAN
};
```

Each LAN is a Linux bridge `br-<name>`. Bridging a Wi-Fi AP means the
`hostapd` interface is a bridge member. Static leases feed both DHCP and
local DNS (FR-NET-012).

`br-<name>`, each bridge member, and a port that only carries LAN VLANs
set `RequiredForOnline=no`. A member leaves `ConfigureWithoutCarrier`
unset. Without carrier, networkd assigns no IPv6 link-local address on
that port, and the port stays in setup state `configuring`. A bridge
stays in that state when a static IPv6 address, such as a ULA, remains
tentative. An IPv4-only bridge has `ConfigureWithoutCarrier=true` and
reaches `configured` without carrier. `systemd-networkd-wait-online`
treats `configuring` as busy and ignores a link that is `configured`
and merely offline. These LAN links stay out of that wait in both
cases, so a configured LAN does not mark the router online. A WAN link
keeps the default, so its lease can still hold `network-online.target`.
The waiter is started without `--any`.

`proxy.mode` is `bypass`, `rule-based`, or `proxy-all`. Unset, it is
`janus.proxy.mode`. Unset `proxy.rules`, `defaultTarget`, and `exceptions`
inherit the router values. A set rule list replaces them. `dns` inherits
`janus.dns` the same way. `dns.recursive = false` answers hosts and leases
only. `isolation` is bridge port isolation inside one LAN. It is not the
firewall rule between zones (D-0039, D-0042). The forward chain also
drops a packet that arrives on that LAN bridge and leaves on it, so a
host that sends to the router MAC does not reach another host on the
same isolated LAN (T-0213). A Wi-Fi access point is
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
are its job. On a proxied LAN, a packet to an address this router owns
returns before the proxy mark and before Xray's tproxy (T-0106). A DHCP
discover is UDP/67 to a broadcast address. That address is not local
and not in the private set, so the broadcast returns and dnsmasq
answers it (T-0104). A renew to an address the router owns returns with
the other local traffic. UDP/67 to any other destination stays
intercepted. Lease hostnames are exported for DNS. RA is provided by
networkd (`IPv6SendRA=`) with the prefix from PD or ULA. A LAN in
`janus.dns.listen.lans` is told to use the router when that LAN's zone
is also in `services.dns.zones`: DHCPv4 option 6 carries the LAN's IPv4
address, `ula-only` names the ULA, and `delegated` names the router's
IPv6 link-local (`DNS=_link_local`). The delegated address itself is
assigned at runtime, and an IPv4 literal is not an RDNSS address.

## 7. NAT and port forwarding

* Masquerade: for every `(lan, wan)` pair where `lan.nat.enable` and wan is
  `default|backup|custom`, `oifname <wan> ip saddr <lan-subnet> masquerade`.
  `<wan>` is the link. A WAN with `mode = "wwan"` is `wwan-<peripheral>`,
  the name networkd matches, not the peripheral name (T-0065). IPTV WANs
  masquerade only if that WAN sets `nat = true`.
* Port forwards:

```
janus.firewall.portForwards.<name> = {
  wan = "main"|null(all default WANs); protocol = "tcp"|"udp"|"tcp+udp";
  externalPort = 443 | "60000-61000"; to = { host = "192.168.10.20"; port = 8443; };
  sourceAllow = [ "203.0.113.0/24" ]; hairpin = true;
};
```

generates DNAT in `prerouting`, the accept rule in `forward`, and, if
`hairpin`, the SNAT for LAN-origin hits. The accept matches the same
WAN interfaces as the DNAT and the same `sourceAllow`. A packet from
another zone to that internal host and port follows the zone policies
(FR-FW-002, FR-FW-004, T-0221).

## 8. Firewall (zone model)

```
janus.firewall = {
  zones = { wan = { interfaces = auto(all WANs); input = "drop"; forward = "drop"; };
            lan = { interfaces = auto(LANs with zone=lan); input = "drop"; forward = "accept"; };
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
zone semantics; ICMPv6 essentials (RA/NS/NA/PMTU) and IPv4 error ICMP
are always allowed. Echo-request follows `icmp.zones`.

The default policy list is `lan → wan` accept (FR-FW-002). The
`guest → wan` row above is an extra policy, so a guest LAN can use the
Internet without reaching `lan`. A zone with no policy to `wan`, such as
`iot`, has no WAN path. There is no implicit forward between LAN zones.
`wan → *` stays drop. Assigning `policies` replaces this default list, so
a written list that should keep the owner's Internet includes the
`lan → wan` row.

`zones.<name>.input` is the default for traffic to the router on that
zone's interfaces. `lan` defaults to `input = "drop"`, so LAN-to-router
traffic is the configured services: SSH, DNS, DHCP, ICMP, and any
other service whose zones name `lan` (FR-FW-002, T-0216).
`zones.<name>.forward` is the default for traffic that arrives on one
of those interfaces and leaves on one of those interfaces. `lan`
defaults to `forward = "accept"`, so a packet the router forwards back
onto the same LAN is accepted. `drop` and `reject` are rendered the
same way. Zone-to-zone traffic still needs a policy. Two LANs stay two
zones unless they share a zone name. The household LAN sets
`zone = "lan"`. A LAN whose zone is its own name gets that zone with
`forward = "drop"` until the operator sets it. `wan` and `mgmt` are
reserved zone names: a LAN that sets either fails evaluation
(FR-FW-001, T-0217). Assigning one `zones.<name>` field keeps `wan`,
`lan`, and `mgmt`, and keeps the other fields of that zone (T-0211).
Each LAN zone name that is not one of those three is created with
`input = "drop"` and `forward = "drop"`.

The forward chain runs port-forward accepts before extra `rules` and
`hooks.forwardExtra`, so an extra drop cannot close a port forward
(FR-FW-004, T-0215). Those accepts match the WAN interfaces of that
forward. A `guest → lan` drop still closes a guest packet to the
forwarded host and port (T-0221). Extra rules and `forwardExtra` then
run before the zone forward default and the policies, so a rule can
accept or drop intra-zone traffic that the default would otherwise
decide, and can override a policy (T-0212).

A service may set `protocol` to `tcp` or `udp`. Unset keeps that
service's historical protocol. A service may set `confine = true`. The
port is then accepted on the named zones and dropped on every other
interface, before a zone whose `input` is `accept` can open it. Prometheus uses this, so
`prometheus.zones` is the only path to port 9100. The DNS service
defaults to the zones of the LANs named by `listen.lans`. A LAN is told
to use the router only when that list includes it and its zone is in
`services.dns.zones` (D-0100, T-0226). Assigning `services.dns.zones`
replaces that default. ICMP echo-request is accepted on `icmp.zones`.
Assigning one `services.<name>` keeps the default `ssh`, `dns`, and
`icmp` services (T-0225). Soloist accepts UDP 5353 and the live Connect
TCP port on `janus.soloist.zones` and drops both elsewhere (D-0094,
T-0231).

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

## 10. Multicast / IPTV

`janus.network.igmpProxy = { enable; upstream = "iptv"; downstream = [ "lan" ]; }`
runs `igmpproxy` and opens the forward rules toward those LANs. `upstream`
is a WAN name. `downstream` names LANs. False adds no unit. The
daemon is IPv4. MLD is not this proxy (Q-0086). The WAN's
`dhcp.requestOptions` lists numbers to ask for. The payload that comes
back is not applied. Serving an option in a LAN offer, including option
125 so a carrier STB learns a VLAN, is not this proxy (Q-0075).

This proxy is the router. The player joins on the same `iptv` role for
its own screen and may run beside the proxy (§13).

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

## 13. Player and the same network

The player is `janus.setTop` on the router image (D-0082, UC-27,
FR-STB-002). It adds no WAN and no LAN. One Ethernet may carry an
untagged household LAN and a tagged uplink. The player options are
*08* §1i. They are in the tree. The player is embedded and stays off
unless `player.enable` is true. It plays a generated local file
(Q-0089).
1.0 leaves the switches off. WAN VLAN and IGMP proxy toward LANs stay
§3, §4, and §10.

`role = "iptv"` is the optional carrier upstream, on a VLAN the
operator writes, with its own DHCP or static address and no default
route. A default route on that WAN fails evaluation. A lease fills
only that WAN. Nothing else in the offer is applied. Option 125 on an
internet offer does not create the `iptv` WAN and does not set a tag.
That offer is how a carrier's own box is triggered. This host does not
implement that trigger. The `iptv` WAN's name servers are not the host
resolvers. With the proxy on, WAN DNS stays out of `resolv.conf`
(FR-DNS-002).

Option 60, option 12, option 61, and a client-sent option 125 are the
DHCP fields of the WAN (§4). Unset means the option is absent. There is
no built-in vendor class. `requestOptions` lists numbers to ask for.
The payload that comes back is not applied. These four stay because a
carrier DHCP server may admit the discover only when they are present.
A household lease does not need them.

SSH stays on LAN and `mgmt` when a LAN exists. With the player on and
no LAN, SSH is accepted on the `default` WAN. The `iptv` WAN does not
accept management.

Multicast for the player is a join (D-0086). `enable` defaults to
false. True requires `version` `v2` or `v3` and names the WAN that
sends the join. `vlan` unset uses that WAN's tag. A VLAN name is the
tag on the stream and may differ from the WAN. That VLAN is not another
WAN. It does not take DHCP, and it is not given the WAN address.
`igmpproxy` resolves its interface from that address, so a second
local copy would move the proxy onto the tag (T-0113). The kernel
sends IGMP from the first address on the output device and does not
read the route for that protocol. Link-local stays off. While the
upstream address exists, filter postrouting after the nat hook sets
source `0.0.0.0` on the tag to that address on every packet. Source
NAT is not used, because the nat hook would keep the first address
(T-0114). When the address is gone, that set is removed and source
`0.0.0.0` to `224.0.0.0/4` on the join interface is dropped in the
same hook. The tag route is table `3000 + index`, selected by
`to 224.0.0.0/4 oif <tag>` at priority `8000 + index`, and the service
installs it only while the address exists. `ManageForeignRoutes=no`
on that link, so networkd does not drop the route early and does not
put it back (T-0112, T-0113). The route is not in the main table and
not in the WAN table. The WAN network file owns `224.0.0.0/4` via the
WAN interface in the WAN table, so the proxy stays on the WAN.
`ppp-<name>` has no networkd file; the service installs
`224.0.0.0/4 dev ppp-<name>` in the WAN table while that address
exists and removes a tag route from that table. The service sets the IGMP
version and retries until the interface and an address exist, then
keeps reapplying. No group is configuration. The stream membership is the
program that opens the address. The embedded player opens a generated
local file, not a carrier address (Q-0089). IGMP proxy toward other hosts may be on beside the join.
Input accepts IGMP, and UDP to `224.0.0.0/4` except `224.0.0.0/24` and
`239.255.255.250`, on the join interface.

`registration.protocol` defaults to `none` and then sends nothing.
`eds` is subscriber authentication: the URL, the service account, and
the service password (D-0083). The HTTP exchange is not specified, so
`eds` fails evaluation until it is. The channel list is a result of
that exchange, not a configuration field (D-0084). Registration does
not choose a VLAN and does not install a route. Option 60 stays on the
WAN. It is not this protocol. The player does not contact a carrier
management server, does not send a heartbeat, and does not upload a
viewing log. IPTV NTP addresses are time servers an operator may write
under `janus.system.ntp.servers`. They are not a register protocol.

The same options cover a board that only sits on a LAN: one `default`
WAN, no `iptv` WAN, multicast off. They also cover a line that splits
internet DHCP from a second VLAN with its own DHCP, plus an optional
multicast tag, and a board that serves an untagged LAN while the
uplink is tagged. Shanghai Unicom, measured 2026-12-05, is one example
and not a default. `home` was untagged DHCP from the home router, and
that path played. The `iptv` WAN transmits VLAN 85. The ONT on that
line rewrites 85 to WAN 44. The multicast tag is 40. Addressing on
VLAN 85 is DHCP. Option 125 in the LAN offer carried VLAN 85, and the
bytes ahead of that sub-option are not a constant. The host does not
read them. Option 60, when the operator sets it on the `iptv` WAN, is
the vendor class on the discover toward the carrier. A replay of an
old value is not a built-in string. An untagged household LAN, a guest
VLAN, and an IoT VLAN stay UC-03 and may run on the same board.
