# SPDX-License-Identifier: Apache-2.0
# IGMPv2 proxy for a WAN of role iptv. docs/06 §10, FR-NET-020.
# The service bridge snoops on its own and does not use this proxy.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.janus.network;
  proxy = cfg.igmpProxy;
  ifaces = import ./ifaces.nix {inherit lib cfg;};
  upstream =
    if proxy.upstream != null && cfg.wans ? ${proxy.upstream}
    then cfg.wans.${proxy.upstream}
    else null;
  uplinkVlan =
    if upstream == null
    then null
    else ifaces.vlanByRef upstream.uplink;
  conf =
    if proxy.upstream == null || !(cfg.wans ? ${proxy.upstream})
    then ""
    else ''
      quickleave
      phyint ${ifaces.wanIface proxy.upstream} upstream ratelimit 0 threshold 1
          altnet 0.0.0.0/0
      ${lib.concatMapStrings (name: ''
          phyint br-${name} downstream ratelimit 0 threshold 1
        '')
        proxy.downstream}
    '';
in {
  config = lib.mkMerge [
    {
      assertions = lib.optionals proxy.enable [
        {
          assertion = proxy.upstream != null && cfg.wans ? ${proxy.upstream};
          message = "janus.network.igmpProxy.upstream is not a WAN.";
        }
        {
          assertion = upstream != null && upstream.role == "iptv";
          message = "janus.network.igmpProxy.upstream must be a WAN of role iptv.";
        }
        {
          assertion = proxy.downstream != [];
          message = "janus.network.igmpProxy.downstream is empty.";
        }
        {
          assertion = lib.all (name: cfg.lans ? ${name}) proxy.downstream;
          message = "janus.network.igmpProxy.downstream names a LAN that does not exist.";
        }
        {
          assertion =
            uplinkVlan
            == null
            || !lib.any (
              sb:
                sb.wan
                == cfg.vlans.${uplinkVlan}.port
                && lib.any (v: v.id == cfg.vlans.${uplinkVlan}.id) sb.vlans
            ) (lib.attrValues cfg.serviceBridges);
          message = "janus.network.igmpProxy.upstream uses a VLAN that is a service-bridge member.";
        }
      ];
    }
    (lib.mkIf proxy.enable {
      environment.etc."igmpproxy.conf".text = conf;
      systemd.services.igmpproxy = {
        description = "IGMPv2 proxy";
        after = ["systemd-networkd.service"];
        wantedBy = ["multi-user.target"];
        serviceConfig = {
          Type = "simple";
          ExecStart = "${lib.getExe pkgs.igmpproxy} -n /etc/igmpproxy.conf";
          Restart = "on-failure";
          RestartSec = 5;
        };
      };
    })
  ];
}
