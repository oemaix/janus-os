# SPDX-License-Identifier: Apache-2.0
# Zone firewall, NAT, and port forwards. docs/06 §7–8.
{
  config,
  lib,
  ...
}: let
  fw = config.janus.firewall;
  net = config.janus.network;

  ipv4ToInt = addr: let
    p = lib.splitString "." addr;
  in
    lib.foldl' (acc: o: acc * 256 + lib.toInt o) 0 p;

  shift = n:
    if n <= 0
    then 1
    else 2 * (shift (n - 1));

  formatIpv4 = n: let
    octet = shiftBy: builtins.bitAnd (n / shiftBy) 255;
  in "${toString (octet 16777216)}.${toString (octet 65536)}.${toString (octet 256)}.${toString (octet 1)}";

  cidr = addr: prefix: let
    ip = ipv4ToInt addr;
    mask = (shift prefix - 1) * (shift (32 - prefix));
  in "${formatIpv4 (builtins.bitAnd ip mask)}/${toString prefix}";

  vlanNetdev = vlan: "${vlan.port}.${toString vlan.id}";
  portIface = name: let
    port = net.ports.${name};
  in
    if port.device != null
    then port.device
    else name;
  vlanByRef = ref:
    lib.findFirst (n: n == ref || vlanNetdev net.vlans.${n} == ref) null (lib.attrNames net.vlans);
  resolve = name:
    if net.ports ? ${name}
    then portIface name
    else if vlanByRef name != null
    then vlanNetdev net.vlans.${vlanByRef name}
    else name;
  # mode = "wwan" is the netdev wwan-<peripheral>, not the peripheral name (T-0065).
  wanIface = name: let
    wan = net.wans.${name};
  in
    if wan.mode == "pppoe"
    then "ppp-${name}"
    else if wan.mode == "wwan"
    then "wwan-${wan.wwan.peripheral}"
    else if wan.mode == "wifi"
    then "wifi-${wan.uplink}"
    else resolve wan.uplink;

  q = s: ''"${s}"'';
  list = xs: lib.concatMapStringsSep ", " q xs;

  zoneIfaces = name: zone:
    if zone.interfaces != []
    then zone.interfaces
    else if name == "wan"
    then map wanIface (lib.attrNames net.wans)
    else map (n: "br-${n}") (lib.filter (n: net.lans.${n}.zone == name) (lib.attrNames net.lans));

  zones = lib.mapAttrs zoneIfaces fw.zones;

  sshRate = fw.rateLimits.sshNew;

  protos = protocol:
    if protocol == "tcp+udp"
    then ["tcp" "udp"]
    else [protocol];

  port = p:
    if builtins.isInt p
    then toString p
    else p;

  natWanNames = lib.filter (n: let
    wan = net.wans.${n};
  in
    builtins.elem wan.role ["default" "backup" "custom"] || (wan.role == "iptv" && wan.nat))
  (lib.attrNames net.wans);
  iptvIfaces = map wanIface (lib.filter (n: net.wans.${n}.role == "iptv") (lib.attrNames net.wans));
  defaultWanIfaces = map wanIface (lib.filter (n: net.wans.${n}.role == "default") (lib.attrNames net.wans));
  # The iptv WAN is still in the wan zone for forwarding. It does not
  # accept management (FR-STB-001).
  inputIfaces = name: ifaces:
    if name == "wan"
    then lib.filter (iface: !lib.elem iface iptvIfaces) ifaces
    else ifaces;

  masquerade = lib.concatMap (lanName: let
    lan = net.lans.${lanName};
    src = cidr lan.address lan.prefixLength;
  in
    lib.optionals lan.nat.enable (map (wanName: ''
        oifname ${q (wanIface wanName)} ip saddr ${src} masquerade
      '')
      natWanNames)) (lib.attrNames net.lans);

  forwards = lib.concatLists (lib.mapAttrsToList (fname: rule: let
    wans =
      if rule.wan == null
      then lib.filter (n: net.wans.${n}.role == "default") (lib.attrNames net.wans)
      else [rule.wan];
    allow =
      if rule.sourceAllow == []
      then ""
      else "ip saddr { ${lib.concatStringsSep ", " rule.sourceAllow} } ";
  in
    lib.concatMap (proto:
      lib.concatMap (wanName: [
        ''
          iifname ${q (wanIface wanName)} ${allow}${proto} dport ${port rule.externalPort} dnat to ${rule.to.host}:${toString rule.to.port} comment ${q fname}
        ''
      ])
      wans)
    (protos rule.protocol))
  fw.portForwards);

  # The accept follows the DNAT: same WAN interfaces and the same
  # sourceAllow. A packet from another zone to that host and port
  # stays on the zone policies (FR-FW-002, FR-FW-004, T-0221).
  forwardAccept = lib.concatLists (lib.mapAttrsToList (_: rule: let
    wans =
      if rule.wan == null
      then lib.filter (n: net.wans.${n}.role == "default") (lib.attrNames net.wans)
      else [rule.wan];
    allow =
      if rule.sourceAllow == []
      then ""
      else "ip saddr { ${lib.concatStringsSep ", " rule.sourceAllow} } ";
  in
    lib.concatMap (proto:
      lib.concatMap (wanName: [
        ''
          iifname ${q (wanIface wanName)} ${allow}ip daddr ${rule.to.host} ${proto} dport ${toString rule.to.port} accept
        ''
      ])
      wans)
    (protos rule.protocol))
  fw.portForwards);

  hairpin = lib.concatLists (lib.mapAttrsToList (_: rule:
    if !rule.hairpin
    then []
    else
      lib.concatMap (lanName: let
        lan = net.lans.${lanName};
      in
        lib.optionals lan.nat.hairpin (map (proto: ''
          ip saddr ${cidr lan.address lan.prefixLength} ip daddr ${rule.to.host} ${proto} dport ${toString rule.to.port} snat to ${lan.address}
        '') (protos rule.protocol))) (lib.attrNames net.lans))
  fw.portForwards);

  iif = ifaces: body:
    if ifaces == []
    then ""
    else ''
      iifname { ${list ifaces} } ${body}
    '';

  serviceRules = lib.concatLists (lib.mapAttrsToList (sname: svc: let
    ifaces = let
      named = lib.filter (iface: !lib.elem iface iptvIfaces) (lib.concatLists (map (z:
        if z == "*"
        then lib.concatLists (lib.attrValues zones)
        else inputIfaces z (zones.${z} or []))
      svc.zones));
    in
      if sname == "ssh" && config.janus.setTop.player.enable && net.lans == {}
      then lib.unique (named ++ defaultWanIfaces)
      else named;
    dport =
      if svc.port != null
      then toString svc.port
      else if sname == "ssh"
      then toString config.janus.access.ssh.port
      else if sname == "dns"
      then "53"
      else if sname == "dhcp"
      then "67"
      else null;
    proto =
      if svc.protocol != null
      then svc.protocol
      else if sname == "icmp"
      then null
      else if sname == "dhcp"
      then "udp"
      else if sname == "dns"
      then null
      else "tcp";
  in
    if sname == "icmp" || dport == null
    then []
    else if sname == "ssh"
    then [
      (iif ifaces "tcp dport ${dport} ct state new limit rate ${sshRate} accept")
      (iif ifaces "tcp dport ${dport} ct state new drop")
    ]
    else if proto == null
    then
      [
        (iif ifaces "tcp dport ${dport} accept")
        (iif ifaces "udp dport ${dport} accept")
      ]
      ++ lib.optionals svc.confine [
        "tcp dport ${dport} drop"
        "udp dport ${dport} drop"
      ]
    else
      [
        (iif ifaces "${proto} dport ${dport} accept")
      ]
      ++ lib.optional svc.confine "${proto} dport ${dport} drop")
  fw.services);

  dhcpOpen = lib.concatMap (n: let
    lan = net.lans.${n};
  in
    lib.optional lan.dhcp.enable (iif ["br-${n}"] "udp dport 67 accept")) (lib.attrNames net.lans);

  # Echo follows icmp.zones. Error ICMP and the ICMPv6 essentials stay
  # unscoped (T-0229, D-0097, *06* §8).
  icmpEcho = let
    svc = fw.services.icmp or {zones = [];};
    ifaces = lib.unique (lib.filter (iface: !lib.elem iface iptvIfaces) (lib.concatLists (map (z:
      if z == "*"
      then lib.concatLists (lib.attrValues zones)
      else inputIfaces z (zones.${z} or []))
    svc.zones)));
  in
    lib.optionals (ifaces != []) [
      (iif ifaces "icmp type echo-request accept")
      (iif ifaces "icmpv6 type echo-request accept")
    ];

  igmp = net.igmpProxy;
  igmpOn = igmp.enable && igmp.upstream != null && net.wans ? ${igmp.upstream} && igmp.downstream != [];
  igmpUp = if igmpOn then wanIface igmp.upstream else null;
  mc = config.janus.setTop.multicast;
  mcJoin =
    if !mc.enable || mc.version == null || mc.upstream == null || !(net.wans ? ${mc.upstream})
    then null
    else if mc.vlan != null && net.vlans ? ${mc.vlan}
    then vlanNetdev net.vlans.${mc.vlan}
    else wanIface mc.upstream;
  mcInput =
    if mcJoin == null
    then []
    else [
      (iif [mcJoin] "ip protocol igmp accept")
      # UDP only. 224.0.0.0/24 is link-local (mDNS). 239.255.255.250 is SSDP.
      (iif [mcJoin] "meta l4proto udp ip daddr 224.0.0.0/4 ip daddr != 224.0.0.0/24 ip daddr != 239.255.255.250 accept")
    ];
  # A second local copy of the WAN address would be the address igmpproxy
  # passes to IP_MULTICAST_IF (T-0113). The tag stays unnumbered. IGMP
  # takes its source from that device. The nat hook would store the first
  # translation (T-0114), so the set and the drop run after it.
  uplinkIs = vlan: n:
    net.wans.${n}.uplink == vlan || (vlanByRef net.wans.${n}.uplink) == vlan;
  mcDistinct =
    mcJoin != null
    && mc.vlan != null
    && net.vlans ? ${mc.vlan}
    && mc.upstream != null
    && net.wans ? ${mc.upstream}
    && !uplinkIs mc.vlan mc.upstream;
  igmpInput =
    if !igmpOn
    then []
    else
      [(iif [igmpUp] "ip protocol igmp accept")]
      ++ map (n: iif ["br-${n}"] "ip protocol igmp accept") igmp.downstream;
  igmpForward =
    if !igmpOn
    then []
    else map (n: ''
      iifname ${q igmpUp} oifname ${q "br-${n}"} ip daddr 224.0.0.0/4 accept
    '')
    igmp.downstream;

  zoneInput = lib.concatStrings (lib.mapAttrsToList (name: zone: let
    ifaces = inputIfaces name zones.${name};
    action =
      if zone.input == "accept"
      then "accept"
      else if zone.input == "reject"
      then "reject"
      else "";
  in
    lib.optionalString (action != "" && ifaces != []) (iif ifaces action))
  fw.zones);

  # Intra-zone forward. lan defaults to accept, so a packet that
  # arrives on a LAN bridge and leaves on a LAN bridge is forwarded
  # (T-0210). Zone-to-zone stays the policies list.
  zoneForward = lib.concatStrings (lib.mapAttrsToList (name: zone: let
    ifaces = zones.${name} or [];
  in
    lib.optionalString (ifaces != []) ''
      iifname { ${list ifaces} } oifname { ${list ifaces} } ${zone.forward}
    '')
  fw.zones);

  policies = lib.concatMapStrings ({
    from,
    to,
    action,
  }: let
    src = zones.${from} or [];
    dst = zones.${to} or [];
  in
    lib.optionalString (src != [] && dst != []) ''
      iifname { ${list src} } oifname { ${list dst} } ${action}
    '')
  fw.policies;

  extraRules = lib.concatMapStrings (rule: let
    src = zones.${rule.from} or [];
    dst = zones.${rule.to} or [];
  in
    lib.optionalString (src != [] && dst != []) ''
      iifname { ${list src} } oifname { ${list dst} } ${lib.optionalString (rule.protocol != null) "${rule.protocol} "}${lib.optionalString (rule.dport != null) "dport ${port rule.dport} "}${lib.optionalString (rule.dest != null) "ip daddr ${rule.dest} "}${rule.action} comment ${q rule.name}
    '')
  fw.rules;

  v6drop = lib.concatMapStrings (n:
    lib.optionalString (net.lans.${n}.ipv6.mode == "disabled") ''
      iifname ${q "br-${n}"} meta nfproto ipv6 drop
    '') (lib.attrNames net.lans);

  # Bridge isolation is L2. A host that sends to the router MAC can still
  # be forwarded back onto the same LAN unless this drop runs first (T-0213).
  isolationDrop = lib.concatMapStrings (n:
    lib.optionalString net.lans.${n}.isolation ''
      iifname ${q "br-${n}"} oifname ${q "br-${n}"} drop
    '') (lib.attrNames net.lans);

  lanMembers = lib.unique (lib.concatLists (lib.mapAttrsToList (_: lan: map resolve lan.members) net.lans));

  proxied = map (n: cidr net.lans.${n}.address net.lans.${n}.prefixLength) (lib.filter (n: net.lans.${n}.internal.intercept) (lib.attrNames net.lans));

  # Soloist picks the Connect TCP port at start. The set stays empty
  # until janus-soloist-port writes the live listener (T-0231, D-0094).
  soloist = config.janus.soloist;
  soloistIfaces = lib.unique (lib.filter (iface: !lib.elem iface iptvIfaces) (lib.concatLists (map (z:
    if z == "*"
    then lib.concatLists (lib.attrValues zones)
    else inputIfaces z (zones.${z} or []))
  soloist.zones)));
  soloistTcp =
    lib.optionalString (soloist.enable && soloistIfaces != []) ''
      iifname { ${list soloistIfaces} } tcp dport @janus_soloist_port accept
      tcp dport @janus_soloist_port drop
    '';

  content = ''
    ${lib.optionalString mcDistinct ''
      map janus_mcast_src {
        type ipv4_addr : ipv4_addr
      }
    ''}
    ${lib.optionalString (proxied != []) ''
      set janus_proxied_src {
        type ipv4_addr
        flags interval
        elements = { ${lib.concatStringsSep ", " proxied} }
      }
    ''}
    ${lib.optionalString soloist.enable ''
      set janus_soloist_port {
        type inet_service
      }
    ''}

    chain input {
      type filter hook input priority 0; policy drop;
      iifname "lo" accept
      ct state established,related accept
      ct state invalid drop
      icmp type { destination-unreachable, time-exceeded, parameter-problem } accept
      icmpv6 type { destination-unreachable, packet-too-big, time-exceeded, parameter-problem, nd-router-advert, nd-neighbor-solicit, nd-neighbor-advert, mld-listener-query } accept
      ${lib.concatStringsSep "\n" (lib.filter (s: s != "") (dhcpOpen ++ igmpInput ++ mcInput ++ icmpEcho ++ serviceRules))}
      ${soloistTcp}
      ${zoneInput}
      ${fw.hooks.inputExtra}
    }

    chain forward {
      type filter hook forward priority 0; policy drop;
      ct state established,related accept
      ct state invalid drop
      ${v6drop}
      ${lib.concatStringsSep "\n" igmpForward}
      ${isolationDrop}
      ${lib.concatStringsSep "\n" forwardAccept}
      ${extraRules}
      ${fw.hooks.forwardExtra}
      ${zoneForward}
      ${policies}
    }

    chain output {
      type filter hook output priority 0; policy accept;
    }

    chain prerouting {
      type nat hook prerouting priority dstnat; policy accept;
      ${lib.concatStringsSep "\n" forwards}
      ${fw.hooks.preroutingRaw}
    }

    chain postrouting {
      type nat hook postrouting priority srcnat; policy accept;
      ${lib.concatStringsSep "\n" masquerade}
      ${lib.concatStringsSep "\n" hairpin}
    }

    ${lib.optionalString (mcJoin != null) ''
      chain mcast_post {
        type filter hook postrouting priority srcnat + 50; policy accept;
        ${lib.optionalString mcDistinct ''
          oifname ${q mcJoin} ip daddr 224.0.0.0/4 ip saddr 0.0.0.0 ip saddr set ip saddr map @janus_mcast_src
        ''}
        oifname ${q mcJoin} ip daddr 224.0.0.0/4 ip saddr 0.0.0.0 drop
      }
    ''}
  '';
in {
  config = {
    networking.firewall.enable = false;
    networking.nftables.enable = true;
    networking.nftables.tables = lib.mkMerge [
      {
        janus = {
          family = "inet";
          content = content;
        };
      }
      (lib.mkIf (lanMembers != []) {
        janus-lan-guard = {
          family = "bridge";
          content = ''
            chain forward {
              type filter hook forward priority 0; policy accept;
              ${lib.concatMapStrings (iface: ''
                iifname ${q iface} udp sport 67 drop
                iifname ${q iface} udp sport 547 drop
                iifname ${q iface} ether type ip6 icmpv6 type nd-router-advert drop
              '')
              lanMembers}
            }
          '';
        };
      })
    ];
  };
}
