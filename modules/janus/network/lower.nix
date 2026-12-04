# SPDX-License-Identifier: Apache-2.0
# Lower janus.network into networkd, pppd, and dnsmasq. docs/06 §1–9, ADR-0004, ADR-0009.
{
  config,
  lib,
  options,
  pkgs,
  ...
}: let
  cfg = config.janus.network;
  pathIsSops = path:
    path
    != null
    && (options ? sops)
    && lib.any (secret: secret.path == path) (lib.attrValues config.sops.secrets);
  wanNames = lib.attrNames cfg.wans;
  lanNames = lib.attrNames cfg.lans;

  ifaces = import ./ifaces.nix {inherit lib cfg;};
  inherit (ifaces) portIface vlanNetdev vlanByRef wanIface;
  resolve = ifaces.resolveMember;

  wanIndex = lib.listToAttrs (lib.imap0 (i: n: {
      name = n;
      value = i;
    })
    wanNames);

  wanMetric = name: let
    wan = cfg.wans.${name};
  in
    if wan.metric != null
    then wan.metric
    else if wan.role == "backup"
    then 1100 + wanIndex.${name}
    else 100 + wanIndex.${name};

  wanTable = name: 100 + wanIndex.${name};

  installDefault = name: let
    role = cfg.wans.${name}.role;
  in
    role == "default" || role == "backup";

  # networkd always adds its own option 61. A configured value is sent by
  # udhcpc, so that value is the only option 61 (T-0076).
  ownClientId = wan: wan.dhcp.clientId != null || wan.dhcp.clientIdHex != null;

  ulaOf = name: lan: let
    raw =
      if lan.ipv6.ula == "auto"
      then builtins.hashString "sha256" "${config.janus.system.hostName}-${name}"
      else lan.ipv6.ula;
    hex = builtins.substring 0 10 raw;
  in
    if lan.ipv6.ula == "auto"
    then "fd${builtins.substring 0 2 hex}:${builtins.substring 2 4 hex}:${builtins.substring 6 4 hex}"
    else lan.ipv6.ula;

  pdWan = lib.findFirst (n: builtins.elem cfg.wans.${n}.ipv6.mode ["dhcpv6-pd" "passthrough" "slaac"]) null wanNames;

  dhcpLanNames = lib.filter (n: cfg.lans.${n}.dhcp.enable) lanNames;
  listenLans = config.janus.dns.listen.lans;
  told = name: listenLans == "all" || lib.elem name listenLans;
  toldDhcp = lib.filter told dhcpLanNames;
  colonHex = hex:
    lib.concatMapStringsSep ":" (i: builtins.substring (i * 2) 2 hex) (
      lib.range 0 (lib.stringLength hex / 2 - 1)
    );
  # systemd-escape -p of /sys/subsystem/net/devices/br-<lan>.
  bridgeDevice = name: "sys-subsystem-net-devices-${lib.replaceStrings ["-"] ["\\x2d"] "br-${name}"}.device";

  portLink = name: port: let
    match =
      lib.optionalAttrs (port.match.path or null != null) {Path = port.match.path;}
      // lib.optionalAttrs (port.match.macAddress or null != null) {MACAddress = port.match.macAddress;};
  in
    lib.optionalAttrs (match != {}) {
      "10-port-${name}" = {
        matchConfig = match;
        linkConfig =
          {
            Name = portIface name;
          }
          // lib.optionalAttrs (port.mtu != null) {MTUBytes = toString port.mtu;}
          // lib.optionalAttrs (port.macAddress != null) {MACAddress = port.macAddress;};
      };
    };

  vlanNetdevs =
    lib.mapAttrs' (n: vlan: {
      name = "30-vlan-${n}";
      value = {
        netdevConfig = {
          Kind = "vlan";
          Name = vlanNetdev vlan;
        };
        vlanConfig =
          {
            Id = vlan.id;
            Protocol = "802.1q";
          }
          // lib.optionalAttrs (vlan.priority != 0) {
            EgressQOSMaps = lib.concatMapStringsSep " " (p: "${toString p}:${toString vlan.priority}") (lib.range 0 7);
          };
      };
    })
    cfg.vlans;

  parentVlans = lib.zipAttrsWith (_: vs: lib.concatLists vs) (lib.mapAttrsToList (_: vlan: {
      ${vlan.port} = [(vlanNetdev vlan)];
    })
    cfg.vlans);

  # hostapd joins the bridge after the radio is in AP mode. A port or a
  # VLAN of the same name stays a networkd bridge port. docs/10 §4.4, §4.7.
  apMember = member:
    (cfg.wifi ? ${member})
    && !(cfg.ports ? ${member})
    && ((vlanByRef member) == null);

  memberFile = lanName: member: let
    vlans =
      if cfg.ports ? ${member}
      then parentVlans.${member} or []
      else [];
    file = "30-member-${lanName}-${builtins.replaceStrings ["."] ["-"] member}";
  in
    # networkd must not enslave the radio first. brcmfmac rejects AP mode
    # on a bridge port. rtl8xxxu returns EOPNOTSUPP, networkd enters
    # failed, and it will not reconfigure the port (T-0056).
    if apMember member
    then {
      ${file} = {
        matchConfig.Name = resolve member;
        linkConfig.Unmanaged = true;
      };
    }
    else {
      ${file} = {
        matchConfig.Name = resolve member;
        networkConfig =
          {Bridge = "br-${lanName}";}
          // lib.optionalAttrs (vlans != []) {VLAN = vlans;};
        bridgeConfig.Isolated = cfg.lans.${lanName}.isolation;
      };
    };

  parentFile = name: vlans:
  # A service bridge owns the physical port. VLAN netdevs hang off that bridge (T-0072).
    lib.optionalAttrs (vlans != [] && !(lib.any (lan: lib.elem name cfg.lans.${lan}.members) lanNames) && ifaces.bridgesOn name == []) {
      "20-port-${name}" = {
        matchConfig.Name = portIface name;
        networkConfig.VLAN = vlans;
      };
    };

  sendOptions = wan: let
    d = wan.dhcp;
    hexOpt = code: hex: "${toString code}:string:hex:${hex}";
  in
    lib.optional (d.vendorClassHex != null) (hexOpt 60 d.vendorClassHex)
    ++ map (o: hexOpt o.code o.hex) d.rawOptions;

  wanFile = name: let
    wan = cfg.wans.${name};
    iface =
      if wan.mode == "wwan"
      then "wwan-${wan.wwan.peripheral}"
      else if wan.mode == "wifi"
      then "wifi-${wan.uplink}"
      else ifaces.resolveUplink wan.uplink;
    v6 = wan.ipv6.mode;
    dhcp = wan.mode == "dhcp" || wan.mode == "wwan" || wan.mode == "wifi";
    # udhcpc owns DHCPv4 when a client id is set (T-0076).
    dhcp4 = dhcp && !ownClientId wan;
    both = dhcp4 && v6 != "disabled";
  in
    if wan.mode == "pppoe"
    then {
      "40-wan-parent-${name}" = {
        matchConfig.Name = iface;
        networkConfig = {
          LinkLocalAddressing = "ipv6";
          IPv6AcceptRA = false;
          ConfigureWithoutCarrier = true;
          IPv6StableSecretAddress = true;
          IPv6LinkLocalAddressGenerationMode = "stable-privacy";
        };
      };
    }
    else {
      "40-wan-${name}" = {
        matchConfig.Name = iface;
        networkConfig =
          {
            IPv6AcceptRA = v6 == "slaac" || v6 == "dhcpv6-pd";
            LinkLocalAddressing = "ipv6";
            ConfigureWithoutCarrier = true;
            IPv6PrivacyExtensions = "kernel";
            IPv6StableSecretAddress = true;
            IPv6LinkLocalAddressGenerationMode = "stable-privacy";
          }
          // lib.optionalAttrs dhcp4 {
            DHCP =
              if both
              then "yes"
              else "ipv4";
          }
          // lib.optionalAttrs (ownClientId wan && v6 != "disabled") {DHCP = "ipv6";}
          // lib.optionalAttrs (ownClientId wan) {KeepConfiguration = true;}
          // lib.optionalAttrs (wan.mode == "static" && wan.static.dns != []) {DNS = wan.static.dns;}
          // lib.optionalAttrs (wan.mode == "static") {DNSDefaultRoute = false;};
        address = lib.optional (wan.mode == "static" && wan.static.address != null) "${wan.static.address}/${toString wan.static.prefixLength}";
        routes =
          lib.optional (wan.mode == "static" && installDefault name && wan.static.gateway != null) {
            Gateway = wan.static.gateway;
            Metric = wanMetric name;
          }
          ++ lib.optional (wan.mode == "static" && wan.static.gateway != null) {
            Gateway = wan.static.gateway;
            Table = wanTable name;
          };
        routingPolicyRules = lib.optional (wan.mode == "static" && wan.static.address != null) {
          From = "${wan.static.address}/32";
          Table = wanTable name;
          Priority = 10000 + wanIndex.${name};
          Family = "ipv4";
        };
        dhcpV4Config =
          lib.optionalAttrs dhcp4 {
            UseDNS = false;
            UseNTP = false;
            UseHostname = false;
            UseDomains = false;
            # Classless routes stay. The default gateway does not, on role
            # iptv (T-0074). custom installs neither.
            UseRoutes = wan.role != "custom";
            UseGateway = installDefault name;
            RouteMetric = wanMetric name;
            SendRelease = wan.dhcp.sendRelease;
          }
          // lib.optionalAttrs (dhcp4 && wan.dhcp.hostname != null) {Hostname = wan.dhcp.hostname;}
          // lib.optionalAttrs (dhcp4 && wan.dhcp.vendorClass != null) {VendorClassIdentifier = wan.dhcp.vendorClass;}
          // lib.optionalAttrs (dhcp4 && wan.dhcp.requestOptions != []) {
            RequestOptions = lib.concatStringsSep " " wan.dhcp.requestOptions;
          }
          // lib.optionalAttrs (dhcp4 && sendOptions wan != []) {SendOption = sendOptions wan;};
        ipv6AcceptRAConfig = lib.optionalAttrs (wan.role == "iptv" && (v6 == "slaac" || v6 == "dhcpv6-pd")) {
          UseGateway = false;
          UseRoutePrefix = false;
        };
        linkConfig = lib.optionalAttrs (wan.macAddress != null) {MACAddress = wan.macAddress;};
      };
    };

  lanFile = name: let
    lan = cfg.lans.${name};
    mode = lan.ipv6.mode;
    ula = ulaOf name lan;
  in {
    "50-lan-${name}" = {
      matchConfig.Name = "br-${name}";
      address =
        ["${lan.address}/${toString lan.prefixLength}"]
        ++ lib.optional (mode == "ula-only") "${ula}::1/64";
      networkConfig = {
        DHCP = "no";
        IPv6AcceptRA = false;
        ConfigureWithoutCarrier = true;
        IPv6SendRA = mode != "disabled";
        IPv6PrivacyExtensions = "kernel";
        LinkLocalAddressing = "ipv6";
        DHCPPrefixDelegation = mode == "delegated" && pdWan != null;
        IPv6StableSecretAddress = true;
        IPv6LinkLocalAddressGenerationMode = "stable-privacy";
      };
      ipv6SendRAConfig =
        lib.optionalAttrs (mode == "ula-only") {
          RouterLifetimeSec = 0;
        }
        // lib.optionalAttrs (mode == "ula-only" && told name) {
          EmitDNS = true;
          DNS = "${ula}::1";
        }
        // lib.optionalAttrs (mode == "delegated" && told name) {
          EmitDNS = true;
          # The delegated address is assigned at runtime. systemd sends the
          # router's IPv6 link-local. An IPv4 literal is not an RDNSS address.
          DNS = "_link_local";
        };
      dhcpPrefixDelegationConfig = lib.optionalAttrs (mode == "delegated" && pdWan != null) {
        UplinkInterface = wanIface pdWan;
        SubnetId = wanIndex.${pdWan} + 1;
        Announce = true;
        Assign = true;
      };
    };
  };

  lanNetdev = name: {
    "50-lan-${name}" = {
      netdevConfig = {
        Kind = "bridge";
        Name = "br-${name}";
      };
    };
  };

  pppSecrets = lib.concatMapStrings (name: let
    wan = cfg.wans.${name};
  in
    lib.optionalString (wan.mode == "pppoe" && wan.pppoe.password != null) ''
      ${wan.pppoe.username} * ${wan.pppoe.password} *
    '')
  wanNames;

  pppFromSecret = name: cfg.wans.${name}.pppoe.passwordFile != null || cfg.wans.${name}.pppoe.passwordSecret != null;

  pppPeerBody = name: ''
    ifname ppp-${name}
    noauth
    hide-password
    persist
    maxfail 0
    nodetach
    nodefaultroute
    ${lib.optionalString (cfg.wans.${name}.pppoe.mtu != null) "mtu ${toString cfg.wans.${name}.pppoe.mtu}"}
    ${lib.optionalString (cfg.wans.${name}.pppoe.mru != null) "mru ${toString cfg.wans.${name}.pppoe.mru}"}
    ${lib.optionalString (cfg.wans.${name}.pppoe.lcpEchoInterval != null) "lcp-echo-interval ${toString cfg.wans.${name}.pppoe.lcpEchoInterval}"}
    ${lib.optionalString (cfg.wans.${name}.pppoe.lcpEchoFailure != null) "lcp-echo-failure ${toString cfg.wans.${name}.pppoe.lcpEchoFailure}"}
    ${lib.optionalString cfg.wans.${name}.pppoe.ipv6 "+ipv6"}
    ${lib.optionalString (cfg.wans.${name}.pppoe.serviceName != null) "rp_pppoe_service ${cfg.wans.${name}.pppoe.serviceName}"}
  '';

  pppPrepare = name: let
    wan = cfg.wans.${name};
    ppp = wan.pppoe;
    src =
      if ppp.passwordFile != null
      then ppp.passwordFile
      else config.sops.secrets.${ppp.passwordSecret}.path;
  in
    pkgs.writeShellScript "janus-pppoe-prep-${name}" ''
      set -eu
      install -d -m 0700 /run/janus/ppp
      src=${lib.escapeShellArg src}
      ${
        if ppp.passwordSecret != null
        then ''
          user=$(sed -n 's/^username:[[:space:]]*//p' "$src" | head -n 1)
          pass=$(sed -n 's/^password:[[:space:]]*//p' "$src" | head -n 1)
          user=''${user#\"}; user=''${user%\"}
          pass=''${pass#\"}; pass=''${pass%\"}
        ''
        else ''
          user=${lib.escapeShellArg ppp.username}
          pass=$(tr -d '\n' < "$src")
        ''
      }
      if [ -z "$user" ] || [ -z "$pass" ]; then
        echo "janus: PPPoE credentials for ${name} are empty" >&2
        exit 1
      fi
      quote() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
      umask 077
      {
        printf 'plugin %s\n' ${lib.escapeShellArg "${pkgs.rp-pppoe}/lib/rp-pppoe.so"}
        printf 'nic-%s\n' ${lib.escapeShellArg (ifaces.resolveUplink wan.uplink)}
        printf 'user "%s"\n' "$(quote "$user")"
        printf 'password "%s"\n' "$(quote "$pass")"
        cat << 'EOF'
      ${pppPeerBody name}
      EOF
      } > /run/janus/ppp/janus-${name}
    '';

  pppService = name: let
    wan = cfg.wans.${name};
    fromSecret = pppFromSecret name;
    needsSops = wan.pppoe.passwordSecret != null || pathIsSops wan.pppoe.passwordFile;
  in
    lib.optionalAttrs (wan.mode == "pppoe") {
      "janus-pppoe-${name}" = {
        description = "PPPoE WAN ${name}";
        after =
          ["systemd-networkd.service" "network-pre.target"]
          ++ lib.optional needsSops "sops-install-secrets.service";
        wants = ["network-online.target"];
        requires = lib.optional needsSops "sops-install-secrets.service";
        wantedBy = ["multi-user.target"];
        # Empty credentials exit in ExecStartPre. A short RestartSec would
        # otherwise slide under the default start limit and retry forever.
        unitConfig = lib.optionalAttrs fromSecret {
          StartLimitBurst = 3;
          StartLimitIntervalSec = 120;
        };
        serviceConfig = {
          Type = "simple";
          ExecStartPre = lib.optional fromSecret (pppPrepare name);
          ExecStart =
            if fromSecret
            then "${pkgs.ppp}/sbin/pppd file /run/janus/ppp/janus-${name}"
            else "${pkgs.ppp}/sbin/pppd call janus-${name}";
          Restart = "on-failure";
          RestartSec = 5;
        };
      };
    };

  policyScript = pkgs.writeShellScript "janus-wan-policy" ''
    set -euo pipefail
    mkdir -p /run/janus/wan
    ${lib.concatMapStrings (name: let
        wan = cfg.wans.${name};
      in ''
        name=${lib.escapeShellArg name}
        iface=${lib.escapeShellArg (wanIface name)}
        table=${toString (wanTable name)}
        pri=${toString (10000 + wanIndex.${name})}
        mkdir -p "/run/janus/wan/$name"
        printf '%s\n' "$iface" > "/run/janus/wan/$name/iface"
        ${
          if wan.mode == "static"
          then ''
            printf '%s\n' ${lib.escapeShellArgs wan.static.dns} > "/run/janus/wan/$name/dns"
          ''
          else ''
            dns=""
            # Resolver entries are objects under DNS. Address is a byte
            # array and AddressString is the text (systemd json-util).
            # DHCP servers are absent here because WAN links set
            # UseDNS = false, so the lease file below is the source.
            if [ -e "/sys/class/net/$iface" ]; then
              # Keep the order networkctl reports. unique would sort it.
              dns=$(${pkgs.systemd}/bin/networkctl status --json=short "$iface" 2>/dev/null | ${pkgs.jq}/bin/jq -r '[.. | objects | .DNS? | arrays | .[]? | objects | .AddressString // empty | select(length > 0)] | reduce .[] as $s ([]; if index($s) then . else . + [$s] end) | join(" ")' 2>/dev/null || true)
            fi
            if [ -z "$dns" ] && [ -e "/sys/class/net/$iface/ifindex" ]; then
              idx=$(${pkgs.coreutils}/bin/cat "/sys/class/net/$iface/ifindex")
              if [ -f "/run/systemd/netif/leases/$idx" ]; then
                dns=$(${pkgs.gnused}/bin/sed -n 's/^DNS=//p' "/run/systemd/netif/leases/$idx" | ${pkgs.coreutils}/bin/tr '\n' ' ')
              fi
            fi
            # An empty read leaves the last learned file. Wiping it would
            # drop resolvers while the lease is briefly absent.
            if [ -n "$dns" ]; then
              printf '%s\n' "$dns" | ${pkgs.coreutils}/bin/tr ' ' '\n' | ${pkgs.gnugrep}/bin/grep -v '^$' > "/run/janus/wan/$name/dns" || true
            fi
          ''
        }
        if [ -e "/sys/class/net/$iface" ]; then
          ${lib.optionalString (wan.role == "iptv") ''
          # Dots in the interface name are path separators for sysctl (T-0074).
          key=$(printf '%s' "$iface" | ${pkgs.gnused}/bin/tr '.' '/')
          ${pkgs.procps}/bin/sysctl -w "net.ipv4.conf.$key.rp_filter=0" >/dev/null || true
        ''}
          op=$(${pkgs.coreutils}/bin/cat "/sys/class/net/$iface/operstate" 2>/dev/null || true)
          # Ethernet reports "up". PPP and some tunnels stay "unknown"
          # while the session has an address.
          live=0
          if [ "$op" = up ]; then
            live=1
          elif [ "$op" = unknown ]; then
            if ${pkgs.iproute2}/bin/ip -4 -o addr show dev "$iface" | ${pkgs.gawk}/bin/awk 'NF { found = 1 } END { exit found ? 0 : 1 }'; then
              live=1
            elif ${pkgs.iproute2}/bin/ip -6 -o addr show dev "$iface" | ${pkgs.gawk}/bin/awk '$4 !~ /^fe80:/ && NF { found = 1 } END { exit found ? 0 : 1 }'; then
              live=1
            fi
          fi
          if [ "$live" = 1 ]; then
            if [ ! -s "/run/janus/wan/$name/up-since" ]; then
              ${pkgs.coreutils}/bin/date +%s > "/run/janus/wan/$name/up-since"
            fi
          else
            ${pkgs.coreutils}/bin/rm -f "/run/janus/wan/$name/up-since"
          fi
          # One rule per address. pipefail keeps a failed ip from looking like success.
          addrs=$(${pkgs.iproute2}/bin/ip -4 -o addr show dev "$iface" | ${pkgs.gawk}/bin/awk '{print $4}')
          printf '%s\n' "$addrs" | while read -r cidr; do
            [ -n "$cidr" ] || continue
            addr=''${cidr%%/*}
            [ -n "$addr" ] || continue
            ${pkgs.iproute2}/bin/ip rule del from "$addr" lookup "$table" priority "$pri" 2>/dev/null || true
            ${pkgs.iproute2}/bin/ip rule add from "$addr" lookup "$table" priority "$pri"
          done
          # No "via" means the default route is on-link, as with PPPoE.
          # Role iptv does not install that route in the main table. The
          # lease or udhcpc still names the gateway for this table (T-0074).
          gw=$(${pkgs.iproute2}/bin/ip -4 route show default dev "$iface" | ${pkgs.gawk}/bin/awk '{
            saw = 1
            for (i = 1; i <= NF; i++) if ($i == "via" && $(i + 1) != "") { print $(i + 1); found = 1; exit }
          } END { if (saw && !found) print "dev" }')
          if [ -z "$gw" ] && [ -e "/sys/class/net/$iface/ifindex" ]; then
            idx=$(${pkgs.coreutils}/bin/cat "/sys/class/net/$iface/ifindex")
            if [ -f "/run/systemd/netif/leases/$idx" ]; then
              gw=$(${pkgs.gawk}/bin/awk -F= '$1=="ROUTER" { print $2; exit }' "/run/systemd/netif/leases/$idx")
            fi
          fi
          if [ -z "$gw" ] && [ -s "/run/janus/wan/$name/router" ]; then
            gw=$(${pkgs.gawk}/bin/awk 'NR==1 { print; exit }' "/run/janus/wan/$name/router")
          fi
          ${lib.optionalString (wan.mode == "pppoe") ''
          if [ -z "$gw" ]; then
            gw=dev
          fi
        ''}
          case "$gw" in
            dev | *[0-9].*[0-9].*[0-9].*[0-9]*) ;;
            *) gw="" ;;
          esac
          if [ "$gw" = dev ]; then
            ${pkgs.iproute2}/bin/ip route replace default dev "$iface" table "$table"
          elif [ -n "$gw" ]; then
            ${pkgs.iproute2}/bin/ip route replace default via "$gw" dev "$iface" table "$table"
          fi
        else
          ${pkgs.coreutils}/bin/rm -f "/run/janus/wan/$name/up-since"
        fi
      '')
      wanNames}
  '';

  udhcpcHook = name: let
    wan = cfg.wans.${name};
    install = installDefault name;
    metric = wanMetric name;
  in
    pkgs.writeShellScript "janus-udhcpc-hook-${name}" ''
      set -eu
      prefix() {
        bits=0
        old=$IFS
        IFS=.
        # shellcheck disable=SC2086
        set -- $1
        IFS=$old
        for oct in "$@"; do
          n=$oct
          while [ "$n" -gt 0 ]; do
            bits=$((bits + n % 2))
            n=$((n / 2))
          done
        done
        printf '%s' "$bits"
      }
      mkdir -p ${lib.escapeShellArg "/run/janus/wan/${name}"}
      case "''${1:-}" in
        bound|renew)
          bits=$(prefix "''${subnet:-255.255.255.0}")
          ${pkgs.iproute2}/bin/ip -4 addr flush dev "$interface"
          ${pkgs.iproute2}/bin/ip addr add "$ip/$bits" dev "$interface"
          first=""
          for r in ''${router:-}; do
            first=$r
            break
          done
          if [ -n "$first" ]; then
            printf '%s\n' "$first" > ${lib.escapeShellArg "/run/janus/wan/${name}/router"}
            # janus-install-default ${
        if install
        then "1"
        else "0"
      }
            if [ "${
        if install
        then "1"
        else "0"
      }" = 1 ]; then
              ${pkgs.iproute2}/bin/ip route replace default via "$first" dev "$interface" metric ${toString metric}
            fi
          fi
          if [ -n "''${dns:-}" ]; then
            printf '%s\n' $dns | ${pkgs.coreutils}/bin/tr ' ' '\n' > ${lib.escapeShellArg "/run/janus/wan/${name}/dns"}
          fi
          ;;
        deconfig)
          ${pkgs.iproute2}/bin/ip -4 addr flush dev "$interface" || true
          ;;
      esac
    '';

  udhcpcRun = name: let
    wan = cfg.wans.${name};
    iface = wanIface name;
    d = wan.dhcp;
  in
    pkgs.writeShellScript "janus-udhcpc-${name}" ''
      set -eu
      hex() {
        printf '%s' "$1" | ${pkgs.coreutils}/bin/od -An -tx1 | ${pkgs.coreutils}/bin/tr -d ' \n'
      }
      args=()
      ${
        if d.clientIdHex != null
        then ''args+=(-x ${lib.escapeShellArg "0x3d:${d.clientIdHex}"})''
        else ''args+=(-x "0x3d:$(hex ${lib.escapeShellArg d.clientId})")''
      }
      ${lib.optionalString (d.vendorClassHex != null) ''
        args+=(-x ${lib.escapeShellArg "0x3c:${d.vendorClassHex}"})
      ''}
      ${lib.optionalString (d.vendorClass != null) ''
        args+=(-x "0x3c:$(hex ${lib.escapeShellArg d.vendorClass})")
      ''}
      ${lib.optionalString (d.hostname != null) ''
        args+=(-x "0x0c:$(hex ${lib.escapeShellArg d.hostname})")
      ''}
      ${lib.concatMapStrings (o: ''
          args+=(-x "$(printf '0x%02x:%s' ${toString o.code} ${lib.escapeShellArg o.hex})")
        '')
        d.rawOptions}
      ${lib.concatMapStrings (r: ''
          args+=(-O ${lib.escapeShellArg r})
        '')
        d.requestOptions}
      exec ${pkgs.busybox}/bin/udhcpc -f -S -i ${lib.escapeShellArg iface} -s ${udhcpcHook name} ${lib.optionalString d.sendRelease "-R"} "''${args[@]}"
    '';

  udhcpcService = name:
    lib.optionalAttrs (
      ownClientId cfg.wans.${name}
      && (
        cfg.wans.${name}.mode
        == "dhcp"
        || cfg.wans.${name}.mode == "wwan"
        || cfg.wans.${name}.mode == "wifi"
      )
    ) {
      "janus-udhcpc-${name}" = {
        description = "DHCP client for ${name}";
        after = ["systemd-networkd.service"];
        wantedBy = ["multi-user.target"];
        serviceConfig = {
          Type = "simple";
          ExecStart = udhcpcRun name;
          Restart = "on-failure";
          RestartSec = 5;
        };
      };
    };
in {
  config = lib.mkMerge [
    {
      assertions = lib.optionals (listenLans != "all") (map (name: {
          assertion = cfg.lans ? ${name};
          message = "janus.dns.listen.lans names ${name}, which is not a LAN.";
        })
        listenLans);
      # Name stable jacks even before a WAN or LAN uses them.
      systemd.network.links = lib.mkMerge (lib.mapAttrsToList portLink cfg.ports);
    }
    (lib.mkIf (cfg.wans != {} || cfg.lans != {} || cfg.serviceBridges != {}) {
      networking.useNetworkd = true;
      networking.useDHCP = false;
      # networkd enables systemd-resolved. Its mDNS socket is UDP 5353,
      # which Soloist needs. The engine catcher is 15353 (T-0035).
      services.resolved.settings.Resolve.MulticastDNS = false;
      boot.kernel.sysctl =
        {
          "net.ipv4.ip_forward" = lib.mkDefault 1;
          "net.ipv6.conf.all.forwarding" = lib.mkDefault 1;
        }
        // lib.optionalAttrs (lib.any (n: cfg.wans.${n}.role == "iptv") wanNames) {
          # max(all, interface) is what the kernel enforces. all stays 0 so
          # the iptv interface can be 0. Other interfaces keep 2 (T-0074).
          "net.ipv4.conf.all.rp_filter" = lib.mkForce 0;
          "net.ipv4.conf.default.rp_filter" = lib.mkForce 2;
        };

      systemd.network.netdevs = lib.mkMerge [
        vlanNetdevs
        (lib.mkMerge (map lanNetdev lanNames))
      ];
      systemd.network.networks = lib.mkMerge [
        (lib.mkMerge (lib.mapAttrsToList parentFile parentVlans))
        (lib.mkMerge (map wanFile wanNames))
        (lib.mkMerge (lib.concatMap (lan: map (memberFile lan) cfg.lans.${lan}.members) lanNames))
        (lib.mkMerge (map lanFile lanNames))
      ];
      systemd.network.config.routeTables = lib.listToAttrs (map (n: {
          name = "janus-${n}";
          value = wanTable n;
        })
        wanNames);

      services.dnsmasq = lib.mkIf (dhcpLanNames != []) {
        enable = true;
        # DHCP only (ADR-0009). The NixOS default would write /etc and listen for DNS.
        resolveLocalQueries = false;
        settings = {
          port = 0;
          bind-interfaces = true;
          interface = map (n: "br-${n}") dhcpLanNames;
          dhcp-leasefile = "/var/lib/janus/leases/dnsmasq.leases";
          dhcp-range = map (n: let
            lan = cfg.lans.${n};
          in "set:janus-${n},${lan.dhcp.rangeStart},${lan.dhcp.rangeEnd},${lan.dhcp.leaseTime}")
          dhcpLanNames;
          dhcp-option =
            map (n: "tag:janus-${n},option:dns-server,${cfg.lans.${n}.address}") toldDhcp
            ++ lib.concatLists (map (n:
              map (o: "tag:janus-${n},${toString o.code},${colonHex o.hex}") cfg.lans.${n}.dhcp.rawOptions)
            dhcpLanNames);
          dhcp-hostsfile = "/var/lib/janus/dhcp-hosts";
        };
      };

      environment.etc = lib.mkMerge (
        [
          {
            "janus/static-leases.json".text = builtins.toJSON (
              lib.mapAttrs (_: lan: lan.dhcp.staticLeases) cfg.lans
            );
            "janus/lans.json".text = builtins.toJSON lanNames;
            "janus/lan-nets.json".text = builtins.toJSON (
              lib.mapAttrs (_: lan: {inherit (lan) address prefixLength;}) cfg.lans
            );
            "janus/bin/janus-dhcp-hosts" = {
              source = pkgs.writeShellScript "janus-dhcp-hosts" ''
                set -eu
                install -d -m 0755 /var/lib/janus
                base=/etc/janus/static-leases.json
                over=/var/lib/janus/overrides.json
                out=/var/lib/janus/dhcp-hosts
                if [ ! -f "$base" ]; then
                  : > "$out"
                  exit 0
                fi
                if [ -f "$over" ]; then
                  src=$over
                else
                  src=$(mktemp)
                  printf '%s\n' '{}' > "$src"
                fi
                ${pkgs.jq}/bin/jq -r --slurpfile extra "$src" '
                  . as $base
                  | ($extra[0] // {}) as $o
                  | reduce ($o | to_entries[]) as $e ($base;
                      if ($e.key | test("^network\\.lans\\.[^.]+\\.dhcp\\.staticLeases\\.")) then
                        ($e.key | capture("^network\\.lans\\.(?<lan>[^.]+)\\.dhcp\\.staticLeases\\.(?<host>.+)$")) as $p
                        | .[$p.lan][$p.host] = $e.value
                      else . end)
                  | to_entries[]
                  | .value | to_entries[]
                  | "\(.value.mac),\(.value.ip),\(.key)"
                ' "$base" > "$out"
              '';
              mode = "0555";
            };
          }
        ]
        ++ map (name: let
          wan = cfg.wans.${name};
        in
          lib.optionalAttrs (wan.mode == "pppoe" && !pppFromSecret name) {
            "ppp/peers/janus-${name}".source = pkgs.writeText "peer-${name}" ''
              plugin ${pkgs.rp-pppoe}/lib/rp-pppoe.so
              nic-${ifaces.resolveUplink wan.uplink}
              user ${wan.pppoe.username}
              ${pppPeerBody name}
            '';
          })
        wanNames
        ++ [
          (lib.optionalAttrs (pppSecrets != "") {
            "ppp/chap-secrets" = {
              mode = "0600";
              text = pppSecrets;
            };
          })
        ]
      );

      systemd.services = lib.mkMerge [
        (lib.mkIf (dhcpLanNames != []) {
          # network.target arrives when networkd starts, before br-* exists.
          # network-online.target also waits for a WAN lease.
          dnsmasq = {
            after = map bridgeDevice dhcpLanNames;
            wants = map bridgeDevice dhcpLanNames;
            serviceConfig.ExecStartPre = ["${pkgs.coreutils}/bin/mkdir -p /var/lib/janus" "/etc/janus/bin/janus-dhcp-hosts"];
          };
        })
        (lib.mkMerge (map pppService wanNames))
        (lib.mkMerge (map udhcpcService wanNames))
        (lib.mkIf (wanNames != []) {
          janus-wan-policy = {
            description = "Record WAN DNS and reply-path routes";
            after = ["systemd-networkd.service" "network-online.target"];
            wantedBy = ["multi-user.target"];
            serviceConfig = {
              Type = "oneshot";
              ExecStart = policyScript;
            };
          };
        })
      ];

      systemd.timers.janus-wan-policy = lib.mkIf (wanNames != []) {
        wantedBy = ["timers.target"];
        timerConfig = {
          OnBootSec = "10s";
          OnUnitActiveSec = "15s";
        };
      };

      systemd.tmpfiles.rules = ["d /var/lib/janus/leases 0755 root root -"];
    })
  ];
}
