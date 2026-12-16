# SPDX-License-Identifier: Apache-2.0
# The player and the local multicast join.
# docs/08 §1i, D-0082, D-0083, FR-STB-003.
{
  config,
  lib,
  options,
  pkgs,
  janusKodiChannel ? null,
  janusBuildPkgs ? pkgs,
  ...
}: let
  inherit (lib) mkOption types;
  cfg = config.janus.setTop;
  net = config.janus.network;
  # docs/10 §3.10, plus the CI guest. A board marked no is not here.
  playerBoards = [
    "le-potato"
    "rockpi-4c"
    "rpi4"
    "rpi3"
    "rpi2"
    "yanyu-stx-r19f"
    "bestv-r3300-l"
    "jiesai-s65"
    "toybrick-tb-rk3399prod"
    "intel-nuc-d54250wyk"
    "khadas-vim1"
    "x86_64-test"
  ];
  vlanNetdev = vlan: "${vlan.port}.${toString vlan.id}";
  vlanByRef = ref:
    lib.findFirst (
      n: n == ref || vlanNetdev net.vlans.${n} == ref
    ) null (lib.attrNames net.vlans);
  portIface = name: let
    port = net.ports.${name};
  in
    if port.device != null
    then port.device
    else name;
  resolve = name:
    if net.ports ? ${name}
    then portIface name
    else if vlanByRef name != null
    then vlanNetdev net.vlans.${vlanByRef name}
    else name;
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
  mc = cfg.multicast;
  reg = cfg.registration;
  wanNames = lib.attrNames net.wans;
  iptvNames = lib.filter (n: net.wans.${n}.role == "iptv") wanNames;
  uplinkIs = vlan: n:
    net.wans.${n}.uplink == vlan || (vlanByRef net.wans.${n}.uplink) == vlan;
  vlanIsUpstream =
    mc.vlan != null
    && mc.upstream != null
    && net.wans ? ${mc.upstream}
    && uplinkIs mc.vlan mc.upstream;
  joinIface =
    if mc.vlan != null && net.vlans ? ${mc.vlan}
    then vlanNetdev net.vlans.${mc.vlan}
    else if mc.upstream != null && net.wans ? ${mc.upstream}
    then wanIface mc.upstream
    else null;
  versionN =
    if mc.version == "v2"
    then "2"
    else "3";
  mcOn = mc.enable && joinIface != null && mc.version != null;
  # A distinct tag is not the WAN that already has the lease.
  distinctTag = mcOn && mc.vlan != null && net.vlans ? ${mc.vlan} && !vlanIsUpstream;
  sourceIface =
    if distinctTag && mc.upstream != null && net.wans ? ${mc.upstream}
    then wanIface mc.upstream
    else "";
  # Same index as modules/janus/network/lower.nix wanTable: 100 + n.
  wanIndex = lib.listToAttrs (lib.imap0 (i: n: {
      name = n;
      value = i;
    })
    wanNames);
  mcTable =
    if mcOn && mc.upstream != null && net.wans ? ${mc.upstream}
    then toString (100 + wanIndex.${mc.upstream})
    else "";
  # Distinct from the WAN table 100 + n. The oif rule is before 10000 + n.
  mcJoinTable =
    if distinctTag
    then 3000 + wanIndex.${mc.upstream}
    else null;
  pppDev =
    if sourceIface != "" && lib.hasPrefix "ppp-" sourceIface
    then sourceIface
    else if sourceIface == "" && joinIface != null && lib.hasPrefix "ppp-" joinIface
    then joinIface
    else "";
  playerOn = cfg.player.enable;
  video = config.janus.video;
  # The channel owns the FFmpeg patches. This tree only picks the output.
  # amlogic: GXL stateful H.264. request: Pi 4 HEVC and the other ARM
  # boards. vaapi: the Yanyu and the CI guest. D-0082.
  playerVariant =
    if lib.elem config.janus.hardware.board ["le-potato" "bestv-r3300-l" "jiesai-s65" "khadas-vim1"]
    then "amlogic"
    else if pkgs.stdenv.hostPlatform.isx86_64
    then "vaapi"
    else "request";
  playerPkg =
    if !playerOn || janusKodiChannel == null
    then null
    else pkgs.callPackage "${janusKodiChannel}/pkgs/kodi-gbm" {variant = playerVariant;};
  # Bars and a 440 Hz tone. No carrier stream: that protocol is not
  # measured (Q-0089). The file is data, so the build host writes it.
  clip =
    if !playerOn
    then null
    else
      janusBuildPkgs.runCommand "janus-player-clip.mkv" {} ''
        ${janusBuildPkgs.ffmpeg}/bin/ffmpeg -hide_banner -loglevel error \
          -f lavfi -i 'testsrc2=size=640x360:rate=25' \
          -f lavfi -i 'sine=frequency=440:sample_rate=48000' \
          -t 8 -shortest \
          -c:v libx264 -pix_fmt yuv420p -preset veryfast \
          -c:a aac -ac 2 \
          -f matroska "$out"
      '';
  # Launcher names. virtio is QEMU's Virtual-1. The others match
  # janus.video.output, which the kodi-gbm wrapper already accepts.
  kodiConnector =
    if video.output == "virtio"
    then "Virtual-1"
    else video.output;
  # Playback PCMs whose card or name contains hdmi, in /proc/asound order.
  # hdmi and hdmi0 are the first. hdmi1 is the second. The NUC DisplayPort
  # PCM is named by that same HDA HDMI codec, so dp uses the first.
  # vga and virtio have no HDMI PCM (T-0117).
  hdmiPcm =
    if video.output == "hdmi" || video.output == "hdmi0" || video.output == "dp"
    then "0"
    else if video.output == "hdmi1"
    then "1"
    else "";
  mesonPlayer =
    playerOn
    && lib.elem config.janus.hardware.board ["le-potato" "bestv-r3300-l" "jiesai-s65" "khadas-vim1"];
  firmwareSlice = import ./hardware/firmware-slice.nix {
    inherit lib pkgs;
    builderPkgs = janusBuildPkgs;
  };
  # GXL names the driver requests. S905L still has no VP9 block. FR-STB-007.
  mesonFirmware = firmwareSlice {
    pname = "meson-vdec-firmware";
    description = "Amlogic GXL video decoder firmware";
    paths = [
      "meson/vdec/gxl_mpeg12.bin"
      "meson/vdec/gxl_h264.bin"
      "meson/vdec/gxl_vp9.bin"
    ];
  };
in {
  options.janus.setTop = {
    player.enable = mkOption {
      type = types.bool;
      default = false;
      description = ''
        kodi-gbm on the connector janus.video.output names.
        False adds no package. True plays a generated local file.
        A carrier address is not configuration (Q-0089).
      '';
    };
    player.program = mkOption {
      type = types.enum ["kodi"];
      default = "kodi";
      description = "Read only when player.enable is true.";
    };
    multicast.enable = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Join multicast on this board (D-0086). False does not join.
        A distinct tag is not given the WAN address (T-0113). No group is configuration.
        This does not start Kodi and does not read janus.video.
      '';
    };
    multicast.version = mkOption {
      type = types.nullOr (types.enum ["v2" "v3"]);
      default = null;
      description = "IGMP version. Required when multicast.enable is true. Not detected.";
    };
    multicast.upstream = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "WAN the join uses. The iptv WAN when one exists, otherwise the default WAN.";
    };
    multicast.vlan = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "A janus.network.vlans name for the stream tag. Null uses that WAN's tag. Not another WAN.";
    };
    registration.protocol = mkOption {
      type = types.enum ["none" "eds"];
      default = "none";
      description = "none sends nothing. eds fails until the HTTP exchange is written (D-0084).";
    };
    registration.url = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "Authentication URL the operator copied. Required for eds. No default.";
    };
    registration.account = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "Service account. Required for eds.";
    };
    registration.passwordSecret = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "sops name of the service password. Required for eds.";
    };
    registration.wan = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "WAN whose address eds uses. Required for eds.";
    };
  };

  config = {
    assertions = [
      {
        assertion = !cfg.player.enable || lib.elem config.janus.hardware.board playerBoards;
        message = "janus.setTop.player.enable needs a board docs/10 §3.10 lists. x86_64-test may enable it for evaluation.";
      }
      {
        assertion = !cfg.player.enable || (config.janus.video.enable && config.janus.video.output != null);
        message = "janus.setTop.player.enable needs janus.video.enable and janus.video.output (D-0085).";
      }
      {
        assertion = !cfg.player.enable || janusKodiChannel != null;
        message = "janus.setTop.player.enable needs the oh-my-nix-channel input (D-0082).";
      }
      {
        assertion = !cfg.player.enable || cfg.player.program == "kodi";
        message = "janus.setTop.player.program is kodi.";
      }
      {
        assertion = mc.enable || (mc.version == null && mc.upstream == null && mc.vlan == null);
        message = "janus.setTop.multicast.enable is false. Leave version, upstream, and vlan unset.";
      }
      {
        assertion = !mc.enable || mc.version != null;
        message = "janus.setTop.multicast.enable needs version v2 or v3.";
      }
      {
        assertion = !mc.enable || (mc.upstream != null && net.wans ? ${mc.upstream});
        message = "janus.setTop.multicast.upstream must name a WAN.";
      }
      {
        assertion =
          !mc.enable
          || mc.upstream == null
          || !(net.wans ? ${mc.upstream})
          || (
            if iptvNames != []
            then net.wans.${mc.upstream}.role == "iptv"
            else net.wans.${mc.upstream}.role == "default"
          );
        message = "janus.setTop.multicast.upstream is the iptv WAN when one exists, otherwise the default WAN (docs/08 §1i).";
      }
      {
        assertion = !mc.enable || mc.vlan == null || net.vlans ? ${mc.vlan};
        message = "janus.setTop.multicast.vlan must name a janus.network.vlans entry, or stay unset.";
      }
      {
        assertion =
          !mc.enable
          || mc.vlan == null
          || !(net.vlans ? ${mc.vlan})
          || vlanIsUpstream
          || !lib.any (uplinkIs mc.vlan) wanNames;
        message = "janus.setTop.multicast.vlan is the stream tag. It is not another WAN (FR-STB-003).";
      }
      {
        assertion =
          !mc.enable
          || mc.vlan == null
          || !(net.vlans ? ${mc.vlan})
          || !lib.any (members:
            lib.elem mc.vlan members || lib.elem (vlanNetdev net.vlans.${mc.vlan}) members)
          (map (lan: lan.members) (lib.attrValues net.lans));
        message = "janus.setTop.multicast.vlan is the stream tag. It is not a LAN member.";
      }
      {
        assertion = reg.protocol != "none" || (reg.url == null && reg.account == null && reg.passwordSecret == null && reg.wan == null);
        message = "janus.setTop.registration.protocol is none and sends nothing. Leave url, account, passwordSecret, and wan unset (D-0083).";
      }
      {
        assertion = reg.protocol != "eds" || (reg.url != null && reg.account != null && reg.passwordSecret != null && reg.wan != null);
        message = "janus.setTop.registration.protocol = eds needs url, account, passwordSecret, and wan (D-0083).";
      }
      {
        assertion = reg.protocol != "eds" || reg.wan == null || net.wans ? ${reg.wan};
        message = "janus.setTop.registration.wan must name a WAN.";
      }
      {
        assertion =
          reg.protocol != "eds"
          || reg.wan == null
          || !(net.wans ? ${reg.wan})
          || (
            if iptvNames != []
            then net.wans.${reg.wan}.role == "iptv"
            else net.wans.${reg.wan}.role == "default"
          );
        message = "janus.setTop.registration.wan is the iptv WAN when one exists, otherwise the default WAN.";
      }
      {
        assertion =
          reg.protocol != "eds"
          || reg.passwordSecret == null
          || (
            (options ? sops)
            && (config.sops.secrets ? ${reg.passwordSecret})
            && (builtins.tryEval config.sops.secrets.${reg.passwordSecret}.sopsFile).success
          );
        message = "janus.setTop.registration.passwordSecret needs sops.secrets.<name>.sopsFile.";
      }
      {
        assertion = reg.protocol != "eds";
        message = "janus.setTop.registration.protocol = eds waits for the HTTP exchange (D-0084). none, the WANs, and multicast do not wait.";
      }
    ];

    # GXL decoder firmware. The profile does not claim VP9 on S905L.
    hardware.firmware = lib.mkIf mesonPlayer [mesonFirmware];

    users.users.janus-player = lib.mkIf playerOn {
      isSystemUser = true;
      group = "janus-player";
      extraGroups = ["video" "render" "audio" "input"];
      home = "/var/lib/janus/kodi";
      createHome = false;
    };
    users.groups.janus-player = lib.mkIf playerOn {};
    users.groups.render = lib.mkIf playerOn {};

    systemd.tmpfiles.rules = lib.mkIf playerOn [
      "d /var/lib/janus/kodi 0755 janus-player janus-player - -"
      "d /var/lib/janus/kodi/userdata 0755 janus-player janus-player - -"
    ];

    environment.systemPackages = lib.optional (playerPkg != null) playerPkg;

    # ALSA, not PipeWire. The picture option stays silent. This service
    # plays the clip's tone on the HDMI playback PCM for that connector.
    # The match ignores case, and a missing index does not use another
    # device (T-0116, T-0117).
    systemd.services.janus-player = lib.mkIf (playerOn && playerPkg != null) {
      description = "Kodi on the board connector";
      wantedBy = ["multi-user.target"];
      after = ["systemd-tmpfiles-setup.service" "systemd-udev-trigger.service"];
      wants = ["systemd-udev-trigger.service"];
      environment = {
        JANUS_PLAYER_BIN = "${playerPkg}/bin/kodi-gbm";
        JANUS_PLAYER_CLIP = clip;
        JANUS_PLAYER_CONNECTOR = kodiConnector;
        JANUS_PLAYER_HDMI = hdmiPcm;
        JANUS_PLAYER_MODE =
          if video.mode == null
          then ""
          else video.mode;
        KODI_DATA = "/var/lib/janus/kodi";
      };
      serviceConfig = {
        Type = "simple";
        User = "janus-player";
        Group = "janus-player";
        SupplementaryGroups = ["video" "render" "audio" "input"];
        Restart = "on-failure";
        RestartSec = 3;
        RuntimeDirectory = "janus-player";
        ExecStart = pkgs.writeShellScript "janus-player" ''
          set -eu
          i=0
          while [ ! -e /dev/dri/card0 ] && [ "$i" -lt 30 ]; do
            sleep 1
            i=$((i + 1))
          done
          conf=$RUNTIME_DIRECTORY/asound.conf
          pcm=
          if [ -n "$JANUS_PLAYER_HDMI" ]; then
            i=0
            while [ "$i" -lt 15 ]; do
              pcm=$(${pkgs.gawk}/bin/awk -v want="$JANUS_PLAYER_HDMI" '
                # BEGIN hdmi-pcm
                FNR == NR {
                  if ($0 ~ /^[ ]*[0-9]+[ ]+\[/) {
                    line = tolower($0)
                    if (line ~ /hdmi/) hdmicard[$1 + 0] = 1
                  }
                  next
                }
                {
                  line = tolower($0)
                  if ($1 ~ /^[0-9]+-[0-9]+:$/ && line ~ /playback/) {
                    split($1, a, "-")
                    card = a[1] + 0
                    dev = a[2]
                    sub(/:$/, "", dev)
                    if (line ~ /hdmi/ || hdmicard[card]) pcms[n++] = card " " (dev + 0)
                  }
                }
                END {
                  if ((want + 0) < n) print pcms[want + 0]
                }
                # END hdmi-pcm
              ' /proc/asound/cards /proc/asound/pcm 2>/dev/null || true)
              if [ -n "$pcm" ]; then
                break
              fi
              sleep 1
              i=$((i + 1))
            done
          fi
          if [ -n "$pcm" ]; then
            set -- $pcm
            cat > "$conf" <<EOF
          pcm.!default {
            type hw
            card $1
            device $2
          }
          ctl.!default {
            type hw
            card $1
          }
          EOF
            export ALSA_CONFIG_PATH=$conf
          fi
          settings=$KODI_DATA/userdata/guisettings.xml
          if [ ! -e "$settings" ]; then
            mkdir -p "$KODI_DATA/userdata"
            cat > "$settings" <<'EOF'
          <?xml version="1.0" encoding="UTF-8"?>
          <settings version="4">
              <setting id="audiooutput.audiodevice" default="false">ALSA:default</setting>
              <setting id="audiooutput.channels" default="false">2</setting>
          </settings>
          EOF
          fi
          if [ -n "$JANUS_PLAYER_MODE" ]; then
            exec "$JANUS_PLAYER_BIN" --connector "$JANUS_PLAYER_CONNECTOR" --mode "$JANUS_PLAYER_MODE" -- "$JANUS_PLAYER_CLIP"
          fi
          exec "$JANUS_PLAYER_BIN" --connector "$JANUS_PLAYER_CONNECTOR" -- "$JANUS_PLAYER_CLIP"
        '';
      };
    };

    systemd.network.networks = lib.mkIf distinctTag {
      "46-multicast-${mc.vlan}" = {
        matchConfig.Name = vlanNetdev net.vlans.${mc.vlan};
        linkConfig.RequiredForOnline = "no";
        networkConfig = {
          DHCP = "no";
          IPv6AcceptRA = false;
          # No link-local and no copied lease. IGMP uses the first address
          # on this device, and a second local copy of the WAN address is
          # the address igmpproxy resolves (T-0110, T-0113).
          LinkLocalAddressing = "no";
          ConfigureWithoutCarrier = true;
        };
        # The tag route exists only while the upstream address exists.
        # This NixOS pin does not accept ManageForeignRoutes in
        # networkConfig. The key is still [Network] (T-0113).
        extraConfig = ''
          [Network]
          ManageForeignRoutes=no
        '';
        # The rule stays. The route does not: it would outlive the address.
        routingPolicyRules = [
          {
            To = "224.0.0.0/4";
            OutgoingInterface = vlanNetdev net.vlans.${mc.vlan};
            Table = mcJoinTable;
            Priority = 8000 + wanIndex.${mc.upstream};
            Family = "ipv4";
          }
        ];
      };
    };

    systemd.network.config.routeTables = lib.mkIf distinctTag {
      "janus-mcast-${mc.vlan}" = mcJoinTable;
    };

    # No group is configuration (D-0084). The player opens that address.
    # This service gives the report a source and an IGMP version, and it
    # retries when the VLAN or the PPP session is late (T-0110).
    systemd.services.janus-multicast = lib.mkIf mcOn {
      description = "IGMP join on the multicast interface";
      after = ["systemd-networkd.service" "nftables.service"];
      wants = ["nftables.service"];
      wantedBy = ["multi-user.target"];
      environment = {
        JANUS_MCAST_IFACE = joinIface;
        JANUS_MCAST_VERSION = versionN;
        JANUS_MCAST_SOURCE = sourceIface;
        JANUS_MCAST_TABLE = mcTable;
        JANUS_MCAST_JOIN = if mcJoinTable == null then "" else toString mcJoinTable;
        JANUS_MCAST_PPP = pppDev;
      };
      serviceConfig = {
        Type = "simple";
        Restart = "on-failure";
        RestartSec = 5;
        AmbientCapabilities = "CAP_NET_ADMIN";
        CapabilityBoundingSet = "CAP_NET_ADMIN";
        ExecStart = pkgs.writeShellScript "janus-multicast" ''
          set -eu
          iface=$JANUS_MCAST_IFACE
          version=$JANUS_MCAST_VERSION
          source=''${JANUS_MCAST_SOURCE:-}
          table=''${JANUS_MCAST_TABLE:-}
          join=''${JANUS_MCAST_JOIN:-}
          ppp=''${JANUS_MCAST_PPP:-}
          ip=${pkgs.iproute2}/bin/ip
          nft=${pkgs.nftables}/bin/nft
          have_addr() {
            "$ip" -4 -o addr show dev "$1" | ${pkgs.gawk}/bin/awk 'NF { found = 1 } END { exit found ? 0 : 1 }'
          }
          global_addr() {
            "$ip" -4 -o addr show dev "$1" scope global | ${pkgs.gawk}/bin/awk 'NR == 1 { split($4, a, "/"); print a[1]; exit }' || true
          }
          i=0
          while [ ! -e "/proc/sys/net/ipv4/conf/$iface/force_igmp_version" ] && [ "$i" -lt 60 ]; do
            sleep 1
            i=$((i + 1))
          done
          if [ ! -e "/proc/sys/net/ipv4/conf/$iface/force_igmp_version" ]; then
            echo "janus: multicast interface $iface is not up" >&2
            exit 1
          fi
          if [ -n "$source" ]; then
            i=0
            while [ -z "$(global_addr "$source")" ] && [ "$i" -lt 60 ]; do
              sleep 1
              i=$((i + 1))
            done
            if [ -z "$(global_addr "$source")" ]; then
              echo "janus: multicast source $source has no IPv4 address" >&2
              exit 1
            fi
          else
            i=0
            while ! have_addr "$iface" && [ "$i" -lt 60 ]; do
              sleep 1
              i=$((i + 1))
            done
            if ! have_addr "$iface"; then
              echo "janus: multicast interface $iface has no IPv4 address" >&2
              exit 1
            fi
          fi
          # The tag is not given the WAN address (T-0113). IGMP reads the
          # source from that device and skips the route. Filter postrouting
          # sets 0.0.0.0 from the map on every packet (T-0114).
          drop_tag_from_wan_table() {
            if [ -n "$source" ] && [ -n "$table" ]; then
              "$ip" route del 224.0.0.0/4 dev "$iface" table "$table" 2>/dev/null || true
            fi
          }
          route_add_join() {
            if [ -n "$join" ]; then
              "$ip" route replace 224.0.0.0/4 dev "$iface" table "$join"
            fi
          }
          route_del_join() {
            if [ -n "$join" ]; then
              "$ip" route del 224.0.0.0/4 dev "$iface" table "$join" 2>/dev/null || true
            fi
          }
          route_add_ppp() {
            if [ -n "$ppp" ] && [ -n "$table" ]; then
              "$ip" route replace 224.0.0.0/4 dev "$ppp" table "$table"
            fi
          }
          route_del_ppp() {
            if [ -n "$ppp" ] && [ -n "$table" ]; then
              "$ip" route del 224.0.0.0/4 dev "$ppp" table "$table" 2>/dev/null || true
            fi
          }
          map_set() {
            "$nft" flush map inet janus janus_mcast_src
            "$nft" add element inet janus janus_mcast_src "{ 0.0.0.0 : $1 }"
          }
          map_clear() {
            "$nft" flush map inet janus janus_mcast_src 2>/dev/null || true
          }
          apply() {
            if [ -n "$source" ]; then
              # Never leave the WAN address local on the tag.
              "$ip" -4 addr flush dev "$iface" scope global || true
              drop_tag_from_wan_table
              addr=$(global_addr "$source")
              if [ -z "$addr" ]; then
                map_clear
                route_del_join
                route_del_ppp
                return 0
              fi
              map_set "$addr"
              route_add_join
              route_add_ppp
            elif [ -n "$ppp" ]; then
              addr=$(global_addr "$ppp")
              if [ -z "$addr" ]; then
                route_del_ppp
                return 0
              fi
              route_add_ppp
            fi
            printf '%s\n' "$version" > "/proc/sys/net/ipv4/conf/$iface/force_igmp_version"
          }
          apply
          while true; do
            sleep 5
            if [ -e "/proc/sys/net/ipv4/conf/$iface/force_igmp_version" ]; then
              apply
            fi
          done
        '';
      };
    };
  };
}
