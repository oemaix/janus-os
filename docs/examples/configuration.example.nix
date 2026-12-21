# Janus OS — example configuration
#
# This file is the shape of hosts/<name>/configuration.nix, one router.
# The fleet index is flake.nix. Add a router with `janus-build host add`.
# Change the values marked with "CHANGE ME", commit, and build:
#
#   janus-build build <host>
#
# Everything here is a NixOS module. You only need three ideas from the Nix
# language:
#   * strings          "like this"
#   * lists            [ "a" "b" "c" ]
#   * attribute sets   { key = value; nested = { key = value; }; }
#
# Lines starting with "#" are comments. Blocks between "/*" and "*/" are
# commented-out templates you can enable by removing the markers.
{
  config,
  lib,
  ...
}: {
  ############################################################################
  # Hardware
  ############################################################################

  janus.hardware.board = "nanopi-r4s"; # CHANGE ME: rpi4 | nanopi-r4s | rockpi-4c | ...

  janus.hardware.peripherals = {
    # A USB Ethernet adapter as an extra port.
    # usbnic0 = { class = "nic"; match.usbVendorProduct = "0bda:8153"; };

    # Huawei E3372s. The allowlist records this ID as ncm, so mode "auto" is ncm.
    # Ethernet modes do not take an APN. A qmi or mbim dongle does.
    # lte0 = { class = "wwan"; match.usbVendorProduct = "12d1:1506"; wwan.mode = "auto"; };

    # Quectel EC25, EC20CEFA-MINIPCIE-C, and EC20CEHDLG-128-SNNS1 share 2c7c:0125.
    # EC20CEA-MINIPCIE-C is 05c6:9215. Both are qmi. docs/10 §4.14.
    # lte1 = { class = "wwan"; match.usbVendorProduct = "2c7c:0125"; wwan.mode = "auto"; };
    # lte2 = { class = "wwan"; match.usbVendorProduct = "05c6:9215"; wwan.mode = "auto"; };

    # Dell DW5550 / 2XGNJ. ncm, then AT*ENAP, then DHCP. The APN is letters,
    # digits, ".", "_", and "-". docs/10 §4.14, ADR-0038.
    # dell = { class = "wwan"; match.usbVendorProduct = "413c:818d"; wwan.mode = "auto"; };

    # Waveshare 1.3" OLED HAT. The board must be rpi-zero-2w, rpi3, or rpi4.
    # screen = {
    #   class = "hmi";
    #   hmi.profile = "waveshare-1.3-oled-hat";
    #   # hmi.keys.KEY3 = "factory-reset";
    # };

    # mcuzone Pi Zero UPS. On a Raspberry Pi the image enables I²C and the INA219.
    # ups = { class = "power"; match.i2cAddress = "0x40"; };

    # Zero 2 W onboard radio. The board must be rpi-zero-2w. 2.4 GHz, WPA2.
    # ROCK Pi 4C uses the same declaration. 2.4 or 5 GHz, WPA2, HT20.
    # Pi 3 is 2.4 GHz WPA2. Pi 4 is 2.4 or 5 GHz, WPA2, HT20.
    # A Pi 2 v1.2 and a CM4 without the chip leave match.onboard unset.
    # wifiCountry follows janus.system.region unless set. docs/06 §11.
    # Add "ap" to the LAN members. docs/10 §4.7, §4.10, and §4.12.
    # radio = { class = "wifi"; match.onboard = true; };

    # RTL8188CUS station and RTL8192EU access point. docs/10 §4.4.
    # cafe0 = { class = "wifi"; match.usbVendorProduct = "0bda:8176"; };
    # ap0 = { class = "wifi"; match.usbVendorProduct = "0bda:818b"; };
    # RTL8188GU. A cold plug is 0bda:1a2b. The configuration names b711.
    # gu0 = { class = "wifi"; match.usbVendorProduct = "0bda:b711"; };

    # USB printers. The class is in the module tree. This block stays commented.
    # docs/10 §4.15, D-0093. A queue below must name the peripheral.
    # Two of one model, or two that share a device-id text, each set usbPath or serial.
    # A different model may omit both when its device-id text is different.
    # The USB match is the fourth quoted field of the CUPS discovery line (T-0237).
    # A driverless match is the service name or usb_MDL (T-0191).
    # lenovo-m7605d shares MDL:DCP-7080; with brother-dcp-7080 (T-0190).
    # study = { class = "printer"; model = "brother-hl-l2320d"; };
    # p1007 = {
    #   class = "printer";
    #   model = "hp-laserjet-p1007";
    #   firmware.file = ./firmware/sihpP1005.dl; # arm2hpdl output, git add this fleet file
    #   match.usbPath = "1-1.3";
    # };
    # P1005 uses that same file. P1006 and P1008 use sihpP1006.dl. P1505 uses sihpP1505.dl.
    # m1005 = { class = "printer"; model = "hp-laserjet-m1005"; };
    # hp-laserjet-pro-m1132s matches HP LaserJet M1132. M1132s is not that text (T-0196).
  };

  ############################################################################
  # System
  ############################################################################

  janus.system = {
    hostName = "janus";
    timeZone = "Asia/Shanghai"; # CHANGE ME
    # kernelProfile = "compact"; # D-0051. standard, the default, is the NixOS kernel.
    # kernelProfile = "matched"; # D-0052. compact, then this board and its peripherals.
  };

  # Bench only. Turn these off before the image leaves the bench
  # (D-0067, D-0068, D-0069). The journal stays
  # janus.system.journal.persistent (ADR-0013). It is not one of these
  # switches.
  # janus.debug = {
  #   serialAutologin = true; # root on each serial console=, no password
  #   initrdShell = true;     # root shell only after a failed state check
  #   kernelLogLevel = 7;     # unset leaves loglevel 4
  #   tools = true;           # tcpdump, ethtool, iw, conntrack, strace
  #   engineLog = true;       # sing-box and xray log at debug
  #   closedFailLog = true;   # name the closed-fail drop; the drop stays
  # };

  janus.access.ssh.authorizedKeys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAA... you@laptop" # CHANGE ME (required)
  ];
  # janus.access.ssh.passwordAuthentication = true;       # not recommended
  # SSH destination for janus-build. mkRouter sets this to the
  # nixosConfigurations attribute name. hostName above does not change it.
  # Set the LAN address when that name does not resolve. After Tailscale
  # is up, set a MagicDNS name, the Tailscale IPv4, or an IPv6 literal.
  # deploy, status, backup, and fleet pull read this file immediately.
  # fleet apply needs a clean git tree. A new image is not required (Q-0043).
  # janus.access.deploy.address = "192.168.10.1";

  # Maintenance page (*20*). Included only when enable is set. After that,
  # janus web stop pauses it without a rebuild. The passphrase is one line
  # in secrets/web/<host>.yaml, encrypted to this router. It is not the
  # root password, and SSH stays key-only.
  # janus.access.web.enable = true;
  # janus.access.web.passphraseSecret = "web-janus";
  # sops.secrets.web-janus.sopsFile = ./secrets/web/janus.yaml;

  # Shared audio. Off by default. playback and recording are read only
  # when enable is true. embedded, usb, and hdmi need a non-blank
  # PipeWire node and kernelProfile standard or matched. compact rejects
  # them. hdmi does not need janus.video.enable. The HDMI controller
  # still comes up so the link can carry audio (Q-0084, D-0061).
  # bluetooth playback is A2DP and does not use a node. It starts
  # PipeWire and BlueZ without Soloist. recording.input bluetooth fails
  # while HFP and HSP stay off (D-0061).
  # janus.audio.enable = true;
  # janus.audio.playback.output = "embedded";
  # janus.audio.playback.node = "alsa_output.platform-analog";
  # janus.audio.playback.output = "usb";
  # janus.audio.playback.node = "alsa_output.usb";
  # janus.audio.playback.output = "hdmi";
  # janus.audio.playback.node = "alsa_output.platform-hdmi";
  # janus.audio.playback.output = "bluetooth";
  # janus.audio.recording.input = "usb";
  # janus.audio.recording.node = "alsa_input.usb";

  # Picture. Off by default. output and mode are read only when enable
  # is true. output is a connector docs/10 §3.10 lists for this board.
  # compact fails while enable is true. matched keeps that scanout
  # driver only then. mode unset follows EDID. A set mode replaces it
  # and needs output.
  # This does not start Kodi. The picture is silent until
  # janus.audio.enable (D-0085).
  # janus.video.enable = true;
  # janus.video.output = "hdmi";
  # janus.video.mode = "1920x1080@60";

  # Spotify Soloist. Off by default: no unit, secret, or package.
  # The key is one line in secrets/soloist/<host>.yaml. True needs
  # janus.audio.enable and a playback device. It installs the build
  # locked in flake.lock for x86_64, aarch64, or armv7l (D-0058).
  # Another architecture fails evaluation. Bluetooth playback starts
  # BlueZ (A2DP and AVRCP) from janus.audio, without Soloist, and may
  # use compact or matched. It needs a bluetooth peripheral or onboard
  # Bluetooth.
  # janus.soloist.enable = true;
  # janus.soloist.name = "Janus";
  # zones defaults to lan. A host with no LAN sets [ "wan" ] (D-0094).
  # janus.soloist.zones = [ "wan" ];
  # janus.soloist.apiKeySecret = "soloist-janus";
  # janus.soloist.sopsFile = ./secrets/soloist/janus.yaml;

  # janus.edge is a namespace and has no switch. janus.edge.api is the
  # shared listener and stays off until it is set. Speech recognition and
  # synthesis are janus.edge.speech. Either fails evaluation while the
  # listener is off. The token is one line in secrets/edge-api/<host>.yaml.
  # Recognition is whisper.cpp base. Synthesis is Piper. tts.voice is a
  # locked id ll_CC-name-quality. Recognition fails on the Zero 2 W, the
  # Pi 1, the Pi 2, the Pi 3, Le Potato, the VisionFive 2, the Bestv R3300-L, the
  # Jiesai S65, the Intel NUC D54250WYK, and the Khadas VIM1. Synthesis
  # fails on the Zero 2 W, the Pi 1, the VisionFive 2, and the Intel NUC
  # D54250WYK. The Pi 2, the Pi 3, Le Potato, the Bestv R3300-L, the
  # Jiesai S65, and the Khadas VIM1 may enable synthesis only (D-0062). A
  # 1.0 image leaves both
  # switches off. janus.edge.llm is not an option yet.
  # janus.edge.api.enable = true;
  # janus.edge.api.tokenSecret = "edge-api-janus";
  # janus.edge.api.sopsFile = ./secrets/edge-api/janus.yaml;
  # janus.edge.speech.asr.enable = true;
  # janus.edge.speech.asr.language = "zh";
  # janus.edge.speech.tts.enable = true;
  # janus.edge.speech.tts.voice = "zh_CN-huayan-medium";

  ############################################################################
  # Physical ports
  ############################################################################
  # The board profile provides default names; override here to swap ports.

  janus.network.ports = {
    wan = {device = "eth0";}; # swap these two lines to swap WAN/LAN
    lan = {device = "eth1";};
  };

  # One port may carry several VLANs. Untagged and tagged are independent.
  # janus.network.vlans.carrier = { port = "wan"; id = 85; };
  # janus.network.vlans.mcast = { port = "wan"; id = 40; };

  ############################################################################
  # WAN
  ############################################################################

  janus.network.wans = {
    main = {
      uplink = "wan";
      mode = "pppoe"; # CHANGE ME: dhcp | static | pppoe
      role = "default";
      pppoe = {
        username = "user@carrier"; # CHANGE ME
        passwordFile = "/var/lib/janus/secrets/pppoe"; # provisioned once over SSH
        ipv6 = true;
      };
      ipv6.mode = "passthrough"; # IPv6CP + DHCPv6-PD on the PPPoE link
    };

    # WPA2 station. role = backup keeps a cabled default route (D-0036).
    # cafe = {
    #   uplink = "cafe0";
    #   mode = "wifi";
    #   role = "backup";
    #   wifi.networks = [
    #     { ssid = "Cafeteria"; passphraseSecret = "wifi-cafe"; priority = 10; }
    #   ];
    # };

    # iptv installs no default route. Leave the client-sent options unset
    # unless this line's server requires them. An offer does not create this WAN.
    # iptv = {
    #   uplink = "carrier";
    #   mode   = "dhcp";
    #   role   = "iptv";
    #   dhcp.vendorClass = "IPTV_RG";
    # };

    /*
       Backup uplink through the ncm dongle declared above. No APN.
    lte = {
      uplink = "lte0";
      mode   = "wwan";
      role   = "backup";
      wwan   = { peripheral = "lte0"; };
    };
    */
  };

  ############################################################################
  # LAN
  ############################################################################

  janus.network.lans = {
    home = {
      members = ["lan"];
      address = "192.168.10.1";
      prefixLength = 24;
      zone = "lan"; # household LAN joins the lan zone (docs/06 §5, §8)
      domain = "home.lan";
      dhcp = {
        rangeStart = "192.168.10.100";
        rangeEnd = "192.168.10.199";
        staticLeases = {
          nas = {
            mac = "aa:bb:cc:dd:ee:01";
            ip = "192.168.10.5";
          };
          printer = {
            mac = "aa:bb:cc:dd:ee:02";
            ip = "192.168.10.6";
          };
        };
      };
      ipv6.mode = "disabled"; # safest when tunneling; see docs/06
      # proxy.mode is unset, so home inherits janus.proxy.mode (rule-based).
    };

    /*
       D-0042. These stay commented because the VLANs and the firewall
       policies below are commented too. home inherits janus.proxy.mode
       and janus.dns. A set proxy.rules replaces the inherited list. Bind
       the same Nix list to reuse it. Nodes and labels stay on janus.proxy.

       Guest: bypass. Unset dns sends every recursive name to the domestic
       encrypted resolvers, not the carrier and not the tunnel.
       Guest DNS is open while listen.lans includes guest and
       services.dns.zones includes the guest zone. Add a guest → wan
       policy below so guests use the Internet.
    guest = {
      members      = [ "lan.20" ];   # requires janus.network.vlans.guest-vlan = { port = "lan"; id = 20; };
      address      = "192.168.20.1";
      prefixLength = 24;
      isolation    = true;           # bridge port isolation inside this LAN
      proxy.mode   = "bypass";
    };

    Agents: proxy-all, same labels as home. Needs agents → wan.
    ai = {
      members      = [ "lan.40" ];
      address      = "192.168.40.1";
      prefixLength = 24;
      proxy.mode   = "proxy-all";
    };

    IoT on VLAN 30. No iot → wan policy, so this zone has no WAN path.
    recursive = false answers hosts and leases only.
    iot = {
      members      = [ "lan.30" ];
      address      = "192.168.30.1";
      prefixLength = 24;
      proxy.mode   = "bypass";
      dns.recursive = false;
      nat.enable   = false;
    };
    */
  };

  # IGMP proxy toward a LAN. The local join is janus.setTop.multicast.
  # janus.network.igmpProxy = { enable = true; upstream = "iptv"; downstream = [ "home" ]; };

  ############################################################################
  # Firewall
  ############################################################################

  janus.firewall = {
    # Default policy is lan → wan accept. Other zones have no WAN path until
    # a policy accepts it, and zones do not forward to each other. Assigning
    # policies replaces the default, so keep the lan row.
    # policies = [
    #   { from = "lan"; to = "wan"; action = "accept"; }
    #   { from = "guest"; to = "wan"; action = "accept"; }  # guests use the Internet
    #   { from = "ai"; to = "wan"; action = "accept"; }     # agents use the tunnel
    # ];
    # iot is absent, so that zone has no WAN path.
    # services.dns.zones defaults to the zones of the LANs listen.lans
    # names. A LAN is told to use the router only when its zone is in
    # that list.
    portForwards = {
      /*
         nas-https = {
        protocol = "tcp"; externalPort = 443;
        to = { host = "192.168.10.5"; port = 443; };
        hairpin = true;
      };
      */
    };
  };

  ############################################################################
  # Reference region: cn (mainland China), ru (Russia), ir (Iran).
  # docs/21-reference-regions.md. ir also sets janus.dns.domestic.resolvers.
  # Changing this is a rebuild. It is not a hot override.
  ############################################################################

  janus.system.region = "cn";

  ############################################################################
  # Proxy (circumvention)
  ############################################################################

  janus.proxy = {
    enable = true;
    engine = "sing-box"; # keep this when LANs differ in DNS (docs/07 §2.1)
    mode = "rule-based"; # default every LAN inherits (D-0042)
    # probe.workers defaults to 16. Lower it on a slow uplink. 1 to 64.

    subscriptions = {
      providerA = {
        url = "https://example.invalid/sub?token=..."; # CHANGE ME
        refresh = "6h";
        via = "tunnel-then-direct";
      };
      # providerB = { url = "..."; refresh = "0 4 * * 2,4,6"; }; # 04:00 Tue, Thu, Sat
      # On one router in a fleet: janus.proxy.subscriptions.providerC.enable = false;
    };

    # Manually defined nodes (optional).
    nodes = {
      /*
         my-vps = {
        protocol = "vless";
        server   = "203.0.113.10"; port = 443;
        vless    = { uuid = "00000000-0000-0000-0000-000000000000"; flow = "xtls-rprx-vision"; };
        tls      = { enable = true; serverName = "www.example.com"; utls = "chrome";
                     reality = { publicKey = "..."; shortId = "abcd"; }; };
      };
      */
    };

    # One region label. geoip writes the official alpha-2 of the node address.
    # A later name pattern fills a node the database does not classify.
    # uk and eu are not region codes. The United Kingdom is gb.
    labels.region = {
      type = "region";
      rules = [
        {match.kind = "geoip";}
        {
          match.kind = "regex";
          match.pattern = "japan|jp|日本";
          value = "jp";
        }
        {
          match.kind = "regex";
          match.pattern = "united states|\\bus\\b|usa|美国";
          value = "us";
        }
        {
          match.kind = "regex";
          match.pattern = "hong ?kong|\\bhk\\b|香港";
          value = "hk";
        }
        {
          match.kind = "regex";
          match.pattern = "singapore|\\bsg\\b|新加坡";
          value = "sg";
        }
        {
          match.kind = "regex";
          match.pattern = "united kingdom|britain|\\buk\\b|英国";
          value = "gb";
        }
        {
          match.kind = "regex";
          match.pattern = "germany|德国";
          value = "de";
        }
        {
          match.kind = "regex";
          match.pattern = "france|法国";
          value = "fr";
        }
        {
          match.kind = "regex";
          match.pattern = "india|\\bin\\b|印度";
          value = "in";
        }
      ];
    };
    # gemini = {
    #   type = "empty";
    #   rules = [{
    #     match.kind = "http";
    #     match.url = "https://gemini.google.com/";
    #   }];
    # };

    defaultTarget = {}; # every node. The engine picks with urltest or leastPing.

    # Unset rules stay empty, and traffic follows defaultTarget.
    # This list is the cn template (docs/21 §4). For ru or ir, replace it
    # with the commented list and set janus.system.region to match.
    rules = [
      {
        match = {
          geosite = ["private"];
          geoip = ["private"];
        };
        target = "direct";
      }
      {
        match = {geosite = ["cn" "geolocation-cn"];};
        target = "direct";
      }
      {
        match = {geoip = ["cn"];};
        target = "direct";
      }
      {
        match = {geosite = ["category-ads-all"];};
        target = "block";
      }

      # Usage templates. failover walks selectors until one has a node.
      # { match = { geosite = [ "telegram" ]; geoip = [ "telegram" ]; }; failover = [ { region = "sg"; } { region = "hk"; } ]; }
      # { match = { domainSuffix = [ "gemini.google.com" "generativelanguage.googleapis.com" ]; }; labels.gemini = "gemini"; }
      # { match = { domainSuffix = [ "anthropic.com" "claude.ai" ]; }; failover = [ { region = "us"; } { region = "jp"; } ]; }
      # { match = { geosite = [ "netflix" ]; }; failover = [ { region = "jp"; } { region = "sg"; } ]; }
      # { match = { geosite = [ "youtube" ]; }; labels.region = "us"; }
      # { match = { geosite = [ "github" ]; }; failover = [ { region = "us"; } { region = "sg"; } ]; }
    ];

    # Russia. Replace rules above. Also set janus.system.region = "ru".
    # rules = [
    #   { match = { geosite = [ "private" ]; geoip = [ "private" ]; }; target = "direct"; }
    #   { match = { domainSuffix = [ "ru" "su" "xn--p1ai" ]; };        target = "direct"; }
    #   { match = { geosite = [ "category-ru" ]; };                    target = "direct"; }
    #   { match = { geoip = [ "ru" ]; };                               target = "direct"; }
    #   { match = { geosite = [ "category-ads-all" ]; };               target = "block"; }
    # ];

    # Iran. Replace rules above. Also set janus.system.region = "ir" and
    # janus.dns.domestic.resolvers.
    # rules = [
    #   { match = { geosite = [ "private" ]; geoip = [ "private" ]; }; target = "direct"; }
    #   { match = { domainSuffix = [ "ir" ]; };                        target = "direct"; }
    #   { match = { geosite = [ "ir" ]; };                             target = "direct"; }
    #   { match = { geoip = [ "ir" ]; };                               target = "direct"; }
    #   { match = { geosite = [ "category-ads-all" ]; };               target = "block"; }
    # ];
  };

  ############################################################################
  # DNS policy
  ############################################################################

  janus.dns = {
    carrierResolvers = "never";
    encryption = "prefer";
    # domestic.resolvers and domestic.domains follow janus.system.region.
    remote.resolvers = ["https://1.1.1.1/dns-query" "https://dns.google/dns-query"];
    fakeIp.enable = "auto";
    ipv6Answers = "strip-for-proxied";
    blockDoT = true;
    # bootstrap follows janus.system.region when unset (D-0040):
    # cn 223.5.5.5 and 223.6.6.6; ru 77.88.8.8 and 77.88.8.1; ir empty.
    # The build does not look hostnames up.
    # bootstrap = [ "223.5.5.5" "223.6.6.6" ];
  };

  ############################################################################
  # Monitoring and remote access
  ############################################################################

  janus.monitoring = {
    enable = true;
    interfaces = ["main" "home"];
    scope = "counters";
  };

  /*
  sops.secrets.tailscale-janus.sopsFile = ./secrets/tailscale/janus.yaml;
  janus.remoteAccess.tailscale = {
    enable = true;
    authKeySecret = "tailscale-janus";
    # authKeyFile is the board file from `janus secrets put`.
    # Exactly one of authKeySecret and authKeyFile.
    # loginServer = "https://headscale.example.com";
    # advertiseRoutes = [ "192.168.10.0/24" ];
    # exitNode = true;
  };
  */

  ############################################################################
  # Print server. The options are in the tree. Off in a 1.0 image (D-0093).
  # share.zones defaults to every LAN zone except guest, iot, and wan.
  # A one-port box whose only jack is the WAN sets share.zones = [ "wan" ].
  ############################################################################
  /*
  janus.print = {
    enable = true;
    # share.zones = [ "lan" ];
    printers.study = {
      peripheral = "study";
      description = "书房";
      # media = "A4";
    };
  };
  */

  ############################################################################
  # Escape hatch: plain NixOS options are allowed.
  ############################################################################
  # system.stateVersion is managed by Janus; do not set it here.
}
