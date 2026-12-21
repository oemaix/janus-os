# 04 — System Architecture

| Field | Value |
|-------|-------|
| Status | Draft |
| Version | 0.1.0 |
| Last updated | 2026-12-21 |

## 1. Architectural drivers

1. **Build/run separation** (G3, C-001): everything that needs compilers or
   unrestricted network lives on the build host; the Board only executes.
2. **Immutability** (G2, G3): read-only root and store; one small rw state
   partition.
3. **Router vocabulary** (G1): a thin, opinionated option layer (`janus.*`)
   that *lowers* into standard NixOS mechanisms rather than reinventing them.
4. **Engine neutrality** (G4): circumvention configuration is expressed
   once and rendered for sing-box or Xray.
5. **Slimness** (G5): systemd-networkd + nftables + one proxy engine + one
   DNS path; nothing else by default.

## 2. Layered view

```
┌────────────────────────────────────────────────────────────────────────┐
│  User configuration        configuration.nix  (janus.* + raw NixOS)    │
├────────────────────────────────────────────────────────────────────────┤
│  Janus option layer        modules/janus/*  — types, defaults,          │
│                            assertions, documentation                    │
├────────────────────────────────────────────────────────────────────────┤
│  Lowering layer            renders janus.* into:                        │
│    network   → systemd.network (netdev/network/link), pppd, udhcpc/    │
│                networkd DHCP client, dnsmasq (DHCPv4), networkd RA        │
│    firewall  → networking.nftables ruleset (zones, NAT, tproxy/tun)     │
│    proxy     → engine config JSON (sing-box | xray) + rule-sets         │
│    dns       → engine DNS section (+ optional local forwarder)          │
│    storage   → fileSystems, custom image builder (*09* §6)              │
│    hardware  → board profile, kernel, firmware, udev, usb_modeswitch    │
│    monitoring→ nftables counters, vnstat/softflowd, exporters           │
│    access    → openssh, users, janus CLI                                │
├────────────────────────────────────────────────────────────────────────┤
│  NixOS base                systemd, networkd, nftables, kernel, initrd  │
├────────────────────────────────────────────────────────────────────────┤
│  Board profile             kernel/DTB/firmware/u-boot, boot layout      │
└────────────────────────────────────────────────────────────────────────┘
```

## 3. Component view

### 3.1 Build host components

| Component | Responsibility |
|-----------|----------------|
| `flake.nix` | Inputs (nixpkgs pinned, janus-os), outputs (`nixosModules`, `nixosConfigurations`, `images`, `templates`, `checks`). |
| `lib.mkRouter` | Helper that turns `{ board, modules }` into a `nixosConfiguration` plus an image derivation. The player is `janus.setTop` on this same image (D-0082). There is no second constructor. |
| **Subscription snapshotter** | Fixed-output or impure derivation that fetches configured subscription URLs at build time, normalizes them to Janus node JSON, and embeds the snapshot. Pinning by hash is optional (FR-BLD-006). |
| **Geo data fetcher** | Fetches GeoIP/GeoSite in the engine's native format (`.srs` for sing-box, `.dat` for Xray) plus a Janus-normalized domain list for DNS. |
| **Node normalizer** | Janet program that parses share links / Clash YAML / sing-box JSON into a canonical node schema; also evaluates matchers (regex, glob, PEG) to compute label membership at build time and to validate PEG syntax. |
| **Engine renderer** | Janet renders the engine configuration from the canonical model. Two backends. A setting the engine cannot express raises an assertion. A subscription protocol it cannot speak is ADR-0029. Transports xray 26 removed are ADR-0031. sing-box `h2` and `h3` are ADR-0032. Other transports sing-box 1.14 cannot speak are ADR-0033. mKCP header and seed are ADR-0034. gRPC `multi` is ADR-0035. A QUIC header and key are ADR-0036. XHTTP mode and extra are ADR-0037. |
| **Image builder** | Creates the partition table and file systems (mkfs.f2fs + sload.f2fs, mkfs.vfat + mcopy), installs board firmware/U-Boot at required offsets, writes the image. |
| **Checks** | Evaluation tests, renderer golden tests, VM boot tests for x86_64 test target, board build tests. |

### 3.2 Runtime components (on the Board)

| Component | Implementation | Notes |
|-----------|----------------|-------|
| Init / service manager | systemd (initrd and main) | NixOS 26.11 has no scripted initrd. Do not set `boot.initrd.systemd.enable`. Initrd units still order the mounts, the state fsck, and the `/etc` overlay. |
| Network | systemd-networkd | Bridges, VLANs, DHCP client, static, RA/PD client. |
| PPPoE | pppd (`rp-pppoe` plugin) | Managed by a systemd unit per PPPoE WAN; publishes state to `/run/janus/wan/<name>`. |
| WWAN | `usb_modeswitch` + networkd for Ethernet modes; `qmicli` / `mbimcli` for QMI and MBIM; AT dial then DHCP for the Ericsson MBM row | ADR-0015 and ADR-0038. ModemManager is not used. |
| DHCPv4 server, RA | dnsmasq (DHCP only); networkd RA | ADR-0009. Leases persisted on the state partition. |
| Firewall / NAT | nftables | Single ruleset generated from zones, rules, forwards, tproxy/tun redirection. |
| Proxy engine | sing-box (default) or Xray | `janus-engine` runs as `janus-engine` with `CAP_NET_ADMIN`, `CAP_NET_BIND_SERVICE`, and `CAP_NET_RAW`. A root oneshot renders the configuration, because that step reads secret files. TUN or TPROXY inbound. |
| DNS | Engine's DNS server (sing-box: built-in; Xray: built-in) exposed on LAN; optional local forwarder for hosts/static leases | Avoids a second resolver daemon where possible. |
| Data refresh | `janus-proxy-refresh-<name>`, `janus-geodata-refresh` | Fetch via engine SOCKS inbound, validate, atomic rename, `systemctl restart`. The subscription template is `janus-proxy-refresh@.service`. |
| Monitoring | nftables named counters; `vnstat` for history; optional `softflowd` (IPFIX); optional `prometheus-node-exporter` | Data under `/var/lib/janus/monitoring`. |
| Remote access | Tailscale. Optional WireGuard to a user endpoint | `tailscale0` (and any `wg` interface) joins the `mgmt` zone. SSH only, unless routes or an exit node are set. |
| Management | OpenSSH; `janus` CLI (shell + Janet) | CLI is the operator UI. |
| Maintenance page | `janus-web` (Janet) behind stunnel | Optional. Pages and routes are *20*. Off unless `janus.access.web.enable` is set. |
| HMI | `janus-hmi` daemon | Renders the pages in *15* from the framebuffer size; control events map onto the capabilities in *15*. |
| Power | `janus-power` | INA219 readings in `janus status`. Early cutoff while the cell is discharging (*10* §4.5). |

Spotify Soloist, Bluetooth audio output, CPU speech, the Ara240
and Hailo-10H HTTP services, and the USB print server are after 1.0
(*13*, D-0056, D-0062, D-0093).
`janus.edge` is the namespace for the shared listener and for CPU speech.
`janus.edge.llm` is the later language-model name and is not an option
yet. Speech and that later face share `janus.edge.api`. That listener
is not the maintenance page. Soloist, audio, and Bluetooth stay outside
the namespace.

Playback is on this same image and stays off unless the operator turns
it on (D-0082, UC-27). `janus.setTop` holds the player and the local
multicast join. LAN, NAT, the DHCP server, and the proxy stay available
beside it. The options are in the tree (*08* §1i). A 1.0 image leaves
the switches off.

The print server is in the module tree (D-0093, UC-28). `janus.print`
publishes queues through Avahi on the share-zone interfaces and on
loopback (T-0189). The unit starts on the immutable `/etc` (T-0238).
The USB device is a peripheral of class
`printer`. A 1.0 image leaves the switch off. The bench has not printed
(*24*).

## 4. Data model (canonical)

The proxy subsystem is engine-neutral because everything is first mapped to a
canonical model in Nix (and mirrored in JSON for Janet tools):

```
Node        { id, name, source: subscription:<name> | manual,
              protocol: vless|trojan|shadowsocks|…, server, port,
              tls: { enabled, sni, alpn, utls, reality:{publicKey, shortId} },
              flow: xtls-rprx-vision | null,
              transport: tcp|ws|grpc|http-upgrade|…,
              credentials: {…}, plugin: { name, options } }

Rule        { match: { domains, domainSuffix, geosite, ipCidr, geoip, port,
                       protocol, sourceLan, sourceIp },
              one of: target direct|block, labels selector, failover }

DnsPolicy   { domesticResolver, remoteResolver, carrierResolvers: never|
              fallback-only|domestic-only, encryption: prefer|require,
              fakeIp: { enabled, range, exclude }, domesticDomains: [set…],
              bootstrap: [ip…], recursive: bool }

LanPolicy   { mode: bypass|rule-based|proxy-all,
              rules: [Rule], defaultTarget, exceptions: [Rule],
              dns: DnsPolicy }
```

Each LAN has a `LanPolicy`. Unset fields inherit the router policy
(D-0042). `bootstrap` is IP literals, not a build-time lookup (D-0040).
Renderers consume this model. A setting or a manual node the target
engine cannot express is an evaluation-time assertion, not a silent drop.
A subscription node whose protocol that engine cannot speak is omitted
from that render and from the labels written with it. The render fails
when that omission would send a selector `direct` that still had members
in the full list (ADR-0029). xray 26 omits transport `http`, `h2`, `h3`,
and `quic` on the same terms (ADR-0031). sing-box renders `h2` as `http`
and omits `h3` (ADR-0032). sing-box renders `websocket` as `ws` and omits `xhttp`, `splithttp`, `kcp`, and `mkcp` (ADR-0033). xray omits a `kcp` or `mkcp` node that sets a seed or a header other than `none` (ADR-0034). sing-box omits a gRPC node whose mode is `multi`; xray writes `multiMode` (ADR-0035). sing-box omits a `quic` node that sets a key or a header other than `none` (ADR-0036). xray writes an XHTTP mode and a JSON `extra` object, and omits any other mode or a value that is not an object (ADR-0037). sing-box renders D-0037
through D-0042 per LAN, plus ECS and the DNS cache. xray 26 has one DNS
module, so LANs that do not share a DNS policy fail evaluation. Which
engine to keep is *07* §2.1.

The diagram above is the model the modules implement. `Group` and a
`group:` target are not options. ADR-0027 and ADR-0028 replace membership
with labels on nodes. A rule sets one of `target` (`direct` or `block`),
`labels` (one selector), and `failover` (*07* §4, §11). `domains` are
exact names, `ipCidr` is destination prefixes, and `sourceIp` is source
addresses. `janus.proxy.groups` and `janus.proxy.groupsAuto` fail
evaluation.

## 5. Key runtime flows

### 5.1 Boot

1. Board firmware → U-Boot, Raspberry Pi firmware, or Limine (Yanyu
   legacy BIOS; Intel NUC D54250WYK legacy BIOS and UEFI) → kernel +
   initrd from the read-only boot partition.
2. systemd-initrd: mounts `/` (ro), `/nix` (ro); `fsck.f2fs -a` + mount
   `/var` (state, rw). A full check runs only on the maintenance reboot
   when `janus.system.reboot.fsck` is set. That unit stops after 30 minutes,
   including the partuuid waits (D-0049). Mounts tmpfs `/run`,
   `/tmp`; sets up `/etc` as the immutable overlay
   (lower = store-generated `/etc`, no writable upper; ADR-0039).
   `machine-id` is bind-mounted from `/var/lib/janus/etc`. SSH host keys
   stay under `/var/lib/janus/etc/ssh`, and sshd reads that path (*11* §4.3).
3. Seed check: if `/var/lib/janus` is empty or fails validation, copy the
   embedded snapshot (subscriptions, Geo data) from the store.
4. networkd brings up ports, bridges, VLANs, WANs; PPPoE units start.
5. nftables ruleset loads (before any WAN is up — default-deny from the
   start).
6. Engine starts with generated config + data files; DNS begins answering.
7. DHCP server, RA start; refresh timers armed; monitoring starts.
8. Remote-access tunnel dials out once a WAN has a default route.

### 5.2 Packet path (rule-based mode)

```
LAN host → bridge → nftables prerouting:
   DNS (udp/tcp 53) → redirect to engine DNS
   an address this router owns → local service
   DHCP discover (udp 67 to a broadcast, including 255.255.255.255) → dnsmasq
   marked "proxied LAN" traffic → TPROXY/TUN → engine
       engine: match rules → selector → node → WAN (via engine's bound
       interface / fwmark-based routing table that bypasses TUN)
   else → forward → nftables zone rules → SNAT → WAN
```

Return traffic and IPv6 follow identical rules; engine outbound traffic is
marked so it is never re-intercepted.

### 5.3 Subscription refresh

```
timer → janus-proxy-refresh-<name>:
   fetch via engine SOCKS (or direct if policy says so) with timeout
   → normalize (Janet) → validate schema & minimum node count
   → write tmp → fsync → rename into /var/lib/janus/subscriptions/<name>.json
→ re-render engine config (runtime renderer, Janet)
→ systemctl restart janus-engine
→ on restart failure: restore the previous subscription file and engine
   config, try the restart again, and log
```

### 5.4 Configuration change

```
edit configuration.nix on build host → nix build (.#images.<host> or
.#nixosConfigurations.<host>) → deploy (flash | remote closure push)
```

The Board never evaluates Nix for configuration changes.

## 6. Module structure (repository layout)

```
janus-os/
├── flake.nix
├── lib/                      mkRouter, types, helpers
├── modules/
│   ├── janus/
│   │   ├── default.nix       imports + top-level assertions
│   │   ├── hardware/         board option, peripherals
│   │   ├── storage/          partitions, mounts, etc-overlay, seed
│   │   ├── network/          ports, wan, lan, vlan, ipv6, dhcp, igmp
│   │   ├── firewall/         zones, rules, nat, hooks
│   │   ├── proxy/            engine, nodes, subscriptions, labels, rules
│   │   ├── dns/              policy
│   │   ├── monitoring/
│   │   ├── hmi/              status panel
│   │   ├── power/            battery readings and cutoff
│   │   ├── remote-access/
│   │   ├── access/           ssh, cli, maintenance page
│   │   ├── system/           hostname, time, journald limits
│   │   └── debug.nix         bench switches, default off
│   └── boards/               one profile per board
├── pkgs/                     janus-cli, janus-tools (Janet), image builder,
│                             renderers, pinned engines if nixpkgs lags
├── janet/                    node normalizer, matchers, runtime renderer, panel, maintenance page
├── templates/default/        flake.nix + configuration.nix for users
├── tests/                    eval tests, golden files, VM tests
└── docs/
```

## 7. Cross-cutting concerns

* **Assertions and warnings** are the primary UX for configuration errors;
  messages name the offending option path and how to fix it.
* **Secrets:** inline values end up world-readable in `/nix/store`. The
  alternative `*.file` options point to files on the state partition
  (`/var/lib/janus/secrets/`), provisioned once over SSH. See *11 — Security*.
* **Logging:** journald with volatile storage by default; optional persistent
  journal with strict `SystemMaxUse`.
* **Time:** routers often boot without RTC; `systemd-timesyncd` via tunnel-
  aware NTP; engine TLS start is gated on time sync when REALITY/TLS is used
  (with a bounded wait).
* **Observability of the build:** every image embeds `/etc/janus/build.json`
  (flake revision, nixpkgs revision, `configRevision` of the private
  repo, board, subscription snapshot hashes, build date).

## 8. Technology choices (summary, see ADRs)

| Concern | Choice | ADR |
|---------|--------|-----|
| Base OS | NixOS stable, flakes | 0001 |
| Deployment model | Image-based, no on-device Nix; hot overrides for day-to-day edits | 0002, 0017 |
| Secrets | sops-nix + age, one key per router, build host encrypts only | 0014, 0022, 0023 |
| DNS policy | Inside the proxy engine, with a leak/poison check | 0019 |
| User repo | Local git required; remote optional; many hosts per repo | 0018, 0021 |
| Storage | One partition per FS, f2fs, ro root/store; `/etc` overlay with no writable upper | 0003, 0039 |
| Network stack | systemd-networkd + nftables (not NetworkManager) | 0004 |
| Config surface | `janus.*` lowering to NixOS | 0005 |
| Proxy engine | Canonical model; sing-box default, Xray optional | 0006 |
| Management | SSH key-only, `janus` CLI | 0007 |
| Scripting | Janet for matchers and data tooling | 0008, 0020 |
