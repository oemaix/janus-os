# SPDX-License-Identifier: Apache-2.0
# Interface names shared by networkd, the firewall, and WAN health.
# A service bridge enslaves the physical WAN port, so untagged L3 moves
# to natv-<port> (T-0072).
{
  lib,
  cfg,
}: let
  portIface = name: let
    port = cfg.ports.${name} or null;
  in
    if port == null
    then name
    else if port.device != null
    then port.device
    else name;

  vlanNetdev = vlan: "${vlan.port}.${toString vlan.id}";

  vlanByRef = ref:
    lib.findFirst (
      n: n == ref || vlanNetdev cfg.vlans.${n} == ref
    )
    null (lib.attrNames cfg.vlans);

  bridgesOn = name: lib.filter (sb: sb.wan == name) (lib.attrValues cfg.serviceBridges);

  taggedBridge = name: lib.any (sb: !sb.wanUntagged) (bridgesOn name);

  untaggedBridge = name: lib.any (sb: sb.wanUntagged) (bridgesOn name);

  untaggedL3 = name:
    lib.any (
      wan: wan.uplink == name && wan.mode != "wwan" && wan.mode != "wifi"
    ) (lib.attrValues cfg.wans);

  # Untagged L3 and an untagged service bridge both want those frames.
  # Evaluation rejects that pair. Do not build a second untagged path.
  portNeedsNative = name: taggedBridge name && untaggedL3 name && !untaggedBridge name;

  resolveMember = name:
    if cfg.ports ? ${name}
    then portIface name
    else if vlanByRef name != null
    then vlanNetdev cfg.vlans.${vlanByRef name}
    else if cfg.wifi ? ${name}
    then "wifi-${name}"
    else name;

  resolveUplink = name:
    if cfg.ports ? ${name} && portNeedsNative name
    then "natv-${name}"
    else resolveMember name;

  wanIface = name: let
    wan = cfg.wans.${name};
  in
    if wan.mode == "pppoe"
    then "ppp-${name}"
    else if wan.mode == "wwan"
    then "wwan-${wan.wwan.peripheral}"
    else if wan.mode == "wifi"
    then "wifi-${wan.uplink}"
    else resolveUplink wan.uplink;

  withEgress = vlans: let
    one = lib.length vlans == 1;
  in
    map (v:
      v
      // {
        egress =
          if v.egress == null
          then one
          else v.egress;
      })
    vlans;

  evenHex = s:
    s
    != ""
    && builtins.match "[0-9A-Fa-f][0-9A-Fa-f]([0-9A-Fa-f][0-9A-Fa-f])*" s != null;
in {
  inherit
    portIface
    vlanNetdev
    vlanByRef
    bridgesOn
    taggedBridge
    untaggedBridge
    portNeedsNative
    resolveMember
    resolveUplink
    wanIface
    withEgress
    evenHex
    ;
}
