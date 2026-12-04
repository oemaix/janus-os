# SPDX-License-Identifier: Apache-2.0
# Service bridge. docs/06 §3.1, D-0078.
# One VLAN-filtering bridge per WAN port. Untagged frames leave on the
# egress id only (T-0070). The WAN port is the multicast router port
# (T-0069). A tagged port that stays in a LAN is a veth, not a second
# master (T-0071). Routed VLANs are netdevs of this bridge (T-0072).
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.janus.network;
  ifaces = import ./ifaces.nix {inherit lib cfg;};
  wanNames = lib.attrNames cfg.wans;
  lanNames = lib.attrNames cfg.lans;
  sbs = cfg.serviceBridges;

  vidList = ids: lib.concatMapStringsSep " " toString (lib.sort (a: b: a < b) (lib.unique ids));

  inLan = port: lib.any (lan: lib.elem port cfg.lans.${lan}.members) lanNames;

  routedVlans = port: lib.filter (v: v.port == port) (lib.attrValues cfg.vlans);

  usedIds = port:
    lib.unique (
      lib.concatMap (sb: map (v: v.id) sb.vlans) (ifaces.bridgesOn port)
      ++ map (v: v.id) (routedVlans port)
    );

  localVid = port:
    lib.findFirst (id: !lib.elem id (usedIds port)) null (lib.reverseList (lib.range 1 4094));

  needFilter = port:
    ifaces.taggedBridge port
    || ifaces.portNeedsNative port
    || (ifaces.untaggedBridge port && routedVlans port != []);

  needLocal = port: ifaces.portNeedsNative port || (ifaces.untaggedBridge port && needFilter port);

  wanPorts = lib.unique (map (sb: sb.wan) (lib.attrValues sbs));

  ownedWan = wan:
    [53 54 50 51 52]
    ++ lib.optional (wan.dhcp.vendorClass != null || wan.dhcp.vendorClassHex != null) 60
    ++ lib.optional (wan.dhcp.clientId != null || wan.dhcp.clientIdHex != null) 61
    ++ lib.optional (wan.dhcp.hostname != null) 12;

  bridgeVlanSection = vids: egress: pvid:
    lib.optional (vids != []) (
      {VLAN = vidList vids;}
      // lib.optionalAttrs (egress != []) {EgressUntagged = vidList egress;}
      // lib.optionalAttrs (pvid != null) {PVID = pvid;}
    );

  quiet = {
    DHCP = "no";
    LinkLocalAddressing = false;
    IPv6AcceptRA = false;
    ConfigureWithoutCarrier = true;
  };

  memberships = lib.concatLists (lib.mapAttrsToList (n: sb:
    map (p: {
      inherit (p) port mode;
      bridge = n;
      inherit (sb) wan wanUntagged;
      ev = ifaces.withEgress sb.vlans;
    })
    sb.ports)
  sbs);

  byPort = lib.groupBy (m: m.port) memberships;

  untaggedMember = port: ms: let
    m = lib.head ms;
    filtering = needFilter m.wan;
    local = localVid m.wan;
    egress = lib.findFirst (v: v.egress) null m.ev;
    vids =
      if m.wanUntagged
      then lib.optional (filtering && local != null) local
      else map (v: v.id) m.ev;
    pvid =
      if m.wanUntagged
      then local
      else if egress == null
      then null
      else egress.id;
  in {
    "26-svc-u-${port}" = {
      matchConfig.Name = ifaces.portIface port;
      networkConfig =
        quiet
        // {
          Bridge = "br-svc-${m.wan}";
        };
      bridgeConfig.MulticastRouter = "no";
      bridgeVLANs = lib.optionals filtering (bridgeVlanSection vids vids (
        if filtering
        then pvid
        else null
      ));
    };
  };

  taggedVids = ms: lib.unique (lib.concatMap (m: map (v: v.id) m.ev) ms);

  taggedWan = ms: (lib.head ms).wan;

  directTagged = port: ms: {
    "26-svc-t-${port}" = {
      matchConfig.Name = ifaces.portIface port;
      networkConfig =
        quiet
        // {
          Bridge = "br-svc-${taggedWan ms}";
        };
      bridgeConfig.MulticastRouter = "no";
      bridgeVLANs = bridgeVlanSection (taggedVids ms) [] null;
    };
  };

  tapNetdev = port: {
    "27-svc-tap-${port}" = {
      netdevConfig = {
        Kind = "veth";
        Name = "sb-${port}";
      };
      peerConfig.Name = "sb-${port}-h";
    };
  };

  tapNetworks = port: ms: {
    "27-svc-tap-${port}" = {
      matchConfig.Name = "sb-${port}";
      networkConfig =
        quiet
        // {
          Bridge = "br-svc-${taggedWan ms}";
        };
      bridgeConfig.MulticastRouter = "no";
      bridgeVLANs = bridgeVlanSection (taggedVids ms) [] null;
    };
    "27-svc-tap-h-${port}" = {
      matchConfig.Name = "sb-${port}-h";
      networkConfig = quiet;
    };
  };

  taps = lib.concatLists (lib.mapAttrsToList (port: ms:
    if (lib.head ms).mode == "tagged" && inLan port
    then [
      {
        port = port;
        lanDev = ifaces.portIface port;
        host = "sb-${port}-h";
        vids = taggedVids ms;
      }
    ]
    else [])
  byPort);

  tapScript = ''
    set -eu
    have() {
      ${pkgs.iproute2}/bin/ip link show "$1" >/dev/null 2>&1
    }
    ${lib.concatMapStrings (tap: ''
        # Tagged frames only. The kernel pulls the 802.1Q header off before
        # clsact, so the protocol is all (T-0073). Untagged frames have no
        # VLAN id and stay on the LAN (T-0071). Do not delete clsact.
        if ! have ${lib.escapeShellArg tap.lanDev} || ! have ${lib.escapeShellArg tap.host}; then
          echo ${lib.escapeShellArg "janus: ${tap.lanDev} is not ready"} >&2
          exit 1
        fi
        ${pkgs.iproute2}/bin/ip link set ${lib.escapeShellArg tap.host} up
        ${pkgs.iproute2}/bin/tc qdisc add dev ${lib.escapeShellArg tap.lanDev} clsact 2>/dev/null || true
        ${lib.concatMapStrings (vid: ''
            ${pkgs.iproute2}/bin/tc filter del dev ${lib.escapeShellArg tap.lanDev} ingress pref ${toString (49100 + vid)} 2>/dev/null || true
            ${pkgs.iproute2}/bin/tc filter add dev ${lib.escapeShellArg tap.lanDev} ingress pref ${toString (49100 + vid)} protocol all flower vlan_id ${toString vid} action mirred egress redirect dev ${lib.escapeShellArg tap.host}
          '')
          tap.vids}
        ${pkgs.iproute2}/bin/tc qdisc add dev ${lib.escapeShellArg tap.host} clsact 2>/dev/null || true
        ${pkgs.iproute2}/bin/tc filter del dev ${lib.escapeShellArg tap.host} ingress pref 49100 2>/dev/null || true
        ${pkgs.iproute2}/bin/tc filter add dev ${lib.escapeShellArg tap.host} ingress pref 49100 protocol all matchall action mirred egress redirect dev ${lib.escapeShellArg tap.lanDev}
      '')
      taps}
  '';

  pcpRules = lib.concatLists (lib.mapAttrsToList (_: ms:
    if (lib.head ms).mode != "untagged"
    then []
    else let
      m = lib.head ms;
      egress = lib.findFirst (v: v.egress) null m.ev;
    in
      if m.wanUntagged || egress == null || egress.priority == 0
      then []
      else [
        {
          dev = ifaces.portIface m.port;
          wanDev = ifaces.portIface m.wan;
          vid = egress.id;
          inherit (egress) priority;
        }
      ])
  byPort);

  pcpByWan = lib.groupBy (r: r.wanDev) pcpRules;

  chainName = dev: "out_${builtins.replaceStrings ["-" "."] ["_" "_"] dev}";

  pcpNft =
    if pcpRules == []
    then ""
    else ''
      table bridge janus_svc_pcp {
        chain prerouting {
          type filter hook prerouting priority -190; policy accept;
          ${lib.concatMapStrings (r: ''
          iifname "${r.dev}" ether type != 0x8100 meta priority set ${toString r.priority}
        '')
        pcpRules}
        }
      }
      table netdev janus_svc_pcp {
        ${lib.concatMapStrings (dev: ''
        chain ${chainName dev} {
          type filter hook egress device "${dev}" priority 0; policy accept;
          ${lib.concatMapStrings (r: ''
          meta priority ${toString r.priority} vlan id ${toString r.vid} vlan pcp set ${toString r.priority}
          meta priority ${toString r.priority} vlan id ${toString r.vid} vlan dei set 0
        '') (lib.unique (map (r: {inherit (r) priority vid;}) pcpByWan.${dev}))}
        }
      '') (lib.attrNames pcpByWan)}
      }
    '';

  pcpScript = ''
    set -eu
    ${lib.concatMapStrings (dev: ''
      if [ ! -e ${lib.escapeShellArg "/sys/class/net/${dev}"} ]; then
        echo ${lib.escapeShellArg "janus: ${dev} is not ready"} >&2
        exit 1
      fi
    '') (lib.unique (map (r: r.dev) pcpRules ++ map (r: r.wanDev) pcpRules))}
    ${pkgs.nftables}/bin/nft delete table bridge janus_svc_pcp 2>/dev/null || true
    ${pkgs.nftables}/bin/nft delete table netdev janus_svc_pcp 2>/dev/null || true
    ${pkgs.nftables}/bin/nft -f /etc/janus/svc-pcp.nft
  '';

  applyScript = ''
    set -eu
    while true; do
      ${lib.optionalString (taps != []) "${pkgs.bash}/bin/bash /etc/janus/svc-tap.sh || true\n"}
      ${lib.optionalString (pcpNft != "") "${pkgs.bash}/bin/bash /etc/janus/svc-pcp.sh || true\n"}
      ${pkgs.coreutils}/bin/sleep 5
    done
  '';

  wanBundle = port: let
    filtering = needFilter port;
    local = localVid port;
    vids =
      lib.concatMap (sb: map (v: v.id) sb.vlans) (ifaces.bridgesOn port)
      ++ map (v: v.id) (routedVlans port)
      ++ lib.optional (needLocal port && local != null) local;
    egress = lib.optional (needLocal port && local != null) local;
    vlanDevs =
      map ifaces.vlanNetdev (routedVlans port)
      ++ lib.optional (ifaces.portNeedsNative port) "natv-${port}";
  in {
    netdevs =
      {
        "25-svc-br-${port}" = {
          netdevConfig = {
            Kind = "bridge";
            Name = "br-svc-${port}";
          };
          bridgeConfig =
            {
              STP = false;
              VLANFiltering = filtering;
              MulticastSnooping = true;
              MulticastIGMPVersion = 2;
            }
            // lib.optionalAttrs filtering {DefaultPVID = "none";};
        };
      }
      // lib.optionalAttrs (ifaces.portNeedsNative port && local != null) {
        "27-svc-native-${port}" = {
          netdevConfig = {
            Kind = "vlan";
            Name = "natv-${port}";
          };
          vlanConfig = {
            Id = local;
            Protocol = "802.1q";
          };
        };
      };
    networks = {
      "25-svc-br-${port}" = {
        matchConfig.Name = "br-svc-${port}";
        networkConfig =
          quiet
          // lib.optionalAttrs (vlanDevs != []) {VLAN = vlanDevs;};
      };
      "25-svc-port-${port}" = {
        matchConfig.Name = ifaces.portIface port;
        networkConfig =
          quiet
          // {
            Bridge = "br-svc-${port}";
          };
        # Reports are forwarded only to a multicast router port (T-0069).
        bridgeConfig.MulticastRouter = "permanent";
        bridgeVLANs = lib.optionals filtering (bridgeVlanSection vids egress (
          if egress == []
          then null
          else lib.head egress
        ));
      };
    };
  };

  bundles = map wanBundle wanPorts;

  memberNetworks = lib.mkMerge (lib.mapAttrsToList (port: ms:
    if (lib.head ms).mode == "untagged"
    then untaggedMember port ms
    else if inLan port
    then tapNetworks port ms
    else directTagged port ms)
  byPort);

  tapNetdevs = lib.mkMerge (lib.mapAttrsToList (port: ms:
    lib.optionalAttrs ((lib.head ms).mode == "tagged" && inLan port) (tapNetdev port))
  byPort);
in {
  config = lib.mkMerge [
    {
      assertions =
        lib.concatLists (lib.mapAttrsToList (n: sb: let
          ev = ifaces.withEgress sb.vlans;
          egressN = lib.length (lib.filter (v: v.egress) ev);
        in
          [
            {
              assertion = cfg.ports ? ${sb.wan};
              message = "janus.network.serviceBridges.${n}.wan is not an Ethernet port.";
            }
            {
              assertion = !inLan sb.wan;
              message = "janus.network.serviceBridges.${n}.wan is a LAN member.";
            }
            {
              assertion = sb.wanUntagged -> sb.vlans == [];
              message = "janus.network.serviceBridges.${n}.wanUntagged needs an empty vlans list.";
            }
            {
              assertion = (!sb.wanUntagged) -> sb.vlans != [];
              message = "janus.network.serviceBridges.${n} needs one or more VLANs.";
            }
            {
              assertion = sb.vlans == [] || egressN == 1;
              message = "janus.network.serviceBridges.${n} needs exactly one egress VLAN.";
            }
            {
              assertion = lib.length (lib.unique (map (v: v.id) sb.vlans)) == lib.length sb.vlans;
              message = "janus.network.serviceBridges.${n} repeats a VLAN id.";
            }
            {
              assertion = lib.length (lib.unique (map (p: p.port) sb.ports)) == lib.length sb.ports;
              message = "janus.network.serviceBridges.${n} repeats a port.";
            }
            {
              assertion = lib.all (p: p.port != sb.wan) sb.ports;
              message = "janus.network.serviceBridges.${n} lists its WAN port as a member.";
            }
            {
              assertion = lib.all (p: cfg.ports ? ${p.port}) sb.ports;
              message = "janus.network.serviceBridges.${n} has a member that is not an Ethernet port.";
            }
            {
              assertion = lib.all (p: p.mode != "tagged" || !sb.wanUntagged) sb.ports;
              message = "janus.network.serviceBridges.${n} tagged port needs VLAN ids.";
            }
            {
              assertion = lib.stringLength "br-svc-${sb.wan}" <= 15;
              message = "janus.network.serviceBridges.${n}.wan makes the bridge name longer than 15 characters.";
            }
            {
              assertion = lib.stringLength "natv-${sb.wan}" <= 15;
              message = "janus.network.serviceBridges.${n}.wan makes the untagged WAN name longer than 15 characters.";
            }
          ]
          ++ lib.concatMap (p:
            lib.optionals (p.mode == "untagged") [
              {
                assertion = !inLan p.port;
                message = "janus.network.serviceBridges.${n} port ${p.port} is untagged and still a LAN member.";
              }
            ]
            ++ lib.optionals (p.mode == "tagged" && inLan p.port) [
              {
                assertion = lib.stringLength "sb-${p.port}-h" <= 15;
                message = "janus.network.serviceBridges.${n} port ${p.port} makes the tap name longer than 15 characters.";
              }
            ])
          sb.ports
          ++ lib.optional (needLocal sb.wan) {
            assertion = localVid sb.wan != null;
            message = "janus.network.serviceBridges.${n}.wan has no free VLAN id for untagged frames.";
          })
        sbs)
        ++ [
          {
            assertion = let
              ports = lib.concatMap (sb: map (p: p.port) (lib.filter (p: p.mode == "untagged") sb.ports)) (lib.attrValues sbs);
            in
              lib.length ports == lib.length (lib.unique ports);
            message = "Two service bridges take the same port as untagged.";
          }
        ]
        ++ lib.mapAttrsToList (port: ms: {
          assertion =
            lib.length (lib.unique (map (m: m.wan) ms))
            == 1
            && (lib.all (m: m.mode == "tagged") ms || lib.length ms == 1);
          message = "Port ${port} is in more than one service bridge.";
        })
        byPort
        ++ lib.concatMap (port: let
          untagged = lib.filter (sb: sb.wan == port && sb.wanUntagged) (lib.attrValues sbs);
          ids = lib.concatMap (sb: map (v: v.id) sb.vlans) (ifaces.bridgesOn port);
        in [
          {
            assertion = lib.length untagged <= 1;
            message = "Two untagged service bridges use port ${port}.";
          }
          {
            assertion = lib.length ids == lib.length (lib.unique ids);
            message = "A VLAN id on port ${port} is in more than one service bridge.";
          }
          {
            assertion = !(ifaces.untaggedBridge port && lib.any (w: cfg.wans.${w}.uplink == port && cfg.wans.${w}.mode != "wwan" && cfg.wans.${w}.mode != "wifi") wanNames);
            message = "Port ${port} is an untagged WAN and an untagged service bridge.";
          }
        ])
        wanPorts
        ++ lib.concatMap (n: let
          wan = cfg.wans.${n};
          ref = ifaces.vlanByRef wan.uplink;
        in
          lib.optional (ref != null) {
            assertion = !lib.any (sb: sb.wan == cfg.vlans.${ref}.port && lib.any (v: v.id == cfg.vlans.${ref}.id) sb.vlans) (lib.attrValues sbs);
            message = "VLAN ${toString cfg.vlans.${ref}.id} on ${cfg.vlans.${ref}.port} is a WAN uplink and a service-bridge member.";
          })
        wanNames
        ++ lib.concatMap (n: let
          wan = cfg.wans.${n};
          dhcp = wan.dhcp;
        in
          [
            {
              assertion = wan.role != "iptv" || builtins.elem wan.mode ["dhcp" "pppoe" "static"];
              message = "janus.network.wans.${n}.role iptv is dhcp, pppoe, or static.";
            }
            {
              assertion = !wan.nat || wan.role == "iptv";
              message = "janus.network.wans.${n}.nat is only for role iptv.";
            }
            {
              assertion = lib.count (x: x != null) [dhcp.vendorClass dhcp.vendorClassHex] <= 1;
              message = "janus.network.wans.${n}.dhcp sets both vendorClass and vendorClassHex.";
            }
            {
              assertion = lib.count (x: x != null) [dhcp.clientId dhcp.clientIdHex] <= 1;
              message = "janus.network.wans.${n}.dhcp sets both clientId and clientIdHex.";
            }
            {
              assertion = dhcp.vendorClassHex == null || ifaces.evenHex dhcp.vendorClassHex;
              message = "janus.network.wans.${n}.dhcp.vendorClassHex is not even-length hexadecimal.";
            }
            {
              assertion = dhcp.clientIdHex == null || ifaces.evenHex dhcp.clientIdHex;
              message = "janus.network.wans.${n}.dhcp.clientIdHex is not even-length hexadecimal.";
            }
            {
              assertion =
                (dhcp.clientId == null && dhcp.clientIdHex == null)
                || builtins.elem wan.mode ["dhcp" "wwan" "wifi"];
              message = "janus.network.wans.${n}.dhcp.clientId needs mode dhcp, wwan, or wifi.";
            }
            {
              assertion =
                (dhcp.clientId == null && dhcp.clientIdHex == null)
                || lib.all (r: builtins.match "[0-9]+" r != null) dhcp.requestOptions;
              message = "janus.network.wans.${n}.dhcp.requestOptions must be option numbers when a client id is set.";
            }
          ]
          ++ lib.concatMap (opt: [
            {
              assertion = ifaces.evenHex opt.hex;
              message = "janus.network.wans.${n}.dhcp.rawOptions code ${toString opt.code} is not even-length hexadecimal.";
            }
            {
              assertion = !lib.elem opt.code (ownedWan wan);
              message = "janus.network.wans.${n}.dhcp.rawOptions reuses option ${toString opt.code}.";
            }
          ])
          dhcp.rawOptions)
        wanNames
        ++ lib.concatLists (lib.mapAttrsToList (n: lan:
          map (opt: {
            assertion = ifaces.evenHex opt.hex && !lib.elem opt.code [3 6];
            message = "janus.network.lans.${n}.dhcp.rawOptions code ${toString opt.code} is not even-length hexadecimal, or the LAN server already owns it.";
          })
          lan.dhcp.rawOptions)
        cfg.lans);
    }
    (lib.mkIf (sbs != {}) {
      networking.useNetworkd = true;
      systemd.network.netdevs = lib.mkMerge (
        map (b: b.netdevs) bundles ++ [tapNetdevs]
      );
      systemd.network.networks = lib.mkMerge (
        map (b: b.networks) bundles ++ [memberNetworks]
      );
      environment.etc = lib.mkMerge [
        (lib.optionalAttrs (taps != []) {
          "janus/svc-tap.sh".text = tapScript;
        })
        (lib.optionalAttrs (pcpNft != "") {
          "janus/svc-pcp.nft".text = pcpNft;
          "janus/svc-pcp.sh".text = pcpScript;
        })
        (lib.optionalAttrs (taps != [] || pcpNft != "") {
          "janus/svc-apply.sh".text = applyScript;
        })
      ];
      systemd.services = lib.mkMerge [
        (lib.optionalAttrs (taps != [] || pcpNft != "") {
          janus-svc-port = {
            description = "Keep service-bridge taps and 802.1p rules installed";
            after = ["systemd-networkd.service" "nftables.service"];
            wantedBy = ["multi-user.target"];
            serviceConfig = {
              Type = "simple";
              ExecStart = "${pkgs.bash}/bin/bash /etc/janus/svc-apply.sh";
              Restart = "on-failure";
              RestartSec = 2;
            };
          };
        })
      ];
    })
  ];
}
