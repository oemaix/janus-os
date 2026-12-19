# SPDX-License-Identifier: Apache-2.0
# janus.firewall option types and nftables lowering. docs/06 §7–8, docs/08 §5.
{
  config,
  lib,
  ...
}: let
  inherit (lib) mkOption types;
in {
  imports = [./lower.nix];

  options.janus.firewall = {
    zones = mkOption {
      type = types.attrsOf (types.submodule {
        options = {
          interfaces = mkOption {
            type = types.listOf types.str;
            default = [];
            description = "Interfaces in this zone. Empty means the automatic set for that zone name.";
          };
          input = mkOption {
            type = types.enum ["accept" "drop" "reject" "ssh"];
            default = "drop";
            description = "Default policy for traffic to the router.";
          };
          forward = mkOption {
            type = types.enum ["accept" "drop" "reject"];
            default = "drop";
            description = "Default for traffic that arrives on this zone and leaves on this zone.";
          };
        };
      });
      default = {};
      description = "Firewall zones. docs/06 §8.";
    };
    policies = mkOption {
      type = types.listOf (types.submodule {
        options = {
          from = mkOption {
            type = types.str;
            description = "Source zone.";
          };
          to = mkOption {
            type = types.str;
            description = "Destination zone.";
          };
          action = mkOption {
            type = types.enum ["accept" "drop" "reject"];
            description = "Policy action.";
          };
        };
      });
      default = [
        {
          from = "lan";
          to = "wan";
          action = "accept";
        }
      ];
      description = "Zone-to-zone default policies.";
    };
    rules = mkOption {
      type = types.listOf (types.submodule {
        options = {
          name = mkOption {
            type = types.str;
            description = "Rule name.";
          };
          from = mkOption {
            type = types.str;
            description = "Source zone.";
          };
          to = mkOption {
            type = types.str;
            description = "Destination zone.";
          };
          protocol = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Transport protocol.";
          };
          dport = mkOption {
            type = types.nullOr (types.either types.int types.str);
            default = null;
            description = "Destination port or range.";
          };
          dest = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Destination address.";
          };
          action = mkOption {
            type = types.enum ["accept" "drop" "reject"];
            description = "Rule action.";
          };
        };
      });
      default = [];
      description = "Extra zone rules.";
    };
    services = mkOption {
      type = types.attrsOf (types.submodule {
        options = {
          zones = mkOption {
            type = types.listOf types.str;
            default = [];
            description = "Zones where this service is accepted.";
          };
          port = mkOption {
            type = types.nullOr types.port;
            default = null;
            description = "Service port.";
          };
          protocol = mkOption {
            type = types.nullOr (types.enum ["tcp" "udp"]);
            default = null;
            description = "Transport. Unset keeps the service's historical protocol.";
          };
          confine = mkOption {
            type = types.bool;
            default = false;
            description = ''
              Drop this port on every interface outside zones.
              A zone with input = accept does not open it.
            '';
          };
        };
      });
      default = {};
      description = "Router services opened in the named zones.";
    };
    portForwards = mkOption {
      type = types.attrsOf (types.submodule {
        options = {
          wan = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "WAN name, or null for every default WAN.";
          };
          protocol = mkOption {
            type = types.enum ["tcp" "udp" "tcp+udp"];
            default = "tcp";
            description = "Forwarded protocol.";
          };
          externalPort = mkOption {
            type = types.either types.int types.str;
            description = "External port or range.";
          };
          to.host = mkOption {
            type = types.str;
            description = "Internal host.";
          };
          to.port = mkOption {
            type = types.int;
            description = "Internal port.";
          };
          sourceAllow = mkOption {
            type = types.listOf types.str;
            default = [];
            description = "Source prefixes allowed to use the forward.";
          };
          hairpin = mkOption {
            type = types.bool;
            default = true;
            description = "NAT reflection.";
          };
        };
      });
      default = {};
      description = "Destination NAT. docs/06 §7.";
    };
    hooks = mkOption {
      type = types.submodule {
        options = {
          preroutingRaw = mkOption {
            type = types.str;
            default = "";
            description = "Raw nftables snippet in prerouting.";
          };
          forwardExtra = mkOption {
            type = types.str;
            default = "";
            description = "Raw nftables snippet in forward.";
          };
          inputExtra = mkOption {
            type = types.str;
            default = "";
            description = "Raw nftables snippet in input.";
          };
        };
      };
      default = {};
      description = "Raw nftables hooks.";
    };
    rateLimits.sshNew = mkOption {
      type = types.str;
      default = "10/minute";
      description = "Rate limit for new SSH connections.";
    };
  };

  # The option default is dropped as soon as any zones.<name> key is set
  # (T-0211). A mkDefault on the whole zone attrset is dropped as soon as
  # one field of that zone is set, so each field is mkDefault. A LAN zone
  # name that is not one of those three is created with the submodule
  # defaults. lan.input stays drop so LAN-to-router traffic is the
  # configured services (FR-FW-002, T-0216). wan and mgmt are not LAN
  # zone names (T-0217).
  config.janus.firewall.zones = lib.mkMerge (
    [
      {
        wan = {
          input = lib.mkDefault "drop";
          forward = lib.mkDefault "drop";
        };
        lan = {
          input = lib.mkDefault "drop";
          forward = lib.mkDefault "accept";
        };
        mgmt = {
          interfaces = lib.mkDefault ["tailscale0"];
          input = lib.mkDefault "ssh";
          forward = lib.mkDefault "drop";
        };
      }
    ]
    ++ map (zone: {
      ${zone} = lib.mkDefault {};
    }) (lib.filter (zone: !(lib.elem zone ["wan" "lan" "mgmt"]))
      (lib.unique (map (lan: lan.zone) (lib.attrValues config.janus.network.lans))))
  );

  # The option default is dropped as soon as any services.<name> key is
  # set (T-0225). access always sets services.ssh, and the maintenance
  # page sets services.maintenance. Each default field is mkDefault so
  # dns and icmp stay. ssh stays the access mkDefault. A mkDefault on
  # the whole service attrset is dropped as soon as one field of that
  # service is set (T-0211).
  #
  # Default dns.zones is the zones of the LANs listen.lans names
  # (T-0226, D-0100). "*" would also open port 53 on the WAN.
  config.janus.firewall.services = let
    listenLans = config.janus.dns.listen.lans;
    lans = config.janus.network.lans;
    toldNames =
      if listenLans == "all"
      then lib.attrNames lans
      else lib.filter (n: lans ? ${n}) listenLans;
    toldZones = lib.unique (map (n: lans.${n}.zone) toldNames);
  in {
    dns.zones = lib.mkDefault (
      if toldZones == []
      then ["lan"]
      else toldZones
    );
    icmp.zones = lib.mkDefault ["*"];
  };
}
