# SPDX-License-Identifier: Apache-2.0
# janus.network option types and structural assertions. docs/06, docs/08 §4.
{
  config,
  lib,
  options,
  ...
}: let
  inherit (lib) mkOption types;
  outer = config;
  cfg = config.janus.network;

  ipv4ToInt = addr: let
    p = lib.splitString "." addr;
  in
    if builtins.length p != 4
    then null
    else lib.foldl' (acc: o: acc * 256 + lib.toInt o) 0 p;

  shift = n:
    if n <= 0
    then 1
    else 2 * (shift (n - 1));

  prefixMask = prefix: let
    host = 32 - prefix;
  in
    (shift prefix - 1) * (shift host);

  overlap = a: b: let
    shorter =
      if a.prefix < b.prefix
      then a
      else b;
    mask = prefixMask shorter.prefix;
  in
    builtins.bitAnd a.ip mask == builtins.bitAnd b.ip mask;

  lanSubnet = lan: let
    ip = ipv4ToInt lan.address;
  in
    if ip == null
    then null
    else {
      inherit ip;
      inherit (lan) prefixLength;
      prefix = lan.prefixLength;
    };

  linkNames =
    lib.attrNames cfg.ports
    ++ lib.attrNames cfg.vlans
    ++ lib.attrNames cfg.wifi
    ++ lib.attrNames config.janus.hardware.peripherals
    ++ lib.mapAttrsToList (n: v: "${v.port}.${toString v.id}") cfg.vlans
    ++ map (n: "port:${n}") (lib.attrNames cfg.ports)
    ++ map (n: "vlan:${n}") (lib.attrNames cfg.vlans);

  known = name: lib.elem name linkNames;
  vlanKey = name: let
    hit = lib.findFirst (
      n: n == name || "${cfg.vlans.${n}.port}.${toString cfg.vlans.${n}.id}" == name
    ) null (lib.attrNames cfg.vlans);
  in
    if hit != null
    then "vlan:${hit}"
    else "link:${name}";
  hexOk = s:
    s == null
    || (
      builtins.match "[0-9A-Fa-f][0-9A-Fa-f]([0-9A-Fa-f][0-9A-Fa-f])*" s != null
      && lib.stringLength s <= 510
    );
  dhcpClient = mode: mode == "dhcp" || mode == "wwan" || mode == "wifi";
in {
  imports = [./lower.nix ./wifi.nix ./station.nix ./wwan.nix ./health.nix];

  options.janus.network = {
    ports = mkOption {
      type = types.attrsOf (types.submodule {
        options = {
          device = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Kernel interface name from the board profile, such as eth0.";
          };
          match = mkOption {
            type = types.attrs;
            default = {};
            description = "Stable match (MAC, path, or USB id) when the kernel name is not stable.";
          };
          mtu = mkOption {
            type = types.nullOr types.int;
            default = null;
            description = "Interface MTU. Null keeps the driver default.";
          };
          macAddress = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Override or clone a MAC address.";
          };
        };
      });
      default = {};
      description = "Physical ports by stable name. docs/06 §2.";
    };

    vlans = mkOption {
      type = types.attrsOf (types.submodule {
        options = {
          port = mkOption {
            type = types.str;
            description = "Parent port name.";
          };
          id = mkOption {
            type = types.ints.between 1 4094;
            description = "802.1Q VLAN id.";
          };
        };
      });
      default = {};
      description = "Named VLANs. A member may also use port.id. docs/06 §3.";
    };

    wans = mkOption {
      type = types.attrsOf (types.submodule ({
        name,
        config,
        ...
      }: {
        options = {
          uplink = mkOption {
            type = types.str;
            description = "Port, VLAN, or peripheral this WAN attaches to.";
          };
          mode = mkOption {
            type = types.enum ["dhcp" "static" "pppoe" "wwan" "wifi"];
            description = "Addressing mode. wifi is a WPA2 station, then the same DHCP client as dhcp.";
          };
          role = mkOption {
            type = types.enum ["default" "backup" "custom" "iptv"];
            default = "default";
            description = "Routing role. iptv installs no default route. It is the optional second upstream. docs/06 §4.";
          };
          metric = mkOption {
            type = types.nullOr types.int;
            default = null;
            description = "Route metric. Null assigns 100 plus the WAN index, or 1100 plus the index when role is backup.";
          };
          dhcp = mkOption {
            type = types.submodule {
              options = {
                vendorClass = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "Option 60 as text. Unset sends none. Exclusive with vendorClassHex.";
                };
                vendorClassHex = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "Option 60 as hex bytes. Unset sends none. Exclusive with vendorClass.";
                };
                clientId = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "Option 61 as text. Unset sends none. Exclusive with clientIdHex.";
                };
                clientIdHex = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "Option 61 as hex bytes. Unset sends none. Exclusive with clientId.";
                };
                requestOptions = mkOption {
                  type = types.listOf (types.ints.between 1 254);
                  default = [];
                  description = "Option numbers to ask for. The payload that comes back is not applied.";
                };
                hostname = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "Option 12. Unset sends none.";
                };
                vendorSpecificHex = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "Option 125 the client sends. Unset sends none. An offer's option 125 is not applied.";
                };
                sendRelease = mkOption {
                  type = types.bool;
                  default = true;
                  description = "Send DHCPRELEASE when the WAN stops.";
                };
              };
            };
            default = {};
            description = "DHCP client options.";
          };
          static = mkOption {
            type = types.submodule {
              options = {
                address = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "Static IPv4 address.";
                };
                prefixLength = mkOption {
                  type = types.ints.between 0 32;
                  default = 24;
                  description = "Prefix length.";
                };
                gateway = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "IPv4 gateway.";
                };
                dns = mkOption {
                  type = types.listOf types.str;
                  default = [];
                  description = "DNS servers learned as data, not installed into resolv.conf.";
                };
              };
            };
            default = {};
            description = "Static addressing.";
          };
          pppoe = mkOption {
            type = types.submodule {
              options = {
                username = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "PPPoE username.";
                };
                password = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "Inline password. Requires janus.security.allowInlineSecrets.";
                };
                passwordFile = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "Password file created on the board.";
                };
                passwordSecret = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = ''
                    sops secret name. The decrypted file is YAML with `username` and
                    `password` keys. The age key is `/var/lib/janus/secrets/age.key`.
                  '';
                };
                serviceName = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "PPPoE service name.";
                };
                mtu = mkOption {
                  type = types.nullOr types.int;
                  default = null;
                  description = "PPPoE MTU.";
                };
                mru = mkOption {
                  type = types.nullOr types.int;
                  default = null;
                  description = "PPPoE MRU.";
                };
                lcpEchoInterval = mkOption {
                  type = types.nullOr types.int;
                  default = 10;
                  description = "LCP echo interval in seconds. Null omits the option. Unset is 10. Echoes without lcpEchoFailure do not drop the session.";
                };
                lcpEchoFailure = mkOption {
                  type = types.nullOr types.int;
                  default = 5;
                  description = "Unanswered LCP echoes before the session is dropped. Null omits the option. Unset is 5.";
                };
                ipv6 = mkOption {
                  type = types.bool;
                  default = false;
                  description = "Enable IPv6CP.";
                };
              };
            };
            default = {};
            description = "PPPoE settings.";
          };
          wwan = mkOption {
            type = types.submodule {
              options = {
                peripheral = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "Name of the wwan peripheral.";
                };
                apn = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "APN. Used for qmi, mbim, and the Ericsson MBM row 413c:818d. Other Ethernet modes ignore it.";
                };
                pin = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "SIM PIN, 4 to 8 digits. Sent on the Ericsson MBM row when AT+CPIN? answers SIM PIN, and on qmi when the PIN1 state line is enabled-not-verified. A PIN2 state is not that check. mbim has no PIN command in this tree. Requires janus.security.allowInlineSecrets.";
                };
                auth = mkOption {
                  type = types.nullOr types.str;
                  default = null;
                  description = "Unset. A set value fails evaluation. No username, password, or protocol is defined.";
                };
              };
            };
            default = {};
            description = "WWAN uplink. Ethernet modes are DHCP clients, except the Ericsson MBM row, which dials before DHCP. QMI and MBIM connect before networkd.";
          };
          wifi = mkOption {
            type = types.submodule {
              options.networks = mkOption {
                type = types.listOf (types.submodule {
                  options = {
                    ssid = mkOption {
                      type = types.str;
                      description = "SSID. Not a secret.";
                    };
                    passphrase = mkOption {
                      type = types.nullOr types.str;
                      default = null;
                      description = "Inline passphrase. Requires janus.security.allowInlineSecrets. Open networks are after 1.0.";
                    };
                    passphraseFile = mkOption {
                      type = types.nullOr types.str;
                      default = null;
                      description = "Passphrase file. One line, the passphrase.";
                    };
                    passphraseSecret = mkOption {
                      type = types.nullOr types.str;
                      default = null;
                      description = "sops secret name. The decrypted file is one line, the passphrase.";
                    };
                    priority = mkOption {
                      type = types.int;
                      default = 0;
                      description = "Higher values are tried first. Unset is 0.";
                    };
                  };
                });
                default = [];
                description = "Known WPA2-PSK networks. docs/06 §11.";
              };
            };
            default = {};
            description = "Station networks for mode = wifi. docs/06 §4 and §11.";
          };
          ipv6.mode = mkOption {
            type = types.enum ["disabled" "slaac" "dhcpv6-pd" "static" "passthrough"];
            default = "disabled";
            description = "IPv6 mode on this WAN.";
          };
          ipv6.prefixDelegationHint = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Optional prefix hint for DHCPv6-PD.";
          };
          healthCheck.enable = mkOption {
            type = types.bool;
            default = false;
            description = "Probe this WAN. Defaults on for a backup WAN and when more than one default WAN exists.";
          };
          healthCheck.targets = mkOption {
            type = types.listOf types.str;
            default = [];
            description = "Probe targets.";
          };
          healthCheck.interval = mkOption {
            type = types.str;
            default = "10s";
            description = "Probe interval.";
          };
          healthCheck.failures = mkOption {
            type = types.int;
            default = 3;
            description = "Consecutive failures before the WAN is marked down.";
          };
          macAddress = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "MAC clone for a carrier lock.";
          };
          nat = mkOption {
            type = types.bool;
            default = false;
            description = "Masquerade LAN traffic out this WAN. Read when role is iptv. Other roles masquerade when the LAN asks. docs/06 §7.";
          };
        };
        config = lib.mkIf (config.role == "backup" || (config.role == "default" && outer.janus.network.internal.multipleDefaults)) {
          healthCheck.enable = lib.mkDefault true;
          healthCheck.targets = lib.mkDefault ["1.1.1.1" "9.9.9.9"];
        };
      }));
      default = {};
      description = "WAN uplinks. docs/06 §4.";
    };

    internal.multipleDefaults = mkOption {
      type = types.bool;
      internal = true;
      default = false;
      description = "True when more than one WAN has role default.";
    };

    lans = mkOption {
      type = types.attrsOf (types.submodule ({
        name,
        config,
        ...
      }: {
        options = {
          members = mkOption {
            type = types.listOf types.str;
            description = "Ports, VLANs, or Wi-Fi APs in this bridge.";
          };
          address = mkOption {
            type = types.str;
            description = "LAN IPv4 address.";
          };
          prefixLength = mkOption {
            type = types.ints.between 0 32;
            description = "LAN prefix length.";
          };
          domain = mkOption {
            type = types.str;
            default = "lan";
            description = "DNS domain for this LAN.";
          };
          dhcp.enable = mkOption {
            type = types.bool;
            default = true;
            description = "DHCPv4 server.";
          };
          dhcp.rangeStart = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "First address of the pool. Null uses the .100 address.";
          };
          dhcp.rangeEnd = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Last address of the pool. Null uses the .199 address.";
          };
          dhcp.leaseTime = mkOption {
            type = types.str;
            default = "12h";
            description = "DHCP lease time.";
          };
          dhcp.staticLeases = mkOption {
            type = types.attrsOf (types.submodule {
              options = {
                mac = mkOption {
                  type = types.str;
                  description = "Client MAC.";
                };
                ip = mkOption {
                  type = types.str;
                  description = "Reserved address.";
                };
              };
            });
            default = {};
            description = "Static leases by hostname.";
          };
          ipv6.mode = mkOption {
            type = types.enum ["disabled" "ula-only" "delegated"];
            default = "disabled";
            defaultText = "delegated when this LAN's proxy.mode is bypass, otherwise disabled";
            description = "LAN IPv6. docs/06 §9.";
          };
          ipv6.ula = mkOption {
            type = types.str;
            default = "auto";
            description = "ULA prefix for ula-only, or auto for a stable prefix.";
          };
          zone = mkOption {
            type = types.str;
            default = name;
            description = "Firewall zone. Defaults to the LAN name.";
          };
          proxy.mode = mkOption {
            type = types.nullOr (types.enum ["bypass" "rule-based" "proxy-all"]);
            default = null;
            description = "Traffic mode for this LAN. Null inherits janus.proxy.mode.";
          };
          proxy.rules = mkOption {
            type = types.nullOr (types.listOf types.attrs);
            default = null;
            description = "Routing rules for this LAN. Null inherits janus.proxy.rules. A list replaces that list.";
          };
          proxy.defaultTarget = mkOption {
            type = types.nullOr (types.either types.str (types.attrsOf types.anything));
            default = null;
            description = "Selector, direct, or block when no rule matches. Null inherits janus.proxy.defaultTarget.";
          };
          proxy.exceptions = mkOption {
            type = types.nullOr (types.listOf types.str);
            default = null;
            description = "proxy-all exceptions that stay direct. Null inherits janus.proxy.exceptions.";
          };
          dns.recursive = mkOption {
            type = types.nullOr types.bool;
            default = null;
            description = "Null inherits janus.dns.recursive. False answers only hosts and static leases.";
          };
          dns.domestic.resolvers = mkOption {
            type = types.nullOr (types.listOf types.str);
            default = null;
            description = "Null inherits janus.dns.domestic.resolvers.";
          };
          dns.domestic.domains = mkOption {
            type = types.nullOr (types.listOf types.str);
            default = null;
            description = "Null inherits janus.dns.domestic.domains.";
          };
          dns.remote.resolvers = mkOption {
            type = types.nullOr (types.listOf types.str);
            default = null;
            description = "Null inherits janus.dns.remote.resolvers. Setting this on a bypass LAN fails evaluation.";
          };
          dns.remote.via = mkOption {
            type = types.nullOr (types.enum ["tunnel" "direct"]);
            default = null;
            description = "Null inherits janus.dns.remote.via.";
          };
          dns.fakeIp.enable = mkOption {
            type = types.nullOr (types.either types.bool (types.enum ["auto"]));
            default = null;
            description = "Null inherits janus.dns.fakeIp.enable. True on a bypass LAN fails evaluation.";
          };
          dns.fakeIp.v4Range = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Null inherits janus.dns.fakeIp.v4Range.";
          };
          dns.fakeIp.v6Range = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Null inherits janus.dns.fakeIp.v6Range.";
          };
          dns.fakeIp.exclude = mkOption {
            type = types.nullOr (types.listOf types.str);
            default = null;
            description = "Null inherits janus.dns.fakeIp.exclude.";
          };
          dns.ipv6Answers = mkOption {
            type = types.nullOr (types.enum ["keep" "strip-for-proxied" "strip-all"]);
            default = null;
            description = "Null inherits janus.dns.ipv6Answers.";
          };
          dns.hosts = mkOption {
            type = types.nullOr (types.attrsOf types.str);
            default = null;
            description = "Null inherits janus.dns.hosts. A set is merged over the inherited hosts.";
          };
          dns.forwarders = mkOption {
            type = types.nullOr (types.attrsOf (types.listOf types.str));
            default = null;
            description = "Null inherits janus.dns.forwarders. A set replaces them.";
          };
          dns.bootstrap = mkOption {
            type = types.nullOr (types.listOf types.str);
            default = null;
            description = "Null inherits janus.dns.bootstrap.";
          };
          internal.intercept = mkOption {
            type = types.bool;
            internal = true;
            readOnly = true;
            default =
              (
                if config.proxy.mode == null
                then outer.janus.proxy.mode
                else config.proxy.mode
              )
              != "bypass";
            description = "This LAN's traffic enters the engine.";
          };
          nat.enable = mkOption {
            type = types.bool;
            default = true;
            description = "Masquerade this LAN toward WAN.";
          };
          nat.hairpin = mkOption {
            type = types.bool;
            default = true;
            description = "NAT reflection for port forwards.";
          };
          isolation = mkOption {
            type = types.bool;
            default = false;
            description = "Bridge port isolation.";
          };
        };
        config = let
          parts = lib.splitString "." config.address;
          prefix = lib.concatStringsSep "." (lib.take 3 parts);
          lanMode =
            if config.proxy.mode == null
            then outer.janus.proxy.mode
            else config.proxy.mode;
        in {
          dhcp.rangeStart = lib.mkIf (config.dhcp.enable && builtins.length parts == 4) (lib.mkDefault "${prefix}.100");
          dhcp.rangeEnd = lib.mkIf (config.dhcp.enable && builtins.length parts == 4) (lib.mkDefault "${prefix}.199");
          ipv6.mode = lib.mkDefault (
            if lanMode == "bypass"
            then "delegated"
            else "disabled"
          );
        };
      }));
      default = {};
      description = "LAN bridges. docs/06 §5.";
    };

    wifi = mkOption {
      type = types.attrsOf (types.submodule {
        options = {
          peripheral = mkOption {
            type = types.str;
            description = "Wi-Fi peripheral name.";
          };
          ssid = mkOption {
            type = types.str;
            description = "Access-point SSID. Not a secret.";
          };
          passphrase = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Inline passphrase. Requires janus.security.allowInlineSecrets.";
          };
          passphraseFile = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Passphrase file on the state partition.";
          };
          passphraseSecret = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = ''
              sops secret name. The decrypted file is one line, the passphrase.
              The age key is `/var/lib/janus/secrets/age.key`.
            '';
          };
          band = mkOption {
            type = types.enum ["2g" "5g"];
            default = "2g";
            description = "Band.";
          };
          channel = mkOption {
            type = types.either types.int (types.enum ["auto"]);
            default = "auto";
            description = "Channel, or auto.";
          };
          security = mkOption {
            type = types.enum ["wpa2" "wpa3" "wpa2+3"];
            default = "wpa2";
            description = "Wi-Fi security.";
          };
          lan = mkOption {
            type = types.str;
            default = "lan";
            description = "LAN this AP joins.";
          };
          hidden = mkOption {
            type = types.bool;
            default = false;
            description = "Hide the SSID.";
          };
        };
      });
      default = {};
      description = "Wi-Fi access points. docs/06 §11.";
    };

    wifiCountry = mkOption {
      type = types.strMatching "[A-Z]{2}";
      defaultText = "CN, RU, or IR from janus.system.region";
      description = "ISO 3166-1 alpha-2 regulatory country for every access point. Unset, cn is CN, ru is RU, and ir is IR. One kernel domain, so this is not set per access point. docs/06 §11.";
    };

    igmpProxy = mkOption {
      type = types.submodule {
        options = {
          enable = mkOption {
            type = types.bool;
            default = false;
            description = "Proxy IGMP from upstream toward downstream LANs. False adds no unit. docs/06 §10.";
          };
          upstream = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Upstream WAN name.";
          };
          downstream = mkOption {
            type = types.listOf types.str;
            default = [];
            description = "Downstream LAN names.";
          };
        };
      };
      default = {};
      description = "IGMP/MLD proxy. docs/06 §10.";
    };
  };

  config = let
    wanNames = lib.attrNames cfg.wans;
    lanNames = lib.attrNames cfg.lans;
    allow = import ../hardware/allowlist.nix;
    hw = config.janus.hardware.peripherals;
    # Empty capabilities use the allowlist. A set list is the requested
    # subset; the hardware module already rejects a capability outside it.
    profileCaps = p:
      if p.class != "wifi"
      then []
      else if p.match.onboard or false
      then (allow.onboard.${config.janus.hardware.board} or {}).capabilities or []
      else if (p.match.usbVendorProduct or null) != null
      then (allow.usb.${p.match.usbVendorProduct} or {}).capabilities or []
      else [];
    effectiveCaps = p:
      if p.wifi.capabilities != []
      then p.wifi.capabilities
      else profileCaps p;
    staWanNames = lib.filter (n: cfg.wans.${n}.mode == "wifi") wanNames;
    staPeriphs = map (n: cfg.wans.${n}.uplink) staWanNames;
    defaultWanNames = lib.filter (n: cfg.wans.${n}.role == "default") wanNames;
    nets =
      lib.mapAttrsToList (n: lan: {
        inherit n;
        net = lanSubnet lan;
      })
      cfg.lans;
    pairs = lib.concatLists (lib.imap0 (i: a: map (b: {inherit a b;}) (lib.drop (i + 1) nets)) nets);
  in {
    janus.network.internal.multipleDefaults = lib.length defaultWanNames > 1;

    assertions =
      lib.concatMap (n: [
        {
          assertion = known cfg.wans.${n}.uplink;
          message = "janus.network.wans.${n}.uplink '${cfg.wans.${n}.uplink}' is not a port, VLAN, or peripheral.";
        }
      ])
      wanNames
      ++ lib.concatMap (n:
        lib.concatMap (member: [
          {
            assertion = known member;
            message = "janus.network.lans.${n}.members entry '${member}' is not a port, VLAN, or peripheral.";
          }
        ])
        cfg.lans.${n}.members)
      lanNames
      ++ lib.concatMap (n: [
        {
          assertion = !(lib.elem cfg.lans.${n}.zone ["wan" "mgmt"]);
          message = "janus.network.lans.${n}.zone '${cfg.lans.${n}.zone}' is reserved. wan is the WAN zone and mgmt is the management zone (FR-FW-001).";
        }
      ])
      lanNames
      ++ lib.concatMap ({
        a,
        b,
      }: [
        {
          assertion = a.net == null || b.net == null || !overlap a.net b.net;
          message = "janus.network.lans.${a.n} and janus.network.lans.${b.n} overlap in IPv4.";
        }
      ])
      pairs
      ++ lib.concatMap (
        n: let
          wan = cfg.wans.${n};
          wip =
            if wan.mode != "static" || wan.static.address == null
            then null
            else {
              ip = ipv4ToInt wan.static.address;
              prefix = wan.static.prefixLength;
            };
        in
          lib.concatMap (
            lan: let
              ln = lanSubnet lan;
            in
              lib.optional (wip != null && wip.ip != null && ln != null) {
                assertion = !overlap wip ln;
                message = "janus.network.wans.${n} overlaps janus.network.lans address ${lan.address}.";
              }
          ) (lib.attrValues cfg.lans)
      )
      wanNames
      ++ [
        {
          assertion = lib.length defaultWanNames <= 1 || lib.all (n: cfg.wans.${n}.metric != null) defaultWanNames;
          message = "More than one role=default WAN needs an explicit janus.network.wans.<name>.metric.";
        }
      ]
      ++ lib.concatMap (n: [
        {
          assertion =
            cfg.wans.${n}.pppoe.password
            == null
            || config.janus.security.allowInlineSecrets;
          message = "janus.network.wans.${n}.pppoe.password is inline. Set janus.security.allowInlineSecrets or use passwordSecret.";
        }
        {
          assertion =
            cfg.wans.${n}.pppoe.passwordSecret
            == null
            || (
              (options ? sops)
              && (config.sops.secrets ? ${cfg.wans.${n}.pppoe.passwordSecret})
              && (builtins.tryEval config.sops.secrets.${cfg.wans.${n}.pppoe.passwordSecret}.sopsFile).success
            );
          message = "janus.network.wans.${n}.pppoe.passwordSecret needs sops.secrets.<name>.sopsFile.";
        }
        {
          assertion = let
            p = cfg.wans.${n}.pppoe;
          in
            lib.count (x: x != null) [p.password p.passwordFile p.passwordSecret] <= 1;
          message = "janus.network.wans.${n}.pppoe has more than one of password, passwordFile, and passwordSecret.";
        }
        {
          assertion =
            cfg.wans.${n}.pppoe.passwordFile
            == null
            || cfg.wans.${n}.pppoe.username != null;
          message = "janus.network.wans.${n}.pppoe.passwordFile needs username.";
        }
        {
          assertion = cfg.wans.${n}.wwan.pin == null || config.janus.security.allowInlineSecrets;
          message = "janus.network.wans.${n}.wwan.pin is inline. Set janus.security.allowInlineSecrets or a secret file.";
        }
        {
          assertion = cfg.wans.${n}.wwan.pin == null || builtins.match "[0-9]{4,8}" cfg.wans.${n}.wwan.pin != null;
          message = "janus.network.wans.${n}.wwan.pin is 4 to 8 digits. See docs/10 §4.14.";
        }
        {
          assertion = let
            wan = cfg.wans.${n};
            periph = wan.wwan.peripheral;
            id =
              if periph == null || !(hw ? ${periph})
              then null
              else hw.${periph}.match.usbVendorProduct;
            recorded =
              if id == null
              then []
              else (allow.usb.${id} or {}).modes or [];
            asked =
              if periph == null || !(hw ? ${periph})
              then null
              else hw.${periph}.wwan.mode;
            effective =
              if asked == "auto"
              then if recorded == [] then null else builtins.head recorded
              else asked;
          in
            wan.mode != "wwan"
            || wan.wwan.pin == null
            || effective != "mbim";
          message = "janus.network.wans.${n}.wwan.pin is not sent for mbim. This tree has no MBIM PIN command. See docs/10 §4.14.";
        }
        {
          assertion = cfg.wans.${n}.wwan.auth == null;
          message = "janus.network.wans.${n}.wwan.auth has no username, password, or protocol. Leave it unset. See docs/06 §4.";
        }
      ])
      wanNames
      ++ lib.mapAttrsToList (n: ap: {
        assertion = ap.passphrase == null || config.janus.security.allowInlineSecrets;
        message = "janus.network.wifi.${n}.passphrase is inline. Set janus.security.allowInlineSecrets or passphraseSecret.";
      })
      cfg.wifi
      ++ lib.mapAttrsToList (n: ap: {
        assertion =
          ap.passphraseSecret
          == null
          || (
            (options ? sops)
            && (config.sops.secrets ? ${ap.passphraseSecret})
            && (builtins.tryEval config.sops.secrets.${ap.passphraseSecret}.sopsFile).success
          );
        message = "janus.network.wifi.${n}.passphraseSecret needs sops.secrets.<name>.sopsFile.";
      })
      cfg.wifi
      ++ lib.concatMap (n: [
        {
          assertion = cfg.wans.${n}.mode != "wwan" || (cfg.wans.${n}.wwan.peripheral != null && config.janus.hardware.peripherals ? ${cfg.wans.${n}.wwan.peripheral});
          message = "janus.network.wans.${n}.mode = wwan needs a declared wwan peripheral.";
        }
        {
          assertion = let
            wan = cfg.wans.${n};
            periph = wan.wwan.peripheral;
            id =
              if periph == null || !(hw ? ${periph})
              then null
              else hw.${periph}.match.usbVendorProduct;
            dial =
              if id == null
              then null
              else (allow.usb.${id} or {}).dial or null;
            apn = wan.wwan.apn;
          in
            wan.mode != "wwan"
            || dial != "mbm"
            || apn == null
            || builtins.match "[A-Za-z0-9._-]*" apn != null;
          message = ''
            janus.network.wans.${n}.wwan.apn on the Ericsson MBM row is letters, digits, ".", "_", and "-".
            See docs/10 §4.14 and ADR-0038.
          '';
        }
      ])
      wanNames
      ++ lib.mapAttrsToList (n: ap: {
        assertion = config.janus.hardware.peripherals ? ${ap.peripheral} && config.janus.hardware.peripherals.${ap.peripheral}.class == "wifi";
        message = "janus.network.wifi.${n}.peripheral '${ap.peripheral}' is not a wifi peripheral.";
      })
      cfg.wifi
      ++ lib.mapAttrsToList (n: ap: {
        assertion = cfg.lans ? ${ap.lan};
        message = "janus.network.wifi.${n}.lan '${ap.lan}' is not a LAN.";
      })
      cfg.wifi
      ++ lib.mapAttrsToList (n: ap: {
        assertion = ap.passphrase != null || ap.passphraseFile != null || ap.passphraseSecret != null;
        message = "janus.network.wifi.${n} needs a passphrase, passphraseFile, or passphraseSecret.";
      })
      cfg.wifi
      ++ lib.mapAttrsToList (n: ap: {
        assertion =
          !(hw ? ${ap.peripheral})
          || lib.elem "ap" (effectiveCaps hw.${ap.peripheral});
        message = "janus.network.wifi.${n}.peripheral '${ap.peripheral}' does not list ap.";
      })
      cfg.wifi
      ++ lib.concatMap (n: let
        wan = cfg.wans.${n};
        p = hw.${wan.uplink} or null;
      in
        lib.optionals (wan.mode == "wifi") (
          [
            {
              assertion = p != null && p.class == "wifi";
              message = "janus.network.wans.${n}.mode = wifi needs a wifi peripheral.";
            }
            {
              assertion = p != null && p.class == "wifi" && lib.elem "sta" (effectiveCaps p);
              message = "janus.network.wans.${n}.uplink '${wan.uplink}' does not list sta.";
            }
            {
              assertion = wan.wifi.networks != [];
              message = "janus.network.wans.${n}.wifi.networks is empty.";
            }
            {
              assertion = wan.macAddress == null;
              message = "janus.network.wans.${n} keeps the dongle MAC.";
            }
          ]
          ++ lib.concatLists (lib.imap0 (i: net: [
              {
                assertion = net.ssid != "" && lib.stringLength net.ssid <= 32;
                message = "janus.network.wans.${n}.wifi.networks.${toString i}.ssid must be 1 to 32 characters.";
              }
              {
                assertion = lib.count (x: x != null) [net.passphrase net.passphraseFile net.passphraseSecret] == 1;
                message = "janus.network.wans.${n}.wifi.networks.${toString i} needs one WPA2 passphrase. An open network is after 1.0.";
              }
              {
                assertion = net.passphrase == null || config.janus.security.allowInlineSecrets;
                message = "janus.network.wans.${n}.wifi.networks.${toString i}.passphrase is inline. Set janus.security.allowInlineSecrets or passphraseSecret.";
              }
              {
                assertion =
                  net.passphrase == null
                  || (lib.stringLength net.passphrase >= 8 && lib.stringLength net.passphrase <= 63);
                message = "janus.network.wans.${n}.wifi.networks.${toString i}.passphrase must be 8 to 63 characters.";
              }
              {
                assertion =
                  net.passphraseSecret == null
                  || (
                    (options ? sops)
                    && (config.sops.secrets ? ${net.passphraseSecret})
                    && (builtins.tryEval config.sops.secrets.${net.passphraseSecret}.sopsFile).success
                  );
                message = "janus.network.wans.${n}.wifi.networks.${toString i}.passphraseSecret needs sops.secrets.<name>.sopsFile.";
              }
            ])
            wan.wifi.networks)
        ))
      wanNames
      ++ [
        {
          assertion = lib.all (p:
            !lib.elem p staPeriphs
            || (hw ? ${p} && lib.elem "concurrent" (effectiveCaps hw.${p})))
          (map (ap: ap.peripheral) (lib.attrValues cfg.wifi));
          message = "A Wi-Fi peripheral is an access point and a station. That needs the concurrent capability. docs/06 §11.";
        }
        {
          assertion = let
            ps = map (ap: ap.peripheral) (lib.attrValues cfg.wifi);
          in
            lib.length ps == lib.length (lib.unique ps);
          message = "Two access points use the same peripheral.";
        }
        {
          assertion = lib.length staPeriphs == lib.length (lib.unique staPeriphs);
          message = "Two Wi-Fi WANs use the same peripheral.";
        }
        {
          assertion = let
            apIfaces = lib.mapAttrsToList (n: _: "wifi-${n}") cfg.wifi;
            staIfaces = map (n: "wifi-${cfg.wans.${n}.uplink}") staWanNames;
          in
            lib.all (iface: !lib.elem iface apIfaces) staIfaces;
          message = "A station interface name matches an access-point interface.";
        }
      ]
      ++ (let
        wanKeys = map (n: vlanKey cfg.wans.${n}.uplink) wanNames;
        memberKeys = lib.concatMap (lan: map vlanKey lan.members) (lib.attrValues cfg.lans);
      in [
        {
          assertion = lib.length wanKeys == lib.length (lib.unique wanKeys);
          message = "Two WANs use the same uplink.";
        }
        {
          assertion = lib.all (k: !lib.elem k memberKeys) wanKeys;
          message = "A WAN uplink is also a LAN member.";
        }
        {
          assertion = !cfg.igmpProxy.enable || (cfg.igmpProxy.upstream != null && cfg.wans ? ${cfg.igmpProxy.upstream});
          message = "janus.network.igmpProxy.upstream must name a WAN.";
        }
        {
          assertion = !cfg.igmpProxy.enable || cfg.igmpProxy.downstream != [];
          message = "janus.network.igmpProxy.downstream needs at least one LAN.";
        }
        {
          assertion = lib.all (n: cfg.lans ? ${n}) cfg.igmpProxy.downstream;
          message = "janus.network.igmpProxy.downstream names a LAN that does not exist.";
        }
      ])
      ++ lib.mapAttrsToList (n: vlan: {
        assertion = cfg.ports ? ${vlan.port};
        message = "janus.network.vlans.${n}.port is not a port.";
      }) cfg.vlans
      ++ lib.mapAttrsToList (n: vlan: {
        assertion = lib.all (m:
          m == n || cfg.vlans.${m}.port != vlan.port || cfg.vlans.${m}.id != vlan.id)
        (lib.attrNames cfg.vlans);
        message = "VLAN id ${toString vlan.id} is already on port ${vlan.port}.";
      }) cfg.vlans
      ++ lib.concatMap (n: let
        wan = cfg.wans.${n};
        d = wan.dhcp;
        client = dhcpClient wan.mode;
        payload =
          d.vendorClass != null
          || d.vendorClassHex != null
          || d.clientId != null
          || d.clientIdHex != null
          || d.hostname != null
          || d.vendorSpecificHex != null
          || d.requestOptions != [];
      in [
        {
          assertion = wan.role != "iptv" || wan.static.gateway == null;
          message = "janus.network.wans.${n}.role = iptv installs no default route. Leave static.gateway unset (docs/06 §4).";
        }
        {
          assertion = client || !payload;
          message = "janus.network.wans.${n} sends DHCP options only for mode dhcp, wwan, or wifi.";
        }
        {
          assertion = d.vendorClass == null || d.vendorClassHex == null;
          message = "janus.network.wans.${n}.dhcp.vendorClass and vendorClassHex are exclusive.";
        }
        {
          assertion = d.clientId == null || d.clientIdHex == null;
          message = "janus.network.wans.${n}.dhcp.clientId and clientIdHex are exclusive.";
        }
        {
          assertion = hexOk d.vendorClassHex;
          message = "janus.network.wans.${n}.dhcp.vendorClassHex is an even run of hex digits, at most 255 bytes.";
        }
        {
          assertion = hexOk d.clientIdHex;
          message = "janus.network.wans.${n}.dhcp.clientIdHex is an even run of hex digits, at most 255 bytes.";
        }
        {
          assertion = hexOk d.vendorSpecificHex;
          message = "janus.network.wans.${n}.dhcp.vendorSpecificHex is an even run of hex digits, at most 255 bytes.";
        }
        {
          assertion = d.clientId == null || builtins.match ".*[\n\r].*" d.clientId == null;
          message = "janus.network.wans.${n}.dhcp.clientId is one line. Use clientIdHex for other bytes.";
        }
        {
          assertion = d.hostname == null || builtins.match ".*[\n\r].*" d.hostname == null;
          message = "janus.network.wans.${n}.dhcp.hostname is one line.";
        }
        {
          assertion = d.vendorClass == null || builtins.match ".*[\n\r].*" d.vendorClass == null;
          message = "janus.network.wans.${n}.dhcp.vendorClass is one line. Use vendorClassHex for other bytes.";
        }
      ]) wanNames;
  };
}
