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

  portIface = name: let
    port = cfg.ports.${name};
  in
    if port.device != null
    then port.device
    else name;

  vlanNetdev = vlan: "${vlan.port}.${toString vlan.id}";

  vlanByRef = ref:
    lib.findFirst (
      n: n == ref || vlanNetdev cfg.vlans.${n} == ref
    )
    null (lib.attrNames cfg.vlans);

  resolve = name:
    if cfg.ports ? ${name}
    then portIface name
    else if vlanByRef name != null
    then vlanNetdev cfg.vlans.${vlanByRef name}
    else if cfg.wifi ? ${name}
    then "wifi-${name}"
    else name;

  wanIface = name: let
    wan = cfg.wans.${name};
  in
    if wan.mode == "pppoe"
    then "ppp-${name}"
    else if wan.mode == "wwan"
    then "wwan-${wan.wwan.peripheral}"
    else if wan.mode == "wifi"
    then "wifi-${wan.uplink}"
    else resolve wan.uplink;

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
  # docs/06 §13. The proxy uses this WAN's address, so 224/4 in this
  # table must leave on this WAN. A distinct tag uses another table (T-0112).
  mc = config.janus.setTop.multicast;
  mcUpstream = name: mc.enable && mc.upstream == name && cfg.wans ? ${name};

  installDefault = name: let
    role = cfg.wans.${name}.role;
  in
    role == "default" || role == "backup";

  # One networkd file matches a port. A second file for the same port
  # drops the first, so VLAN= lives on the file that already owns it (T-0109).
  portVlanNames = port: parentVlans.${port} or [];
  hexSend = code: hex: let
    n = lib.stringLength hex / 2;
    pairs = map (i: lib.substring (i * 2) 2 hex) (lib.genList (i: i) n);
  in "${toString code}:string:${lib.concatMapStrings (p: "\\x${p}") pairs}";
  textSend = code: text: "${toString code}:string:${lib.replaceStrings ["\\"] ["\\\\"] text}";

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
  dnsZones = config.janus.firewall.services.dns.zones or [];
  # A LAN is told only when listen.lans names it and its zone is open
  # for DNS (T-0226, D-0100). The default zone list does not read told.
  told = name:
    (listenLans == "all" || lib.elem name listenLans)
    && (lib.elem "*" dnsZones || lib.elem cfg.lans.${name}.zone dnsZones);
  toldDhcp = lib.filter told dhcpLanNames;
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
        vlanConfig.Id = vlan.id;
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
        linkConfig = {
          Unmanaged = true;
          RequiredForOnline = "no";
        };
      };
    }
    else {
      ${file} = {
        matchConfig.Name = resolve member;
        # ConfigureWithoutCarrier is unset. Without carrier, IPv6
        # link-local is not assigned and the port stays configuring
        # (T-0072).
        linkConfig.RequiredForOnline = "no";
        networkConfig =
          {Bridge = "br-${lanName}";}
          // lib.optionalAttrs (vlans != []) {VLAN = vlans;};
        bridgeConfig.Isolated = cfg.lans.${lanName}.isolation;
      };
    };

  portOwned = name:
    lib.any (lan: lib.elem name cfg.lans.${lan}.members) lanNames
    || lib.any (n: cfg.wans.${n}.uplink == name) wanNames;

  parentFile = name: vlans:
    lib.optionalAttrs (vlans != [] && !portOwned name) {
      "20-port-${name}" = {
        matchConfig.Name = portIface name;
        linkConfig.RequiredForOnline = "no";
        networkConfig.VLAN = vlans;
      };
    };

  wanFile = name: let
    wan = cfg.wans.${name};
    iface =
      if wan.mode == "wwan"
      then "wwan-${wan.wwan.peripheral}"
      else if wan.mode == "wifi"
      then "wifi-${wan.uplink}"
      else resolve wan.uplink;
    v6 = wan.ipv6.mode;
    dhcp = wan.mode == "dhcp" || wan.mode == "wwan" || wan.mode == "wifi";
    both = dhcp && v6 != "disabled";
    ownedVlans =
      if cfg.ports ? ${wan.uplink}
      then portVlanNames wan.uplink
      else [];
    send = lib.optionals dhcp (
      lib.optional (wan.dhcp.vendorClassHex != null) (hexSend 60 wan.dhcp.vendorClassHex)
      ++ lib.optional (wan.dhcp.clientId != null) (textSend 61 wan.dhcp.clientId)
      ++ lib.optional (wan.dhcp.clientIdHex != null) (hexSend 61 wan.dhcp.clientIdHex)
      ++ lib.optional (wan.dhcp.vendorSpecificHex != null) (hexSend 125 wan.dhcp.vendorSpecificHex)
    );
  in
    if wan.mode == "pppoe"
    then {
      "40-wan-parent-${name}" = {
        matchConfig.Name = iface;
        networkConfig =
          {
            LinkLocalAddressing = "ipv6";
            IPv6AcceptRA = false;
            ConfigureWithoutCarrier = true;
            IPv6StableSecretAddress = true;
            IPv6LinkLocalAddressGenerationMode = "stable-privacy";
          }
          // lib.optionalAttrs (ownedVlans != []) {VLAN = ownedVlans;};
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
          // lib.optionalAttrs (ownedVlans != []) {VLAN = ownedVlans;}
          // lib.optionalAttrs dhcp {
            DHCP =
              if both
              then "yes"
              else "ipv4";
          }
          // lib.optionalAttrs (wan.mode == "static" && wan.static.dns != []) {DNS = wan.static.dns;}
          // lib.optionalAttrs (wan.mode == "static") {DNSDefaultRoute = false;};
        address = lib.optional (wan.mode == "static" && wan.static.address != null) "${wan.static.address}/${toString wan.static.prefixLength}";
        routes =
          lib.optional (wan.mode == "static" && installDefault name && wan.static.gateway != null) {
            Gateway = wan.static.gateway;
            Metric = wanMetric name;
          }
          ++ lib.optional (wan.mode == "static" && wan.role != "iptv" && wan.static.gateway != null) {
            Gateway = wan.static.gateway;
            Table = wanTable name;
          }
          # ppp-<name> is not this file (T-0071). The service owns that route.
          ++ lib.optional (mcUpstream name && wan.mode != "pppoe") {
            Destination = "224.0.0.0/4";
            Table = wanTable name;
            Scope = "link";
          };
        routingPolicyRules = lib.optional (wan.mode == "static" && wan.static.address != null) {
          From = "${wan.static.address}/32";
          Table = wanTable name;
          Priority = 10000 + wanIndex.${name};
          Family = "ipv4";
        };
        dhcpV4Config =
          lib.optionalAttrs dhcp {
            UseDNS = false;
            UseNTP = false;
            UseHostname = false;
            UseDomains = false;
            UseRoutes = installDefault name;
            UseGateway = installDefault name;
            RouteMetric = wanMetric name;
            SendRelease = wan.dhcp.sendRelease;
            SendHostname = wan.dhcp.hostname != null;
          }
          // lib.optionalAttrs (dhcp && wan.dhcp.hostname != null) {Hostname = wan.dhcp.hostname;}
          // lib.optionalAttrs (dhcp && wan.dhcp.vendorClass != null) {VendorClassIdentifier = wan.dhcp.vendorClass;}
          // lib.optionalAttrs (dhcp && wan.dhcp.requestOptions != []) {
            RequestOptions = lib.concatStringsSep " " (map toString wan.dhcp.requestOptions);
          }
          // lib.optionalAttrs (send != []) {SendOption = send;};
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
      # A tentative static IPv6 address keeps the bridge configuring.
      # An IPv4-only bridge still must not count as online (T-0072).
      linkConfig.RequiredForOnline = "no";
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
        printf 'nic-%s\n' ${lib.escapeShellArg (resolve wan.uplink)}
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
          # Drop a from-address rule whose address left on this pass (T-0222).
          froms="/run/janus/wan/$name/froms"
          prevfrom="/run/janus/wan/$name/froms.prev"
          : > "$froms"
          addrs=$(${pkgs.iproute2}/bin/ip -4 -o addr show dev "$iface" | ${pkgs.gawk}/bin/awk '{print $4}')
          printf '%s\n' "$addrs" | while read -r cidr; do
            [ -n "$cidr" ] || continue
            addr=''${cidr%%/*}
            [ -n "$addr" ] || continue
            ${pkgs.iproute2}/bin/ip rule del from "$addr" lookup "$table" priority "$pri" 2>/dev/null || true
            ${pkgs.iproute2}/bin/ip rule add from "$addr" lookup "$table" priority "$pri"
            printf '%s\n' "$addr" >> "$froms"
          done
          if [ -f "$prevfrom" ]; then
            while read -r addr; do
              [ -n "$addr" ] || continue
              if ! ${pkgs.gnugrep}/bin/grep -qxF "$addr" "$froms"; then
                ${pkgs.iproute2}/bin/ip rule del from "$addr" lookup "$table" priority "$pri" 2>/dev/null || true
              fi
            done < "$prevfrom"
          fi
          ${pkgs.coreutils}/bin/cp "$froms" "$prevfrom"
          # The from-address rule looks up this table. Copy each
          # proto kernel scope link prefix so a reply to an on-link
          # neighbour leaves on this WAN (T-0209). Drop only a prefix
          # this script copied on the previous pass (T-0214). default
          # and 224/4 stay.
          onlink="/run/janus/wan/$name/onlink"
          prev="/run/janus/wan/$name/onlink.prev"
          : > "$onlink"
          prefixes=$(${pkgs.iproute2}/bin/ip -4 route show dev "$iface" proto kernel scope link | ${pkgs.gawk}/bin/awk '
            $1 == "default" { next }
            $0 ~ / via / { next }
            $1 ~ /^22[4-9]\./ || $1 ~ /^23[0-9]\./ { next }
            NF { print $1 }
          ')
          printf '%s\n' "$prefixes" | while read -r prefix; do
            [ -n "$prefix" ] || continue
            ${pkgs.iproute2}/bin/ip route replace "$prefix" dev "$iface" table "$table"
            printf '%s\n' "$prefix" >> "$onlink"
          done
          if [ -f "$prev" ]; then
            while read -r prefix; do
              [ -n "$prefix" ] || continue
              if ! ${pkgs.gnugrep}/bin/grep -qxF "$prefix" "$onlink"; then
                ${pkgs.iproute2}/bin/ip route del "$prefix" dev "$iface" table "$table" 2>/dev/null || true
              fi
            done < "$prev"
          fi
          ${pkgs.coreutils}/bin/cp "$onlink" "$prev"
          # IPv6 uses the same table. A from-address rule without the
          # connected prefix sends an on-link reply out the default
          # (T-0218). Link-local stays on the local table.
          # Global unicast is 2000::/3. The first hextet is 2000 through
          # 3fff, so a shorter 2 or 3 prefix is not this set (T-0218,
          # T-0223, T-0224). Link-local and ULA stay off this rule.
          froms6="/run/janus/wan/$name/froms6"
          prevfrom6="/run/janus/wan/$name/froms6.prev"
          : > "$froms6"
          addrs6=$(${pkgs.iproute2}/bin/ip -6 -o addr show dev "$iface" | ${pkgs.gawk}/bin/awk '$4 ~ /^[23][0-9a-fA-F]{3}:/ { print $4 }')
          printf '%s\n' "$addrs6" | while read -r cidr; do
            [ -n "$cidr" ] || continue
            addr=''${cidr%%/*}
            [ -n "$addr" ] || continue
            ${pkgs.iproute2}/bin/ip -6 rule del from "$addr" lookup "$table" priority "$pri" 2>/dev/null || true
            ${pkgs.iproute2}/bin/ip -6 rule add from "$addr" lookup "$table" priority "$pri"
            printf '%s\n' "$addr" >> "$froms6"
          done
          if [ -f "$prevfrom6" ]; then
            while read -r addr; do
              [ -n "$addr" ] || continue
              if ! ${pkgs.gnugrep}/bin/grep -qxF "$addr" "$froms6"; then
                ${pkgs.iproute2}/bin/ip -6 rule del from "$addr" lookup "$table" priority "$pri" 2>/dev/null || true
              fi
            done < "$prevfrom6"
          fi
          ${pkgs.coreutils}/bin/cp "$froms6" "$prevfrom6"
          onlink6="/run/janus/wan/$name/onlink6"
          prev6="/run/janus/wan/$name/onlink6.prev"
          : > "$onlink6"
          prefixes6=$(${pkgs.iproute2}/bin/ip -6 route show dev "$iface" proto kernel | ${pkgs.gawk}/bin/awk '
            $1 == "default" { next }
            $0 ~ / via / { next }
            $1 ~ /^ff/ { next }
            $1 ~ /^fe80:/ { next }
            NF { print $1 }
          ')
          printf '%s\n' "$prefixes6" | while read -r prefix; do
            [ -n "$prefix" ] || continue
            ${pkgs.iproute2}/bin/ip -6 route replace "$prefix" dev "$iface" table "$table"
            printf '%s\n' "$prefix" >> "$onlink6"
          done
          if [ -f "$prev6" ]; then
            while read -r prefix; do
              [ -n "$prefix" ] || continue
              if ! ${pkgs.gnugrep}/bin/grep -qxF "$prefix" "$onlink6"; then
                ${pkgs.iproute2}/bin/ip -6 route del "$prefix" dev "$iface" table "$table" 2>/dev/null || true
              fi
            done < "$prev6"
          fi
          ${pkgs.coreutils}/bin/cp "$onlink6" "$prev6"
          ${lib.optionalString (wan.mode == "pppoe" && installDefault name) ''
          # pppd is started with nodefaultroute. An IPv4 address is the
          # session. operstate up and a global IPv6 address are not.
          # Metric 50 is the health promotion. Leaving it, or copying any
          # remaining on-link default into the WAN table, keeps a dead
          # session in the path (T-0071). iptv and custom do not reach
          # here. DHCP and static stay on networkd.
          has4=0
          if ${pkgs.iproute2}/bin/ip -4 -o addr show dev "$iface" | ${pkgs.gawk}/bin/awk 'NF { found = 1 } END { exit found ? 0 : 1 }'; then
            has4=1
          fi
          if [ "$has4" = 1 ]; then
            ${pkgs.iproute2}/bin/ip route replace default dev "$iface" metric ${toString (wanMetric name)}
            ${pkgs.iproute2}/bin/ip route replace default dev "$iface" table "$table"
          else
            ${pkgs.iproute2}/bin/ip route del default dev "$iface" metric ${toString (wanMetric name)} 2>/dev/null || true
            ${pkgs.iproute2}/bin/ip route del default dev "$iface" metric 50 2>/dev/null || true
            ${pkgs.iproute2}/bin/ip route del default dev "$iface" table "$table" 2>/dev/null || true
          fi
          has6=0
          if ${pkgs.iproute2}/bin/ip -6 -o addr show dev "$iface" | ${pkgs.gawk}/bin/awk '$4 ~ /^[23][0-9a-fA-F]{3}:/ && NF { found = 1 } END { exit found ? 0 : 1 }'; then
            has6=1
          fi
          if [ "$has6" = 1 ]; then
            ${pkgs.iproute2}/bin/ip -6 route replace default dev "$iface" table "$table"
          else
            ${pkgs.iproute2}/bin/ip -6 route del default dev "$iface" table "$table" 2>/dev/null || true
          fi
        ''}
          ${lib.optionalString (installDefault name && wan.mode != "pppoe") ''
          # No "via" means the default route is on-link, as with PPPoE.
          # iptv and custom do not copy a default (docs/06 §4).
          gw=$(${pkgs.iproute2}/bin/ip -4 route show default dev "$iface" | ${pkgs.gawk}/bin/awk '{
            saw = 1
            for (i = 1; i <= NF; i++) if ($i == "via" && $(i + 1) != "") { print $(i + 1); found = 1; exit }
          } END { if (saw && !found) print "dev" }')
          if [ "$gw" = dev ]; then
            ${pkgs.iproute2}/bin/ip route replace default dev "$iface" table "$table"
          elif [ -n "$gw" ]; then
            ${pkgs.iproute2}/bin/ip route replace default via "$gw" dev "$iface" table "$table"
          fi
          gw6=$(${pkgs.iproute2}/bin/ip -6 route show default dev "$iface" | ${pkgs.gawk}/bin/awk '{
            saw = 1
            for (i = 1; i <= NF; i++) if ($i == "via" && $(i + 1) != "") { print $(i + 1); found = 1; exit }
          } END { if (saw && !found) print "dev" }')
          if [ "$gw6" = dev ]; then
            ${pkgs.iproute2}/bin/ip -6 route replace default dev "$iface" table "$table"
          elif [ -n "$gw6" ]; then
            ${pkgs.iproute2}/bin/ip -6 route replace default via "$gw6" dev "$iface" table "$table"
          else
            ${pkgs.iproute2}/bin/ip -6 route del default dev "$iface" table "$table" 2>/dev/null || true
          fi
        ''}
        else
          ${pkgs.coreutils}/bin/rm -f "/run/janus/wan/$name/up-since"
          # The interface is gone. Drop prefixes this timer copied so the
          # table does not keep a stale on-link route (T-0219). Drop the
          # from-address rules of the previous pass and the WAN-table
          # default of that interface as well (T-0222).
          ${pkgs.iproute2}/bin/ip route del default dev "$iface" table "$table" 2>/dev/null || true
          ${pkgs.iproute2}/bin/ip -6 route del default dev "$iface" table "$table" 2>/dev/null || true
          prevfrom="/run/janus/wan/$name/froms.prev"
          if [ -f "$prevfrom" ]; then
            while read -r addr; do
              [ -n "$addr" ] || continue
              ${pkgs.iproute2}/bin/ip rule del from "$addr" lookup "$table" priority "$pri" 2>/dev/null || true
            done < "$prevfrom"
            ${pkgs.coreutils}/bin/rm -f "/run/janus/wan/$name/froms" "$prevfrom"
          fi
          prevfrom6="/run/janus/wan/$name/froms6.prev"
          if [ -f "$prevfrom6" ]; then
            while read -r addr; do
              [ -n "$addr" ] || continue
              ${pkgs.iproute2}/bin/ip -6 rule del from "$addr" lookup "$table" priority "$pri" 2>/dev/null || true
            done < "$prevfrom6"
            ${pkgs.coreutils}/bin/rm -f "/run/janus/wan/$name/froms6" "$prevfrom6"
          fi
          prev="/run/janus/wan/$name/onlink.prev"
          if [ -f "$prev" ]; then
            while read -r prefix; do
              [ -n "$prefix" ] || continue
              ${pkgs.iproute2}/bin/ip route del "$prefix" dev "$iface" table "$table" 2>/dev/null || true
            done < "$prev"
            ${pkgs.coreutils}/bin/rm -f "/run/janus/wan/$name/onlink" "$prev"
          fi
          prev6="/run/janus/wan/$name/onlink6.prev"
          if [ -f "$prev6" ]; then
            while read -r prefix; do
              [ -n "$prefix" ] || continue
              ${pkgs.iproute2}/bin/ip -6 route del "$prefix" dev "$iface" table "$table" 2>/dev/null || true
            done < "$prev6"
            ${pkgs.coreutils}/bin/rm -f "/run/janus/wan/$name/onlink6" "$prev6"
          fi
        fi
      '')
      wanNames}
  '';

  igmp = cfg.igmpProxy;
  igmpOn =
    igmp.enable
    && igmp.upstream != null
    && cfg.wans ? ${igmp.upstream}
    && igmp.downstream != [];
  igmpUpstream = if igmpOn then wanIface igmp.upstream else null;
  igmpDown = if igmpOn then map (n: "br-${n}") igmp.downstream else [];
  igmpConf = ''
    quickleave
    phyint ${igmpUpstream} upstream ratelimit 0 threshold 1
            altnet 0.0.0.0/0
    ${lib.concatMapStrings (down: ''
      phyint ${down} downstream ratelimit 0 threshold 1
    '') igmpDown}
  '';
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
    (lib.mkIf (cfg.wans != {} || cfg.lans != {}) {
      networking.useNetworkd = true;
      networking.useDHCP = false;
      # networkd enables systemd-resolved. Its mDNS socket is UDP 5353,
      # which Soloist needs. The engine catcher is 15353 (T-0035).
      services.resolved.settings.Resolve.MulticastDNS = false;
      boot.kernel.sysctl = {
        "net.ipv4.ip_forward" = lib.mkDefault 1;
        "net.ipv6.conf.all.forwarding" = lib.mkDefault 1;
        # The lease stays after carrier loss. Lookup must skip that
        # linkdown route. IPv4 ORs all. IPv6 copies default onto a
        # device that appears later (T-0075).
        "net.ipv4.conf.all.ignore_routes_with_linkdown" = lib.mkDefault 1;
        "net.ipv4.conf.default.ignore_routes_with_linkdown" = lib.mkDefault 1;
        "net.ipv6.conf.all.ignore_routes_with_linkdown" = lib.mkDefault 1;
        "net.ipv6.conf.default.ignore_routes_with_linkdown" = lib.mkDefault 1;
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
          dhcp-option = map (n: "tag:janus-${n},option:dns-server,${cfg.lans.${n}.address}") toldDhcp;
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
            # networkd does not own ppp-<name> (T-0071, T-0077).
            "janus/wans.json".text = builtins.toJSON (
              lib.mapAttrs (name: wan:
                {
                  inherit (wan) mode role;
                  link = wanIface name;
                }
                // lib.optionalAttrs (wan.mode == "pppoe") {
                  parent = resolve wan.uplink;
                })
              cfg.wans
            );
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
              nic-${resolve wan.uplink}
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
          (lib.optionalAttrs igmpOn {
            "janus/igmpproxy.conf".text = igmpConf;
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
        (lib.mkIf (wanNames != []) {
          # network-online.target waits while any required link is still
          # configuring. The 15s timer does not run this oneshot until
          # that wait ends, so a PPPoE session has no default route
          # (T-0072).
          janus-wan-policy = {
            description = "Record WAN DNS and reply-path routes";
            after = ["systemd-networkd.service"];
            wantedBy = ["multi-user.target"];
            serviceConfig = {
              Type = "oneshot";
              ExecStart = policyScript;
            };
          };
        })
        (lib.mkIf igmpOn {
          janus-igmpproxy = {
            description = "IGMP proxy from ${igmp.upstream}";
            after = ["systemd-networkd.service"];
            wantedBy = ["multi-user.target"];
            serviceConfig = {
              Type = "simple";
              ExecStart = pkgs.writeShellScript "janus-igmpproxy" ''
                set -eu
                iface=${lib.escapeShellArg igmpUpstream}
                i=0
                while [ "$i" -lt 60 ]; do
                  if ${pkgs.iproute2}/bin/ip -4 -o addr show dev "$iface" | ${pkgs.gawk}/bin/awk 'NF { found = 1 } END { exit found ? 0 : 1 }'; then
                    exec ${pkgs.igmpproxy}/bin/igmpproxy -n /etc/janus/igmpproxy.conf
                  fi
                  i=$((i + 1))
                  sleep 1
                done
                echo "janus: IGMP upstream $iface has no IPv4 address" >&2
                exit 1
              '';
              Restart = "on-failure";
              RestartSec = 5;
              AmbientCapabilities = "CAP_NET_ADMIN CAP_NET_RAW";
              CapabilityBoundingSet = "CAP_NET_ADMIN CAP_NET_RAW";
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
