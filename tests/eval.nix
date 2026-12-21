# SPDX-License-Identifier: Apache-2.0
# Evaluation checks for the phase 0 skeleton. docs/09 §9.
{
  pkgs,
  lib,
  self,
}: let
  mk = modules:
    self.lib.mkRouter {
      inherit modules;
      buildSystem = pkgs.stdenv.hostPlatform.system;
      source = self;
      configRevision = self.rev or "unknown";
      name = "eval";
    };
  # NixOS 26.11 leaves toplevel.name lazy so `nix flake show` stays
  # cheap. Failed assertions throw from toplevel.type and from the
  # builder. A check that only reads .name reports success. T-0133.
  checked = modules: (mk modules).config.system.build.toplevel.type;
  bad = modules: builtins.tryEval (checked modules);
  pass = name: modules: let
    os = mk modules;
  in
    pkgs.runCommand name {} ''
      echo ${lib.escapeShellArg (builtins.seq os.config.system.build.toplevel.type os.config.system.build.toplevel.name)} > "$out"
    '';
  fail = name: modules:
    pkgs.runCommand name {} ''
      if [ "${
        if (bad modules).success
        then "yes"
        else "no"
      }" = yes ]; then
        echo "expected evaluation to fail" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  # A failed assertion is the reason these checks exist. tryEval only
  # sees that evaluation failed (T-0133).
  failMsg = name: needle: modules: let
    os = mk modules;
    threw = !(bad modules).success;
    msgs = map (a: a.message) (lib.filter (a: !a.assertion) os.config.assertions);
    hit = lib.any (m: lib.hasInfix needle m) msgs;
  in
    pkgs.runCommand name {} ''
      if [ "${
        if threw
        then "yes"
        else "no"
      }" != yes ]; then
        echo "expected evaluation to fail" >&2
        exit 1
      fi
      if [ "${
        if hit
        then "yes"
        else "no"
      }" != yes ]; then
        echo "evaluation failed without the expected assertion" >&2
        printf '%s\n' ${lib.escapeShellArgs msgs} >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITestKeyForJanusEval janus-eval";
  # The unit's ExecStart is the board package set's script. Reading .text
  # and dropping its store context keeps an x86_64 check from building
  # aarch64 hostapd, ip, and iw. The image still runs those binaries.
  hostapdText = name: exec:
    pkgs.writeText name (builtins.unsafeDiscardStringContext exec.text);
  base = {
    janus.hardware.board = "x86_64-test";
    janus.access.ssh.authorizedKeys = [key];
  };
  soloistPkg = os:
    lib.findFirst (p: (p.pname or "") == "soloist") null os.config.environment.systemPackages;
  pkgOn = os: name:
    if lib.any (p: (p.pname or p.name or "") == name) os.config.environment.systemPackages
    then "yes"
    else "no";
  # Nixpkgs names the CUPS build ghostscript-with-X.
  gsOn = os:
    if lib.any (p: lib.hasPrefix "ghostscript" (p.pname or "")) os.config.environment.systemPackages
    then "yes"
    else "no";
  udevOn = os: name:
    if lib.any (p: (p.pname or p.name or "") == name) os.config.services.udev.packages
    then "yes"
    else "no";
  yesno = cond:
    if cond
    then "yes"
    else "no";
  # Set only once a WAN or a LAN exists (T-0035). Missing means resolved is off.
  mdnsOn = os: let
    settings = os.config.services.resolved.settings;
  in
    settings ? Resolve
    && settings.Resolve ? MulticastDNS
    && settings.Resolve.MulticastDNS != false;
  # The queue script names CUPS and Avahi. Drop the context so the check
  # can read FWVER without building those packages (T-0025).
  printScript = os: builtins.unsafeDiscardStringContext os.config.systemd.services.janus-print-queues.script;
  printSpool = os: builtins.unsafeDiscardStringContext os.config.systemd.services.janus-print-spool.script;
in {
  eval-minimal = pass "eval-minimal" [base];
  eval-missing-board = fail "eval-missing-board" [
    {janus.access.ssh.authorizedKeys = [key];}
  ];
  eval-missing-key = fail "eval-missing-key" [
    {janus.hardware.board = "x86_64-test";}
  ];
  eval-root-writable = fail "eval-root-writable" [
    base
    {janus.storage.layout.partitions.JANUS_ROOT.readOnly = false;}
  ];
  eval-overlap = fail "eval-overlap" [
    base
    {
      janus.network.lans.a = {
        members = ["lan"];
        address = "192.168.1.1";
        prefixLength = 24;
      };
      janus.network.lans.b = {
        members = ["lan"];
        address = "192.168.1.2";
        prefixLength = 24;
      };
    }
  ];
  eval-bad-uplink = fail "eval-bad-uplink" [
    base
    {
      janus.network.wans.main = {
        uplink = "nope";
        mode = "dhcp";
      };
    }
  ];
  eval-inline-secret = fail "eval-inline-secret" [
    base
    {janus.proxy.subscriptions.a.url = "https://example.invalid/sub";}
  ];
  eval-wwan = fail "eval-wwan" [
    base
    {
      janus.hardware.peripherals.lte = {
        class = "wwan";
        match.usbVendorProduct = "1234:5678";
      };
    }
  ];
  eval-nix-size = let
    os = mk [
      base
      {janus.storage.layout.partitions.JANUS_NIX.size = "2048M";}
    ];
    auto = mk [base];
    sized = spec:
      (mk [
        base
        {janus.storage.layout.partitions.JANUS_NIX.size = spec;}
      ]).config.system.build.janusNixPartition.exactMiB;
    part = os.config.system.build.janusNixPartition;
  in
    pkgs.runCommand "eval-nix-size" {
      nativeBuildInputs = [pkgs.bash pkgs.coreutils pkgs.gawk pkgs.findutils];
    } ''
      test ${part.mode} = exact
      test ${toString part.exactMiB} = 2048
      test ${toString part.minimumMiB} = 2560
      test ${toString (sized "1.5M")} = 2
      test ${toString (sized "512.9M")} = 513
      test ${toString (sized "2.1G")} = 2151
      test ${toString (sized "2.5G")} = 2560
      test ${lib.escapeShellArg auto.config.janus.storage.nix.minimumSize} = 2.5G
      test ${toString auto.config.system.build.janusNixPartition.minimumMiB} = 2560
      grep -F -q -- 'f2fs-mib.sh' ${../pkgs/image.nix}
      grep -F -q -- 'f2fs_partition_mib' ${../pkgs/image.nix}
      grep -F -q -- 'nix.img "$nixMinMiB" "$nixSlackPercent" ""' ${../pkgs/image.nix}
      grep -F -q -- 'nix.img 0 0 "$nixExactMiB"' ${../pkgs/image.nix}
      grep -F -q -- 'f2fs-mib.sh' ${../pkgs/slot-images.nix}
      grep -F -q -- 'f2fs_partition_mib' ${../pkgs/slot-images.nix}
      grep -F -q -- 'nix-a.img "$nixMinMiB" "$nixSlackPercent" ""' ${../pkgs/slot-images.nix}
      grep -F -q -- 'nix-a.img 0 0 "$nixExactMiB"' ${../pkgs/slot-images.nix}
      . ${../pkgs/f2fs-mib.sh}
      dir=$(mktemp -d)
      echo x > "$dir/a"
      floor=$(f2fs_partition_mib "$dir" 2560 15 "")
      test "$floor" = 2560
      auto_mib=$(f2fs_partition_mib "$dir" 64 15 "")
      test "$auto_mib" -gt 64
      test "$auto_mib" -lt 2560
      test "$(f2fs_partition_mib "$dir" 2560 15 32)" = 32
      echo ok > "$out"
    '';
  eval-router = let
    os = mk [
      base
      {
        janus.network.wans.main = {
          uplink = "wan";
          mode = "dhcp";
        };
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
          ipv6.mode = "delegated";
        };
      }
    ];
    rules = os.config.networking.nftables.tables.janus.content;
    dhcp = os.config.systemd.network.networks."40-wan-main".networkConfig.DHCP;
    range = builtins.head os.config.services.dnsmasq.settings.dhcp-range;
    dnsOpt = builtins.head os.config.services.dnsmasq.settings.dhcp-option;
    raDns = os.config.systemd.network.networks."50-lan-lan".ipv6SendRAConfig.DNS;
    engine = os.config.system.build.janusEngineConfig;
    policy = os.config.environment.etc."janus/dns-policy.json".text;
    intercept = os.config.networking.nftables.tables.janus_intercept.content;
  in
    pkgs.runCommand "eval-router" {
      nativeBuildInputs = [pkgs.jq];
    } ''
      cat > rules.nft <<'EOF'
      ${rules}
      EOF
      grep -q masquerade rules.nft
      grep -q 192.168.10.0/24 rules.nft
      grep -q 'iifname { "br-lan" } oifname { "br-lan" } accept' rules.nft
      grep -q 'iifname { "eth0" } oifname { "eth0" } drop' rules.nft
      grep -q 'iifname { "br-lan" } oifname { "eth0" } accept' rules.nft
      test ${lib.escapeShellArg os.config.janus.firewall.zones.lan.input} = drop
      if grep -q 'iifname { "br-lan" } accept' rules.nft; then
        echo "lan input drop still accepted every LAN packet to the router" >&2
        exit 1
      fi
      grep -q 'tcp dport 22' rules.nft
      grep -q 'iifname { "br-lan" } tcp dport 53 accept' rules.nft
      grep -q 'iifname { "br-lan" } udp dport 53 accept' rules.nft
      if grep 'dport 53' rules.nft | grep -q eth0; then
        echo "WAN still accepts DNS on port 53" >&2
        exit 1
      fi
      grep -q 'iifname { "br-lan" } tcp dport 15353 accept' rules.nft
      grep -q 'iifname { "br-lan" } udp dport 15353 accept' rules.nft
      if grep 'dport 15353 accept' rules.nft | grep -vq iifname; then
        echo "DNS catcher accept is not limited to a LAN bridge" >&2
        exit 1
      fi
      if grep 'dport 15353' rules.nft | grep -q eth0; then
        echo "WAN still accepts the DNS catcher" >&2
        exit 1
      fi
      grep -q 'icmp type echo-request accept' rules.nft
      grep -q 'icmpv6 type echo-request accept' rules.nft
      grep -q 'icmp type { destination-unreachable, time-exceeded, parameter-problem } accept' rules.nft
      test ${
        if os.config.systemd.services ? janus-engine
        then "yes"
        else "no"
      } = yes
      test ${
        if os.config.janus.proxy.enable
        then "yes"
        else "no"
      } = no
      jq -e 'any(.inbounds[]; .tag == "dns-lan-lan" and .listen == "192.168.10.1" and .listen_port == 53)' ${engine} >/dev/null
      if jq -e 'any(.dns.servers[]; .type == "fakeip")' ${engine} >/dev/null; then
        echo "proxy off still rendered fake-IP" >&2
        exit 1
      fi
      echo ${lib.escapeShellArg policy} | jq -e '.lans[] | select(.name == "lan") | .mode == "bypass" and .fakeIp == false' >/dev/null
      if echo ${lib.escapeShellArg intercept} | grep -q '0x00004a01'; then
        echo "proxy off still marked LAN traffic" >&2
        exit 1
      fi
      echo ${lib.escapeShellArg intercept} | grep -q 'dport 853 reject'
      test ${lib.escapeShellArg (lib.concatStringsSep "," os.config.janus.firewall.services.dns.zones)} = lan
      test ${lib.escapeShellArg (lib.concatStringsSep "," os.config.janus.firewall.services.icmp.zones)} = '*'
      test ${lib.escapeShellArg dhcp} = ipv4
      echo ${lib.escapeShellArg range} | grep -q 192.168.10.100
      echo ${lib.escapeShellArg range} | grep -q 'set:janus-lan,'
      echo ${lib.escapeShellArg dnsOpt} | grep -q 'tag:janus-lan,option:dns-server,192.168.10.1'
      test ${lib.escapeShellArg raDns} = _link_local
      mdns=${lib.escapeShellArg (builtins.toJSON os.config.services.resolved.settings.Resolve.MulticastDNS)}
      if [ "$mdns" != false ]; then
        echo "MulticastDNS is $mdns" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " os.config.systemd.services.dnsmasq.wants)} | grep -F -q 'sys-subsystem-net-devices-br\x2dlan.device'
      if printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " os.config.systemd.services.dnsmasq.wants)} | grep -F -q network-online.target; then
        echo "dnsmasq still waits for the WAN" >&2
        exit 1
      fi
      test ${
        if os.config.services.openssh.enable
        then "yes"
        else "no"
      } = yes
      test ${
        if os.config.services.vnstat.enable
        then "yes"
        else "no"
      } = yes
      echo ok > "$out"
    '';
  eval-dns-guest = let
    os = mk [
      base
      {
        janus.network.wans.main = {
          uplink = "wan";
          mode = "dhcp";
        };
        janus.network.vlans.guest-vlan = {
          port = "lan";
          id = 20;
        };
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.network.lans.guest = {
          members = ["lan.20"];
          address = "192.168.20.1";
          prefixLength = 24;
          proxy.mode = "bypass";
        };
      }
    ];
    rules = os.config.networking.nftables.tables.janus.content;
    dnsOpts = lib.concatStringsSep "\n" os.config.services.dnsmasq.settings.dhcp-option;
    engine = os.config.system.build.janusEngineConfig;
  in
    pkgs.runCommand "eval-dns-guest" {
      nativeBuildInputs = [pkgs.jq];
    } ''
      cat > rules.nft <<'EOF'
      ${rules}
      EOF
      test ${lib.escapeShellArg (lib.concatStringsSep "," (lib.sort (a: b: a < b) os.config.janus.firewall.services.dns.zones))} = guest,lan
      echo ${lib.escapeShellArg dnsOpts} | grep -q 'tag:janus-lan,option:dns-server,192.168.10.1'
      echo ${lib.escapeShellArg dnsOpts} | grep -q 'tag:janus-guest,option:dns-server,192.168.20.1'
      grep 'tcp dport 53 accept' rules.nft | grep -q br-guest
      grep 'udp dport 53 accept' rules.nft | grep -q br-guest
      jq -e 'any(.inbounds[]; .tag == "dns-lan-guest" and .listen == "192.168.20.1" and .listen_port == 53)' ${engine} >/dev/null
      echo ok > "$out"
    '';
  eval-dns-zones-lan = let
    os = mk [
      base
      {
        janus.network.vlans.guest-vlan = {
          port = "lan";
          id = 20;
        };
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.network.lans.guest = {
          members = ["lan.20"];
          address = "192.168.20.1";
          prefixLength = 24;
        };
        janus.firewall.services.dns.zones = ["lan"];
      }
    ];
    rules = os.config.networking.nftables.tables.janus.content;
    dnsOpts = lib.concatStringsSep "\n" os.config.services.dnsmasq.settings.dhcp-option;
  in
    pkgs.runCommand "eval-dns-zones-lan" {} ''
      cat > rules.nft <<'EOF'
      ${rules}
      EOF
      echo ${lib.escapeShellArg dnsOpts} | grep -q 'tag:janus-lan,option:dns-server,192.168.10.1'
      if echo ${lib.escapeShellArg dnsOpts} | grep -q 192.168.20.1; then
        echo "guest is told to use the router while dns.zones is lan" >&2
        exit 1
      fi
      grep -q 'iifname { "br-lan" } udp dport 53 accept' rules.nft
      if grep 'dport 53 accept' rules.nft | grep -q br-guest; then
        echo "guest still accepts DNS on port 53" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-dns-port = let
    os = mk [
      base
      {
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.firewall.services.dns.port = 53;
      }
    ];
    rules = os.config.networking.nftables.tables.janus.content;
  in
    pkgs.runCommand "eval-dns-port" {} ''
      cat > rules.nft <<'EOF'
      ${rules}
      EOF
      test ${lib.escapeShellArg (lib.concatStringsSep "," os.config.janus.firewall.services.dns.zones)} = lan
      test ${lib.escapeShellArg (lib.concatStringsSep "," os.config.janus.firewall.services.icmp.zones)} = '*'
      grep -q 'iifname { "br-lan" } udp dport 53 accept' rules.nft
      grep -q 'icmp type echo-request accept' rules.nft
      echo ok > "$out"
    '';
  eval-icmp-zones = let
    os = mk [
      base
      {
        janus.network.wans.main = {
          uplink = "wan";
          mode = "dhcp";
        };
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.firewall.services.icmp.zones = ["lan"];
      }
    ];
    rules = os.config.networking.nftables.tables.janus.content;
  in
    pkgs.runCommand "eval-icmp-zones" {} ''
      cat > rules.nft <<'EOF'
      ${rules}
      EOF
      grep -q 'iifname { "br-lan" } icmp type echo-request accept' rules.nft
      grep -q 'iifname { "br-lan" } icmpv6 type echo-request accept' rules.nft
      if grep 'icmp type echo-request accept' rules.nft | grep -q eth0; then
        echo "WAN still accepts ICMP echo-request" >&2
        exit 1
      fi
      if grep 'icmpv6 type echo-request accept' rules.nft | grep -q eth0; then
        echo "WAN still accepts ICMPv6 echo-request" >&2
        exit 1
      fi
      grep -q 'icmp type { destination-unreachable, time-exceeded, parameter-problem } accept' rules.nft
      echo ok > "$out"
    '';
  eval-zone-forward = let
    lan = {
      members = ["lan"];
      address = "192.168.10.1";
      prefixLength = 24;
    };
    wan = {
      uplink = "wan";
      mode = "dhcp";
    };
    reject = mk [
      base
      {
        janus.network.wans.main = wan;
        janus.network.lans.lan = lan;
        janus.firewall.zones.lan.forward = "reject";
      }
    ];
    drop = mk [
      base
      {
        janus.network.wans.main = wan;
        janus.network.lans.lan = lan;
        janus.firewall.zones.lan.forward = "drop";
      }
    ];
    two = mk [
      base
      {
        janus.network.ports.lan2 = {device = "eth2";};
        janus.network.lans.lan = lan // {zone = "lan";};
        janus.network.lans.lab = {
          members = ["lan2"];
          address = "192.168.20.1";
          prefixLength = 24;
          zone = "lan";
        };
      }
    ];
    home = mk [
      base
      {
        janus.network.wans.main = {
          uplink = "wan";
          mode = "dhcp";
        };
        janus.network.lans.home = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
          zone = "lan";
        };
      }
    ];
    named = mk [
      base
      {
        janus.network.wans.main = {
          uplink = "wan";
          mode = "dhcp";
        };
        janus.network.lans.home = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
      }
    ];
    extra = mk [
      base
      {
        janus.network.wans.main = wan;
        janus.network.lans.lan = lan;
        janus.firewall.rules = [
          {
            name = "no-hairpin";
            from = "lan";
            to = "lan";
            action = "drop";
          }
          {
            name = "drop-wan-lan";
            from = "wan";
            to = "lan";
            action = "drop";
          }
          {
            name = "drop-lan-wan";
            from = "lan";
            to = "wan";
            action = "drop";
          }
        ];
        janus.firewall.portForwards.nas = {
          protocol = "tcp";
          externalPort = 443;
          to = {
            host = "192.168.10.20";
            port = 443;
          };
        };
      }
    ];
    isolated = mk [
      base
      {
        janus.network.lans.lan = lan // {isolation = true;};
      }
    ];
    guest = mk [
      base
      {
        janus.network.ports.lan2 = {device = "eth2";};
        janus.network.wans.main = wan;
        janus.network.lans.lan = lan // {zone = "lan";};
        janus.network.lans.guest = {
          members = ["lan2"];
          address = "192.168.20.1";
          prefixLength = 24;
          zone = "guest";
        };
        janus.firewall.policies = [
          {
            from = "lan";
            to = "wan";
            action = "accept";
          }
          {
            from = "guest";
            to = "wan";
            action = "accept";
          }
          {
            from = "guest";
            to = "lan";
            action = "drop";
          }
        ];
        janus.firewall.portForwards.nas = {
          protocol = "tcp";
          externalPort = 443;
          to = {
            host = "192.168.10.20";
            port = 443;
          };
          sourceAllow = ["203.0.113.0/24"];
        };
      }
    ];
    lineOf = file: needle: ''
      grep -n ${lib.escapeShellArg needle} ${file} | head -1 | cut -d: -f1
    '';
  in
    pkgs.runCommand "eval-zone-forward" {
      nativeBuildInputs = [pkgs.nftables];
    } ''
      printf '%s\n' ${lib.escapeShellArg reject.config.networking.nftables.tables.janus.content} > reject.nft
      printf '%s\n' ${lib.escapeShellArg drop.config.networking.nftables.tables.janus.content} > drop.nft
      printf '%s\n' ${lib.escapeShellArg two.config.networking.nftables.tables.janus.content} > two.nft
      printf '%s\n' ${lib.escapeShellArg home.config.networking.nftables.tables.janus.content} > home.nft
      printf '%s\n' ${lib.escapeShellArg named.config.networking.nftables.tables.janus.content} > named.nft
      printf '%s\n' ${lib.escapeShellArg extra.config.networking.nftables.tables.janus.content} > extra.nft
      printf '%s\n' ${lib.escapeShellArg isolated.config.networking.nftables.tables.janus.content} > isolated.nft
      printf '%s\n' ${lib.escapeShellArg guest.config.networking.nftables.tables.janus.content} > guest.nft
      test ${lib.escapeShellArg (lib.concatStringsSep "," (lib.attrNames reject.config.janus.firewall.zones))} = lan,mgmt,wan
      test ${lib.escapeShellArg reject.config.janus.firewall.zones.lan.input} = drop
      if grep -q 'iifname { "br-lan" } accept' reject.nft; then
        echo "lan input drop still accepted every LAN packet to the router" >&2
        exit 1
      fi
      grep -q 'iifname { "br-lan" } oifname { "br-lan" } reject' reject.nft
      grep -q 'iifname { "br-lan" } oifname { "eth0" } accept' reject.nft
      grep -q 'iifname { "eth0" } oifname { "eth0" } drop' reject.nft
      if grep -q 'iifname { "br-lan" } oifname { "br-lan" } accept' reject.nft; then
        echo "lan forward reject still accepted" >&2
        exit 1
      fi
      grep -q 'iifname { "br-lan" } oifname { "br-lan" } drop' drop.nft
      if grep -q 'iifname { "br-lan" } oifname { "br-lan" } accept' drop.nft; then
        echo "lan forward drop still accepted" >&2
        exit 1
      fi
      grep -q 'iifname { "br-lab", "br-lan" } oifname { "br-lab", "br-lan" } accept' two.nft
      grep -q 'iifname { "br-home" } oifname { "br-home" } accept' home.nft
      grep -q 'iifname { "br-home" } oifname { "eth0" } accept' home.nft
      test ${lib.escapeShellArg (lib.concatStringsSep "," (lib.attrNames named.config.janus.firewall.zones))} = home,lan,mgmt,wan
      grep -q 'iifname { "br-home" } oifname { "br-home" } drop' named.nft
      if grep -q 'iifname { "br-home" } oifname { "eth0" } accept' named.nft; then
        echo "a LAN whose zone is its name used the lan to wan policy" >&2
        exit 1
      fi
      extra_drop=$(${lineOf "extra.nft" "comment \"no-hairpin\""})
      zone_accept=$(${lineOf "extra.nft" "iifname { \"br-lan\" } oifname { \"br-lan\" } accept"})
      test "$extra_drop" -lt "$zone_accept"
      fwd=$(${lineOf "extra.nft" "iifname \"eth0\" ip daddr 192.168.10.20 tcp dport 443 accept"})
      wan_drop=$(${lineOf "extra.nft" "comment \"drop-wan-lan\""})
      lan_drop=$(${lineOf "extra.nft" "comment \"drop-lan-wan\""})
      policy=$(${lineOf "extra.nft" "iifname { \"br-lan\" } oifname { \"eth0\" } accept"})
      test "$fwd" -lt "$wan_drop"
      test "$lan_drop" -lt "$policy"
      if grep -q '^[[:space:]]*ip daddr 192.168.10.20 tcp dport 443 accept' extra.nft; then
        echo "port-forward accept was not limited to the WAN" >&2
        exit 1
      fi
      grep -q 'iifname "eth0" ip saddr { 203.0.113.0/24 } ip daddr 192.168.10.20 tcp dport 443 accept' guest.nft
      grep -q 'iifname { "br-guest" } oifname { "br-lan" } drop' guest.nft
      guest_fwd=$(${lineOf "guest.nft" "iifname \"eth0\" ip saddr { 203.0.113.0/24 } ip daddr 192.168.10.20 tcp dport 443 accept"})
      guest_drop=$(${lineOf "guest.nft" "iifname { \"br-guest\" } oifname { \"br-lan\" } drop"})
      test "$guest_fwd" -lt "$guest_drop"
      iso=$(${lineOf "isolated.nft" "iifname \"br-lan\" oifname \"br-lan\" drop"})
      iso_accept=$(${lineOf "isolated.nft" "iifname { \"br-lan\" } oifname { \"br-lan\" } accept"})
      test "$iso" -lt "$iso_accept"
      {
        echo 'table inet janus {'
        cat extra.nft
        echo '}'
      } > table.nft
      # nft -c parses the file, then opens netlink. The Nix sandbox
      # refuses that socket (T-0220). A syntax error is printed first.
      set +e
      nft_out=$(nft -c -f table.nft 2>&1)
      nft_status=$?
      set -e
      if printf '%s\n' "$nft_out" | grep -q 'syntax error'; then
        printf '%s\n' "$nft_out" >&2
        exit 1
      fi
      if [ "$nft_status" -ne 0 ] && ! printf '%s\n' "$nft_out" | grep -q 'Operation not permitted'; then
        printf '%s\n' "$nft_out" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-lan-zone-wan = failMsg "eval-lan-zone-wan" "is reserved" [
    base
    {
      janus.network.lans.home = {
        members = ["lan"];
        address = "192.168.10.1";
        prefixLength = 24;
        zone = "wan";
      };
    }
  ];
  eval-lan-zone-mgmt = failMsg "eval-lan-zone-mgmt" "is reserved" [
    base
    {
      janus.network.lans.home = {
        members = ["lan"];
        address = "192.168.10.1";
        prefixLength = 24;
        zone = "mgmt";
      };
    }
  ];
  eval-vlan = let
    os = mk [
      base
      {
        janus.network.vlans.iot = {
          port = "lan";
          id = 20;
        };
        janus.network.lans.lan = {
          members = ["lan.20"];
          address = "192.168.20.1";
          prefixLength = 24;
        };
        janus.network.wans.main = {
          uplink = "wan";
          mode = "static";
          static = {
            address = "203.0.113.2";
            prefixLength = 24;
            gateway = "203.0.113.1";
          };
        };
      }
    ];
    vlan = os.config.systemd.network.netdevs."30-vlan-iot".netdevConfig.Name;
  in
    pkgs.runCommand "eval-vlan" {} ''
      test ${lib.escapeShellArg vlan} = lan.20
      test ${lib.escapeShellArg (lib.concatStringsSep " " os.config.systemd.network.networks."20-port-lan".networkConfig.VLAN)} = lan.20
      test ${lib.escapeShellArg os.config.systemd.network.networks."20-port-lan".linkConfig.RequiredForOnline} = no
      test ${lib.escapeShellArg os.config.systemd.network.networks."30-member-lan-lan-20".linkConfig.RequiredForOnline} = no
      test ${lib.escapeShellArg os.config.systemd.network.networks."50-lan-lan".linkConfig.RequiredForOnline} = no
      test ${lib.escapeShellArg (os.config.systemd.network.networks."40-wan-main".linkConfig.RequiredForOnline or "yes")} = yes
      echo ok > "$out"
    '';
  cli-usage = let
    system = pkgs.stdenv.hostPlatform.system;
  in
    pkgs.runCommand "cli-usage" {} ''
      set +e
      janus=${self.packages.${system}.janus-cli}/bin/janus
      build=${self.packages.${system}.janus-build}/bin/janus-build
      "$janus" >/dev/null 2>"$TMPDIR/none.err"
      s1=$?
      "$build" >/dev/null 2>"$TMPDIR/none-build.err"
      s2=$?
      jhelp=$("$janus" --help 2>"$TMPDIR/jhelp.err")
      s3=$?
      juse=$("$janus" --usage 2>"$TMPDIR/juse.err")
      s4=$?
      jjson=$("$janus" --json --help 2>"$TMPDIR/jjson.err")
      s5=$?
      bhelp=$("$build" --help 2>"$TMPDIR/bhelp.err")
      s6=$?
      buse=$("$build" --usage 2>"$TMPDIR/buse.err")
      s7=$?
      "$janus" nosuch >/dev/null 2>"$TMPDIR/bad.err"
      s8=$?
      "$build" nosuch >/dev/null 2>"$TMPDIR/bad-build.err"
      s9=$?
      set -e
      test "$s1" = 2
      test "$s2" = 2
      test "$s3" = 0
      test "$s4" = 0
      test "$s5" = 0
      test "$s6" = 0
      test "$s7" = 0
      test "$s8" = 2
      test "$s9" = 2
      test ! -s "$TMPDIR/jhelp.err"
      test ! -s "$TMPDIR/juse.err"
      test ! -s "$TMPDIR/jjson.err"
      test ! -s "$TMPDIR/bhelp.err"
      test ! -s "$TMPDIR/buse.err"
      test "$jhelp" = "$juse"
      test "$jhelp" = "$jjson"
      test "$bhelp" = "$buse"
      printf '%s\n' "$jhelp" | grep -q 'proxy refresh'
      printf '%s\n' "$jhelp" | grep -q 'edge api start|stop|status|fingerprint'
      printf '%s\n' "$jhelp" | grep -q 'edge speech asr'
      printf '%s\n' "$jhelp" | grep -q 'edge speech tts'
      printf '%s\n' "$jhelp" | grep -q 'secrets install-age-key'
      printf '%s\n' "$bhelp" | grep -q 'secret keygen'
      printf '%s\n' "$bhelp" | grep -q 'deploy --age-key'
      grep -q -- '--help' "$TMPDIR/none.err"
      grep -q -- '--help' "$TMPDIR/none-build.err"
      grep -q -- '--help' "$TMPDIR/bad.err"
      grep -q -- '--help' "$TMPDIR/bad-build.err"
      echo ok > "$out"
    '';
  cli-edge = let
    system = pkgs.stdenv.hostPlatform.system;
  in
    pkgs.runCommand "cli-edge" {} ''
      set +e
      janus=${self.packages.${system}.janus-cli}/bin/janus
      "$janus" http start >/dev/null 2>"$TMPDIR/old-http.err"
      s1=$?
      "$janus" speech asr >/dev/null 2>"$TMPDIR/old-speech.err"
      s2=$?
      "$janus" edge >/dev/null 2>"$TMPDIR/edge.err"
      s3=$?
      "$janus" edge nope >/dev/null 2>"$TMPDIR/edge-nope.err"
      s4=$?
      "$janus" edge api start >/dev/null 2>"$TMPDIR/api-missing.err"
      s5=$?
      "$janus" edge speech tts hi >/dev/null 2>"$TMPDIR/speech-missing.err"
      s6=$?
      set -e
      test "$s1" = 2
      test "$s2" = 2
      test "$s3" = 2
      test "$s4" = 2
      test "$s5" = 2
      test "$s6" = 2
      grep -q -- '--help' "$TMPDIR/old-http.err"
      grep -q -- '--help' "$TMPDIR/old-speech.err"
      grep -q -- '--help' "$TMPDIR/edge.err"
      grep -q -- '--help' "$TMPDIR/edge-nope.err"
      if grep -q 'not in this image' "$TMPDIR/old-http.err" "$TMPDIR/old-speech.err"; then
        echo "old command names still reach the listener" >&2
        exit 1
      fi
      grep -q 'janus edge api is not in this image' "$TMPDIR/api-missing.err"
      grep -q 'janus edge speech is not in this image' "$TMPDIR/speech-missing.err"
      dir=$TMPDIR/bin
      mkdir -p "$dir"
      printf '%s\n' '#!/bin/sh' 'printf "%s\n" "$*" > "$JANUS_EDGE_ARGS"; exit 3' > "$dir/http"
      printf '%s\n' '#!/bin/sh' 'printf "%s\n" "$*" > "$JANUS_EDGE_ARGS"; exit 4' > "$dir/speech"
      chmod +x "$dir/http" "$dir/speech"
      export JANUS_HTTP_BIN=$dir/http
      export JANUS_SPEECH_BIN=$dir/speech
      export JANUS_EDGE_ARGS=$dir/api-args
      set +e
      "$janus" edge api start >/dev/null 2>"$TMPDIR/api.err"
      s7=$?
      export JANUS_EDGE_ARGS=$dir/speech-args
      "$janus" edge speech tts --play hello >/dev/null 2>"$TMPDIR/speech.err"
      s8=$?
      set -e
      test "$s7" = 3
      test "$s8" = 4
      test ! -s "$TMPDIR/api.err"
      test ! -s "$TMPDIR/speech.err"
      grep -qx 'start' "$dir/api-args"
      grep -qx 'tts --play hello' "$dir/speech-args"
      echo ok > "$out"
    '';
  cli-init = let
    system = pkgs.stdenv.hostPlatform.system;
  in
    pkgs.runCommand "cli-init" {
      nativeBuildInputs = [self.packages.${system}.janus-build pkgs.age pkgs.sops pkgs.jq];
    } ''
      export HOME=$TMPDIR
      janus-build init "$TMPDIR/fleet"
      test -f "$TMPDIR/fleet/flake.nix"
      test -d "$TMPDIR/fleet/.git"
      test -f "$TMPDIR/fleet/.gitignore"
      grep -qx 'result/' "$TMPDIR/fleet/.gitignore"
      grep -qx 'backup/' "$TMPDIR/fleet/.gitignore"
      url=$(sed -n 's/.*inputs\.janus\.url = "\([^"]*\)".*/\1/p' "$TMPDIR/fleet/flake.nix")
      case "$url" in
        github:oemaix/janus-os/*)
          ref=''${url#github:oemaix/janus-os/}
          case "$ref" in
            main | [0-9]*) ;;
            *)
              echo "janus url is not a train: $url" >&2
              exit 1
              ;;
          esac
          if [ ''${#ref} -eq 40 ] && ! echo "$ref" | grep -q '[^0-9a-f]'; then
            echo "janus url is a commit: $url" >&2
            exit 1
          fi
          jq -e --arg ref "$ref" '
            .nodes.janus.original.ref == $ref
            and (.nodes.janus.original | has("rev") | not)
            and (.nodes.janus.locked.rev | test("^[0-9a-f]{40}$"))
          ' "$TMPDIR/fleet/flake.lock" >/dev/null
          ;;
        path:*) ;;
        *)
          echo "unexpected janus url: $url" >&2
          exit 1
          ;;
      esac
      cd "$TMPDIR/fleet"
      if janus-build update --train 1.3-dev; then
        echo "a topic branch was accepted as a train" >&2
        exit 1
      fi
      if janus-build update --train v1.3.0; then
        echo "a tag was accepted as a train" >&2
        exit 1
      fi
      if janus-build update --train 1.3.0; then
        echo "a patch version was accepted as a train" >&2
        exit 1
      fi
      now=$(sed -n 's/.*inputs\.janus\.url = "\([^"]*\)".*/\1/p' flake.nix)
      test "$now" = "$url"
      janus-build host add potato
      test -f hosts/potato/configuration.nix
      janus-build secret keygen potato > "$TMPDIR/age.key"
      test -s secrets/keys/potato.pub
      grep -q age1 secrets/keys/potato.pub
      if printf '%s\n' x | janus-build secret set secrets/nope/potato.yaml; then
        echo "unknown secret path should exit 2" >&2
        exit 1
      fi
      if : | janus-build secret set secrets/wifi/potato/ap.yaml; then
        echo "empty secret was accepted" >&2
        exit 1
      fi
      printf '%s\n' 'page-secret' | janus-build secret set secrets/web/potato.yaml
      test -s secrets/web/potato.yaml
      if grep -q page-secret secrets/web/potato.yaml; then
        echo "maintenance passphrase was stored in plaintext" >&2
        exit 1
      fi
      SOPS_AGE_KEY_FILE="$TMPDIR/age.key" sops -d --extract '["value"]' secrets/web/potato.yaml > "$TMPDIR/web-pass"
      printf '%s' 'page-secret' | cmp - "$TMPDIR/web-pass"
      printf '%s\n' 'edge-token' | janus-build secret set secrets/edge-api/potato.yaml
      printf '%s\n' 'soloist-key' | janus-build secret set secrets/soloist/potato.yaml
      test -s secrets/edge-api/potato.yaml
      if grep -q edge-token secrets/edge-api/potato.yaml; then
        echo "edge api token was stored in plaintext" >&2
        exit 1
      fi
      SOPS_AGE_KEY_FILE="$TMPDIR/age.key" sops -d --extract '["value"]' secrets/edge-api/potato.yaml > "$TMPDIR/edge-token"
      printf '%s' 'edge-token' | cmp - "$TMPDIR/edge-token"
      test -s secrets/soloist/potato.yaml
      if grep -q soloist-key secrets/soloist/potato.yaml; then
        echo "soloist api key was stored in plaintext" >&2
        exit 1
      fi
      SOPS_AGE_KEY_FILE="$TMPDIR/age.key" sops -d --extract '["value"]' secrets/soloist/potato.yaml > "$TMPDIR/soloist-key"
      printf '%s' 'soloist-key' | cmp - "$TMPDIR/soloist-key"
      printf '%s\n' 'username: alice' 'password: s3cret' | janus-build secret set secrets/pppoe/potato/wan.yaml
      SOPS_AGE_KEY_FILE="$TMPDIR/age.key" sops -d secrets/pppoe/potato/wan.yaml > "$TMPDIR/pppoe"
      printf '%s\n' 'username: alice' 'password: s3cret' | cmp - "$TMPDIR/pppoe"
      printf '%s\n' 'uuid: abc' 'password: node-secret' | janus-build secret set secrets/nodes/exit.yaml
      SOPS_AGE_KEY_FILE="$TMPDIR/age.key" sops -d secrets/nodes/exit.yaml > "$TMPDIR/node"
      printf '%s\n' 'uuid: abc' 'password: node-secret' | cmp - "$TMPDIR/node"
      printf '%s\n' 'wg-private' | janus-build secret set secrets/wireguard/potato/uplink.yaml
      SOPS_AGE_KEY_FILE="$TMPDIR/age.key" sops -d --extract '["value"]' secrets/wireguard/potato/uplink.yaml > "$TMPDIR/wg"
      printf '%s' 'wg-private' | cmp - "$TMPDIR/wg"
      if grep -q -- '--arg value' "$(command -v janus-build)"; then
        echo "secret plaintext is passed to jq as an argument" >&2
        exit 1
      fi
      grep -q 'jq -Rs' "$(command -v janus-build)"
      janus-build host add other
      janus-build secret keygen other > "$TMPDIR/other.key"
      if SOPS_AGE_KEY_FILE="$TMPDIR/other.key" sops -d --extract '["value"]' secrets/web/potato.yaml > "$TMPDIR/stolen"; then
        echo "maintenance passphrase was readable by another host" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-boards = let
    one = board:
      mk [
        {
          janus.hardware.board = board;
          janus.access.ssh.authorizedKeys = [key];
        }
      ];
    yanyu = one "yanyu-stx-r19f";
    r4s = one "nanopi-r4s";
    rock = one "rockpi-4c";
    potato = one "le-potato";
    zero = one "rpi-zero-2w";
    rpi = one "rpi3";
    rpi4 = one "rpi4";
    rpi2 = one "rpi2";
    rpi1 = one "rpi1";
    # override rebuilds the builder. The overlay must inject GOARM again
    # (T-0208). Keep the dummy source out of the shell string.
    goarmOverride = (rpi1.pkgs.buildGoModule.override (_: {})) {
      pname = "janus-goarm-override";
      version = "0";
      src = pkgs.writeTextDir "go.mod" ''
        module janus.goarm.override

        go 1.22
      '';
      vendorHash = null;
      doCheck = false;
    };
    # emulated and native share the non-cross path. This locks the Pi 1
    # host platform there (D-0095, T-0194).
    rpi1Emu = mk [
      {
        janus.hardware.board = "rpi1";
        janus.access.ssh.authorizedKeys = [key];
        janus.build.strategy = "emulated";
      }
    ];
    vf2 = one "visionfive2";
    plain = mk [base];
    # The boot scripts name store paths. Drop that context so the check
    # evaluates the profiles without building U-Boot or the kernel.
    text = value: lib.escapeShellArg (builtins.unsafeDiscardStringContext value);
    ledExec = unit: r4s.config.systemd.services.${unit}.serviceConfig.ExecStart;
    ledScriptOf = unit: lib.head (lib.splitString " " (ledExec unit));
    ledArg = unit: lib.removePrefix "${ledScriptOf unit} " (ledExec unit);
    # The script file is built on the host. This is the shell that runs it.
    ledShebang = lib.escapeShellArg "#!${r4s.pkgs.runtimeShell}";
    r4sFirmwarePkgs = lib.filter (p: lib.isAttrs p && lib.isDerivation p) (
      lib.flatten r4s.options.hardware.firmware.definitions
    );
    r4sFirmwareNames = lib.concatMapStringsSep " " (p: p.name) r4sFirmwarePkgs;
    # config.hardware.firmware is a buildEnv of the board system. The
    # check runs on the build host, so link that same package list here.
    r4sFirmware = pkgs.buildEnv {
      name = "eval-r4s-firmware";
      paths = r4sFirmwarePkgs;
      pathsToLink = ["/lib/firmware"];
      ignoreCollisions = true;
    };
    # Initrd TPM2 stays off. The Pi 1 kernel cannot build tpm_crb. T-0202.
    fwNames = os:
      lib.concatMapStringsSep " " (p: p.name) (
        lib.filter (p: lib.isAttrs p && lib.isDerivation p) (
          lib.flatten os.options.hardware.firmware.definitions
        )
      );
    # The redistributable collection stays out. T-0203.
    collectionOff = name: os: ''
      test ${yesno os.config.hardware.enableRedistributableFirmware} = no
      test ${yesno os.config.hardware.enableAllFirmware} = no
      test ${yesno os.config.hardware.wirelessRegulatoryDatabase} = no
      names=${lib.escapeShellArg (fwNames os)}
      for bad in linux-firmware sof-firmware alsa-firmware libreelec-dvb-firmware rtl8192su-firmware rt5677-firmware rtl8761b-firmware ipw2200-firmware zd1211fw broadcom-bt-firmware raspberrypi-wireless-firmware wireless-regdb; do
        if printf '%s\n' "$names" | grep -F -q "$bad"; then
          echo ${lib.escapeShellArg name} "still installs $bad (T-0203)" >&2
          exit 1
        fi
      done
    '';
    tpmOff = name: os: ''
      test ${
        if os.config.boot.initrd.systemd.tpm2.enable
        then "yes"
        else "no"
      } = no
      if echo ${lib.escapeShellArg (lib.concatStringsSep " " os.config.boot.initrd.availableKernelModules)} | grep -Eq '(^| )tpm-(crb|tis)( |$)'; then
        echo ${lib.escapeShellArg "${name} initrd lists a TPM module (T-0202)"} >&2
        exit 1
      fi
    '';
  in
    pkgs.runCommand "eval-boards" {} ''
      test ${lib.escapeShellArg yanyu.config.systemd.network.links."10-port-lan1".matchConfig.Path} = pci-0000:01:00.0
      test ${lib.escapeShellArg yanyu.config.systemd.network.links."10-port-lan4".matchConfig.Path} = pci-0000:04:00.0
      test ${
        if yanyu.config.system.build.janusBoardImage.limineBios or false
        then "yes"
        else "no"
      } = yes
      test ${toString yanyu.config.janus.storage.firmwareOffsetMiB} = 1
      echo ${lib.escapeShellArg (lib.concatStringsSep " " yanyu.config.boot.initrd.availableKernelModules)} | grep -q usb_storage
      echo ${lib.escapeShellArg (lib.concatStringsSep " " yanyu.config.boot.initrd.availableKernelModules)} | grep -q uas
      echo ${lib.escapeShellArg (lib.concatStringsSep " " yanyu.config.boot.initrd.availableKernelModules)} | grep -q xhci_pci
      echo ${lib.escapeShellArg (lib.concatStringsSep " " yanyu.config.boot.initrd.availableKernelModules)} | grep -q ehci_pci
      echo ${text yanyu.config.system.build.janusImage.limineConfigScript} | grep -q 'editor_enabled: no'
      echo ${text yanyu.config.system.build.janusImage.limineBiosPartitionScript} | grep -q 'bios-install'
      test ${toString r4s.config.janus.storage.firmwareOffsetMiB} = 15
      echo ${text r4s.config.system.build.janusBoardImage.firmwareInstall} | grep -q 'seek=64'
      echo ${lib.escapeShellArg (lib.concatStringsSep " " r4s.config.boot.initrd.availableKernelModules)} | grep -q dw_mmc-rockchip
      test ${
        (lib.findFirst (p: p.name == "janus-r4s-netdev-led") (throw "missing R4S netdev LED patch") r4s.config.boot.kernelPatches)
        .structuredExtraConfig
        .LEDS_TRIGGER_NETDEV
        .tristate
      } = y
      test ${
        (lib.findFirst (p: p.name == "janus-r4s-netdev-led") (throw "missing R4S netdev LED patch") r4s.config.boot.kernelPatches)
        .structuredExtraConfig
        .LEDS_TRIGGER_HEARTBEAT
        .tristate
      } = y
      test ${
        if (lib.findFirst (p: p.name == "janus-r4s-sd-uhs") null r4s.config.boot.kernelPatches) == null
        then "no"
        else "yes"
      } = yes
      test ${
        if (lib.findFirst (p: p.name == "janus-r4s-sys-led") null r4s.config.boot.kernelPatches) == null
        then "no"
        else "yes"
      } = yes
      test ${lib.escapeShellArg (ledArg "janus-r4s-wan-led@")} = %i
      test ${lib.escapeShellArg (ledArg "janus-r4s-lan-led@")} = %i
      test ${lib.escapeShellArg r4s.config.systemd.services."janus-r4s-wan-led@".serviceConfig.Restart} = on-failure
      test ${lib.escapeShellArg r4s.config.systemd.services."janus-r4s-lan-led@".serviceConfig.Restart} = on-failure
      test ${toString r4s.config.systemd.services."janus-r4s-wan-led@".startLimitBurst} = 6
      test ${toString r4s.config.systemd.services."janus-r4s-lan-led@".startLimitBurst} = 6
      check_led() {
        script=$1
        led=$2
        other=$3
        shebang=$4
        if [ "$(head -n 1 "$script")" != "$shebang" ]; then
          echo "LED script for $led starts with $(head -n 1 "$script")" >&2
          exit 1
        fi
        grep -q "/sys/class/leds/$led" "$script"
        grep -q '$led/trigger' "$script"
        grep -q '$led/device_name' "$script"
        grep -q '$led/link' "$script"
        grep -q '$led/tx' "$script"
        grep -q '$led/rx' "$script"
        grep -q netdev "$script"
        if grep -q "$other" "$script"; then
          echo "LED script for $led also names $other" >&2
          exit 1
        fi
      }
      check_led ${ledScriptOf "janus-r4s-wan-led@"} green:wan green:lan ${ledShebang}
      check_led ${ledScriptOf "janus-r4s-lan-led@"} green:lan green:wan ${ledShebang}
      rules=${lib.escapeShellArg r4s.config.services.udev.extraRules}
      printf '%s\n' "$rules" | grep 'DRIVERS=="rk_gmac-dwmac"' | grep -q 'janus-r4s-wan-led@%k.service'
      printf '%s\n' "$rules" | grep 'DRIVERS=="r8169"' | grep -q 'janus-r4s-lan-led@%k.service'
      if printf '%s\n' "$rules" | grep 'DRIVERS=="r8169"' | grep -q 'wan-led'; then
        echo "r8169 is bound to the wan LED" >&2
        exit 1
      fi
      if printf '%s\n' "$rules" | grep 'DRIVERS=="rk_gmac-dwmac"' | grep -q 'lan-led'; then
        echo "rk_gmac-dwmac is bound to the lan LED" >&2
        exit 1
      fi
      echo ${lib.escapeShellArg r4sFirmwareNames} | grep -q rtl8168h-firmware
      fw=${r4sFirmware}
      # buildEnv links the directory. find does not follow that link.
      n=$(find -L "$fw/lib/firmware" -type f -name 'rtl8168h-2.fw*' | wc -l)
      test "$((n + 0))" = 1
      if find -L "$fw/lib/firmware" -type f ! -name 'rtl8168h-2.fw*' | grep -q .; then
        echo "R4S firmware tree has more than rtl8168h-2.fw" >&2
        exit 1
      fi
      test ${toString rock.config.janus.storage.firmwareOffsetMiB} = 15
      test ${lib.escapeShellArg (lib.head (lib.attrNames rock.config.janus.network.ports))} = eth0
      test ${toString (lib.length (lib.attrNames rock.config.janus.network.ports))} = 1
      echo ${text rock.config.system.build.janusBoardImage.firmwareInstall} | grep -q 'seek=64'
      echo ${text rock.config.system.build.janusBoardImage.firmwareInstall} | grep -q u-boot-rockchip.bin
      echo ${text rock.config.system.build.janusBoardImage.firmwareInstall} | grep -q rock-pi-4c-rk3399_defconfig
      grep -q 'mmc0 mmc1' ${../modules/boards/janus-rockpi-4c-boot.patch}
      grep -q 'bootmenu_0=eMMC, then SD=setenv boot_targets mmc0 mmc1; bootflow scan -lb' ${../modules/boards/janus-rockpi-4c-boot.patch}
      grep -q 'bootmenu_1=SD card=setenv boot_targets mmc1; bootflow scan -lb' ${../modules/boards/janus-rockpi-4c-boot.patch}
      grep -q 'CONFIG_BOOTCOMMAND="bootmenu"' ${../modules/boards/janus-rockpi-4c-boot.patch}
      if grep -F -q '; boot\0' ${../modules/boards/janus-rockpi-4c-boot.patch}; then
        echo "ROCK Pi 4C menu command boot reruns bootcmd" >&2
        exit 1
      fi
      if echo ${text rock.config.system.build.janusBoardImage.firmwareInstall} | grep -q u-boot-rockchip-spi.bin; then
        echo "ROCK Pi 4C image programs SPI" >&2
        exit 1
      fi
      echo ${text rock.config.system.build.janusBoardImage.dtbName} | grep -q rk3399-rock-pi-4c.dtb
      echo ${text rock.config.system.build.janusBoardImage.dtbSource} | grep -q /dtbs/rockchip/rk3399-rock-pi-4c.dtb
      echo ${text r4s.config.system.build.janusBoardImage.dtbSource} | grep -q /dtbs/rockchip/rk3399-nanopi-r4s.dtb
      echo ${text potato.config.system.build.janusBoardImage.dtbSource} | grep -q /dtbs/amlogic/meson-gxl-s905x-libretech-cc.dtb
      echo ${lib.escapeShellArg (lib.concatStringsSep " " rock.config.boot.kernelParams)} | grep -q 'console=ttyS2,1500000n8'
      echo ${lib.escapeShellArg (lib.concatStringsSep " " rock.config.boot.initrd.availableKernelModules)} | grep -q dw_mmc-rockchip
      echo ${lib.escapeShellArg (lib.concatStringsSep " " rock.config.boot.initrd.availableKernelModules)} | grep -q sdhci-of-arasan
      echo ${lib.escapeShellArg (lib.concatStringsSep " " rock.config.boot.initrd.availableKernelModules)} | grep -q phy-rockchip-emmc
      mods=${lib.escapeShellArg (lib.concatStringsSep " " rock.config.boot.blacklistedKernelModules)}
      printf '%s\n' "$mods" | grep -q brcmfmac
      printf '%s\n' "$mods" | grep -q hci_uart
      if printf '%s\n' "$mods" | grep -q btusb; then
        echo "ROCK Pi 4C blacklists btusb" >&2
        exit 1
      fi
      test ${
        if rock.config.hardware.enableRedistributableFirmware
        then "yes"
        else "no"
      } = no
      test ${toString (lib.length rock.config.boot.kernelPatches)} = 0
      fw=${text potato.config.system.build.janusBoardImage.firmwareInstall}
      printf '%s\n' "$fw" | grep -q u-boot.gxl.sd.bin
      printf '%s\n' "$fw" | grep -q 'skip=1 seek=1'
      printf '%s\n' "$fw" | grep -q 'count=444'
      echo ${lib.escapeShellArg (lib.concatStringsSep " " potato.config.boot.kernelParams)} | grep -qw gpt
      test ${
        if potato.config.system.build.janusImage.amlogicSd or false
        then "yes"
        else "no"
      } = yes
      grow=${text potato.config.boot.initrd.systemd.services.janus-grow-state.script}
      printf '%s\n' "$grow" | grep -q janus-gpt-fix
      printf '%s\n' "$grow" | grep -q relocate
      printf '%s\n' "$grow" | grep -q 'seq 1 600'
      if printf '%s\n' "$grow" | grep -q 'seq 1 50'; then
        echo "le potato grow still polls 50 times" >&2
        exit 1
      fi
      if printf '%s\n' "$grow" | grep -q sgdisk; then
        echo "le potato grow script still calls sgdisk" >&2
        exit 1
      fi
      printf '%s\n' "$grow" > grow-potato.sh
      bash -n grow-potato.sh
      if echo ${lib.escapeShellArg (lib.concatStringsSep " " potato.config.boot.initrd.availableKernelModules)} | grep -q sdhci_meson; then
        echo "le potato still requests sdhci_meson" >&2
        exit 1
      fi
      test ${toString (lib.length (lib.attrNames zero.config.janus.network.ports))} = 0
      echo ${text zero.config.system.build.janusBoardImage.bootExtra} | grep -q config.txt
      echo ${text zero.config.system.build.janusBoardImage.bootExtra} | grep -q bcm2837-rpi-zero-2-w.dtb
      echo ${text zero.config.system.build.janusBoardImage.bootExtra} | grep -q /dtbs/broadcom/bcm2837-rpi-zero-2-w.dtb
      test ${
        if zero.config.system.build.janusImage.hybridFatMbr or false
        then "yes"
        else "no"
      } = yes
      test ${
        if (lib.findFirst (p: p.name == "janus-rpi-zero-2w-usb-host") null zero.config.boot.kernelPatches) == null
        then "no"
        else "yes"
      } = yes
      test ${
        if (lib.findFirst (p: p.name == "janus-rpi-zero-2w-usb-host") null rpi.config.boot.kernelPatches) == null
        then "yes"
        else "no"
      } = yes
      test ${
        if (lib.findFirst (p: p.name == "janus-rpi-zero-2w-usb-host") null rpi2.config.boot.kernelPatches) == null
        then "yes"
        else "no"
      } = yes
      test ${
        if (lib.findFirst (p: p.name == "janus-rpi-zero-2w-usb-host") null rpi1.config.boot.kernelPatches) == null
        then "yes"
        else "no"
      } = yes
      test ${
        if (lib.findFirst (p: p.name == "janus-rpi-zero-2w-usb-host") null rpi4.config.boot.kernelPatches) == null
        then "yes"
        else "no"
      } = yes
      test ${lib.escapeShellArg (lib.head (lib.attrNames rpi.config.janus.network.ports))} = eth0
      echo ${text rpi.config.system.build.janusBoardImage.bootExtra} | grep -q bcm2837-rpi-3-b.dtb
      echo ${text rpi.config.system.build.janusBoardImage.bootExtra} | grep -q bcm2837-rpi-3-b-plus.dtb
      echo ${text rpi.config.system.build.janusBoardImage.bootExtra} | grep -q /dtbs/broadcom/bcm2837-rpi-3-b.dtb
      echo ${text rpi.config.system.build.janusBoardImage.bootExtra} | grep -q /dtbs/broadcom/bcm2837-rpi-3-b-plus.dtb
      echo ${text rpi.config.system.build.janusBoardImage.bootExtra} | grep -q '\[pi3\]'
      echo ${text rpi.config.system.build.janusBoardImage.bootExtra} | grep -q '\[pi3+\]'
      if echo ${text rpi.config.system.build.janusBoardImage.bootExtra} | grep -q bcm2710-rpi-3; then
        echo "rpi3 profile still names the downstream bcm2710 trees" >&2
        exit 1
      fi
      test ${
        if (lib.findFirst (p: p.name == "janus-rpi-onboard-wifi") null rpi.config.boot.kernelPatches) == null
        then "yes"
        else "no"
      } = yes
      test ${
        (lib.findFirst (p: p.name == "janus-rpi3-sdhci") (throw "missing rpi3 sdhci pin") rpi.config.boot.kernelPatches)
        .structuredExtraConfig
        .MMC_SDHCI_IPROC
        .tristate
      } = n
      test ${
        if rpi.config.system.build.janusImage.hybridFatMbr or false
        then "yes"
        else "no"
      } = yes
      test ${lib.escapeShellArg rpi4.config.janus.build.strategy} = emulated
      test ${lib.escapeShellArg rpi4.pkgs.stdenv.hostPlatform.system} = aarch64-linux
      test ${lib.escapeShellArg (lib.head (lib.attrNames rpi4.config.janus.network.ports))} = eth0
      test ${toString rpi4.config.janus.storage.firmwareOffsetMiB} = 0
      test ${
        if rpi4.config.system.build.janusImage.hybridFatMbr or false
        then "yes"
        else "no"
      } = yes
      echo ${text rpi4.config.system.build.janusBoardImage.bootExtra} | grep -q bcm2711-rpi-4-b.dtb
      echo ${text rpi4.config.system.build.janusBoardImage.bootExtra} | grep -q bcm2711-rpi-cm4-io.dtb
      echo ${text rpi4.config.system.build.janusBoardImage.bootExtra} | grep -q '\[pi4\]'
      echo ${text rpi4.config.system.build.janusBoardImage.bootExtra} | grep -q '\[cm4\]'
      echo ${text rpi4.config.system.build.janusBoardImage.bootExtra} | grep -q arm_64bit
      echo ${text rpi4.config.system.build.janusBoardImage.bootExtra} | grep -q start4.elf
      echo ${text rpi4.config.system.build.janusBoardImage.bootExtra} | grep -q fixup4.dat
      echo ${text rpi4.config.system.build.janusBoardImage.bootExtra} | grep -q /dtbs/broadcom/bcm2711-rpi-4-b.dtb
      echo ${text rpi4.config.system.build.janusBoardImage.bootExtra} | grep -q /dtbs/broadcom/bcm2711-rpi-cm4-io.dtb
      if echo ${text rpi4.config.system.build.janusBoardImage.bootExtra} | grep -q 'bcm2711-rpi-400\|\[pi400\]'; then
        echo "rpi4 profile still names the Pi 400" >&2
        exit 1
      fi
      test ${
        (lib.findFirst (p: p.name == "janus-rpi4-sdhci") (throw "missing rpi4 sdhci patch") rpi4.config.boot.kernelPatches)
        .structuredExtraConfig
        .MMC_SDHCI_IPROC
        .content
        .tristate
      } = y
      if echo ${lib.escapeShellArg (lib.concatStringsSep " " rpi4.config.boot.initrd.availableKernelModules)} | grep -q sdhci_iproc; then
        echo "rpi4 asks the initrd for the built-in SD host" >&2
        exit 1
      fi
      rpi4mods=${lib.escapeShellArg (lib.concatStringsSep " " rpi4.config.boot.blacklistedKernelModules)}
      printf '%s\n' "$rpi4mods" | grep -q brcmfmac
      if printf '%s\n' "$rpi4mods" | grep -q btusb; then
        echo "rpi4 blacklists btusb" >&2
        exit 1
      fi
      if printf '%s\n' "$rpi4mods" | grep -q hci_uart; then
        echo "rpi4 blacklists hci_uart" >&2
        exit 1
      fi
      test ${lib.escapeShellArg rpi2.config.janus.build.strategy} = cross
      test ${lib.escapeShellArg rpi2.config.nixpkgs.hostPlatform.system} = armv7l-linux
      test ${lib.escapeShellArg rpi2.config.nixpkgs.buildPlatform.system} = ${lib.escapeShellArg pkgs.stdenv.hostPlatform.system}
      test ${lib.escapeShellArg (lib.head (lib.attrNames rpi2.config.janus.network.ports))} = eth0
      test ${toString rpi2.config.janus.storage.firmwareOffsetMiB} = 0
      test ${
        if rpi2.config.system.build.janusImage.hybridFatMbr or false
        then "yes"
        else "no"
      } = yes
      echo ${text rpi2.config.system.build.janusBoardImage.bootExtra} | grep -q bcm2836-rpi-2-b.dtb
      echo ${text rpi2.config.system.build.janusBoardImage.bootExtra} | grep -q /dtbs/bcm2836-rpi-2-b.dtb
      echo ${text rpi2.config.system.build.janusBoardImage.bootExtra} | grep -q 'device_tree=bcm2836-rpi-2-b.dtb'
      if echo ${text rpi2.config.system.build.janusBoardImage.bootExtra} | grep -q /dtbs/broadcom/; then
        echo "rpi2 copies the arm64 DTB directory (T-0199)" >&2
        exit 1
      fi
      if echo ${text rpi2.config.system.build.janusBoardImage.bootExtra} | grep -q arm_64bit; then
        echo "rpi2 config.txt enables aarch64" >&2
        exit 1
      fi
      test ${lib.escapeShellArg rpi1.config.janus.build.strategy} = cross
      test ${lib.escapeShellArg rpi1.config.nixpkgs.hostPlatform.system} = armv6l-linux
      test ${lib.escapeShellArg rpi1.config.nixpkgs.hostPlatform.gcc.arch} = armv6kz
      test ${lib.escapeShellArg rpi1.config.nixpkgs.hostPlatform.gcc.fpu} = vfpv2
      test ${lib.escapeShellArg rpi1.config.nixpkgs.buildPlatform.system} = ${lib.escapeShellArg pkgs.stdenv.hostPlatform.system}
      test ${lib.escapeShellArg (rpi1.pkgs.sops.GOARM or "")} = 6
      test ${lib.escapeShellArg (rpi1Emu.pkgs.sops.GOARM or "")} = 6
      test ${lib.escapeShellArg rpi1.pkgs.stdenv.hostPlatform.go.GOARM} = 6
      test ${lib.escapeShellArg (rpi2.pkgs.sops.GOARM or "")} = 7
      test ${lib.escapeShellArg (rpi1.pkgs.tailscale.GOARM or "")} = 6
      test ${
        if rpi1.pkgs.buildGoModule ? override
        then "yes"
        else "no"
      } = yes
      test ${lib.escapeShellArg (goarmOverride.GOARM or "")} = 6
      printf '%s\n' ${lib.escapeShellArg rpi1.config.boot.initrd.services.udev.rules} | grep -q 'disk/by-partuuid/$env{PARTUUID}'
      printf '%s\n' ${lib.escapeShellArg rpi1.config.services.udev.extraRules} | grep -q 'disk/by-partuuid/$env{PARTUUID}'
      test ${lib.escapeShellArg rpi1Emu.config.janus.build.strategy} = emulated
      test ${lib.escapeShellArg rpi1Emu.config.nixpkgs.hostPlatform.system} = armv6l-linux
      test ${lib.escapeShellArg rpi1Emu.config.nixpkgs.hostPlatform.gcc.arch} = armv6kz
      test ${lib.escapeShellArg rpi1Emu.config.nixpkgs.hostPlatform.gcc.fpu} = vfpv2
      test ${lib.escapeShellArg rpi1Emu.config.nixpkgs.buildPlatform.system} = armv6l-linux
      test ${lib.escapeShellArg rpi1Emu.config.nixpkgs.buildPlatform.gcc.arch} = armv6kz
      test ${lib.escapeShellArg rpi1Emu.config.nixpkgs.buildPlatform.gcc.fpu} = vfpv2
      test ${lib.escapeShellArg (lib.head (lib.attrNames rpi1.config.janus.network.ports))} = eth0
      test ${toString rpi1.config.janus.storage.firmwareOffsetMiB} = 0
      test ${
        if rpi1.config.system.build.janusImage.hybridFatMbr or false
        then "yes"
        else "no"
      } = yes
      echo ${text rpi1.config.system.build.janusBoardImage.bootExtra} | grep -q bcm2835-rpi-b.dtb
      echo ${text rpi1.config.system.build.janusBoardImage.bootExtra} | grep -q bcm2835-rpi-b-rev2.dtb
      echo ${text rpi1.config.system.build.janusBoardImage.bootExtra} | grep -q /dtbs/bcm2835-rpi-b.dtb
      echo ${text rpi1.config.system.build.janusBoardImage.bootExtra} | grep -q /dtbs/bcm2835-rpi-b-rev2.dtb
      if echo ${text rpi1.config.system.build.janusBoardImage.bootExtra} | grep -q /dtbs/broadcom/; then
        echo "rpi1 copies the arm64 DTB directory (T-0199)" >&2
        exit 1
      fi
      if echo ${text rpi1.config.system.build.janusBoardImage.bootExtra} | grep -q 'device_tree='; then
        echo "rpi1 config.txt pins one device tree" >&2
        exit 1
      fi
      if echo ${text rpi1.config.system.build.janusBoardImage.bootExtra} | grep -q 'bcm2835-rpi-b-plus\|bcm2835-rpi-zero\|arm_64bit'; then
        echo "rpi1 boot files name another Pi" >&2
        exit 1
      fi
      echo ${lib.escapeShellArg (lib.concatStringsSep " " rpi1.config.boot.initrd.availableKernelModules)} | grep -qw mmc_block
      if echo ${lib.escapeShellArg (lib.concatStringsSep " " rpi1.config.boot.initrd.availableKernelModules)} | grep -Eq '(^| )(bcm2835|dwc2|smsc95xx|sdhci_iproc)( |$)'; then
        echo "rpi1 initrd lists a built-in driver" >&2
        exit 1
      fi
      test ${
        (lib.findFirst (p: p.name == "janus-rpi1-sdhci") (throw "missing rpi1 sdhci pin") rpi1.config.boot.kernelPatches)
        .structuredExtraConfig
        .MMC_SDHCI_IPROC
        .content
        .tristate
      } = n
      test ${
        (lib.findFirst (p: p.name == "janus-rpi1-sdhci") (throw "missing rpi1 sdhci pin") rpi1.config.boot.kernelPatches)
        .structuredExtraConfig
        .MMC_BCM2835
        .content
        .tristate
      } = y
      test ${
        (lib.findFirst (p: p.name == "janus-rpi1-sdhci") (throw "missing rpi1 sdhci pin") rpi1.config.boot.kernelPatches)
        .structuredExtraConfig
        .USB_DWC2
        .content
        .tristate
      } = y
      test ${
        (lib.findFirst (p: p.name == "janus-rpi1-sdhci") (throw "missing rpi1 sdhci pin") rpi1.config.boot.kernelPatches)
        .structuredExtraConfig
        .USB_NET_SMSC95XX
        .content
        .tristate
      } = y
      test ${
        (lib.findFirst (p: p.name == "janus-rpi1-sdhci") (throw "missing rpi1 sdhci pin") rpi1.config.boot.kernelPatches)
        .structuredExtraConfig
        .MMC_BLOCK
        .content
        .tristate
      } = m
      test ${
        (lib.findFirst (p: p.name == "janus-rpi1-sdhci") (throw "missing rpi1 sdhci pin") rpi1.config.boot.kernelPatches)
        .structuredExtraConfig
        .MISC_FILESYSTEMS
        .content
        .tristate
      } = y
      test ${
        (lib.findFirst (p: p.name == "janus-rpi1-sdhci") (throw "missing rpi1 sdhci pin") rpi1.config.boot.kernelPatches)
        .structuredExtraConfig
        .EROFS_FS
        .content
        .tristate
      } = m
      ${tpmOff "rpi1" rpi1}
      ${tpmOff "rpi1-emulated" rpi1Emu}
      ${tpmOff "yanyu" yanyu}
      ${tpmOff "r4s" r4s}
      ${tpmOff "rock" rock}
      ${tpmOff "potato" potato}
      ${tpmOff "zero" zero}
      ${tpmOff "rpi3" rpi}
      ${tpmOff "rpi4" rpi4}
      ${tpmOff "rpi2" rpi2}
      ${tpmOff "vf2" vf2}
      ${tpmOff "x86_64-test" plain}
      ${collectionOff "rpi1" rpi1}
      ${collectionOff "rpi2" rpi2}
      ${collectionOff "rpi3" rpi}
      ${collectionOff "rpi4" rpi4}
      ${collectionOff "zero" zero}
      ${collectionOff "rock" rock}
      if echo ${lib.escapeShellArg (lib.concatStringsSep " " rpi1.config.boot.kernelParams)} | grep -Eq '(^|[^A-Za-z])(cma|mem)='; then
        echo "rpi1 sets a RAM size" >&2
        exit 1
      fi
      test ${lib.escapeShellArg vf2.config.janus.build.strategy} = cross
      test ${lib.escapeShellArg vf2.config.nixpkgs.hostPlatform.system} = riscv64-linux
      test ${toString vf2.config.janus.storage.firmwareOffsetMiB} = 0
      test ${toString (lib.length (lib.attrNames vf2.config.janus.network.ports))} = 2
      echo ${lib.escapeShellArg (lib.concatStringsSep " " vf2.config.boot.initrd.availableKernelModules)} | grep -q pcie-starfive
      echo ${lib.escapeShellArg (lib.concatStringsSep " " vf2.config.boot.initrd.availableKernelModules)} | grep -q phy-jh7110-pcie
      echo ${text vf2.config.system.build.janusBoardImage.bootExtra} | grep -q u-boot-spl.bin.normal.out
      echo ${text vf2.config.system.build.janusBoardImage.bootExtra} | grep -q u-boot.itb
      echo ${text vf2.config.system.build.janusBoardImage.bootExtra} | grep -q 0xf0000
      echo ${text vf2.config.system.build.janusBoardImage.bootExtra} | grep -q 0xf00000
      echo ${text vf2.config.system.build.janusBoardImage.bootExtra} | grep -q jh7110-starfive-visionfive-2-v1.2a.dtb
      echo ${text vf2.config.system.build.janusBoardImage.bootExtra} | grep -q jh7110-starfive-visionfive-2-v1.3b.dtb
      echo ${text vf2.config.system.build.janusBoardImage.bootExtra} | grep -q /dtbs/starfive/jh7110-starfive-visionfive-2-v1.2a.dtb
      echo ${text vf2.config.system.build.janusBoardImage.bootExtra} | grep -q /dtbs/starfive/jh7110-starfive-visionfive-2-v1.3b.dtb
      test ${lib.escapeShellArg plain.config.janus.build.strategy} = emulated
      test ${lib.escapeShellArg plain.config.sops.age.keyFile} = /var/lib/janus/secrets/age.key
      echo ok > "$out"
    '';
  eval-rpi2-mbr =
    pkgs.runCommand "eval-rpi2-mbr" {
      nativeBuildInputs = [pkgs.gptfdisk];
    } ''
      set -eu
      truncate -s 64M disk.img
      boot_start=1
      bootMiB=16
      sgdisk -o \
        -n "1:$((boot_start * 2048)):$(((boot_start + bootMiB) * 2048 - 1))" \
        -c 1:JANUS_BOOT -t 1:EF00 \
        disk.img >/dev/null
      export boot_start bootMiB
      bash ${../pkgs/hybrid-mbr.sh}
      typebyte=$(od -An -t u1 -j 450 -N 1 disk.img | tr -d '[:space:]')
      test "$typebyte" = 12
      start=$(od -An -t u4 -j 454 -N 4 disk.img | tr -d '[:space:]')
      count=$(od -An -t u4 -j 458 -N 4 disk.img | tr -d '[:space:]')
      test "$start" = 2048
      test "$count" = 32768
      eetype=$(od -An -t u1 -j 466 -N 1 disk.img | tr -d '[:space:]')
      eestart=$(od -An -t u4 -j 470 -N 4 disk.img | tr -d '[:space:]')
      eecount=$(od -An -t u4 -j 474 -N 4 disk.img | tr -d '[:space:]')
      test "$eetype" = 238
      test "$eestart" = 1
      test "$eecount" = 2047
      sig=$(od -An -t x1 -j 510 -N 2 disk.img | tr -d '[:space:]')
      test "$sig" = 55aa
      sgdisk -p disk.img | grep -q JANUS_BOOT
      echo ok > "$out"
    '';
  # Le Potato: sector 1 is the FIP, sector 0 is DOS, the backup GPT moves.
  # docs/10 §3.6, D-0055. This does not build a NixOS image.
  eval-le-potato-sd = let
    gptFix = pkgs.callPackage ../pkgs/janus-gpt-fix.nix {};
  in
    pkgs.runCommand "eval-le-potato-sd" {
      nativeBuildInputs = [gptFix pkgs.gptfdisk pkgs.util-linux pkgs.coreutils];
    } ''
      set -eu
      ${
        if pkgs.stdenv.hostPlatform.isx86_64 || pkgs.stdenv.hostPlatform.isAarch64
        then ''
          mach=$(od -An -t x1 -j 18 -N 2 ${
            if pkgs.stdenv.hostPlatform.isx86_64
            then pkgs.pkgsCross.aarch64-multiplatform.callPackage ../pkgs/janus-gpt-fix.nix {}
            else gptFix
          }/bin/janus-gpt-fix | tr -d '[:space:]')
          test "$mach" = b700
        ''
        else ""
      }
      state_guid=4a414e55-5300-4000-8000-000000000004

      # Slots: boot, then one EBR sector before each of five filesystems.
      boot_lba=64
      boot_sectors=128
      root_sectors=128
      nix_sectors=128
      state_sectors=256
      root_lba=$((boot_lba + boot_sectors + 1))
      nix_lba=$((root_lba + root_sectors + 1))
      root_b_lba=$((nix_lba + nix_sectors + 1))
      nix_b_lba=$((root_b_lba + root_sectors + 1))
      state_lba=$((nix_b_lba + nix_sectors + 1))
      state_last=$((state_lba + state_sectors - 1))
      image_sectors=$((state_last + 1 + 2048))

      truncate -s "$((image_sectors * 512))" disk.img
      sgdisk -o -a 1 \
        -n "1:$boot_lba:$((boot_lba + boot_sectors - 1))" \
        -c 1:JANUS_BOOT -t 1:EF00 \
        -u 1:4a414e55-5300-4000-8000-000000000001 \
        -n "2:$root_lba:$((root_lba + root_sectors - 1))" \
        -c 2:JANUS_ROOT -t 2:8300 \
        -u 2:4a414e55-5300-4000-8000-000000000002 \
        -n "3:$nix_lba:$((nix_lba + nix_sectors - 1))" \
        -c 3:JANUS_NIX -t 3:8300 \
        -u 3:4a414e55-5300-4000-8000-000000000003 \
        -n "6:$root_b_lba:$((root_b_lba + root_sectors - 1))" \
        -c 6:JANUS_ROOT_B -t 6:8300 \
        -u 6:4a414e55-5300-4000-8000-000000000006 \
        -n "7:$nix_b_lba:$((nix_b_lba + nix_sectors - 1))" \
        -c 7:JANUS_NIX_B -t 7:8300 \
        -u 7:4a414e55-5300-4000-8000-000000000007 \
        -n "4:$state_lba:$state_last" \
        -c 4:JANUS_STATE -t 4:8300 \
        -u "4:$state_guid" \
        disk.img >/dev/null

      printf 'BOOTCODE' | dd of=disk.img bs=1 seek=0 conv=notrunc status=none
      printf 'ZZ' | dd of=disk.img bs=1 seek=444 conv=notrunc status=none
      printf 'FIPMARK' | dd of=disk.img bs=1 seek=512 conv=notrunc status=none
      printf '@AML' | dd of=disk.img bs=1 seek=528 conv=notrunc status=none
      dd if=disk.img of=sector1 bs=512 skip=1 count=1 status=none

      janus-gpt-fix prepare disk.img \
        --hint-lba $((boot_lba - 1)) \
        --first-usable "$boot_lba" \
        --boot-lba "$boot_lba" \
        --boot-sectors "$boot_sectors" \
        --logical "$root_lba:$root_sectors" \
        --logical "$nix_lba:$nix_sectors" \
        --logical "$root_b_lba:$root_sectors" \
        --logical "$nix_b_lba:$nix_sectors" \
        --logical "$state_lba:$state_sectors"

      dd if=disk.img of=sector1b bs=512 skip=1 count=1 status=none
      cmp sector1 sector1b
      head -c 8 disk.img | cmp - <(printf 'BOOTCODE')
      dd if=disk.img bs=1 skip=444 count=2 status=none | cmp - <(printf 'ZZ')
      test "$(od -An -t u1 -j 450 -N 1 disk.img | tr -d '[:space:]')" = 12
      test "$(od -An -t u1 -j 466 -N 1 disk.img | tr -d '[:space:]')" = 15
      for off in 450 466 482 498; do
        typebyte=$(od -An -t u1 -j "$off" -N 1 disk.img | tr -d '[:space:]')
        if [ "$typebyte" = 238 ]; then
          echo "sector 0 still has a protective GPT entry at $off" >&2
          exit 1
        fi
      done
      test "$(od -An -t x1 -j 510 -N 2 disk.img | tr -d '[:space:]')" = 55aa
      last=$((image_sectors - 1))
      test "$(od -An -t x1 -j $((last * 512)) -N 8 disk.img | tr -d '[:space:]')" = 4546492050415254
      info=$(janus-gpt-fix show disk.img $((boot_lba - 1)) "$state_guid")
      printf '%s\n' "$info" | grep -qx "start=$state_lba"
      printf '%s\n' "$info" | grep -qx "end=$state_last"

      extra=4096
      truncate -s "$(((image_sectors + extra) * 512))" disk.img
      sfdisk -d disk.img > dos.dump
      grep -Eq "start=[[:space:]]*$boot_lba," dos.dump
      grep -Eq "start=[[:space:]]*$root_lba," dos.dump
      grep -Eq "start=[[:space:]]*$state_lba," dos.dump

      janus-gpt-fix relocate disk.img $((boot_lba - 1))
      info=$(janus-gpt-fix show disk.img $((boot_lba - 1)) "$state_guid")
      printf '%s\n' "$info" | grep -qx "start=$state_lba"
      new_last=$((image_sectors + extra - 1))
      test "$(od -An -t x1 -j $((new_last * 512)) -N 8 disk.img | tr -d '[:space:]')" = 4546492050415254
      dd if=disk.img of=sector1c bs=512 skip=1 count=1 status=none
      cmp sector1 sector1c

      grown=$((state_last + 1000))
      janus-gpt-fix set-end disk.img $((boot_lba - 1)) "$state_guid" "$grown"
      info=$(janus-gpt-fix show disk.img $((boot_lba - 1)) "$state_guid")
      printf '%s\n' "$info" | grep -qx "end=$grown"
      dd if=disk.img of=sector1d bs=512 skip=1 count=1 status=none
      cmp sector1 sector1d

      info=$(janus-gpt-fix show disk.img $((boot_lba - 1)) "$state_guid")
      usable=''${info#*last=}
      usable=''${usable%%$'\n'*}
      test "$usable" -gt "$grown"
      janus-gpt-fix set-end disk.img $((boot_lba - 1)) "$state_guid" "$usable"
      info=$(janus-gpt-fix show disk.img $((boot_lba - 1)) "$state_guid")
      printf '%s\n' "$info" | grep -qx "end=$usable"

      printf 'XXXXXXXX' | dd of=disk.img bs=1 seek=$((new_last * 512)) conv=notrunc status=none
      janus-gpt-fix relocate disk.img $((boot_lba - 1))
      info=$(janus-gpt-fix show disk.img $((boot_lba - 1)) "$state_guid")
      printf '%s\n' "$info" | grep -qx "start=$state_lba"
      printf '%s\n' "$info" | grep -qx "end=$usable"
      dd if=disk.img of=sector1e bs=512 skip=1 count=1 status=none
      cmp sector1 sector1e

      # No slots: four DOS partitions, so a torn header rebuilds SPEC3.
      boot_lba=64
      boot_sectors=128
      root_sectors=128
      nix_sectors=128
      state_sectors=256
      root_lba=$((boot_lba + boot_sectors + 1))
      nix_lba=$((root_lba + root_sectors + 1))
      state_lba=$((nix_lba + nix_sectors + 1))
      state_last=$((state_lba + state_sectors - 1))
      image_sectors=$((state_last + 1 + 2048))
      truncate -s "$((image_sectors * 512))" plain.img
      sgdisk -o -a 1 \
        -n "1:$boot_lba:$((boot_lba + boot_sectors - 1))" \
        -c 1:JANUS_BOOT -t 1:EF00 \
        -u 1:4a414e55-5300-4000-8000-000000000001 \
        -n "2:$root_lba:$((root_lba + root_sectors - 1))" \
        -c 2:JANUS_ROOT -t 2:8300 \
        -u 2:4a414e55-5300-4000-8000-000000000002 \
        -n "3:$nix_lba:$((nix_lba + nix_sectors - 1))" \
        -c 3:JANUS_NIX -t 3:8300 \
        -u 3:4a414e55-5300-4000-8000-000000000003 \
        -n "4:$state_lba:$state_last" \
        -c 4:JANUS_STATE -t 4:8300 \
        -u "4:$state_guid" \
        plain.img >/dev/null
      printf 'FIPMARK' | dd of=plain.img bs=1 seek=512 conv=notrunc status=none
      dd if=plain.img of=plain-sector1 bs=512 skip=1 count=1 status=none
      janus-gpt-fix prepare plain.img \
        --hint-lba $((boot_lba - 1)) \
        --first-usable "$boot_lba" \
        --boot-lba "$boot_lba" \
        --boot-sectors "$boot_sectors" \
        --logical "$root_lba:$root_sectors" \
        --logical "$nix_lba:$nix_sectors" \
        --logical "$state_lba:$state_sectors"
      extra=4096
      truncate -s "$(((image_sectors + extra) * 512))" plain.img
      janus-gpt-fix relocate plain.img $((boot_lba - 1))
      info=$(janus-gpt-fix show plain.img $((boot_lba - 1)) "$state_guid")
      usable=''${info#*last=}
      usable=''${usable%%$'\n'*}
      test "$usable" -gt "$state_last"
      janus-gpt-fix set-end plain.img $((boot_lba - 1)) "$state_guid" "$usable"
      new_last=$((image_sectors + extra - 1))
      printf 'XXXXXXXX' | dd of=plain.img bs=1 seek=$((new_last * 512)) conv=notrunc status=none
      janus-gpt-fix relocate plain.img $((boot_lba - 1))
      info=$(janus-gpt-fix show plain.img $((boot_lba - 1)) "$state_guid")
      printf '%s\n' "$info" | grep -qx "start=$state_lba"
      printf '%s\n' "$info" | grep -qx "end=$usable"
      dd if=plain.img of=plain-sector1b bs=512 skip=1 count=1 status=none
      cmp plain-sector1 plain-sector1b

      # The image builder and this check run the same layout script.
      image_script=${../pkgs/amlogic-disk.sh}
      run_image_layout() {
        dir=$1
        use_slots=$2
        mkdir -p "$dir"
        (
          cd "$dir"
          export boot_start=1 bootMiB=1 root_mib=1 nix_mib=1 stateMiB=1
          export slots="$use_slots"
          export bootLabel=JANUS_BOOT rootLabel=JANUS_ROOT nixLabel=JANUS_NIX stateLabel=JANUS_STATE
          export JANUS_GPT_FIX=janus-gpt-fix
          truncate -s 1M boot.img root.img nix.img state.img
          printf 'BOOTFS' | dd of=boot.img conv=notrunc status=none
          printf 'ROOTFS' | dd of=root.img conv=notrunc status=none
          printf 'NIXFS!' | dd of=nix.img conv=notrunc status=none
          printf 'STATE!' | dd of=state.img conv=notrunc status=none
          if [ "$slots" = 1 ]; then
            truncate -s 1M root-b.img nix-b.img
            printf 'ROOTB!' | dd of=root-b.img conv=notrunc status=none
            printf 'NIXB!!' | dd of=nix-b.img conv=notrunc status=none
          fi
          bash "$image_script" layout
          printf 'BOOTCODE' | dd of=disk.img bs=1 seek=0 conv=notrunc status=none
          printf 'ZZ' | dd of=disk.img bs=1 seek=444 conv=notrunc status=none
          printf 'FIPMARK' | dd of=disk.img bs=1 seek=512 conv=notrunc status=none
          printf '@AML' | dd of=disk.img bs=1 seek=528 conv=notrunc status=none
          dd if=disk.img of=sector1 bs=512 skip=1 count=1 status=none
          bash "$image_script" prepare
          dd if=disk.img of=sector1b bs=512 skip=1 count=1 status=none
          cmp sector1 sector1b
          # shellcheck disable=SC1091
          . ./amlogic-layout.env
          test "$boot_lba" = $((boot_start * 2048))
          test "$root_lba" = $((boot_lba + boot_sectors + 1))
          test "$nix_lba" = $((root_lba + root_sectors + 1))
          if [ "$slots" = 1 ]; then
            test "$state_lba" = $((nix_b_lba + nix_sectors + 1))
          else
            test "$state_lba" = $((nix_lba + nix_sectors + 1))
          fi
          test $((state_lba % 2048)) -ne 0
          dd if=disk.img bs=1 skip=$((boot_lba * 512)) count=6 status=none | cmp - <(printf 'BOOTFS')
          dd if=disk.img bs=1 skip=$((root_lba * 512)) count=6 status=none | cmp - <(printf 'ROOTFS')
          dd if=disk.img bs=1 skip=$((state_lba * 512)) count=6 status=none | cmp - <(printf 'STATE!')
          test "$(od -An -t x1 -j 528 -N 4 disk.img | tr -d '[:space:]')" = 40414d4c
          test "$(od -An -t u1 -j 450 -N 1 disk.img | tr -d '[:space:]')" = 12
          test "$(od -An -t u1 -j 466 -N 1 disk.img | tr -d '[:space:]')" = 15
          sfdisk -d disk.img > dos.dump
          grep -Eq "start=[[:space:]]*$boot_lba," dos.dump
          grep -Eq "start=[[:space:]]*$state_lba," dos.dump
          if grep -q '^state_start_mib=' amlogic-layout.env; then
            echo "amlogic layout recorded a MiB state start" >&2
            exit 1
          fi
        )
      }
      run_image_layout from-image-slots 1
      run_image_layout from-image-plain 0

      echo ok > "$out"
    '';
  eval-tier3-boot = let
    board = name:
      mk [
        {
          janus.hardware.board = name;
          janus.access.ssh.authorizedKeys = [key];
        }
      ];
    rpi2 = board "rpi2";
    rpi4 = board "rpi4";
    vf2 = board "visionfive2";
    r4s = board "nanopi-r4s";
    rock = board "rockpi-4c";
    vf2Rxc = lib.findFirst (p: p.name == "janus-vf2-yt8531-rxc") null vf2.config.boot.kernelPatches;
    r4sUhs = lib.findFirst (p: p.name == "janus-r4s-sd-uhs") null r4s.config.boot.kernelPatches;
    r4sSys = lib.findFirst (p: p.name == "janus-r4s-sys-led") null r4s.config.boot.kernelPatches;
  in
    pkgs.runCommand "eval-tier3-boot" {
      nativeBuildInputs = [pkgs.gnutar pkgs.xz pkgs.bzip2 pkgs.patch pkgs.dtc pkgs.gcc];
      passAsFile = ["bootExtra"];
      bootExtra = builtins.unsafeDiscardStringContext vf2.config.system.build.janusBoardImage.bootExtra;
    } ''
      set -eu
      grep -A 12 -F ubootVisionFive2 ${self.inputs.nixpkgs}/pkgs/misc/uboot/default.nix > uboot.slice
      grep -q u-boot-spl.bin.normal.out uboot.slice
      grep -q u-boot.itb uboot.slice
      grep -q u-boot-spl.bin.normal.out "$bootExtraPath"
      grep -q u-boot.itb "$bootExtraPath"
      grep -q 0xf0000 "$bootExtraPath"
      grep -q 0xf00000 "$bootExtraPath"
      list_dts() {
        src=$1
        shift
        if [ -d "$src" ]; then
          for rel in "$@"; do
            test -f "$src/$rel"
          done
        else
          tar -tf "$src" > listing
          for rel in "$@"; do
            grep -q "$rel" listing
          done
        fi
      }
      list_dts ${rpi2.config.boot.kernelPackages.kernel.src} \
        arch/arm/boot/dts/broadcom/bcm2836-rpi-2-b.dts
      list_dts ${rpi4.config.boot.kernelPackages.kernel.src} \
        arch/arm64/boot/dts/broadcom/bcm2711-rpi-4-b.dts \
        arch/arm64/boot/dts/broadcom/bcm2711-rpi-cm4-io.dts
      list_dts ${vf2.config.boot.kernelPackages.kernel.src} \
        arch/riscv/boot/dts/starfive/jh7110-starfive-visionfive-2-v1.2a.dts \
        arch/riscv/boot/dts/starfive/jh7110-starfive-visionfive-2-v1.3b.dts
      list_dts ${r4s.config.boot.kernelPackages.kernel.src} \
        arch/arm64/boot/dts/rockchip/rk3399-nanopi-r4s.dts \
        arch/arm64/boot/dts/rockchip/rk3399-nanopi-r4s.dtsi
      list_dts ${rock.config.boot.kernelPackages.kernel.src} \
        arch/arm64/boot/dts/rockchip/rk3399-rock-pi-4c.dts \
        arch/arm64/boot/dts/rockchip/rk3399-rock-pi-4.dtsi
      awk '/^  ubootRockPi4 = buildUBoot \{/,/^  \};/' ${self.inputs.nixpkgs}/pkgs/misc/uboot/default.nix > rock4.slice
      grep -q rock-pi-4-rk3399_defconfig rock4.slice
      if grep -q u-boot-rockchip.bin rock4.slice; then
        echo "ubootRockPi4 installs u-boot-rockchip.bin; the 4C override needs another look" >&2
        exit 1
      fi
      if [ -d ${pkgs.ubootRockPi4.src} ]; then
        test -f ${pkgs.ubootRockPi4.src}/configs/rock-pi-4c-rk3399_defconfig
      else
        tar -tf ${pkgs.ubootRockPi4.src} > uboot.listing
        grep -q 'configs/rock-pi-4c-rk3399_defconfig$' uboot.listing
      fi
      src=${vf2.config.boot.kernelPackages.kernel.src}
      phy=drivers/net/phy/motorcomm.c
      dts=arch/riscv/boot/dts/starfive/jh7110-starfive-visionfive-2-v1.3b.dts
      rm -rf apply
      mkdir -p "apply/$(dirname "$phy")" "apply/$(dirname "$dts")"
      if [ -d "$src" ]; then
        cp "$src/$phy" "apply/$phy"
        cp "$src/$dts" "apply/$dts"
      else
        tar -tf "$src" > vf2-files
        phy_in=$(grep -m1 "$phy\$" vf2-files)
        dts_in=$(grep -m1 "$dts\$" vf2-files)
        test -n "$phy_in"
        test -n "$dts_in"
        tar -xJf "$src" -O "$phy_in" > "apply/$phy"
        tar -xJf "$src" -O "$dts_in" > "apply/$dts"
      fi
      patch -p1 -d apply < ${vf2Rxc.patch}
      grep -A1 'phydev->dev_flags & PHY_F_RXC_ALWAYS_ON ||' "apply/$phy" > flag-ifs
      flag_n=$(grep -c 'phydev->dev_flags & PHY_F_RXC_ALWAYS_ON ||' flag-ifs || true)
      sleep_n=$(grep -c 'motorcomm,auto-sleep-disabled' flag-ifs || true)
      pll_n=$(grep -c 'motorcomm,keep-pll-enabled' flag-ifs || true)
      test "$flag_n" = 4
      test "$sleep_n" = 2
      test "$pll_n" = 2
      grep -q motorcomm,keep-pll-enabled "apply/$dts"
      grep -q motorcomm,auto-sleep-disabled "apply/$dts"
      r4s_src=${r4s.config.boot.kernelPackages.kernel.src}
      rm -rf r4s-tree
      mkdir -p r4s-tree
      if [ -d "$r4s_src" ]; then
        mkdir -p r4s-tree/arch/arm64/boot r4s-tree/include r4s-tree/scripts/dtc
        cp -a "$r4s_src/arch/arm64/boot/dts" r4s-tree/arch/arm64/boot/dts
        cp -a "$r4s_src/include/dt-bindings" r4s-tree/include/dt-bindings
        cp -a "$r4s_src/include/uapi" r4s-tree/include/uapi
        cp -a "$r4s_src/scripts/dtc/include-prefixes" r4s-tree/scripts/dtc/include-prefixes
      else
        tar -xJf "$r4s_src" -C r4s-tree --strip-components=1 --wildcards \
          '*/arch/arm64/boot/dts/*' \
          '*/include/dt-bindings/*' \
          '*/include/uapi/*' \
          '*/scripts/dtc/include-prefixes/*'
      fi
      patch -p1 --fuzz=0 -d r4s-tree < ${r4sUhs.patch}
      patch -p1 --fuzz=0 -d r4s-tree < ${r4sSys.patch}
      cpp -nostdinc -undef -D__DTS__ -x assembler-with-cpp \
        -I r4s-tree/scripts/dtc/include-prefixes \
        -I r4s-tree/include \
        -o r4s.pp r4s-tree/arch/arm64/boot/dts/rockchip/rk3399-nanopi-r4s.dts
      dtc -q -I dts -O dts -o r4s.dts r4s.pp
      awk '/mmc@fe320000 \{/,/^[[:space:]]*\};/' r4s.dts > sdmmc.node
      test -s sdmmc.node
      grep -q 'cap-sd-highspeed' sdmmc.node
      grep -q 'no-1-8-v' sdmmc.node
      if grep -q 'sd-uhs-' sdmmc.node; then
        echo "sdmmc still advertises a UHS mode" >&2
        exit 1
      fi
      awk '/led-sys \{/,/^[[:space:]]*\};/' r4s.dts > sysled.node
      test -s sysled.node
      grep -q 'linux,default-trigger = "heartbeat"' sysled.node
      if grep -q 'default-state' sysled.node; then
        echo "SYS LED still has a default state" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-pppoe-secret = fail "eval-pppoe-secret" [
    base
    {
      janus.network.wans.main = {
        uplink = "wan";
        mode = "pppoe";
        pppoe.passwordSecret = "missing";
      };
    }
  ];
  eval-pppoe-file = let
    os = mk [
      base
      {
        janus.network.wans.main = {
          uplink = "wan";
          mode = "pppoe";
          pppoe = {
            username = "alice";
            passwordFile = "/var/lib/janus/secrets/pppoe";
          };
        };
      }
    ];
    pre = os.config.systemd.services.janus-pppoe-main.serviceConfig.ExecStartPre;
    script =
      if builtins.isList pre
      then builtins.head pre
      else pre;
  in
    pkgs.runCommand "eval-pppoe-file" {} ''
      grep -q '/var/lib/janus/secrets/pppoe' ${script}
      grep -q 'rp-pppoe.so' ${script}
      grep -q 'ifname ppp-main' ${script}
      test ${toString os.config.systemd.services.janus-pppoe-main.unitConfig.StartLimitBurst} = 3
      echo ok > "$out"
    '';
  eval-seed = let
    os = mk [base];
    seed = os.config.system.build.janusSeed;
  in
    pkgs.runCommand "eval-seed" {} ''
      hash=$(cat ${seed}/seed.hash)
      echo "$hash" | grep -Eq '^[0-9a-f]{64}$'
      test "$(cat ${seed}/seed.generation)" = 1
      printf '%s\n' ${lib.escapeShellArg os.config.systemd.services.janus-seed.script} > seed.sh
      grep -q 'mkdir -p' seed.sh
      grep -q 'for name in subscriptions geodata engine' seed.sh
      if grep -q 'install -d' seed.sh; then
        echo "janus-seed chmods state directories" >&2
        exit 1
      fi
      if grep -q 'engine/.' seed.sh; then
        echo "janus-seed copies the engine directory onto itself" >&2
        exit 1
      fi
      test ${lib.escapeShellArg os.config.systemd.services.janus-seed.serviceConfig.ProtectSystem} = strict
      echo ok > "$out"
    '';
  eval-proxy = let
    os = mk [
      base
      {
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.dns.blockDoT = true;
        janus.dns.blockKnownDoH = true;
        janus.dns.encryption = "require";
        janus.proxy = {
          enable = true;
          blockQuic = true;
          nodes.demo = {
            protocol = "vless";
            server = "203.0.113.10";
            port = 443;
            vless.uuid = "b831381d-6324-4d53-ad4f-8cda48b30811";
            tls.enable = true;
            tls.serverName = "www.example.com";
            tls.insecure = true;
          };
          nodes.plain = {
            protocol = "trojan";
            server = "203.0.113.20";
            port = 443;
            trojan.passwordFile = "/var/lib/janus/secrets/trojan";
          };
        };
      }
    ];
    engine = os.config.system.build.janusEngineConfig;
    mark = os.config.networking.nftables.tables.janus_intercept.content;
    dnsUdp = os.config.networking.nftables.tables.janus_dns.content;
    nat = os.config.networking.nftables.tables.janus.content;
    geo = os.config.environment.etc."janus/geodata".source;
    proxyBin = os.config.environment.etc."janus/bin/janus-proxy".source;
    pre = os.config.systemd.services.janus-engine-prepare.serviceConfig.ExecStart;
    preAfter = pkgs.writeText "prepare-after" (
      lib.concatStringsSep "\n" (os.config.systemd.services.janus-engine-prepare.after or [])
    );
    preText = pkgs.writeText "exec-start-pre" (
      if builtins.isList pre
      then lib.concatStringsSep "\n" pre
      else pre
    );
    markFile = pkgs.writeText "mark.nft" mark;
    dnsFile = pkgs.writeText "dns.nft" dnsUdp;
    natFile = pkgs.writeText "nat.nft" nat;
  in
    pkgs.runCommand "eval-proxy" {
      nativeBuildInputs = [pkgs.sing-box pkgs.jq];
    } ''
      sing-box check -c ${engine}
      jq -e 'any(.dns.servers[]; .type == "fakeip")' ${engine} >/dev/null
      jq -e '.experimental.cache_file.enabled == true and .experimental.cache_file.store_fakeip == true and .experimental.cache_file.path == "/var/lib/janus/engine/cache.db"' ${engine} >/dev/null
      jq -e 'any(.outbounds[]; .type == "vless" and .server == "203.0.113.10" and .tls.enabled == true)' ${engine} >/dev/null
      jq -e 'any(.outbounds[]; .type == "trojan" and .server == "203.0.113.20" and .tls.enabled == true and .tls.server_name == "203.0.113.20")' ${engine} >/dev/null
      jq -e 'any(.route.rule_set[]; .type == "remote" and .format == "binary")' ${engine} >/dev/null
      jq -e '.inbounds[] | select(.type == "tun" and .auto_route == false and .stack == "gvisor")' ${engine} >/dev/null
      jq -e '.outbounds[] | select(.tag == "direct" and .routing_mark == 74)' ${engine} >/dev/null
      jq -e 'any(.outbounds[]; .type == "urltest" and (.tag | startswith("sel-")))' ${engine} >/dev/null
      jq -e 'any(.inbounds[]; .tag == "refresh" and .type == "socks" and .listen == "127.0.0.1" and .listen_port == 2080)' ${engine} >/dev/null
      jq -e '
        .route.rules as $rules
        | ($rules | to_entries | map(select(.value.inbound == ["refresh"])) | .[0].key) as $r
        | ($rules | to_entries | map(select(.value.source_ip_cidr == ["192.168.10.0/24"])) | .[0].key) as $lan
        | $r != null and $lan != null and ($r < $lan)
          and $rules[$r].action == "route"
          and ($rules[$r].outbound | startswith("sel-"))
      ' ${engine} >/dev/null
      jq -e '[.inbounds[] | select(.type == "tproxy" and .network == "udp" and .listen == "0.0.0.0" and .listen_port == 15353)] | length == 1' ${engine} >/dev/null
      jq -e '[.inbounds[] | select(.type == "tproxy" and .network == "udp" and .listen == "::" and .listen_port == 15353)] | length == 1' ${engine} >/dev/null
      jq -e '[.inbounds[] | select(.listen_port == 5353)] | length == 0' ${engine} >/dev/null
      jq -e '[.inbounds[] | select(.type == "tproxy" and .network == "tcp")] | length == 0' ${engine} >/dev/null
      grep -q geodata-missing ${preText}
      wait=$(head -n 1 ${preText})
      grep -q 'lib/systemd/systemd-time-wait-sync' "$wait"
      grep -q 'is missing' "$wait"
      if grep -q 'bin/systemd-time-wait-sync' "$wait"; then
        echo "janus-wait-clock looks in bin/" >&2
        exit 1
      fi
      grep -q network-online ${preAfter}
      grep -q '0x00004a01' ${markFile}
      grep -q 'dport 53 return' ${markFile}
      grep -q 'fib daddr type local return' ${markFile}
      grep -q 'fib daddr type broadcast meta l4proto udp th dport 67 return' ${markFile}
      if grep 'dport 67 return' ${markFile} | grep -qv 'fib daddr type broadcast'; then
        echo "UDP/67 returns for a destination that is not broadcast" >&2
        exit 1
      fi
      if grep -q '255.255.255.255' ${markFile}; then
        echo "limited broadcast is inside the private set" >&2
        exit 1
      fi
      awk '
        /fib daddr type local return/ { local = 1 }
        /fib daddr type broadcast meta l4proto udp th dport 67 return/ { dhcp = 1 }
        /meta mark set 0x00004a01/ { if (!local || !dhcp) bad = 1 }
        END { exit bad }
      ' ${markFile}
      grep -q 'ip6 daddr != fc00::/18' ${markFile}
      grep -q 'priority -200' ${markFile}
      grep -q 'dport 853 reject' ${markFile}
      grep -q '1.1.1.1' ${markFile}
      if grep -q 'udp dport 443 reject' ${markFile}; then
        echo "QUIC is dropped for every LAN destination" >&2
        exit 1
      fi
      jq -e 'any(.route.rules[]; .network == "udp" and .port == [443] and .action == "reject")' ${engine} >/dev/null
      jq -e '.dns.cache_capacity == 4096' ${engine} >/dev/null
      jq -e '[.dns.servers[] | select(.tag | startswith("domestic-lan-"))] | length == 1' ${engine} >/dev/null
      jq -e '[.dns.servers[] | select(.tag | startswith("remote-lan-"))] | length == 1' ${engine} >/dev/null
      jq -e '[.dns.servers[] | select(.tag | startswith("bootstrap-"))] | length == 1' ${engine} >/dev/null
      jq -e 'any(.dns.servers[]; .tag == "domestic-lan-0" and .server == "dns.alidns.com")' ${engine} >/dev/null
      if jq -e 'any(.dns.servers[]; .server == "dot.pub")' ${engine} >/dev/null; then
        echo "the second domestic resolver is still queried" >&2
        exit 1
      fi
      jq -e 'any(.dns.rules[]; .server == "domestic-lan-0" and .rewrite_ttl == 60 and .client_subnet == null)' ${engine} >/dev/null
      jq -e 'any(.dns.rules[]; .server == "remote-lan-0" and .rewrite_ttl == 60 and .client_subnet == null)' ${engine} >/dev/null
      if grep -q 'hook forward' ${markFile}; then
        echo "DoT and DoH rejects are still on the forward hook" >&2
        exit 1
      fi
      grep -q 'tproxy to :15353' ${dnsFile}
      grep -q 'mdig @127.0.0.1 -p 15353' ${../pkgs/janus-engine.sh}
      grep -q 'redirect to :15353' ${../pkgs/janus-engine.sh}
      grep -q 'fib daddr type local return' ${dnsFile}
      grep -q '0x00004a02' ${dnsFile}
      grep -q 'meta mark 0x00004a01 oifname "tun0" accept' ${natFile}
      grep -q 'iifname "tun0" oifname { "br-lan" } meta l4proto udp ct state new accept' ${natFile}
      if grep -q 'iifname "tun0" oifname { "br-lan" } accept' ${natFile}; then
        echo "tun0 return accepts every packet" >&2
        exit 1
      fi
      awk '
        /chain forward/ { forward = 1 }
        forward && /ct state invalid drop/ && !invalid { invalid = NR }
        forward && /iifname "tun0" oifname \{ "br-lan" \} meta l4proto udp ct state new accept/ { back = NR }
        END { exit !(invalid && back && invalid < back) }
      ' ${natFile}
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep "\n" os.config.systemd.tmpfiles.rules)} | grep -q 'd /var/lib/janus/engine 3770 root janus-engine'
      grep -q 'meta l4proto tcp th dport 53 redirect to :15353' ${natFile}
      grep -q 'iifname { "br-lan" } tcp dport 15353 accept' ${natFile}
      grep -q 'iifname { "br-lan" } udp dport 15353 accept' ${natFile}
      if grep 'dport 15353 accept' ${natFile} | grep -vq iifname; then
        echo "DNS catcher accept is not limited to a LAN bridge" >&2
        exit 1
      fi
      if grep -q 'l4proto udp th dport 53 redirect' ${natFile}; then
        echo "UDP/53 is still NAT-redirected" >&2
        exit 1
      fi
      test -s ${geo}/geosite-private.srs
      test -s ${geo}/geosite-cn.srs
      test -s ${geo}/geosite-geolocation-cn.srs
      for f in geosite-private.srs geosite-cn.srs geosite-geolocation-cn.srs; do
        src=$(readlink "${geo}/$f")
        test -f "$src"
        test "$(dirname "$src")" = /nix/store
      done
      grep -q '^export JANUS_DIG=' ${proxyBin}
      if grep -q '^JANUS_DIG=' ${proxyBin}; then
        echo "JANUS_DIG is assigned and not exported" >&2
        exit 1
      fi
      grep -q '^export JANUS_SYNC=' ${proxyBin}
      if grep -q '^JANUS_SYNC=' ${proxyBin}; then
        echo "JANUS_SYNC is assigned and not exported" >&2
        exit 1
      fi
      syncbin=$(sed -n 's/^export JANUS_SYNC=//p' ${proxyBin})
      test -x "$syncbin"
      test "$(basename "$syncbin")" = sync
      dig=$(sed -n 's/^export JANUS_DIG=//p' ${proxyBin})
      test -x "$dig"
      test "$(basename "$dig")" = dig
      if [ -e "$(dirname "$dig")/named" ]; then
        echo "JANUS_DIG points at the bind server output" >&2
        exit 1
      fi
      grep -a -F -q 'dest}.partial' ${proxyBin}
      if grep -a -F -q 'rm -f "/var/lib/janus/geodata/' ${proxyBin}; then
        echo "geo refresh deletes the live rule set" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  # A LAN client keeps a fake-IP after the rewritten TTL. The probe
  # restarts the engine when the rendered config changes (T-0232).
  eval-fakeip-persist = let
    os = mk [
      base
      {
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.security.allowInlineSecrets = true;
        janus.proxy = {
          enable = true;
          nodes.demo = {
            protocol = "trojan";
            server = "203.0.113.10";
            port = 443;
            trojan.password = "janus-build-check";
          };
        };
      }
    ];
    engine = os.config.system.build.janusEngineConfig;
  in
    pkgs.runCommand "eval-fakeip-persist" {
      nativeBuildInputs = [pkgs.sing-box pkgs.jq pkgs.curl pkgs.python3 pkgs.gnugrep pkgs.coreutils];
    } ''
      set -eu
      jq -e '.experimental.cache_file.enabled == true and .experimental.cache_file.store_fakeip == true' ${engine} >/dev/null
      jq --arg db "$PWD/cache.db" '
        .log.level = "info"
        | .experimental.cache_file.path = $db
        | .experimental.clash_api.external_controller = "127.0.0.1:19090"
        | .inbounds = [{
            type: "mixed",
            tag: "mixed-in",
            listen: "127.0.0.1",
            listen_port: 11080
          }]
        | .dns.servers = [
            {type: "hosts", tag: "hosts", predefined: {
              "held.example": "127.0.0.1",
              "other.example": "127.0.0.1",
              "fresh.example": "127.0.0.1"
            }},
            {type: "fakeip", tag: "fakeip", inet4_range: "198.18.0.0/15", inet6_range: "fc00::/18"}
          ]
        | .dns.rules = [{
            domain: ["held.example", "other.example", "fresh.example"],
            action: "route",
            server: "fakeip"
          }]
        | .dns.final = "hosts"
        | .dns.strategy = "prefer_ipv4"
        | .outbounds = [{type: "direct", tag: "direct"}]
        | .route = {
            rules: [{action: "sniff"}],
            default_domain_resolver: "hosts",
            final: "direct"
          }
      ' ${engine} > persist.json
      sing-box check -c persist.json
      answer() {
        curl -fsS --max-time 2 -G 'http://127.0.0.1:19090/dns/query' \
          --data-urlencode "name=$1" --data-urlencode "type=$2" \
          | jq -r '.Answer[0].data // empty'
      }
      # /version does not allocate a fake-IP. Querying a name here would
      # hide a restart that starts the allocator again at the first address.
      wait_api() {
        log=$1
        i=0
        while [ "$i" -lt 40 ]; do
          i=$((i + 1))
          if curl -fsS --max-time 1 'http://127.0.0.1:19090/version' >/dev/null 2>&1; then
            return 0
          fi
          sleep 0.2
        done
        echo "clash API did not start" >&2
        cat "$log" >&2 || true
        return 1
      }
      web=$(mktemp -d)
      printf '%s\n' held-ok > "$web/index.html"
      python3 -m http.server 18080 --bind 127.0.0.1 --directory "$web" > http.log 2>&1 &
      http=$!
      sing-box run -c persist.json > run.log 2>&1 &
      pid=$!
      trap 'kill "$pid" "$http" 2>/dev/null || true' EXIT
      wait_api run.log
      held=$(answer held.example A)
      other=$(answer other.example A)
      held6=$(answer held.example AAAA)
      other6=$(answer other.example AAAA)
      case "$held" in
        198.18.*) ;;
        *) echo "held.example was not a fake-IP: $held" >&2; exit 1 ;;
      esac
      case "$other" in
        198.18.*) ;;
        *) echo "other.example was not a fake-IP: $other" >&2; exit 1 ;;
      esac
      if [ "$held" = "$other" ]; then
        echo "two names received the same fake-IP" >&2
        exit 1
      fi
      case "$held6" in
        fc00:*) ;;
        *) echo "held.example was not an IPv6 fake-IP: $held6" >&2; exit 1 ;;
      esac
      case "$other6" in
        fc00:*) ;;
        *) echo "other.example was not an IPv6 fake-IP: $other6" >&2; exit 1 ;;
      esac
      if [ "$held6" = "$other6" ]; then
        echo "two names received the same IPv6 fake-IP" >&2
        exit 1
      fi
      if curl -fsS --max-time 3 --socks5 127.0.0.1:11080 "http://198.18.9.9:18080/" >/dev/null 2>unmap.err; then
        echo "an unmapped fake-IP completed a connection" >&2
        exit 1
      fi
      if ! grep -q "missing fakeip record" run.log; then
        echo "an unmapped fake-IP did not fail as a missing mapping" >&2
        cat run.log >&2 || true
        cat unmap.err >&2 || true
        exit 1
      fi
      kill "$pid"
      wait "$pid" 2>/dev/null || true
      trap 'kill "$http" 2>/dev/null || true' EXIT
      sleep 0.3
      sing-box run -c persist.json > run2.log 2>&1 &
      pid=$!
      trap 'kill "$pid" "$http" 2>/dev/null || true' EXIT
      wait_api run2.log
      # A new name is the first allocation after the restart. It must not
      # receive an address a client may still hold.
      fresh=$(answer fresh.example A)
      held2=$(answer held.example A)
      fresh6=$(answer fresh.example AAAA)
      held6b=$(answer held.example AAAA)
      if [ "$fresh" = "$held" ] || [ "$fresh" = "$other" ]; then
        echo "fresh.example received a fake-IP that a client may still hold: $fresh" >&2
        exit 1
      fi
      if [ "$held2" != "$held" ]; then
        echo "held.example moved from $held to $held2 across the restart" >&2
        exit 1
      fi
      if [ "$fresh6" = "$held6" ] || [ "$fresh6" = "$other6" ]; then
        echo "fresh.example received an IPv6 fake-IP that a client may still hold: $fresh6" >&2
        exit 1
      fi
      if [ "$held6b" != "$held6" ]; then
        echo "held.example moved from $held6 to $held6b across the restart" >&2
        exit 1
      fi
      if ! curl -fsS --max-time 5 --socks5 127.0.0.1:11080 "http://$held:18080/" | grep -q held-ok; then
        echo "a connection to the fake-IP from before the restart did not reach held.example" >&2
        cat run2.log >&2 || true
        cat http.log >&2 || true
        exit 1
      fi
      sleep 0.3
      if ! grep -q "outbound connection to held.example:18080" run2.log; then
        echo "the engine did not map the held fake-IP back to held.example" >&2
        cat run2.log >&2 || true
        exit 1
      fi
      if grep -q "outbound connection to fresh.example:18080" run2.log; then
        echo "the held fake-IP was given to fresh.example" >&2
        cat run2.log >&2 || true
        exit 1
      fi
      kill "$pid"
      wait "$pid" 2>/dev/null || true
      trap 'kill "$http" 2>/dev/null || true' EXIT
      sleep 0.3
      # A range change clears the stored table, even when the new range
      # still contains the old address (T-0232). Query a new name first
      # so a reused first address cannot hide that clear.
      jq '.dns.servers |= map(if .type == "fakeip" then .inet4_range = "198.18.0.0/16" else . end)' \
        persist.json > range.json
      sing-box check -c range.json
      sing-box run -c range.json > run3.log 2>&1 &
      pid=$!
      trap 'kill "$pid" "$http" 2>/dev/null || true' EXIT
      wait_api run3.log
      fresh3=$(answer fresh.example A)
      held3=$(answer held.example A)
      if [ "$fresh3" != "$held" ]; then
        echo "after a range change the first address was $fresh3, not the old $held" >&2
        cat run3.log >&2 || true
        exit 1
      fi
      if [ "$held3" = "$held" ]; then
        echo "held.example kept $held after a range change" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-preserve-state = let
    system = pkgs.stdenv.hostPlatform.system;
  in
    pkgs.runCommand "eval-preserve-state" {
      nativeBuildInputs = [pkgs.gnugrep pkgs.gnutar pkgs.coreutils pkgs.gawk];
    } ''
      set -eu
      build=${self.packages.${system}.janus-build}
      januspkg=${self.packages.${system}.janus-cli}
      grep -R -F -q 'var/lib/janus/engine/cache.db' "$build"
      grep -R -F -q 'var/lib/janus/engine/selection.json' "$build"
      grep -R -F -q 'var/lib/janus/engine/cache.db' "$januspkg"
      grep -R -F -q 'var/lib/janus/etc/*' "$januspkg"
      grep -R -F -q 'var/lib/janus/secrets/*' "$januspkg"
      grep -R -F -q 'var/lib/janus/subscriptions/*' "$januspkg"
      grep -R -F -q 'var/lib/janus/geodata/*' "$januspkg"
      grep -R -F -q 'systemctl restart janus-engine-prepare.service' "$januspkg"
      grep -R -F -q 'systemctl restart janus-engine.service' "$januspkg"
      grep -R -F -q 'systemctl start janus-engine.service' "$januspkg"
      grep -R -F -q 'systemctl restart sops-install-secrets.service' "$januspkg"
      grep -R -F -q 'systemctl restart sshd.service' "$januspkg"
      grep -R -F -q 'mount --bind /var/lib/janus/etc/machine-id /etc/machine-id' "$januspkg"
      grep -R -F -q 'systemctl reload dnsmasq' "$januspkg"
      grep -R -F -q 'janus-hostapd-''${ap}.service' "$januspkg"
      grep -R -F -q 'janus restore: DHCP hosts were not reloaded.' "$januspkg"
      janus=${self.packages.${system}.janus-cli}/bin/janus
      # A member outside the allowlist is rejected before extract.
      mkdir -p "$TMPDIR/bad/etc"
      printf '%s\n' no > "$TMPDIR/bad/etc/passwd"
      tar -C "$TMPDIR/bad" -cf "$TMPDIR/bad.tar" etc/passwd
      set +e
      "$janus" restore --yes < "$TMPDIR/bad.tar" > "$TMPDIR/restore.out" 2> "$TMPDIR/restore.err"
      status=$?
      set -e
      test "$status" = 2
      grep -q 'rejected etc/passwd' "$TMPDIR/restore.err"
      # Feed a preserve-state archive through restore. The sandbox cannot
      # write /, so extract lands under JANUS_RESTORE_ROOT.
      src=$TMPDIR/preserve
      mkdir -p "$src/var/lib/janus/etc/ssh" "$src/var/lib/janus/secrets" \
        "$src/var/lib/janus/subscriptions" "$src/var/lib/janus/geodata" \
        "$src/var/lib/janus/engine"
      printf '%s\n' restored-id > "$src/var/lib/janus/etc/machine-id"
      printf '%s\n' host-key > "$src/var/lib/janus/etc/ssh/ssh_host_ed25519_key"
      printf '%s\n' AGE-SECRET-KEY-1restore > "$src/var/lib/janus/secrets/age.key"
      printf '%s\n' restored-pass > "$src/var/lib/janus/secrets/wifi-home"
      printf '%s\n' '{}' > "$src/var/lib/janus/subscriptions/home.json"
      printf '%s\n' geo > "$src/var/lib/janus/geodata/geoip.dat"
      printf '%s\n' '{}' > "$src/var/lib/janus/overrides.json"
      printf '%s\n' sel > "$src/var/lib/janus/engine/selection.json"
      printf '%s\n' cache > "$src/var/lib/janus/engine/cache.db"
      tar -C "$src" -cf "$TMPDIR/preserve.tar" \
        var/lib/janus/etc var/lib/janus/secrets var/lib/janus/subscriptions \
        var/lib/janus/geodata var/lib/janus/overrides.json \
        var/lib/janus/engine/selection.json var/lib/janus/engine/cache.db
      JANUS_RESTORE_ROOT=$TMPDIR/root "$janus" restore --yes < "$TMPDIR/preserve.tar"
      test "$(cat "$TMPDIR/root/var/lib/janus/engine/cache.db")" = cache
      test "$(cat "$TMPDIR/root/var/lib/janus/secrets/age.key")" = AGE-SECRET-KEY-1restore
      test "$(cat "$TMPDIR/root/var/lib/janus/etc/ssh/ssh_host_ed25519_key")" = host-key
      test "$(cat "$TMPDIR/root/var/lib/janus/etc/machine-id")" = restored-id
      test -f "$TMPDIR/root/var/lib/janus/subscriptions/home.json"
      test -f "$TMPDIR/root/var/lib/janus/geodata/geoip.dat"
      test -f "$TMPDIR/root/var/lib/janus/overrides.json"
      test -f "$TMPDIR/root/var/lib/janus/secrets/wifi-home"
      # After extract, restore activates secrets, DHCP, hostapd, prepare,
      # the engine, and sshd. The installed CLI runs with errexit.
      mkdir -p "$TMPDIR/act/bin"
      {
        printf '%s\n' 'set -o errexit' 'set -o nounset' 'set -o pipefail'
        cat ${../pkgs/janus.sh}
      } > "$TMPDIR/act/janus"
      chmod +x "$TMPDIR/act/janus"
      cat > "$TMPDIR/act/bin/systemctl" << 'EOF'
      #!/bin/sh
      printf '%s\n' "$*" >> "$JANUS_LOG"
      if [ "$1" = list-units ]; then
        printf '%s\n' 'janus-engine-prepare.service loaded failed'
        exit 0
      fi
      if [ "$1" = cat ]; then
        exit 0
      fi
      if [ "$1" = is-active ]; then
        case "$*" in
          *sshd.service*) exit 0 ;;
          *dnsmasq*) exit 0 ;;
          *janus-engine.service*)
            if [ "$JANUS_ENGINE_ACTIVE" = 1 ]; then
              exit 0
            fi
            exit 1
            ;;
        esac
        exit 1
      fi
      exit 0
      EOF
      cat > "$TMPDIR/act/bin/mountpoint" << 'EOF'
      #!/bin/sh
      printf 'mountpoint %s\n' "$*" >> "$JANUS_LOG"
      if [ "$1" = -q ] && [ "$2" = /etc/machine-id ]; then
        exit 0
      fi
      exit 1
      EOF
      cat > "$TMPDIR/act/bin/umount" << 'EOF'
      #!/bin/sh
      printf 'umount %s\n' "$*" >> "$JANUS_LOG"
      exit 0
      EOF
      cat > "$TMPDIR/act/bin/mount" << 'EOF'
      #!/bin/sh
      printf 'mount %s\n' "$*" >> "$JANUS_LOG"
      exit 0
      EOF
      cat > "$TMPDIR/act/dhcp-hosts" << 'EOF'
      #!/bin/sh
      printf '%s\n' dhcp-hosts >> "$JANUS_LOG"
      exit 0
      EOF
      chmod +x "$TMPDIR/act/bin/systemctl" "$TMPDIR/act/bin/mountpoint" \
        "$TMPDIR/act/bin/umount" "$TMPDIR/act/bin/mount" "$TMPDIR/act/dhcp-hosts"
      JANUS_RESTORE_ROOT=$TMPDIR/act-root JANUS_RESTORE_ACTIVATE=1 \
        JANUS_SECRETS_DIR=$TMPDIR/act-root/var/lib/janus/secrets \
        JANUS_DHCP_HOSTS=$TMPDIR/act/dhcp-hosts \
        JANUS_LOG=$TMPDIR/act/log PATH="$TMPDIR/act/bin:$PATH" \
        bash "$TMPDIR/act/janus" restore --yes < "$TMPDIR/preserve.tar"
      awk '
        $1 == "umount" && $2 == "/etc/machine-id" { umount = NR }
        $1 == "mount" && $2 == "--bind" { bind = NR }
        $1 == "restart" && $2 == "sops-install-secrets.service" { sops = NR }
        $1 == "dhcp-hosts" { dhcp = NR }
        $1 == "reload" && $2 == "dnsmasq" { reload = NR }
        $1 == "restart" && $2 == "janus-hostapd-home.service" { ap = NR }
        $1 == "restart" && $2 == "janus-engine-prepare.service" { prep = NR }
        $1 == "start" && $2 == "janus-engine.service" { eng = NR }
        $1 == "restart" && $2 == "sshd.service" { sshd = NR }
        END {
          if (!(umount && bind && sops && dhcp && reload && ap && prep && eng && sshd &&
                umount < bind && bind < sops && sops < dhcp && dhcp < reload &&
                reload < ap && ap < prep && prep < eng && eng < sshd)) exit 1
        }
      ' "$TMPDIR/act/log"
      # A running engine is restarted, not started again.
      JANUS_RESTORE_ROOT=$TMPDIR/act-root-restart JANUS_RESTORE_ACTIVATE=1 \
        JANUS_SECRETS_DIR=$TMPDIR/act-root-restart/var/lib/janus/secrets \
        JANUS_DHCP_HOSTS=$TMPDIR/act/dhcp-hosts JANUS_ENGINE_ACTIVE=1 \
        JANUS_LOG=$TMPDIR/act/log-restart PATH="$TMPDIR/act/bin:$PATH" \
        bash "$TMPDIR/act/janus" restore --yes < "$TMPDIR/preserve.tar"
      grep -q '^restart janus-engine.service$' "$TMPDIR/act/log-restart"
      if grep -q '^start janus-engine.service$' "$TMPDIR/act/log-restart"; then
        echo "restore started an engine that was already running" >&2
        exit 1
      fi
      # A DHCP helper failure still finishes prepare, the engine, and sshd.
      cat > "$TMPDIR/act/dhcp-hosts-fail" << 'EOF'
      #!/bin/sh
      printf '%s\n' dhcp-hosts-fail >> "$JANUS_LOG"
      exit 1
      EOF
      chmod +x "$TMPDIR/act/dhcp-hosts-fail"
      set +e
      JANUS_RESTORE_ROOT=$TMPDIR/act-root-fail JANUS_RESTORE_ACTIVATE=1 \
        JANUS_SECRETS_DIR=$TMPDIR/act-root-fail/var/lib/janus/secrets \
        JANUS_DHCP_HOSTS=$TMPDIR/act/dhcp-hosts-fail \
        JANUS_LOG=$TMPDIR/act/log-fail PATH="$TMPDIR/act/bin:$PATH" \
        bash "$TMPDIR/act/janus" restore --yes < "$TMPDIR/preserve.tar" \
        > "$TMPDIR/act/fail.out" 2> "$TMPDIR/act/fail.err"
      fail_status=$?
      set -e
      test "$fail_status" = 1
      grep -q 'DHCP hosts were not reloaded' "$TMPDIR/act/fail.err"
      awk '
        $1 == "restart" && $2 == "janus-engine-prepare.service" { prep = NR }
        $1 == "start" && $2 == "janus-engine.service" { eng = NR }
        $1 == "restart" && $2 == "sshd.service" { sshd = NR }
        END {
          if (!(prep && eng && sshd && prep < eng && eng < sshd)) exit 1
        }
      ' "$TMPDIR/act/log-fail"
      echo ok > "$out"
    '';
  eval-proxy-lans = let
    os = mk [
      base
      {
        janus.network.vlans.guest-vlan = {
          port = "lan";
          id = 20;
        };
        janus.network.vlans.iot-vlan = {
          port = "lan";
          id = 30;
        };
        janus.network.lans.home = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.network.lans.guest = {
          members = ["lan.20"];
          address = "192.168.20.1";
          prefixLength = 24;
          proxy.mode = "bypass";
        };
        janus.network.lans.iot = {
          members = ["lan.30"];
          address = "192.168.30.1";
          prefixLength = 24;
          proxy.mode = "bypass";
          dns.recursive = false;
        };
        janus.dns.listen.lans = ["home"];
        janus.proxy = {
          enable = true;
          nodes.demo = {
            protocol = "vless";
            server = "203.0.113.10";
            port = 443;
            vless.uuid = "b831381d-6324-4d53-ad4f-8cda48b30811";
            tls.enable = true;
            tls.serverName = "www.example.com";
            tls.insecure = true;
          };
          rules = [
            {
              match.domains = ["blocked.example"];
              target = "block";
            }
            {
              match.domains = ["proxy.example"];
              labels = {};
            }
          ];
        };
      }
    ];
    engine = os.config.system.build.janusEngineConfig;
    mark = os.config.networking.nftables.tables.janus_intercept.content;
    nat = os.config.networking.nftables.tables.janus.content;
    policy = os.config.environment.etc."janus/dns-policy.json".text;
    markFile = pkgs.writeText "mark.nft" mark;
    natFile = pkgs.writeText "nat.nft" nat;
    dnsOpts = lib.concatStringsSep "\n" os.config.services.dnsmasq.settings.dhcp-option;
    guestRa = os.config.systemd.network.networks."50-lan-guest".ipv6SendRAConfig.EmitDNS or false;
  in
    pkgs.runCommand "eval-proxy-lans" {
      nativeBuildInputs = [pkgs.sing-box pkgs.jq];
    } ''
      sing-box check -c ${engine}
      jq -e 'any(.dns.servers[]; .type == "udp" and .server == "223.5.5.5")' ${engine} >/dev/null
      jq -e 'any(.inbounds[]; .tag == "dns-lan-guest" and .listen == "192.168.20.1" and .listen_port == 53 and .network == "udp")' ${engine} >/dev/null
      jq -e 'any(.inbounds[]; .tag == "dns-lan-guest-tcp" and .listen == "192.168.20.1" and .network == "tcp")' ${engine} >/dev/null
      jq -e '.route.final == "direct"' ${engine} >/dev/null
      jq -e '
        .dns.rules as $r
        | ($r | to_entries | map(select(.value.domain == ["blocked.example"] and .value.action == "reject" and .value.source_ip_cidr == ["192.168.10.0/24"])) | .[0].key) as $block
        | ($r | to_entries | map(select(.value.domain == ["proxy.example"] and .value.server == "fakeip" and .value.source_ip_cidr == ["192.168.10.0/24"])) | .[0].key) as $fake
        | ($r | to_entries | map(select(.value.query_type == ["AAAA"] and .value.action == "reject" and .value.source_ip_cidr == ["192.168.10.0/24"] and .value.domain == null)) | .[0].key) as $aaaa
        | ($block != null) and ($fake != null) and ($aaaa != null) and ($block < $aaaa) and ($fake < $aaaa)
      ' ${engine} >/dev/null
      jq -e 'any(.dns.rules[]; .source_ip_cidr == ["192.168.20.0/24"] and .server == "domestic-guest-0" and .action == "route")' ${engine} >/dev/null
      if jq -e 'any(.dns.rules[]; .source_ip_cidr == ["192.168.20.0/24"] and .server == "fakeip")' ${engine} >/dev/null; then
        echo "bypass guest received a fake-IP" >&2
        exit 1
      fi
      if jq -e 'any(.route.rules[]; .source_ip_cidr == ["192.168.20.0/24"])' ${engine} >/dev/null; then
        echo "bypass guest entered the route table" >&2
        exit 1
      fi
      jq -e 'any(.dns.rules[]; .source_ip_cidr == ["192.168.30.0/24"] and .action == "reject")' ${engine} >/dev/null
      echo ${lib.escapeShellArg policy} | jq -e '.lans[] | select(.name == "home") | .mode == "rule-based" and .fakeIp == true' >/dev/null
      echo ${lib.escapeShellArg policy} | jq -e '.lans[] | select(.name == "guest") | .mode == "bypass" and .fakeIp == false' >/dev/null
      echo ${lib.escapeShellArg policy} | jq -e '.lans[] | select(.name == "iot") | .recursive == false and .address == "192.168.30.1"' >/dev/null
      grep -q '192.168.10.0/24' ${natFile}
      if grep -q '192.168.20.0/24' ${natFile}; then
        echo "bypass guest is in janus_proxied_src" >&2
        exit 1
      fi
      grep 'meta mark set 0x00004a01' ${markFile} | grep -q 'br-home'
      if grep 'meta mark set 0x00004a01' ${markFile} | grep -q 'br-guest'; then
        echo "bypass guest is marked into table 2022" >&2
        exit 1
      fi
      grep 'redirect to :15353' ${natFile} | grep -q 'br-guest'
      grep 'redirect to :15353' ${natFile} | grep -q 'br-iot'
      echo ${lib.escapeShellArg dnsOpts} | grep -q 'tag:janus-home,option:dns-server,192.168.10.1'
      if echo ${lib.escapeShellArg dnsOpts} | grep -q 192.168.20.1; then
        echo "guest is told to use the router" >&2
        exit 1
      fi
      test ${
        if guestRa
        then "yes"
        else "no"
      } = no
      echo ok > "$out"
    '';
  eval-proxy-bypass-fakeip = fail "eval-proxy-bypass-fakeip" [
    base
    {
      janus.network.lans.lan = {
        members = ["lan"];
        address = "192.168.10.1";
        prefixLength = 24;
        proxy.mode = "bypass";
        dns.fakeIp.enable = true;
      };
      janus.proxy.enable = true;
    }
  ];
  eval-proxy-bypass-remote = fail "eval-proxy-bypass-remote" [
    base
    {
      janus.network.lans.lan = {
        members = ["lan"];
        address = "192.168.10.1";
        prefixLength = 24;
        proxy.mode = "bypass";
        dns.remote.resolvers = ["https://dns.google/dns-query"];
      };
      janus.proxy.enable = true;
    }
  ];
  eval-proxy-xray-lan = fail "eval-proxy-xray-lan" [
    base
    {
      janus.network.vlans.guest-vlan = {
        port = "lan";
        id = 20;
      };
      janus.network.lans.home = {
        members = ["lan"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.lans.guest = {
        members = ["lan.20"];
        address = "192.168.20.1";
        prefixLength = 24;
        proxy.mode = "bypass";
      };
      janus.proxy = {
        enable = true;
        engine = "xray";
      };
    }
  ];
  eval-proxy-bootstrap-empty = fail "eval-proxy-bootstrap-empty" [
    base
    {
      janus.network.lans.lan = {
        members = ["lan"];
        address = "192.168.10.1";
        prefixLength = 24;
        dns.bootstrap = [];
      };
      janus.proxy.enable = true;
    }
  ];
  eval-dns-require-plain = fail "eval-dns-require-plain" [
    base
    {
      janus.network.lans.lan = {
        members = ["lan"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.dns.encryption = "require";
      janus.dns.domestic.resolvers = ["223.5.5.5"];
      janus.dns.bootstrap = ["223.5.5.5"];
      janus.proxy.enable = true;
    }
  ];
  eval-dns-listen-unknown = fail "eval-dns-listen-unknown" [
    base
    {janus.dns.listen.lans = ["nope"];}
  ];
  eval-dns-xray-cache = fail "eval-dns-xray-cache" [
    base
    {
      janus.proxy = {
        enable = true;
        engine = "xray";
      };
      janus.dns.cache.size = 1024;
    }
  ];
  eval-proxy-sourcelan = fail "eval-proxy-sourcelan" [
    base
    {
      janus.network.vlans.guest-vlan = {
        port = "lan";
        id = 20;
      };
      janus.network.lans.home = {
        members = ["lan"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.lans.guest = {
        members = ["lan.20"];
        address = "192.168.20.1";
        prefixLength = 24;
      };
      janus.proxy = {
        enable = true;
        rules = [
          {
            match.domains = ["shared.example"];
            match.sourceLan = ["guest"];
            target = "direct";
          }
        ];
      };
    }
  ];
  eval-proxy-password = let
    os = mk [
      base
      {
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.proxy = {
          enable = true;
          nodes.secret = {
            protocol = "trojan";
            server = "203.0.113.10";
            port = 443;
            trojan.passwordFile = "/var/lib/janus/secrets/trojan";
          };
        };
      }
    ];
    nodes = os.config.environment.etc."janus/nodes-built.json".source;
    passwords = os.config.environment.etc."janus/password-files.json".source;
    engine = os.config.system.build.janusEngineConfig;
  in
    pkgs.runCommand "eval-proxy-password" {
      nativeBuildInputs = [pkgs.jq pkgs.sing-box];
    } ''
      jq -e '.[] | select(.name == "secret") | .trojan.passwordFile == "/var/lib/janus/secrets/trojan" and .trojan.password == "janus-build-check" and .tls.enable == true and .tls.serverName == "203.0.113.10"' ${nodes} >/dev/null
      jq -e '.secret == "/var/lib/janus/secrets/trojan"' ${passwords} >/dev/null
      jq -e '.outbounds[] | select(.tag == "secret") | .password == "janus-build-check" and .tls.enabled == true and .tls.server_name == "203.0.113.10"' ${engine} >/dev/null
      sing-box check -c ${engine}
      echo ok > "$out"
    '';
  eval-proxy-local = let
    os = mk [
      base
      {
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.security.allowInlineSecrets = true;
        janus.proxy = {
          enable = true;
          nodes.local = {
            protocol = "shadowsocks";
            server = "127.0.0.1";
            port = 18388;
            shadowsocks.method = "aes-256-gcm";
            shadowsocks.password = "janus-local-proxy-test";
          };
        };
      }
    ];
    engine = os.config.system.build.janusEngineConfig;
  in
    pkgs.runCommand "eval-proxy-local" {
      nativeBuildInputs = [pkgs.sing-box pkgs.jq pkgs.curl pkgs.python3];
    } ''
      set -eu
      sing-box check -c ${engine}
      jq -e '
        .outbounds[]
        | select(.tag == "local")
        | .type == "shadowsocks"
          and .server == "127.0.0.1"
          and .server_port == 18388
          and .method == "aes-256-gcm"
          and .password == "janus-local-proxy-test"
          and .routing_mark == 74
      ' ${engine} >/dev/null
      jq -e '.outbounds[] | select(.tag == "local") | del(.routing_mark)' ${engine} > outbound.json
      jq -n --slurpfile ob outbound.json '{
        log: {level: "info"},
        inbounds: [{
          type: "socks",
          tag: "socks",
          listen: "127.0.0.1",
          listen_port: 11080
        }],
        outbounds: $ob,
        route: {final: "local"}
      }' > client.json
      jq -n --slurpfile ob outbound.json '{
        log: {level: "info"},
        inbounds: [{
          type: "shadowsocks",
          tag: "ss",
          listen: "127.0.0.1",
          listen_port: $ob[0].server_port,
          method: $ob[0].method,
          password: $ob[0].password
        }],
        outbounds: [{type: "direct", tag: "direct"}]
      }' > server.json
      sing-box check -c client.json
      sing-box check -c server.json
      web=$(mktemp -d)
      printf '%s\n' janus-local-ok > "$web/token"
      python3 -m http.server 18080 --bind 127.0.0.1 --directory "$web" > http.log 2>&1 &
      sing-box run -c server.json > server.log 2>&1 &
      sing-box run -c client.json > client.log 2>&1 &
      trap 'kill $(jobs -p) 2>/dev/null || true' EXIT
      if ! curl -fsS --retry 30 --retry-delay 0 --retry-all-errors --max-time 20 \
        --socks5-hostname 127.0.0.1:11080 \
        http://127.0.0.1:18080/token | grep -q janus-local-ok; then
        echo "--- server ---" >&2
        cat server.log >&2 || true
        echo "--- client ---" >&2
        cat client.log >&2 || true
        echo "--- http ---" >&2
        cat http.log >&2 || true
        exit 1
      fi
      if ! grep -q 'inbound connection' server.log; then
        echo "the page was fetched without a shadowsocks hop" >&2
        cat server.log >&2 || true
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-proxy-xray = let
    os = mk [
      base
      {
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.proxy = {
          enable = true;
          engine = "xray";
          nodes.demo = {
            protocol = "trojan";
            server = "203.0.113.10";
            port = 443;
            trojan.password = "janus-build-check";
          };
          rules = [
            {
              match.domains = ["example.com"];
              target = "direct";
            }
            {
              match.port = [123];
              match.protocol = "udp";
              target = "direct";
            }
            {
              match.port = [80 443];
              target = "direct";
            }
          ];
        };
        janus.security.allowInlineSecrets = true;
      }
    ];
    engine = os.config.system.build.janusEngineConfig;
    proxyBin = os.config.environment.etc."janus/bin/janus-proxy".source;
    mark = os.config.networking.nftables.tables.janus_intercept.content;
    rules = pkgs.writeText "xray-intercept.nft" ''
      table inet janus_intercept {
        ${mark}
      }
    '';
    start = os.config.systemd.services.janus-engine.serviceConfig.ExecStart;
  in
    pkgs.runCommand "eval-proxy-xray" {
      nativeBuildInputs = [pkgs.jq pkgs.xray pkgs.nftables pkgs.janet pkgs.util-linux pkgs.gawk];
    } ''
      xray run -test -c ${engine}
      jq -e 'any(.outbounds[]; .tag == "demo" and .protocol == "trojan" and .streamSettings.security == "tls" and .streamSettings.tlsSettings.serverName == "203.0.113.10" and (.streamSettings.tlsSettings | has("allowInsecure") | not))' ${engine} >/dev/null
      jq -e '.inbounds[] | select(.protocol == "dokodemo-door" and .port == 12345)' ${engine} >/dev/null
      jq -e '.inbounds[] | select(.tag == "dns-udp4" and .listen == "0.0.0.0" and .port == 15353 and .streamSettings.sockopt.tproxy == "tproxy")' ${engine} >/dev/null
      jq -e '.inbounds[] | select(.tag == "dns-udp6" and .listen == "::" and .port == 15353 and .streamSettings.sockopt.tproxy == "tproxy" and .streamSettings.sockopt.v6only == true)' ${engine} >/dev/null
      jq -e '.inbounds[] | select(.tag == "dns-tcp" and .listen == "::" and .port == 15353 and .settings.network == "tcp")' ${engine} >/dev/null
      jq -e '[.inbounds[] | select(.port == 5353)] | length == 0' ${engine} >/dev/null
      jq -e 'any(.routing.rules[]; (["dns-tcp","dns-udp4","dns-udp6"] - (.inboundTag // [])) == [])' ${engine} >/dev/null
      jq -e '.inbounds[] | select(.tag == "api" and .port == 8080)' ${engine} >/dev/null
      jq -e '.inbounds[] | select(.tag == "refresh" and .protocol == "socks" and .listen == "127.0.0.1" and .port == 2080 and .settings.auth == "noauth")' ${engine} >/dev/null
      jq -e '
        .routing.rules as $rules
        | ($rules | to_entries | map(select(.value.inboundTag == ["refresh"])) | .[0].key) as $r
        | ($rules | to_entries | map(select(.value.network == "tcp,udp" and .value.outboundTag == "direct" and .value.source == null)) | .[0].key) as $final
        | ($rules | to_entries | map(select(.value.source == ["192.168.10.0/24"])) | .[0].key) as $lan
        | $r != null and $final != null and $lan != null and ($r < $lan) and ($r < $final)
          and ($rules[$r].balancerTag | startswith("sel-"))
      ' ${engine} >/dev/null
      jq -e '.outbounds[] | select(.protocol == "dns" and .tag == "dns-out")' ${engine} >/dev/null
      jq -e 'any(.routing.rules[]; ((.domain // []) | index("full:example.com")) and .source == ["192.168.10.0/24"] and .outboundTag == "direct")' ${engine} >/dev/null
      jq -e 'any(.routing.rules[]; .port == 123 and .network == "udp" and .outboundTag == "direct")' ${engine} >/dev/null
      jq -e 'any(.routing.rules[]; .port == "80,443" and .outboundTag == "direct")' ${engine} >/dev/null
      jq -e '.dns.queryStrategy == "UseIP"' ${engine} >/dev/null
      jq -e 'any(.dns.servers[]; .address == "fakedns" and .queryStrategy == "UseIPv4")' ${engine} >/dev/null
      jq -e '.fakedns | length == 2 and all(.[]; has("ipPool") and has("poolSize") and (has("store") | not))' ${engine} >/dev/null
      jq -e 'any(.inbounds[]; .tag == "dns-lan-lan" and .listen == "192.168.10.1" and .port == 53)' ${engine} >/dev/null
      jq -e 'all(.dns.servers[]; .clientIp == null)' ${engine} >/dev/null
      jq -e '.dns.disableCache != true' ${engine} >/dev/null
      jq -e '.routing.balancers[] | select(.tag | startswith("sel-")) | .strategy.type == "leastPing"' ${engine} >/dev/null
      jq -e '.api.services | index("ObservatoryService")' ${engine} >/dev/null
      jq -e '[.inbounds[] | select(.protocol == "tun" or .type == "tun")] | length == 0' ${engine} >/dev/null
      echo ${lib.escapeShellArg start} | grep -q 'xray run'
      grep -q 'export XRAY_LOCATION_ASSET=' ${proxyBin}
      grep -q 'meta l4proto { tcp, udp } meta mark set 0x00004a02 tproxy to :12345' ${rules}
      grep -q 'fib daddr type local return' ${rules}
      grep -q 'fib daddr type broadcast meta l4proto udp th dport 67 return' ${rules}
      if grep 'dport 67 return' ${rules} | grep -qv 'fib daddr type broadcast'; then
        echo "UDP/67 returns for a destination that is not broadcast" >&2
        exit 1
      fi
      if grep -q '255.255.255.255' ${rules}; then
        echo "limited broadcast is inside the private set" >&2
        exit 1
      fi
      awk '
        $1 == "chain" { xray = ($2 == "xray"); seenlocal = 0; seendhcp = 0 }
        xray && /fib daddr type local return/ { seenlocal = 1 }
        xray && /fib daddr type broadcast meta l4proto udp th dport 67 return/ { seendhcp = 1 }
        xray && /tproxy to :12345/ { if (!seenlocal || !seendhcp) bad = 1 }
        END { exit bad }
      ' ${rules}
      touch hosts
      export NIX_REDIRECTS="/etc/hosts=$PWD/hosts:/etc/protocols=${pkgs.iana-etc}/etc/protocols:/etc/services=${pkgs.iana-etc}/etc/services"
      LD_PRELOAD="${pkgs.libredirect}/lib/libredirect.so ${pkgs.lklWithFirewall.lib}/lib/liblkl-hijack.so" \
        nft --check --file ${rules}
      if echo ${lib.escapeShellArg mark} | grep -q '0x00004a01'; then
        echo "xray still marks 0x4a01" >&2
        exit 1
      fi
      root=$TMPDIR/root
      mkdir -p "$root/etc/janus" "$root/var/lib/janus/subscriptions" "$root/var/lib/janus/engine"
      cp ${os.config.environment.etc."janus/proxy-model.json".source} "$root/etc/janus/proxy-model.json"
      cp ${os.config.environment.etc."janus/nodes-built.json".source} "$root/etc/janus/nodes-built.json"
      printf '%s\n' '{"cnix":{"format":"auto","via":"tunnel","minimumNodes":1,"urlSecret":"subscription-cnix"}}' > "$root/etc/janus/subscriptions.json"
      printf '%s\n' '[{"name":"cnix/a","protocol":"trojan","server":"203.0.113.20","port":443,"trojan":{"password":"secret"}}]' > "$root/var/lib/janus/subscriptions/cnix.json"
      {
        printf '%s\n' 'set -euo pipefail' 'JANUS_ENGINE=xray' 'JANUS_FAIL_MODE=closed' 'JANUS_INTERCEPT=0' 'JANUS_DNS_TPROXY=0' 'JANUS_EGRESS_TABLE=' 'JANUS_CLOSED_LOG=0'
        printf 'JANUS_SCRIPT=%s\n' "$(sed -n 's/^JANUS_SCRIPT=//p' ${proxyBin})"
        sed -e "s|/var/lib/janus|$root/var/lib/janus|g" -e "s|/etc/janus|$root/etc/janus|g" ${../pkgs/janus-engine.sh}
      } > "$root/run.sh"
      ${pkgs.bashNonInteractive}/bin/bash "$root/run.sh" render
      jq -e 'any(.inbounds[]; .tag == "refresh" and .port == 2080)' "$root/var/lib/janus/engine/config.json" >/dev/null
      jq -e 'any(.outbounds[]; .tag == "cnix/a" and .protocol == "trojan" and .streamSettings.security == "tls" and .streamSettings.tlsSettings.serverName == "203.0.113.20" and (.streamSettings.tlsSettings | has("allowInsecure") | not))' "$root/var/lib/janus/engine/config.json" >/dev/null
      jq -e '[.outbounds[] | select(.tag == "demo")] | length == 1' "$root/var/lib/janus/engine/config.json" >/dev/null
      printf '%s\n' '[]' > "$root/empty.json"
      mkdir -p "$root/janet"
      cp ${../janet}/janus.janet ${../janet}/labels.janet "$root/janet/"
      janet "$root/janet/janus.janet" render \
        --model "$root/etc/janus/proxy-model.json" \
        --nodes "$root/empty.json" \
        --engine xray \
        --rule-set remote \
        --output "$root/empty-xray.json"
      jq -e '.routing.rules[] | select(.inboundTag == ["refresh"]) | .outboundTag == "direct"' "$root/empty-xray.json" >/dev/null
      xray run -test -c "$root/empty-xray.json"
      echo ok > "$out"
    '';
  eval-proxy-refresh-lan = let
    os = mk [
      base
      {
        janus.security.allowInlineSecrets = true;
        janus.network.vlans.guest-vlan = {
          port = "lan";
          id = 20;
        };
        janus.network.lans.guest = {
          members = ["lan.20"];
          address = "192.168.20.1";
          prefixLength = 24;
          proxy.defaultTarget = "direct";
        };
        janus.network.lans.home = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.proxy = {
          enable = true;
          nodes.demo = {
            protocol = "trojan";
            server = "203.0.113.10";
            port = 443;
            trojan.password = "janus-build-check";
          };
        };
      }
    ];
    engine = os.config.system.build.janusEngineConfig;
    model = os.config.environment.etc."janus/proxy-model.json".source;
  in
    pkgs.runCommand "eval-proxy-refresh-lan" {
      nativeBuildInputs = [pkgs.jq pkgs.sing-box pkgs.janet];
    } ''
      sing-box check -c ${engine}
      jq -e '
        .route.rules as $rules
        | ($rules | to_entries | map(select(.value.inbound == ["refresh"])) | .[0].key) as $r
        | ($rules | to_entries | map(select(.value.source_ip_cidr == ["192.168.20.0/24"] and .value.outbound == "direct")) | .[0].key) as $guest
        | $r != null and $guest != null and ($r < $guest)
          and ($rules[$r].outbound | startswith("sel-"))
      ' ${engine} >/dev/null
      printf '%s\n' '[]' > empty.json
      mkdir -p janet
      cp ${../janet}/janus.janet ${../janet}/labels.janet janet/
      janet janet/janus.janet render \
        --model ${model} \
        --nodes empty.json \
        --engine sing-box \
        --rule-set remote \
        --output empty.json.out
      jq -e '.route.rules[] | select(.inbound == ["refresh"]) | .outbound == "direct"' empty.json.out >/dev/null
      sing-box check -c empty.json.out
      echo ok > "$out"
    '';
  eval-proxy-xray-insecure = fail "eval-proxy-xray-insecure" [
    base
    {
      janus.security.allowInlineSecrets = true;
      janus.proxy = {
        enable = true;
        engine = "xray";
        nodes.demo = {
          protocol = "trojan";
          server = "203.0.113.10";
          port = 443;
          trojan.password = "janus-build-check";
          tls.enable = true;
          tls.insecure = true;
        };
      };
    }
  ];
  eval-proxy-xray-fallback = fail "eval-proxy-xray-fallback" [
    base
    {
      janus.security.allowInlineSecrets = true;
      janus.proxy = {
        enable = true;
        engine = "xray";
        nodes.demo = {
          protocol = "trojan";
          server = "203.0.113.10";
          port = 443;
          trojan.password = "janus-build-check";
        };
        labels.vendor.type = "string";
      };
    }
  ];
  eval-wifi = let
    os = mk [
      base
      {
        janus.security.allowInlineSecrets = true;
        janus.hardware.peripherals.stick = {
          class = "wifi";
          match.usbVendorProduct = "0bda:818b";
        };
        janus.network.lans.lan = {
          members = ["lan" "home"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.network.wifi.home = {
          peripheral = "stick";
          ssid = "ja\$nus";
          passphrase = "secret\$1";
          lan = "lan";
        };
      }
    ];
    iso = mk [
      base
      {
        janus.security.allowInlineSecrets = true;
        janus.hardware.peripherals.stick = {
          class = "wifi";
          match.usbVendorProduct = "0bda:b711";
        };
        janus.network.lans.lan = {
          members = ["lan" "home"];
          address = "192.168.10.1";
          prefixLength = 24;
          isolation = true;
        };
        janus.network.wifi.home = {
          peripheral = "stick";
          ssid = "janus";
          passphrase = "secret-pass";
          lan = "lan";
        };
      }
    ];
    script = os.config.systemd.services.janus-hostapd-home.serviceConfig.ExecStart;
    isoScript = iso.config.systemd.services.janus-hostapd-home.serviceConfig.ExecStart;
  in
    pkgs.runCommand "eval-wifi" {} ''
        test ${lib.escapeShellArg os.config.systemd.network.networks."30-member-lan-lan".networkConfig.Bridge} = br-lan
        test ${
        if os.config.systemd.network.networks."30-member-lan-home".linkConfig.Unmanaged or false
        then "yes"
        else "no"
      } = yes
        test ${lib.escapeShellArg os.config.systemd.network.networks."30-member-lan-home".linkConfig.RequiredForOnline} = no
        test ${lib.escapeShellArg os.config.systemd.network.networks."30-member-lan-lan".linkConfig.RequiredForOnline} = no
        test ${lib.escapeShellArg os.config.systemd.network.networks."50-lan-lan".linkConfig.RequiredForOnline} = no
        test ${
        if os.config.systemd.network.networks."30-member-lan-home".networkConfig ? Bridge
        then "yes"
        else "no"
      } = no
        test ${lib.escapeShellArg os.config.systemd.network.networks."30-member-lan-home".matchConfig.Name} = wifi-home
        grep -q 'wpa_passphrase=%s' ${script}
        grep -q 'country_code=CN' ${script}
        grep -q 'ieee80211d=1' ${script}
        grep -q 'channel=6' ${script}
        grep -q 'ip link set dev wifi-home nomaster' ${script}
        grep -q 'bridge=br-lan' ${script}
        grep -q 'ap_isolate=1' ${script}
        grep -q 'bridge -d link show dev wifi-home' ${script}
        grep -q 'master br-lan ' ${script}
        grep -q 'bridge link set dev wifi-home hairpin on' ${script}
        grep -q 'has no hairpin' ${script}
        if grep -q 'link show dev wifi-home >/dev/null' ${script}; then
          echo "USB join check uses the bridge link exit status" >&2
          exit 1
        fi
        joined_of() {
          case "$1" in
            *"master br-lan "*) echo yes ;;
            *) echo no ;;
          esac
        }
        test "$(joined_of "")" = no
        test "$(joined_of "3: wifi-home: <UP> mtu 1500 state forwarding")" = no
        test "$(joined_of "3: wifi-home: <UP> mtu 1500 master br-lan state forwarding
      hairpin off isolated off")" = yes
        hairpin_of() {
          case "$1" in
            *"hairpin on"*) echo on ;;
            *) echo off ;;
          esac
        }
        test "$(hairpin_of "hairpin off isolated off")" = off
        test "$(hairpin_of "hairpin on isolated off")" = on
        grep -F -q 'ht_capab=[HT20][SHORT-GI-20]' ${script}
        if grep -q 'set type __ap' ${script}; then
          echo "USB access point forces the onboard AP type" >&2
          exit 1
        fi
        if grep -q 'isolated on' ${script}; then
          echo "isolation path is in the default USB AP" >&2
          exit 1
        fi
        test ${
        if iso.config.systemd.network.networks."30-member-lan-home".linkConfig.Unmanaged or false
        then "yes"
        else "no"
      } = yes
        test ${
        if iso.config.systemd.network.networks."30-member-lan-home".networkConfig ? Bridge
        then "yes"
        else "no"
      } = no
        grep -q 'ip link set dev wifi-home nomaster' ${isoScript}
        grep -q 'ap_isolate=1' ${isoScript}
        grep -q 'bridge -d link show dev wifi-home' ${isoScript}
        grep -q 'master br-lan ' ${isoScript}
        grep -q 'bridge link set dev wifi-home isolated on' ${isoScript}
        grep -q 'did not join br-lan' ${isoScript}
        if grep -q 'link show dev wifi-home >/dev/null' ${isoScript}; then
          echo "isolated USB join check uses the bridge link exit status" >&2
          exit 1
        fi
        if grep -q 'grep -q isolated' ${isoScript}; then
          echo "isolated USB check matches isolated off" >&2
          exit 1
        fi
        iso_of() {
          case "$1" in
            *"isolated on"*) echo on ;;
            *) echo off ;;
          esac
        }
        test "$(iso_of "isolated off")" = off
        test "$(iso_of "hairpin off isolated off")" = off
        test "$(iso_of "isolated on")" = on
        if grep -q 'hairpin on' ${isoScript}; then
          echo "isolated USB access point enables hairpin" >&2
          exit 1
        fi
        if grep -q 'set type __ap' ${isoScript}; then
          echo "isolated USB access point forces the onboard AP type" >&2
          exit 1
        fi
        grep -q ${lib.escapeShellArg "ssid='ja\$nus'"} ${script}
        if grep -q '<<' ${script}; then
          echo "hostapd config is still a shell heredoc" >&2
          exit 1
        fi
        printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " os.config.boot.blacklistedKernelModules)} > blacklist
        if grep -q rtl8xxxu blacklist || grep -q rtl8192cu blacklist; then
          echo "0bda:818b blacklists a Realtek USB driver" >&2
          exit 1
        fi
        printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " os.config.boot.kernelModules)} > modules
        grep -q rtl8xxxu modules
        if grep -q rtl8192cu modules; then
          echo "0bda:818b loads rtl8192cu" >&2
          exit 1
        fi
        printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} > rules
        grep -F -q 'KERNEL=="wlan*"' rules
        grep -q 'NAME="wifi-home"' rules
        grep -q 'ATTRS{idProduct}=="818b"' rules
        if grep -q 'janus-rtl8192cu-bind' rules; then
          echo "0bda:8176 still rebinds in udev" >&2
          exit 1
        fi
        test ${
        if os.config.systemd.services ? janus-rtl8192cu-bind
        then "yes"
        else "no"
      } = no
        echo ok > "$out"
    '';
  eval-wifi-sta = let
    os = mk [
      base
      {
        janus.security.allowInlineSecrets = true;
        janus.hardware.peripherals.cafe0 = {
          class = "wifi";
          match.usbVendorProduct = "0bda:8176";
        };
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.network.wans.cafe = {
          uplink = "cafe0";
          mode = "wifi";
          role = "backup";
          wifi.networks = [
            {
              ssid = "Cafeteria";
              passphrase = "secret12";
              priority = 10;
            }
          ];
        };
      }
    ];
    script = os.config.systemd.services.janus-wpa-cafe.serviceConfig.ExecStart;
    net = os.config.systemd.network.networks."40-wan-cafe";
    names = lib.concatMapStringsSep " " (p: p.name) (
      lib.filter (p: lib.isAttrs p && lib.isDerivation p) (
        lib.flatten os.options.hardware.firmware.definitions
      )
    );
  in
    pkgs.runCommand "eval-wifi-sta" {} ''
      test ${lib.escapeShellArg net.matchConfig.Name} = wifi-cafe0
      test ${lib.escapeShellArg net.networkConfig.DHCP} = ipv4
      test ${toString net.dhcpV4Config.RouteMetric} = 1100
      test ${
        if net.dhcpV4Config.UseRoutes
        then "yes"
        else "no"
      } = yes
      test ${
        if net.dhcpV4Config.UseDNS
        then "yes"
        else "no"
      } = no
      test ${
        if net.linkConfig ? MACAddress
        then "yes"
        else "no"
      } = no
      grep -q 'key_mgmt=WPA-PSK' ${script}
      grep -q 'priority=10' ${script}
      grep -q 'country=CN' ${script}
      grep -q ${lib.escapeShellArg "ssid=%s"} ${script}
      grep -q ${lib.escapeShellArg "'\"Cafeteria\"'"} ${script}
      if grep -q 'key_mgmt=NONE' ${script} || grep -q 'key_mgmt=WPA-EAP' ${script}; then
        echo "station config is not WPA2-PSK" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg os.config.networking.nftables.tables.janus.content} > nft
      grep -q wifi-cafe0 nft
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " os.config.boot.kernelModules)} > modules
      grep -q rtl8xxxu modules
      if grep -q rtl8192cu modules; then
        echo "station image loads rtl8192cu" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " os.config.boot.blacklistedKernelModules)} > blacklist
      grep -q rtl8192cu blacklist
      if grep -q rtl8xxxu blacklist; then
        echo "station image blacklists rtl8xxxu" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} > rules
      grep -q 'NAME="wifi-cafe0"' rules
      grep -F -q 'KERNEL=="wlan*"' rules
      printf '%s\n' ${lib.escapeShellArg names} > names
      if grep -q rtl8188eu-firmware names; then
        echo "station image still ships rtl8188eu firmware" >&2
        exit 1
      fi
      grep -q rtl8192cu-firmware names
      grep -q wireless-regdb names
      if grep -q linux-firmware names; then
        echo "station image still ships linux-firmware (T-0203)" >&2
        exit 1
      fi
      test ${yesno os.config.hardware.enableRedistributableFirmware} = no
      echo ok > "$out"
    '';
  eval-wifi-sta-ap = fail "eval-wifi-sta-ap" [
    base
    {
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.cafe0 = {
        class = "wifi";
        match.usbVendorProduct = "0bda:8179";
      };
      janus.network.lans.lan = {
        members = ["lan" "room"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.room = {
        peripheral = "cafe0";
        ssid = "janus";
        passphrase = "secret12";
        lan = "lan";
      };
    }
  ];
  eval-wifi-rtl-5g = fail "eval-wifi-rtl-5g" [
    base
    {
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.stick = {
        class = "wifi";
        match.usbVendorProduct = "0bda:818b";
      };
      janus.network.lans.lan = {
        members = ["lan" "room"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.room = {
        peripheral = "stick";
        ssid = "janus";
        passphrase = "secret12";
        lan = "lan";
        band = "5g";
      };
    }
  ];
  eval-wifi-rtl-wpa3 = fail "eval-wifi-rtl-wpa3" [
    base
    {
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.stick = {
        class = "wifi";
        match.usbVendorProduct = "0bda:818b";
      };
      janus.network.lans.lan = {
        members = ["lan" "room"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.room = {
        peripheral = "stick";
        ssid = "janus";
        passphrase = "secret12";
        lan = "lan";
        security = "wpa3";
      };
    }
  ];
  eval-wifi-rtl-channel = fail "eval-wifi-rtl-channel" [
    base
    {
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.stick = {
        class = "wifi";
        match.usbVendorProduct = "0bda:818b";
      };
      janus.network.lans.lan = {
        members = ["lan" "room"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.room = {
        peripheral = "stick";
        ssid = "janus";
        passphrase = "secret12";
        lan = "lan";
        channel = 36;
      };
    }
  ];
  eval-wifi-f179-5g = fail "eval-wifi-f179-5g" [
    base
    {
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.stick = {
        class = "wifi";
        match.usbVendorProduct = "0bda:f179";
      };
      janus.network.lans.lan = {
        members = ["lan" "room"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.room = {
        peripheral = "stick";
        ssid = "janus";
        passphrase = "secret12";
        lan = "lan";
        band = "5g";
      };
    }
  ];
  eval-wifi-f179 = let
    os = mk [
      base
      {
        janus.security.allowInlineSecrets = true;
        janus.hardware.peripherals.stick = {
          class = "wifi";
          match.usbVendorProduct = "0bda:f179";
        };
        janus.network.lans.lan = {
          members = ["lan" "room"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.network.wifi.room = {
          peripheral = "stick";
          ssid = "janus";
          passphrase = "secret12";
          lan = "lan";
        };
      }
    ];
    script = os.config.systemd.services.janus-hostapd-room.serviceConfig.ExecStart;
  in
    pkgs.runCommand "eval-wifi-f179" {} ''
      grep -q 'channel=6' ${script}
      grep -F -q 'ht_capab=[HT20][SHORT-GI-20]' ${script}
      grep -q 'wpa_key_mgmt=WPA-PSK' ${script}
      if grep -q 'wpa_key_mgmt=SAE' ${script}; then
        echo "RTL8188FU access point enables SAE" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} > rules
      grep -q 'ATTRS{idProduct}=="f179"' rules
      grep -q 'NAME="wifi-room"' rules
      if ${
        if os.config.systemd.services ? janus-wifi-switch-rtl8188gu
        then "true"
        else "false"
      }; then
        echo "RTL8188FU image ejects RTL8188GU" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-wifi-b711-5g = fail "eval-wifi-b711-5g" [
    base
    {
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.stick = {
        class = "wifi";
        match.usbVendorProduct = "0bda:b711";
      };
      janus.network.lans.lan = {
        members = ["lan" "room"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.room = {
        peripheral = "stick";
        ssid = "janus";
        passphrase = "secret12";
        lan = "lan";
        band = "5g";
      };
    }
  ];
  eval-wifi-b711 = let
    os = mk [
      base
      {
        janus.security.allowInlineSecrets = true;
        janus.hardware.peripherals.stick = {
          class = "wifi";
          match.usbVendorProduct = "0bda:b711";
        };
        janus.network.lans.lan = {
          members = ["lan" "room"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.network.wifi.room = {
          peripheral = "stick";
          ssid = "janus";
          passphrase = "secret12";
          lan = "lan";
        };
      }
    ];
    script = os.config.systemd.services.janus-hostapd-room.serviceConfig.ExecStart;
    switchSvc = os.config.systemd.services.janus-wifi-switch-rtl8188gu;
    switch = switchSvc.serviceConfig.ExecStart;
  in
    pkgs.runCommand "eval-wifi-b711" {} ''
      grep -q 'channel=6' ${script}
      grep -F -q 'ht_capab=[HT20][SHORT-GI-20]' ${script}
      grep -q 'wpa_key_mgmt=WPA-PSK' ${script}
      printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} > rules
      grep -q 'ATTRS{idProduct}=="b711"' rules
      grep -q 'NAME="wifi-room"' rules
      grep -q 'ATTR{idProduct}=="1a2b"' rules
      grep -q 'janus-wifi-switch-rtl8188gu.service' rules
      if grep -q 'ATTRS{idProduct}=="1a2b"' rules; then
        echo "RTL8188GU rename matches the CD-ROM id" >&2
        exit 1
      fi
      echo ${lib.escapeShellArg (lib.concatStringsSep " " os.config.boot.kernelModules)} | grep -q rtl8xxxu
      if echo ${lib.escapeShellArg (lib.concatStringsSep " " os.config.boot.blacklistedKernelModules)} | grep -q rtl8xxxu; then
        echo "RTL8188GU image blacklists rtl8xxxu" >&2
        exit 1
      fi
      test ${lib.escapeShellArg switchSvc.serviceConfig.Restart} = on-failure
      test ${lib.escapeShellArg switchSvc.serviceConfig.RestartSec} = 2s
      test ${lib.escapeShellArg switchSvc.serviceConfig.TimeoutStartSec} = 15s
      test ${toString switchSvc.startLimitBurst} = 5
      test ${toString switchSvc.startLimitIntervalSec} = 120
      test ${
        if lib.elem "systemd-networkd.service" switchSvc.before
        then "yes"
        else "no"
      } = no
      grep -q usb_modeswitch ${switch}
      grep -q 'idProduct.*= 1a2b' ${switch}
      grep -q 'still 0bda:1a2b' ${switch}
      conf=$(grep -o '/nix/store/[^ ]*rtl8188gu-modeswitch.conf' ${switch})
      grep -q 'DefaultProduct=0x1a2b' "$conf"
      grep -q 'TargetProduct=0xb711' "$conf"
      grep -q 'StandardEject=1' "$conf"
      echo ok > "$out"
    '';
  eval-wifi-b711-wpa3 = fail "eval-wifi-b711-wpa3" [
    base
    {
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.stick = {
        class = "wifi";
        match.usbVendorProduct = "0bda:b711";
      };
      janus.network.lans.lan = {
        members = ["lan" "room"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.room = {
        peripheral = "stick";
        ssid = "janus";
        passphrase = "secret12";
        lan = "lan";
        security = "wpa3";
      };
    }
  ];
  eval-wifi-b711-channel = fail "eval-wifi-b711-channel" [
    base
    {
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.stick = {
        class = "wifi";
        match.usbVendorProduct = "0bda:b711";
      };
      janus.network.lans.lan = {
        members = ["lan" "room"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.room = {
        peripheral = "stick";
        ssid = "janus";
        passphrase = "secret12";
        lan = "lan";
        channel = 36;
      };
    }
  ];
  eval-wifi-1a2b = fail "eval-wifi-1a2b" [
    base
    {
      janus.hardware.peripherals.stick = {
        class = "wifi";
        match.usbVendorProduct = "0bda:1a2b";
      };
    }
  ];
  eval-wifi-b711-sta = let
    os = mk [
      base
      {
        janus.security.allowInlineSecrets = true;
        janus.hardware.peripherals.cafe0 = {
          class = "wifi";
          match.usbVendorProduct = "0bda:b711";
        };
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.network.wans.cafe = {
          uplink = "cafe0";
          mode = "wifi";
          role = "backup";
          wifi.networks = [
            {
              ssid = "Cafeteria";
              passphrase = "secret12";
              priority = 10;
            }
          ];
        };
      }
    ];
    switchSvc = os.config.systemd.services.janus-wifi-switch-rtl8188gu;
    switch = switchSvc.serviceConfig.ExecStart;
    wpa = os.config.systemd.services.janus-wpa-cafe.serviceConfig.ExecStart;
    hostapd = lib.filter (n: lib.hasPrefix "janus-hostapd-" n) (lib.attrNames os.config.systemd.services);
  in
    pkgs.runCommand "eval-wifi-b711-sta" {} ''
      test ${
        if hostapd == []
        then "yes"
        else "no"
      } = yes
      grep -q 'key_mgmt=WPA-PSK' ${wpa}
      printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} > rules
      grep -q 'ATTRS{idProduct}=="b711"' rules
      grep -q 'NAME="wifi-cafe0"' rules
      grep -q 'ATTR{idProduct}=="1a2b"' rules
      if grep -q 'ATTRS{idProduct}=="1a2b"' rules; then
        echo "RTL8188GU station rename matches the CD-ROM id" >&2
        exit 1
      fi
      echo ${lib.escapeShellArg (lib.concatStringsSep " " os.config.boot.kernelModules)} | grep -q rtl8xxxu
      test ${lib.escapeShellArg switchSvc.serviceConfig.Restart} = on-failure
      test ${lib.escapeShellArg switchSvc.serviceConfig.TimeoutStartSec} = 15s
      test ${toString switchSvc.startLimitBurst} = 5
      test ${
        if lib.elem "systemd-networkd.service" switchSvc.before
        then "yes"
        else "no"
      } = no
      grep -q 'still 0bda:1a2b' ${switch}
      echo ok > "$out"
    '';
  eval-wifi-potato-pair = let
    os = mk [
      base
      {
        janus.security.allowInlineSecrets = true;
        janus.hardware.peripherals.cafe0 = {
          class = "wifi";
          match.usbVendorProduct = "0bda:8176";
          match.usbPath = "1-1.3";
        };
        janus.hardware.peripherals.ap0 = {
          class = "wifi";
          match.usbVendorProduct = "0bda:818b";
          match.usbPath = "1-1.2";
        };
        janus.network.lans.lan = {
          members = ["lan" "room"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.network.wifi.room = {
          peripheral = "ap0";
          ssid = "janus";
          passphrase = "secret12";
          lan = "lan";
        };
        janus.network.wans.cafe = {
          uplink = "cafe0";
          mode = "wifi";
          role = "backup";
          wifi.networks = [
            {
              ssid = "Cafeteria";
              passphrase = "secret12";
            }
          ];
        };
      }
    ];
    script = os.config.systemd.services.janus-hostapd-room.serviceConfig.ExecStart;
    names = lib.concatMapStringsSep " " (p: p.name) (
      lib.filter (p: lib.isAttrs p && lib.isDerivation p) (
        lib.flatten os.options.hardware.firmware.definitions
      )
    );
  in
    pkgs.runCommand "eval-wifi-potato-pair" {} ''
      grep -q 'channel=6' ${script}
      grep -F -q 'ht_capab=[HT20][SHORT-GI-20]' ${script}
      grep -q 'interface=wifi-room' ${script}
      printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} > rules
      grep -q 'NAME="wifi-room"' rules
      grep -q 'NAME="wifi-cafe0"' rules
      grep -q 'ATTRS{idProduct}=="818b"' rules
      grep -q 'ATTRS{idProduct}=="8176"' rules
      grep -q 'KERNELS=="1-1.2"' rules
      grep -q 'KERNELS=="1-1.3"' rules
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " os.config.boot.kernelModules)} > modules
      grep -q rtl8xxxu modules
      if grep -q rtl8192cu modules; then
        echo "lab pair loads rtl8192cu" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " os.config.boot.blacklistedKernelModules)} > blacklist
      grep -q rtl8192cu blacklist
      if grep -q rtl8xxxu blacklist; then
        echo "lab pair blacklists rtl8xxxu" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg names} > names
      grep -q rtl8192cu-firmware names
      grep -q rtl8192eu-firmware names
      if grep -q rtl8188eu-firmware names || grep -q rtl8188fu-firmware names; then
        echo "lab pair ships a firmware file it does not use" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-wifi-cus-ap = fail "eval-wifi-cus-ap" [
    base
    {
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.stick = {
        class = "wifi";
        match.usbVendorProduct = "0bda:8176";
      };
      janus.network.lans.lan = {
        members = ["lan" "room"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.room = {
        peripheral = "stick";
        ssid = "janus";
        passphrase = "secret12";
        lan = "lan";
      };
    }
  ];
  eval-wifi-sta-role = fail "eval-wifi-sta-role" [
    base
    {
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.stick = {
        class = "wifi";
        match.usbVendorProduct = "0bda:8176";
      };
      janus.network.lans.lan = {
        members = ["lan" "room"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.room = {
        peripheral = "stick";
        ssid = "janus";
        passphrase = "secret12";
        lan = "lan";
      };
      janus.network.wans.cafe = {
        uplink = "stick";
        mode = "wifi";
        role = "backup";
        wifi.networks = [
          {
            ssid = "Cafeteria";
            passphrase = "secret12";
          }
        ];
      };
    }
  ];
  eval-wifi-same-id = fail "eval-wifi-same-id" [
    base
    {
      janus.hardware.peripherals.cafe0 = {
        class = "wifi";
        match.usbVendorProduct = "0bda:8176";
      };
      janus.hardware.peripherals.ap0 = {
        class = "wifi";
        match.usbVendorProduct = "0bda:8176";
      };
    }
  ];
  eval-wifi-concurrent = let
    os = mk [
      base
      {
        janus.security.allowInlineSecrets = true;
        janus.hardware.peripherals.radio = {
          class = "wifi";
          match.usbVendorProduct = "0e8d:7612";
        };
        janus.network.lans.lan = {
          members = ["lan" "room"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.network.wifi.room = {
          peripheral = "radio";
          ssid = "janus";
          passphrase = "secret12";
          lan = "lan";
        };
        janus.network.wans.cafe = {
          uplink = "radio";
          mode = "wifi";
          role = "backup";
          wifi.networks = [
            {
              ssid = "Cafeteria";
              passphrase = "secret12";
            }
          ];
        };
      }
    ];
    vif = os.config.systemd.services.janus-wifi-vif-radio.serviceConfig.ExecStart;
    rules = os.config.services.udev.extraRules;
  in
    pkgs.runCommand "eval-wifi-concurrent" {} ''
      grep -q 'interface add wifi-radio type managed' ${vif}
      printf '%s\n' ${lib.escapeShellArg rules} > rules
      grep -q 'NAME="wifi-room"' rules
      if grep -q 'NAME="wifi-radio"' rules; then
        echo "concurrent station is also a udev rename" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-wifi-sta-nosta = fail "eval-wifi-sta-nosta" [
    base
    {
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.stick = {
        class = "wifi";
        match.usbVendorProduct = "0bda:8176";
        wifi.capabilities = ["ap"];
      };
      janus.network.wans.cafe = {
        uplink = "stick";
        mode = "wifi";
        wifi.networks = [
          {
            ssid = "Cafeteria";
            passphrase = "secret12";
          }
        ];
      };
    }
  ];
  eval-wifi-sta-open = fail "eval-wifi-sta-open" [
    base
    {
      janus.hardware.peripherals.cafe0 = {
        class = "wifi";
        match.usbVendorProduct = "0bda:8176";
      };
      janus.network.wans.cafe = {
        uplink = "cafe0";
        mode = "wifi";
        wifi.networks = [
          {ssid = "Cafeteria";}
        ];
      };
    }
  ];
  eval-wifi-country = let
    wifi = extra:
      mk [
        base
        {
          janus.security.allowInlineSecrets = true;
          janus.hardware.peripherals.stick = {
            class = "wifi";
            match.usbVendorProduct = "0bda:818b";
          };
          janus.network.lans.lan = {
            members = ["home"];
            address = "192.168.10.1";
            prefixLength = 24;
          };
          janus.network.wifi.home = {
            peripheral = "stick";
            ssid = "janus";
            passphrase = "secret-pass";
            lan = "lan";
          };
        }
        extra
      ];
    ru = wifi {janus.system.region = "ru";};
    ir = wifi {janus.system.region = "ir";};
    over = wifi {janus.network.wifiCountry = "DE";};
    scriptOf = os: os.config.systemd.services.janus-hostapd-home.serviceConfig.ExecStart;
  in
    pkgs.runCommand "eval-wifi-country" {} ''
      test ${ru.config.janus.network.wifiCountry} = RU
      test ${ir.config.janus.network.wifiCountry} = IR
      test ${over.config.janus.network.wifiCountry} = DE
      grep -q 'country_code=RU' ${scriptOf ru}
      grep -q 'ieee80211d=1' ${scriptOf ru}
      grep -q 'country_code=DE' ${scriptOf over}
      echo ok > "$out"
    '';
  eval-wifi-country-bad = fail "eval-wifi-country-bad" [
    base
    {
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.stick = {
        class = "wifi";
        match.usbVendorProduct = "0bda:818b";
      };
      janus.network.lans.lan = {
        members = ["home"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.home = {
        peripheral = "stick";
        ssid = "janus";
        passphrase = "secret-pass";
        lan = "lan";
      };
      janus.network.wifiCountry = "cn";
    }
  ];
  eval-wifi-mt76 = let
    names = os:
      lib.concatMapStringsSep " " (p: p.name) (
        lib.filter (p: lib.isAttrs p && lib.isDerivation p) (
          lib.flatten os.options.hardware.firmware.definitions
        )
      );
    declared = id:
      mk [
        base
        {
          janus.hardware.peripherals.stick = {
            class = "wifi";
            match.usbVendorProduct = id;
          };
        }
      ];
    mt7612 = declared "0e8d:7612";
    mt7921 = declared "0e8d:7961";
    rtl = declared "0bda:8176";
    eus = declared "0bda:8179";
    eu = declared "0bda:818b";
    fu = declared "0bda:f179";
    gu = declared "0bda:b711";
  in
    pkgs.runCommand "eval-wifi-mt76" {} ''
      set -eu
      echo ${lib.escapeShellArg (names mt7612)} | grep -q mt7662-firmware
      if echo ${lib.escapeShellArg (names mt7612)} | grep -q mt7921-firmware; then
        echo "MT7612U config also installed MT7921 firmware" >&2
        exit 1
      fi
      fw=${mt7612.config.hardware.firmware}
      n=$(find -L "$fw/lib/firmware" -type f -name 'mt7662.bin*' | wc -l)
      test "$n" = 1
      n=$(find -L "$fw/lib/firmware" -type f -name 'mt7662_rom_patch.bin*' | wc -l)
      test "$n" = 1
      n=$(find -L "$fw/lib/firmware" -type f | wc -l)
      test "$n" = 2
      echo ${lib.escapeShellArg (names mt7921)} | grep -q mt7921-firmware
      fw=${mt7921.config.hardware.firmware}
      n=$(find -L "$fw/lib/firmware" -type f -name 'WIFI_RAM_CODE_MT7961_1.bin*' | wc -l)
      test "$n" = 1
      n=$(find -L "$fw/lib/firmware" -type f -name 'WIFI_MT7961_patch_mcu_1_2_hdr.bin*' | wc -l)
      test "$n" = 1
      n=$(find -L "$fw/lib/firmware" -type f | wc -l)
      test "$n" = 2
      echo ${lib.escapeShellArg (names rtl)} | grep -q rtl8192cu-firmware
      if echo ${lib.escapeShellArg (names rtl)} | grep -q mt7662-firmware; then
        echo "RTL8188CUS config installed MT7612 firmware" >&2
        exit 1
      fi
      fw=${rtl.config.hardware.firmware}
      for f in rtl8192cufw_A.bin rtl8192cufw_B.bin rtl8192cufw_TMSC.bin; do
        n=$(find -L "$fw/lib/firmware" -type f -name "$f*" | wc -l)
        test "$n" = 1
      done
      n=$(find -L "$fw/lib/firmware" -type f -name 'rtl8192cufw.bin*' | wc -l)
      test "$n" = 0
      n=$(find -L "$fw/lib/firmware" -type f | wc -l)
      test "$n" = 3
      echo ${lib.escapeShellArg (names eus)} | grep -q rtl8188eu-firmware
      fw=${eus.config.hardware.firmware}
      n=$(find -L "$fw/lib/firmware" -type f -name 'rtl8188eufw.bin*' | wc -l)
      test "$n" = 1
      n=$(find -L "$fw/lib/firmware" -type f | wc -l)
      test "$n" = 1
      echo ${lib.escapeShellArg (names eu)} | grep -q rtl8192eu-firmware
      fw=${eu.config.hardware.firmware}
      n=$(find -L "$fw/lib/firmware" -type f -name 'rtl8192eu_nic.bin*' | wc -l)
      test "$n" = 1
      n=$(find -L "$fw/lib/firmware" -type f | wc -l)
      test "$n" = 1
      echo ${lib.escapeShellArg (names fu)} | grep -q rtl8188fu-firmware
      fw=${fu.config.hardware.firmware}
      n=$(find -L "$fw/lib/firmware" -type f -name 'rtl8188fufw.bin*' | wc -l)
      test "$n" = 1
      n=$(find -L "$fw/lib/firmware" -type f | wc -l)
      test "$n" = 1
      echo ${lib.escapeShellArg (names gu)} | grep -q rtl8710bu-firmware
      if echo ${lib.escapeShellArg (names gu)} | grep -q rtl8188fu-firmware; then
        echo "RTL8188GU config installed RTL8188FU firmware" >&2
        exit 1
      fi
      fw=${gu.config.hardware.firmware}
      for f in rtl8710bufw_SMIC.bin rtl8710bufw_UMC.bin; do
        n=$(find -L "$fw/lib/firmware" -type f -name "$f*" | wc -l)
        test "$n" = 1
      done
      n=$(find -L "$fw/lib/firmware" -type f | wc -l)
      test "$n" = 2
      echo ok > "$out"
    '';
  eval-wifi-sops = let
    os = mk [
      base
      {
        janus.hardware.peripherals.stick = {
          class = "wifi";
          match.usbVendorProduct = "0bda:818b";
        };
        janus.network.lans.lan = {
          members = ["lan" "home"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.network.wifi.home = {
          peripheral = "stick";
          ssid = "janus";
          passphraseSecret = "wifi-eval-home";
          lan = "lan";
        };
        sops.secrets.wifi-eval-home.sopsFile = ./fixtures/sops-placeholder;
      }
    ];
    requires = os.config.systemd.services.janus-hostapd-home.requires or [];
    secretRequires = os.config.systemd.services.janus-wifi-secret-home.requires or [];
    secretWants = os.config.systemd.services.janus-wifi-secret-home.wants or [];
    secretStart = os.config.systemd.services.janus-wifi-secret-home.serviceConfig.ExecStart;
    script = os.config.systemd.services.janus-hostapd-home.serviceConfig.ExecStart;
  in
    pkgs.runCommand "eval-wifi-sops" {} ''
      set -eu
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " requires)} | grep -q janus-wifi-secret-home.service
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " secretWants)} | grep -q sops-install-secrets.service
      if printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " secretRequires)} | grep -q sops-install-secrets.service; then
        echo "a failed sops unit must not hide a Wi-Fi override" >&2
        exit 1
      fi
      grep -q ${lib.escapeShellArg os.config.sops.secrets.wifi-eval-home.path} ${script}
      grep -q '/var/lib/janus/secrets/wifi-home' ${script}
      awk '
        /JANUS_WIFI_PASS:-\/var\/lib\/janus\/secrets\/wifi-home/ { over = NR }
        /JANUS_WIFI_SOPS:-/ { sops = NR }
        END { if (!(over && sops && over < sops)) exit 1 }
      ' ${script}
      test ${lib.escapeShellArg os.config.sops.secrets.wifi-eval-home.key} = value
      dir=$TMPDIR/wifi
      mkdir -p "$dir"
      if JANUS_WIFI_PASS=$dir/over JANUS_WIFI_SOPS=$dir/sops ${secretStart}; then
        echo "empty wifi passphrase was accepted" >&2
        exit 1
      fi
      printf '%s\n' 'from-sops' > "$dir/sops"
      JANUS_WIFI_PASS=$dir/missing JANUS_WIFI_SOPS=$dir/sops ${secretStart}
      printf '%s\n' 'from-override' > "$dir/over"
      rm -f "$dir/sops"
      JANUS_WIFI_PASS=$dir/over JANUS_WIFI_SOPS=$dir/sops ${secretStart}
      echo ok > "$out"
    '';
  eval-secret-apply =
    pkgs.runCommand "eval-secret-apply" {
      nativeBuildInputs = [pkgs.jq];
    } ''
      set -eu
      sed -n '/^subscription_url()/,/^}/p' ${../pkgs/janus-engine.sh} > fn.sh
      . ./fn.sh
      root=$TMPDIR/apply
      mkdir -p "$root/secrets/subscription" "$root/saved"
      meta=$root/meta.json
      export meta
      printf '%s\n' '{"vendor":{"urlSecret":"subscription/vendor"}}' > "$meta"
      printf '%s\n' 'https://sops.example/sub' > "$root/secrets/subscription/vendor"
      printf '%s\n' 'https://saved.example/sub' > "$root/saved/vendor"
      got=$(JANUS_OVERRIDES=$root/no-overrides JANUS_SECRETS_RUN=$root/secrets JANUS_SUBSCRIPTION_URLS=$root/saved subscription_url vendor)
      test "$got" = 'https://sops.example/sub'
      printf '%s\n' '{"proxy.subscriptions.vendor.url":"https://override.example/sub"}' > "$root/overrides.json"
      got=$(JANUS_OVERRIDES=$root/overrides.json JANUS_SECRETS_RUN=$root/secrets JANUS_SUBSCRIPTION_URLS=$root/saved subscription_url vendor)
      test "$got" = 'https://override.example/sub'
      rm -f "$root/secrets/subscription/vendor"
      got=$(JANUS_OVERRIDES=$root/no-overrides JANUS_SECRETS_RUN=$root/secrets JANUS_SUBSCRIPTION_URLS=$root/saved subscription_url vendor)
      test "$got" = 'https://saved.example/sub'
      rm -f "$root/saved/vendor"
      got=$(JANUS_OVERRIDES=$root/no-overrides JANUS_SECRETS_RUN=$root/secrets JANUS_SUBSCRIPTION_URLS=$root/saved subscription_url vendor)
      test -z "$got"
      echo ok > "$out"
    '';
  eval-wifi-onboard = let
    os = mk [
      {
        janus.hardware.board = "rpi-zero-2w";
        janus.access.ssh.authorizedKeys = [key];
        janus.security.allowInlineSecrets = true;
        janus.hardware.peripherals.radio = {
          class = "wifi";
          match.onboard = true;
        };
        janus.network.lans.lan = {
          members = ["home"];
          address = "10.255.252.32";
          prefixLength = 22;
        };
        janus.network.wifi.home = {
          peripheral = "radio";
          ssid = "janus";
          passphrase = "secret-pass";
          lan = "lan";
        };
      }
    ];
    script = hostapdText "eval-wifi-onboard-script" os.config.systemd.services.janus-hostapd-home.serviceConfig.ExecStart;
    patch = lib.findFirst (p: p.name == "janus-rpi-onboard-wifi") null os.config.boot.kernelPatches;
    member = os.config.systemd.network.networks."30-member-lan-home";
    firmwareNames = lib.concatMapStringsSep " " (p: p.name) (
      lib.filter (p: lib.isAttrs p && lib.isDerivation p) (
        lib.flatten os.options.hardware.firmware.definitions
      )
    );
  in
    pkgs.runCommand "eval-wifi-onboard" {} ''
      test ${lib.escapeShellArg os.config.systemd.network.links."10-wifi-home".linkConfig.Name} = wifi-home
      test ${lib.escapeShellArg os.config.systemd.network.links."10-wifi-home".matchConfig.Driver} = brcmfmac
      test ${
        if member.linkConfig.Unmanaged or false
        then "yes"
        else "no"
      } = yes
      test ${
        if member.networkConfig ? Bridge
        then "yes"
        else "no"
      } = no
      echo ${lib.escapeShellArg (lib.concatStringsSep " " os.config.boot.kernelModules)} | grep -q sdhci_iproc
      echo ${lib.escapeShellArg (lib.concatStringsSep " " os.config.boot.kernelModules)} | grep -q brcmfmac
      test ${lib.escapeShellArg patch.structuredExtraConfig.MMC_SDHCI_IPROC.tristate} = m
      test ${lib.escapeShellArg patch.structuredExtraConfig.BRCMFMAC_SDIO.tristate} = y
      echo ${lib.escapeShellArg firmwareNames} | grep -q raspberrypi-wireless-firmware
      echo ${lib.escapeShellArg firmwareNames} | grep -q brcmfmac43436s-clm
      echo ${lib.escapeShellArg firmwareNames} | grep -q wireless-regdb
      if echo ${lib.escapeShellArg firmwareNames} | grep -q linux-firmware; then
        echo "onboard access point still ships linux-firmware (T-0203)" >&2
        exit 1
      fi
      test ${yesno os.config.hardware.enableRedistributableFirmware} = no
      test ${yesno os.config.hardware.wirelessRegulatoryDatabase} = no
      grep -q 'ht_capab=\[HT20\]\[SHORT-GI-20\]' ${script}
      grep -q wmm_enabled=1 ${script}
      grep -q 'set type __ap' ${script}
      grep -q 'interface=wifi-home' ${script}
      grep -q 'ap_isolate=1' ${script}
      grep -q 'bridge -d link show dev wifi-home' ${script}
      grep -q 'master br-lan ' ${script}
      grep -q 'bridge link set dev wifi-home hairpin on' ${script}
      grep -q 'has no hairpin' ${script}
      if grep -q 'link show dev wifi-home >/dev/null' ${script}; then
        echo "onboard join check uses the bridge link exit status" >&2
        exit 1
      fi
      echo ${lib.escapeShellArg (lib.concatStringsSep " " os.config.systemd.services.janus-hostapd-home.after)} | grep -q 'wifi\\x2dhome'
      echo ${lib.escapeShellArg (lib.concatStringsSep " " os.config.systemd.services.janus-hostapd-home.after)} | grep -q 'br\\x2dlan'
      echo ${lib.escapeShellArg (lib.concatStringsSep " " os.config.systemd.services.janus-hostapd-home.wants)} | grep -q 'br\\x2dlan'
      echo ${lib.escapeShellArg (lib.concatStringsSep " " os.config.systemd.services.janus-hostapd-home.bindsTo)} | grep -q 'wifi\\x2dhome[.]device'
      if grep -q 'isolated on' ${script}; then
        echo "isolation path is in the default AP" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-wifi-rockpi = let
    os = mk [
      {
        janus.hardware.board = "rockpi-4c";
        janus.access.ssh.authorizedKeys = [key];
        janus.security.allowInlineSecrets = true;
        janus.hardware.peripherals.radio = {
          class = "wifi";
          match.onboard = true;
        };
        janus.network.lans.lan = {
          members = ["home"];
          address = "10.255.252.32";
          prefixLength = 22;
        };
        janus.network.wifi.home = {
          peripheral = "radio";
          ssid = "janus";
          passphrase = "secret-pass";
          lan = "lan";
          band = "5g";
          channel = 36;
        };
      }
    ];
    script = hostapdText "eval-wifi-rockpi-script" os.config.systemd.services.janus-hostapd-home.serviceConfig.ExecStart;
    piPatch = lib.findFirst (p: p.name == "janus-rpi-onboard-wifi") null os.config.boot.kernelPatches;
    firmwarePkgs = lib.filter (p: lib.isAttrs p && lib.isDerivation p) (
      lib.flatten os.options.hardware.firmware.definitions
    );
    firmware = pkgs.buildEnv {
      name = "eval-rockpi-firmware";
      paths = firmwarePkgs;
      pathsToLink = ["/lib/firmware"];
      ignoreCollisions = true;
    };
    mods = lib.concatStringsSep " " os.config.boot.blacklistedKernelModules;
  in
    pkgs.runCommand "eval-wifi-rockpi" {} ''
      printf '%s\n' ${lib.escapeShellArg mods} | grep -q hci_uart
      if printf '%s\n' ${lib.escapeShellArg mods} | grep -q brcmfmac; then
        echo "ROCK Pi 4C still blacklists brcmfmac while the access point is declared" >&2
        exit 1
      fi
      test ${
        if piPatch == null
        then "yes"
        else "no"
      } = yes
      echo ${lib.escapeShellArg (lib.concatStringsSep " " os.config.boot.kernelModules)} | grep -q brcmfmac
      grep -q 'hw_mode=a' ${script}
      grep -q 'channel=36' ${script}
      grep -q 'country_code=CN' ${script}
      grep -q 'ieee80211d=1' ${script}
      grep -q 'ht_capab=\[HT20\]\[SHORT-GI-20\]' ${script}
      fw=${firmware}
      test -f "$fw/lib/firmware/brcm/brcmfmac43456-sdio.bin"
      test -f "$fw/lib/firmware/brcm/brcmfmac43456-sdio.clm_blob"
      test -f "$fw/lib/firmware/brcm/brcmfmac43456-sdio.radxa,rockpi4c.txt"
      cmp "$fw/lib/firmware/brcm/brcmfmac43456-sdio.txt" \
        "$fw/lib/firmware/brcm/brcmfmac43456-sdio.radxa,rockpi4c.txt"
      echo ok > "$out"
    '';
  eval-wifi-onboard-isolate = let
    os = mk [
      {
        janus.hardware.board = "rpi-zero-2w";
        janus.access.ssh.authorizedKeys = [key];
        janus.security.allowInlineSecrets = true;
        janus.hardware.peripherals.radio = {
          class = "wifi";
          match.onboard = true;
        };
        janus.network.lans.lan = {
          members = ["home"];
          address = "192.168.10.1";
          prefixLength = 24;
          isolation = true;
        };
        janus.network.wifi.home = {
          peripheral = "radio";
          ssid = "janus";
          passphrase = "secret-pass";
          lan = "lan";
        };
      }
    ];
    script = hostapdText "eval-wifi-onboard-isolate-script" os.config.systemd.services.janus-hostapd-home.serviceConfig.ExecStart;
  in
    pkgs.runCommand "eval-wifi-onboard-isolate" {} ''
      grep -q 'ap_isolate=1' ${script}
      grep -q 'bridge -d link show dev wifi-home' ${script}
      grep -q 'master br-lan ' ${script}
      grep -q 'bridge link set dev wifi-home isolated on' ${script}
      grep -q 'did not join br-lan' ${script}
      grep -q 'bridge port is not isolated' ${script}
      grep -q 'exit 1' ${script}
      if grep -q 'link show dev wifi-home >/dev/null' ${script}; then
        echo "isolated onboard join check uses the bridge link exit status" >&2
        exit 1
      fi
      if grep -q 'grep -q isolated' ${script}; then
        echo "isolated onboard check matches isolated off" >&2
        exit 1
      fi
      if grep -q 'hairpin on' ${script}; then
        echo "isolated onboard access point enables hairpin" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-wifi-onboard-5g = fail "eval-wifi-onboard-5g" [
    {
      janus.hardware.board = "rpi-zero-2w";
      janus.access.ssh.authorizedKeys = [key];
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.radio = {
        class = "wifi";
        match.onboard = true;
      };
      janus.network.lans.lan = {
        members = ["home"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.home = {
        peripheral = "radio";
        ssid = "janus";
        passphrase = "secret-pass";
        lan = "lan";
        band = "5g";
      };
    }
  ];
  eval-wifi-rockpi-wpa3 = fail "eval-wifi-rockpi-wpa3" [
    {
      janus.hardware.board = "rockpi-4c";
      janus.access.ssh.authorizedKeys = [key];
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.radio = {
        class = "wifi";
        match.onboard = true;
      };
      janus.network.lans.lan = {
        members = ["home"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.home = {
        peripheral = "radio";
        ssid = "janus";
        passphrase = "secret-pass";
        lan = "lan";
        security = "wpa3";
      };
    }
  ];
  eval-wifi-rpi3-5g = fail "eval-wifi-rpi3-5g" [
    {
      janus.hardware.board = "rpi3";
      janus.access.ssh.authorizedKeys = [key];
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.radio = {
        class = "wifi";
        match.onboard = true;
      };
      janus.network.lans.lan = {
        members = ["home"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.home = {
        peripheral = "radio";
        ssid = "janus";
        passphrase = "secret-pass";
        lan = "lan";
        band = "5g";
      };
    }
  ];
  eval-wifi-rpi3-wpa3 = fail "eval-wifi-rpi3-wpa3" [
    {
      janus.hardware.board = "rpi3";
      janus.access.ssh.authorizedKeys = [key];
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.radio = {
        class = "wifi";
        match.onboard = true;
      };
      janus.network.lans.lan = {
        members = ["home"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.home = {
        peripheral = "radio";
        ssid = "janus";
        passphrase = "secret-pass";
        lan = "lan";
        security = "wpa3";
      };
    }
  ];
  eval-wifi-rpi4-wpa3 = fail "eval-wifi-rpi4-wpa3" [
    {
      janus.hardware.board = "rpi4";
      janus.access.ssh.authorizedKeys = [key];
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.radio = {
        class = "wifi";
        match.onboard = true;
      };
      janus.network.lans.lan = {
        members = ["home"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.home = {
        peripheral = "radio";
        ssid = "janus";
        passphrase = "secret-pass";
        lan = "lan";
        band = "5g";
        security = "wpa3";
      };
    }
  ];
  eval-wifi-onboard-wpa3 = fail "eval-wifi-onboard-wpa3" [
    {
      janus.hardware.board = "rpi-zero-2w";
      janus.access.ssh.authorizedKeys = [key];
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.radio = {
        class = "wifi";
        match.onboard = true;
      };
      janus.network.lans.lan = {
        members = ["home"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.home = {
        peripheral = "radio";
        ssid = "janus";
        passphrase = "secret-pass";
        lan = "lan";
        security = "wpa3";
      };
    }
  ];
  eval-wifi-onboard-channel = fail "eval-wifi-onboard-channel" [
    {
      janus.hardware.board = "rpi-zero-2w";
      janus.access.ssh.authorizedKeys = [key];
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.radio = {
        class = "wifi";
        match.onboard = true;
      };
      janus.network.lans.lan = {
        members = ["home"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.home = {
        peripheral = "radio";
        ssid = "janus";
        passphrase = "secret-pass";
        lan = "lan";
        channel = 36;
      };
    }
  ];
  eval-wifi-onboard-two = fail "eval-wifi-onboard-two" [
    {
      janus.hardware.board = "rpi-zero-2w";
      janus.access.ssh.authorizedKeys = [key];
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.radio = {
        class = "wifi";
        match.onboard = true;
      };
      janus.network.lans.lan = {
        members = ["one" "two"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.one = {
        peripheral = "radio";
        ssid = "janus";
        passphrase = "secret-pass";
        lan = "lan";
      };
      janus.network.wifi.two = {
        peripheral = "radio";
        ssid = "janus-2";
        passphrase = "secret-pass";
        lan = "lan";
      };
    }
  ];
  eval-wifi-onboard-kernel = let
    radio = board: {
      janus.hardware.board = board;
      janus.access.ssh.authorizedKeys = [key];
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.radio = {
        class = "wifi";
        match.onboard = true;
      };
      janus.network.lans.lan = {
        members = ["home"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.home = {
        peripheral = "radio";
        ssid = "janus";
        passphrase = "secret-pass";
        lan = "lan";
      };
      # Cross keeps linux-config on the build machine. The emulated
      # aarch64 configfile does not run here. The greps read the
      # generated .config, after generate-config.pl.
      janus.build.strategy = "cross";
    };
    zero = (mk [(radio "rpi-zero-2w")]).config.boot.kernelPackages.kernel;
    rpi3 = (mk [(radio "rpi3")]).config.boot.kernelPackages.kernel;
    # No access point: the NixOS answer is m, and the profile pins n.
    rpi3Bare =
      (mk [
        {
          janus.hardware.board = "rpi3";
          janus.access.ssh.authorizedKeys = [key];
          janus.build.strategy = "cross";
        }
      ]).config.boot.kernelPackages.kernel;
    # No access point: the Pi 4 pins the SD host built in on every image.
    rpi4 =
      (mk [
        {
          janus.hardware.board = "rpi4";
          janus.access.ssh.authorizedKeys = [key];
          janus.build.strategy = "cross";
        }
      ]).config.boot.kernelPackages.kernel;
  in
    pkgs.runCommand "eval-wifi-onboard-kernel" {} ''
      grep -q '^CONFIG_MMC_SDHCI_IPROC=m$' ${zero.configfile}
      grep -q '^CONFIG_BRCMFMAC=m$' ${zero.configfile}
      grep -q '^CONFIG_BRCMFMAC_SDIO=y$' ${zero.configfile}
      grep -q '^CONFIG_ARCH_BCM2835=y$' ${zero.configfile}
      grep -q '^CONFIG_MMC_SDHCI_IPROC=m$' ${rpi3.configfile}
      grep -q '^CONFIG_BRCMFMAC=m$' ${rpi3.configfile}
      grep -q '^CONFIG_BRCMFMAC_SDIO=y$' ${rpi3.configfile}
      grep -q '^# CONFIG_MMC_SDHCI_IPROC is not set$' ${rpi3Bare.configfile}
      grep -q '^CONFIG_MMC_SDHCI_IPROC=y$' ${rpi4.configfile}
      grep -q '^CONFIG_BRCMFMAC=m$' ${rpi4.configfile}
      grep -q '^CONFIG_BRCMFMAC_SDIO=y$' ${rpi4.configfile}
      tar -tJf ${zero.src} > "$TMPDIR/kernel-files"
      dts=$(grep -m1 'arch/arm64/boot/dts/broadcom/bcm2837-rpi-zero-2-w.dts$' "$TMPDIR/kernel-files")
      test -n "$dts"
      tar -xJf ${zero.src} -O "''${dts%bcm2837-rpi-zero-2-w.dts}Makefile" > "$TMPDIR/broadcom.mk"
      grep -q 'dtb-$(CONFIG_ARCH_BCM2835)' "$TMPDIR/broadcom.mk"
      grep -q 'bcm2837-rpi-zero-2-w.dtb' "$TMPDIR/broadcom.mk"
      grep -q 'bcm2837-rpi-3-b.dtb' "$TMPDIR/broadcom.mk"
      grep -q 'bcm2837-rpi-3-b-plus.dtb' "$TMPDIR/broadcom.mk"
      grep -q 'bcm2711-rpi-4-b.dtb' "$TMPDIR/broadcom.mk"
      grep -q 'bcm2711-rpi-cm4-io.dtb' "$TMPDIR/broadcom.mk"
      if grep -q 'bcm2710-rpi-3-b.dtb' "$TMPDIR/broadcom.mk"; then
        echo "kernel Makefile still installs bcm2710-rpi-3-b.dtb" >&2
        exit 1
      fi
      arm_dts=$(grep -m1 'arch/arm/boot/dts/broadcom/bcm2837-rpi-zero-2-w.dts$' "$TMPDIR/kernel-files")
      arm64_dts=$(grep -m1 'arch/arm64/boot/dts/broadcom/bcm2837-rpi-zero-2-w.dts$' "$TMPDIR/kernel-files")
      host_dtsi=$(grep -m1 'arch/arm/boot/dts/broadcom/bcm283x-rpi-usb-host.dtsi$' "$TMPDIR/kernel-files")
      otg_dtsi=$(grep -m1 'arch/arm/boot/dts/broadcom/bcm283x-rpi-usb-otg.dtsi$' "$TMPDIR/kernel-files")
      pi3_dts=$(grep -m1 'arch/arm/boot/dts/broadcom/bcm2837-rpi-3-b.dts$' "$TMPDIR/kernel-files")
      test -n "$arm_dts"
      test -n "$arm64_dts"
      test -n "$host_dtsi"
      test -n "$otg_dtsi"
      test -n "$pi3_dts"
      tar -xJf ${zero.src} -O "$arm64_dts" > "$TMPDIR/zero-arm64.dts"
      grep -q 'arm/broadcom/bcm2837-rpi-zero-2-w.dts' "$TMPDIR/zero-arm64.dts"
      tar -xJf ${zero.src} -O "$host_dtsi" > "$TMPDIR/usb-host.dtsi"
      tar -xJf ${zero.src} -O "$otg_dtsi" > "$TMPDIR/usb-otg.dtsi"
      tar -xJf ${zero.src} -O "$pi3_dts" > "$TMPDIR/pi3.dts"
      grep -q 'dr_mode = "host"' "$TMPDIR/usb-host.dtsi"
      if grep -q 'g-rx-fifo-size' "$TMPDIR/usb-host.dtsi"; then
        echo "host dtsi sets a gadget fifo" >&2
        exit 1
      fi
      grep -q 'dr_mode = "otg"' "$TMPDIR/usb-otg.dtsi"
      grep -q 'g-rx-fifo-size' "$TMPDIR/usb-otg.dtsi"
      grep -q 'bcm283x-rpi-usb-host.dtsi' "$TMPDIR/pi3.dts"
      mkdir -p "$TMPDIR/tree/arch/arm/boot/dts/broadcom"
      tar -xJf ${zero.src} -O "$arm_dts" > "$TMPDIR/tree/arch/arm/boot/dts/broadcom/bcm2837-rpi-zero-2-w.dts"
      grep -q 'bcm283x-rpi-usb-otg.dtsi' "$TMPDIR/tree/arch/arm/boot/dts/broadcom/bcm2837-rpi-zero-2-w.dts"
      patch -p1 --fuzz=0 -d "$TMPDIR/tree" < ${../modules/boards/janus-rpi-zero-2w-usb-host.patch}
      grep -q 'bcm283x-rpi-usb-host.dtsi' "$TMPDIR/tree/arch/arm/boot/dts/broadcom/bcm2837-rpi-zero-2-w.dts"
      if grep -q 'bcm283x-rpi-usb-otg.dtsi' "$TMPDIR/tree/arch/arm/boot/dts/broadcom/bcm2837-rpi-zero-2-w.dts"; then
        echo "zero tree still includes the otg dtsi" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-wifi-onboard-board = fail "eval-wifi-onboard-board" [
    base
    {
      janus.hardware.board = lib.mkForce "x86_64-test";
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.radio = {
        class = "wifi";
        match.onboard = true;
      };
      janus.network.lans.lan = {
        members = ["home"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.home = {
        peripheral = "radio";
        ssid = "janus";
        passphrase = "secret-pass";
        lan = "lan";
      };
    }
  ];
  # Every docs/10 onboard radio, and no other board. rpi3 and rpi4 are
  # in the allowlist. A Pi 2 v1.2 and a CM4 without the chip leave
  # match.onboard unset. rpi2 has no radio and must fail that flag.
  eval-wifi-onboard-boards = let
    allow = import ../modules/janus/hardware/allowlist.nix;
    allBoards = builtins.attrNames (import ../lib/boards.nix);
    radioBoards = builtins.attrNames allow.onboard;
    plainBoards = lib.filter (board: !(lib.elem board radioBoards)) allBoards;
    # File names the driver asks for. docs/10 §4.7, §4.10, and §4.12.
    # The 43436s CLM names are copies of the 43436 blob.
    firmwareFiles = {
      "rpi-zero-2w" = [
        "brcm/brcmfmac43430b0-sdio.raspberrypi,model-zero-2-w.bin"
        "brcm/brcmfmac43430b0-sdio.raspberrypi,model-zero-2-w.txt"
        "brcm/brcmfmac43430b0-sdio.raspberrypi,model-zero-2-w.clm_blob"
        "brcm/brcmfmac43436-sdio.raspberrypi,model-zero-2-w.bin"
        "brcm/brcmfmac43436-sdio.raspberrypi,model-zero-2-w.txt"
        "brcm/brcmfmac43436-sdio.raspberrypi,model-zero-2-w.clm_blob"
        "brcm/brcmfmac43436s-sdio.raspberrypi,model-zero-2-w.bin"
        "brcm/brcmfmac43436s-sdio.raspberrypi,model-zero-2-w.txt"
        "brcm/brcmfmac43436s-sdio.clm_blob"
        "brcm/brcmfmac43436s-sdio.raspberrypi,model-zero-2-w.clm_blob"
      ];
      "rpi3" = [
        "brcm/brcmfmac43430-sdio.raspberrypi,3-model-b.bin"
        "brcm/brcmfmac43430-sdio.raspberrypi,3-model-b.txt"
        "brcm/brcmfmac43430-sdio.raspberrypi,3-model-b.clm_blob"
        "brcm/brcmfmac43455-sdio.raspberrypi,3-model-b-plus.bin"
        "brcm/brcmfmac43455-sdio.raspberrypi,3-model-b-plus.txt"
        "brcm/brcmfmac43455-sdio.raspberrypi,3-model-b-plus.clm_blob"
      ];
      "rpi4" = [
        "brcm/brcmfmac43455-sdio.raspberrypi,4-model-b.bin"
        "brcm/brcmfmac43455-sdio.raspberrypi,4-model-b.txt"
        "brcm/brcmfmac43455-sdio.raspberrypi,4-model-b.clm_blob"
        "brcm/brcmfmac43455-sdio.raspberrypi,4-compute-module.bin"
        "brcm/brcmfmac43455-sdio.raspberrypi,4-compute-module.txt"
        "brcm/brcmfmac43455-sdio.raspberrypi,4-compute-module.clm_blob"
        "brcm/brcmfmac43456-sdio.raspberrypi,4-compute-module.bin"
        "brcm/brcmfmac43456-sdio.raspberrypi,4-compute-module.txt"
        "brcm/brcmfmac43456-sdio.raspberrypi,4-compute-module.clm_blob"
      ];
      "rockpi-4c" = [
        "brcm/brcmfmac43456-sdio.bin"
        "brcm/brcmfmac43456-sdio.clm_blob"
        "brcm/brcmfmac43456-sdio.txt"
        "brcm/brcmfmac43456-sdio.radxa,rockpi4c.txt"
      ];
    };
    missingFiles = lib.subtractLists (builtins.attrNames firmwareFiles) radioBoards;
    extraFiles = lib.subtractLists radioBoards (builtins.attrNames firmwareFiles);
    # lib.last would hide a 5 GHz row added in front of 2g, or a 2g row
    # dropped from rpi4. docs/10 §4.12.
    expectedBands = {
      "rpi-zero-2w" = ["2g"];
      "rpi3" = ["2g"];
      "rpi4" = ["2g" "5g"];
      "rockpi-4c" = ["2g" "5g"];
    };
    bandMismatch = lib.filter (board: allow.onboard.${board}.bands != expectedBands.${board}) radioBoards;
    securityMismatch = lib.filter (board: allow.onboard.${board}.security != ["wpa2"]) radioBoards;
    radioModule = board: band: {
      janus.hardware.board = board;
      janus.access.ssh.authorizedKeys = [key];
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.radio = {
        class = "wifi";
        match.onboard = true;
      };
      janus.network.lans.lan = {
        members = ["home"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.wifi.home = {
        peripheral = "radio";
        ssid = "janus";
        passphrase = "secret-pass";
        lan = "lan";
        inherit band;
      };
    };
    firmwarePkgs = os:
      lib.filter (
        p:
          lib.isAttrs p
          && lib.isDerivation p
          && (
            lib.hasInfix "raspberrypi-wireless-firmware" p.name
            || lib.hasInfix "ap6256-firmware" p.name
            || lib.hasInfix "brcmfmac43436s-clm" p.name
          )
      ) (lib.flatten os.options.hardware.firmware.definitions);
    boardScript = board: let
      row = allow.onboard.${board};
      band = lib.last row.bands;
      os = mk [(radioModule board band)];
      # The script derivation is aarch64. Interpolating it builds hostapd
      # on the runner. T-0025, T-0026.
      script = hostapdText "hostapd-${board}" os.config.systemd.services.janus-hostapd-home.serviceConfig.ExecStart;
      member = os.config.systemd.network.networks."30-member-lan-home";
      link = os.config.systemd.network.links."10-wifi-home";
      patch = lib.findFirst (p: p.name == "janus-rpi-onboard-wifi") null os.config.boot.kernelPatches;
      sdPatch = lib.findFirst (p: p.name == "janus-rpi4-sdhci") null os.config.boot.kernelPatches;
      fw = firmwarePkgs os;
      allNames = lib.concatMapStringsSep " " (p: p.name) (
        lib.filter (p: lib.isAttrs p && lib.isDerivation p) (
          lib.flatten os.options.hardware.firmware.definitions
        )
      );
      hwMode =
        if band == "5g"
        then "a"
        else "g";
      channel =
        if band == "5g"
        then "36"
        else "6";
    in ''
      echo ${lib.escapeShellArg "onboard ${board}"}
      test ${toString (lib.length fw)} -ge 1
      test ${yesno os.config.hardware.enableRedistributableFirmware} = no
      test ${yesno os.config.hardware.wirelessRegulatoryDatabase} = no
      echo ${lib.escapeShellArg allNames} | grep -q wireless-regdb
      for bad in linux-firmware sof-firmware alsa-firmware libreelec-dvb-firmware; do
        if echo ${lib.escapeShellArg allNames} | grep -F -q "$bad"; then
          echo ${lib.escapeShellArg board} "access point still installs $bad (T-0203)" >&2
          exit 1
        fi
      done
      test ${lib.escapeShellArg link.linkConfig.Name} = wifi-home
      test ${lib.escapeShellArg link.matchConfig.Driver} = ${lib.escapeShellArg row.driver}
      test ${
        if member.linkConfig.Unmanaged or false
        then "yes"
        else "no"
      } = yes
      test ${
        if member.networkConfig ? Bridge
        then "yes"
        else "no"
      } = no
      echo ${lib.escapeShellArg (lib.concatStringsSep " " os.config.boot.kernelModules)} | grep -q ${lib.escapeShellArg row.driver}
      if echo ${lib.escapeShellArg (lib.concatStringsSep " " os.config.boot.blacklistedKernelModules)} | grep -q ${lib.escapeShellArg row.driver}; then
        echo ${lib.escapeShellArg "${board} blacklists ${row.driver} while the access point is declared"} >&2
        exit 1
      fi
      grep -q ${lib.escapeShellArg "hw_mode=${hwMode}"} ${script}
      grep -q ${lib.escapeShellArg "channel=${channel}"} ${script}
      grep -q 'country_code=CN' ${script}
      grep -q 'wmm_enabled=1' ${script}
      grep -q 'ht_capab=\[HT20\]\[SHORT-GI-20\]' ${script}
      ${
        if board == "rpi-zero-2w" || board == "rpi3"
        then ''
          test ${lib.escapeShellArg patch.structuredExtraConfig.MMC_SDHCI_IPROC.tristate} = m
          test ${lib.escapeShellArg patch.structuredExtraConfig.BRCMFMAC.tristate} = m
          test ${lib.escapeShellArg patch.structuredExtraConfig.BRCMFMAC_SDIO.tristate} = y
          ${lib.optionalString (board == "rpi3") ''
            test ${
              if (lib.findFirst (p: p.name == "janus-rpi3-sdhci") null os.config.boot.kernelPatches) == null
              then "yes"
              else "no"
            } = yes
          ''}
        ''
        else if board == "rpi4"
        then ''
          test ${
            if patch == null
            then "yes"
            else "no"
          } = yes
          test ${lib.escapeShellArg sdPatch.structuredExtraConfig.MMC_SDHCI_IPROC.content.tristate} = y
        ''
        else ''
          test ${
            if patch == null
            then "yes"
            else "no"
          } = yes
        ''
      }
      ${lib.concatMapStrings (rel: ''
          found=0
          for root in ${lib.concatMapStringsSep " " (p: lib.escapeShellArg p) fw}; do
            if [ -f "$root/lib/firmware/${rel}" ]; then
              found=1
            fi
          done
          if [ "$found" != 1 ]; then
            echo ${lib.escapeShellArg "${board} firmware lacks ${rel}"} >&2
            exit 1
          fi
        '')
        firmwareFiles.${board}}
      ${lib.optionalString (board == "rockpi-4c") ''
        for root in ${lib.concatMapStringsSep " " (p: lib.escapeShellArg p) fw}; do
          if [ -f "$root/lib/firmware/brcm/brcmfmac43456-sdio.txt" ]; then
            cmp "$root/lib/firmware/brcm/brcmfmac43456-sdio.txt" \
              "$root/lib/firmware/brcm/brcmfmac43456-sdio.radxa,rockpi4c.txt"
          fi
        done
      ''}
    '';
    rejectScript = board: ''
      if [ "${
        if (bad [(radioModule board "2g")]).success
        then "yes"
        else "no"
      }" = yes ]; then
        echo ${lib.escapeShellArg "${board} accepted match.onboard"} >&2
        exit 1
      fi
    '';
  in
    if radioBoards == [] || missingFiles != [] || extraFiles != [] || bandMismatch != [] || securityMismatch != []
    then throw "allow.onboard and the onboard firmware list disagree: missing ${toString missingFiles}, extra ${toString extraFiles}, bands ${toString bandMismatch}, security ${toString securityMismatch}."
    else
      pkgs.runCommand "eval-wifi-onboard-boards" {} ''
        set -eu
        ${lib.concatMapStrings boardScript radioBoards}
        ${lib.concatMapStrings rejectScript plainBoards}
        echo ok > "$out"
      '';
  eval-wwan-qmi = let
    os = mk [
      base
      {
        janus.hardware.peripherals.lte = {
          class = "wwan";
          match.usbVendorProduct = "2c7c:0125";
          wwan.mode = "qmi";
          wwan.modeSwitch = {
            DefaultVendor = "0x2c7c";
            DefaultProduct = "0x0125";
          };
        };
        janus.network.wans.cell = {
          uplink = "lte";
          mode = "wwan";
          wwan.peripheral = "lte";
          wwan.apn = "in'ternet";
        };
        janus.network.lans.lan = {
          members = ["lan"];
          address = "172.31.255.1";
          prefixLength = 24;
        };
      }
    ];
    rules = os.config.networking.nftables.tables.janus.content;
    connect = os.config.systemd.services.janus-wwan-cell.serviceConfig.ExecStart;
    health = os.config.systemd.services.janus-wwan-health-cell.serviceConfig.ExecStart;
    switch = os.config.systemd.services.janus-wwan-switch-cell.serviceConfig.ExecStart;
  in
    pkgs.runCommand "eval-wwan-qmi" {} ''
      test ${lib.escapeShellArg os.config.systemd.network.networks."40-wan-cell".matchConfig.Name} = wwan-lte
      test ${lib.escapeShellArg os.config.systemd.network.networks."40-wan-cell".networkConfig.DHCP} = ipv4
      grep -q wds-start-network ${connect}
      grep -F ${lib.escapeShellArg "apn=${lib.escapeShellArg "in'ternet"}"} ${connect}
      if grep -q 'qmi=failed' ${connect}; then
        echo "qmi connect hides failure" >&2
        exit 1
      fi
      if grep -q wds-start-network ${health}; then
        echo "wwan health dials again" >&2
        exit 1
      fi
      echo ${lib.escapeShellArg switch} | grep -q usb_modeswitch
      conf=$(printf '%s\n' ${lib.escapeShellArg switch} | awk '{print $NF}')
      grep -q 'DefaultVendor=0x2c7c' "$conf"
      test ${lib.escapeShellArg os.config.systemd.services.janus-wwan-cell.serviceConfig.Type} = oneshot
      bash -n ${connect}
      echo ${lib.escapeShellArg (lib.concatStringsSep " " os.config.boot.kernelModules)} | grep -q qmi_wwan
      cat > rules.nft <<'EOF'
      ${rules}
      EOF
      grep -q 'oifname "wwan-lte"' rules.nft
      grep -q 'oifname { "wwan-lte" }' rules.nft
      if grep -q 'oifname "lte"' rules.nft || grep -q 'oifname { "lte" }' rules.nft; then
        echo "wwan firewall uses the peripheral name" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-wwan-huawei-ncm = let
    os = mk [
      base
      {
        janus.hardware.peripherals.lte = {
          class = "wwan";
          match.usbVendorProduct = "12d1:1506";
          wwan.mode = "ncm";
        };
        janus.network.wans.cell = {
          uplink = "lte";
          mode = "wwan";
          wwan.peripheral = "lte";
        };
      }
    ];
    mods = lib.concatStringsSep " " os.config.boot.kernelModules;
    connect = os.config.systemd.services.janus-wwan-cell.serviceConfig.ExecStart or "";
  in
    pkgs.runCommand "eval-wwan-huawei-ncm" {} ''
      case ${lib.escapeShellArg mods} in
        *cdc_ncm*huawei_cdc_ncm*) ;;
        *) echo "huawei ncm modules are ${mods}" >&2; exit 1 ;;
      esac
      if [ -n ${lib.escapeShellArg connect} ] && grep -F -q 'AT*ENAP' ${connect}; then
        echo "huawei ncm dials AT*ENAP" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-wwan-mbm = let
    os = mk [
      base
      {
        janus.hardware.peripherals.lte = {
          class = "wwan";
          match.usbVendorProduct = "413c:818d";
        };
        janus.network.wans.cell = {
          uplink = "lte";
          mode = "wwan";
          wwan.peripheral = "lte";
          wwan.apn = "cmnet";
        };
      }
    ];
    connect = os.config.systemd.services.janus-wwan-cell.serviceConfig.ExecStart;
    health = os.config.systemd.services.janus-wwan-health-cell.serviceConfig.ExecStart;
    mods = lib.concatStringsSep " " os.config.boot.kernelModules;
  in
    pkgs.runCommand "eval-wwan-mbm" {} ''
      test ${lib.escapeShellArg os.config.systemd.network.networks."40-wan-cell".matchConfig.Name} = wwan-lte
      test ${lib.escapeShellArg os.config.systemd.network.networks."40-wan-cell".networkConfig.DHCP} = ipv4
      test ${lib.escapeShellArg os.config.systemd.services.janus-wwan-cell.serviceConfig.Type} = notify
      grep -F -q 'AT+CGDCONT=1,\"IP\",\"$apn\"' ${connect}
      grep -F -q 'AT*ENAP=1,1' ${connect}
      grep -F -q 'apn=cmnet' ${connect}
      grep -q 'systemd-notify' ${connect}
      grep -q 'sleep infinity' ${connect}
      open_line=$(grep -n 'exec 3<>"$1"' ${connect} | head -1 | cut -d: -f1)
      stty_line=$(grep -n 'stty -F "$1"' ${connect} | head -1 | cut -d: -f1)
      test -n "$open_line"
      test -n "$stty_line"
      test "$open_line" -lt "$stty_line"
      stty_text=$(grep -F 'stty -F "$1"' ${connect} | head -1)
      printf '%s\n' "$stty_text" | grep -F -q ' hupcl '
      if printf '%s\n' "$stty_text" | grep -F -q -- '-hupcl'; then
        echo "wwan dial clears HUPCL" >&2
        exit 1
      fi
      if grep -F -q 'AT*ENAP' ${health}; then
        echo "wwan health dials again" >&2
        exit 1
      fi
      if grep -F -q 'dial=mbm' ${health}; then
        echo "wwan health claims the dial" >&2
        exit 1
      fi
      grep -F -q 'dial=*)' ${health}
      grep -F -q 'dial=down' ${health}
      mods=${lib.escapeShellArg mods}
      printf '%s\n' "mbm modules: $mods" >&2
      printf '%s\n' "$mods" | grep -q cdc_ncm
      printf '%s\n' "$mods" | grep -q cdc_acm
      bash -n ${connect}
      bash -n ${health}
      echo ok > "$out"
    '';
  eval-wwan-mbm-pin = let
    os = mk [
      base
      {
        janus.security.allowInlineSecrets = true;
        janus.hardware.peripherals.lte = {
          class = "wwan";
          match.usbVendorProduct = "413c:818d";
        };
        janus.network.wans.cell = {
          uplink = "lte";
          mode = "wwan";
          wwan.peripheral = "lte";
          wwan.apn = "cmnet";
          wwan.pin = "1234";
        };
      }
    ];
    connect = os.config.systemd.services.janus-wwan-cell.serviceConfig.ExecStart;
  in
    pkgs.runCommand "eval-wwan-mbm-pin" {} ''
      grep -F -q 'AT+CPIN?' ${connect}
      grep -F -q 'AT+CPIN=\"$pin\"' ${connect}
      if grep -F -q 'AT+CPIN="1234"' ${connect}; then
        echo "wwan connect stores the PIN in the AT text" >&2
        exit 1
      fi
      grep -F -q 'line//"$pin"/' ${connect}
      bash -n ${connect}
      echo ok > "$out"
    '';
  eval-wwan-mbm-pin-bad = fail "eval-wwan-mbm-pin-bad" [
    base
    {
      janus.security.allowInlineSecrets = true;
      janus.hardware.peripherals.lte = {
        class = "wwan";
        match.usbVendorProduct = "413c:818d";
      };
      janus.network.wans.cell = {
        uplink = "lte";
        mode = "wwan";
        wwan.peripheral = "lte";
        wwan.pin = "12ab";
      };
    }
  ];
  eval-wwan-auth = fail "eval-wwan-auth" [
    base
    {
      janus.hardware.peripherals.lte = {
        class = "wwan";
        match.usbVendorProduct = "2c7c:0125";
      };
      janus.network.wans.cell = {
        uplink = "lte";
        mode = "wwan";
        wwan.peripheral = "lte";
        wwan.auth = "pap";
      };
    }
  ];
  eval-wwan-qmi-pin = let
    os = mk [
      base
      {
        janus.security.allowInlineSecrets = true;
        janus.hardware.peripherals.lte = {
          class = "wwan";
          match.usbVendorProduct = "2c7c:0125";
        };
        janus.network.wans.cell = {
          uplink = "lte";
          mode = "wwan";
          wwan.peripheral = "lte";
          wwan.apn = "cmnet";
          wwan.pin = "1234";
        };
      }
    ];
    connect = os.config.systemd.services.janus-wwan-cell.serviceConfig.ExecStart;
  in
    pkgs.runCommand "eval-wwan-qmi-pin" {} ''
      grep -F -q -- '--uim-get-card-status' ${connect}
      grep -F -q "PIN1 state: 'enabled-not-verified'" ${connect}
      grep -F -q -- '--uim-verify-pin="PIN1,$pin"' ${connect}
      if grep -F -q '*enabled-not-verified*' ${connect}; then
        echo "qmi pin matches every enabled-not-verified line" >&2
        exit 1
      fi
      if grep -F -q '"$card" >>' ${connect}; then
        echo "qmi pin copies the card status" >&2
        exit 1
      fi
      if grep -F -q 'PIN1,1234' ${connect}; then
        echo "qmi connect stores the PIN in the verify argument" >&2
        exit 1
      fi
      bash -n ${connect}
      echo ok > "$out"
    '';
  eval-wwan-mbm-apn = fail "eval-wwan-mbm-apn" [
    base
    {
      janus.hardware.peripherals.lte = {
        class = "wwan";
        match.usbVendorProduct = "413c:818d";
      };
      janus.network.wans.cell = {
        uplink = "lte";
        mode = "wwan";
        wwan.peripheral = "lte";
        wwan.apn = "in'ternet";
      };
    }
  ];
  eval-wwan-ec20-r1 = let
    os = mk [
      base
      {
        janus.hardware.peripherals.lte = {
          class = "wwan";
          match.usbVendorProduct = "05c6:9215";
        };
        janus.network.wans.cell = {
          uplink = "lte";
          mode = "wwan";
          wwan.peripheral = "lte";
          wwan.apn = "cmnet";
        };
      }
    ];
    connect = os.config.systemd.services.janus-wwan-cell.serviceConfig.ExecStart;
    mods = lib.concatStringsSep " " os.config.boot.kernelModules;
  in
    pkgs.runCommand "eval-wwan-ec20-r1" {} ''
      test ${lib.escapeShellArg os.config.systemd.services.janus-wwan-cell.serviceConfig.Type} = oneshot
      grep -q wds-start-network ${connect}
      if grep -F -q 'AT*ENAP' ${connect}; then
        echo "ec20 r1 uses the ericsson dial" >&2
        exit 1
      fi
      mods=${lib.escapeShellArg mods}
      printf '%s\n' "ec20 modules: $mods" >&2
      printf '%s\n' "$mods" | grep -q qmi_wwan
      printf '%s\n' "$mods" | grep -q qcserial
      bash -n ${connect}
      echo ok > "$out"
    '';
  eval-wwan-ec600n = fail "eval-wwan-ec600n" [
    base
    {
      janus.hardware.peripherals.lte = {
        class = "wwan";
        match.usbVendorProduct = "2c7c:6001";
      };
    }
  ];
  eval-wwan-ec600n-6002 = fail "eval-wwan-ec600n-6002" [
    base
    {
      janus.hardware.peripherals.lte = {
        class = "wwan";
        match.usbVendorProduct = "2c7c:6002";
      };
    }
  ];
  eval-remote = let
    os = mk [
      base
      {
        janus.remoteAccess.tailscale.enable = true;
        janus.remoteAccess.tailscale.authKeyFile = "/var/lib/janus/secrets/tailscale-authkey";
        janus.remoteAccess.wireguard.uplink = {
          privateKeyFile = "/var/lib/janus/secrets/wg";
          address = "10.9.0.2/32";
          peer.publicKey = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa=";
          peer.endpoint = "203.0.113.8:51820";
          peer.allowedIPs = ["0.0.0.0/0"];
          via = "tunnel";
        };
      }
    ];
    ifaces = lib.concatStringsSep " " os.config.janus.firewall.zones.mgmt.interfaces;
  in
    pkgs.runCommand "eval-remote" {} ''
      test ${
        if os.config.services.tailscale.enable
        then "yes"
        else "no"
      } = yes
      test ${lib.escapeShellArg os.config.services.tailscale.useRoutingFeatures} = none
      test ${lib.escapeShellArg (toString os.config.networking.wireguard.interfaces.wg-uplink.fwMark)} = 74
      echo ${lib.escapeShellArg ifaces} | grep -q tailscale0
      echo ${lib.escapeShellArg ifaces} | grep -q wg-uplink
      test ${lib.escapeShellArg (lib.concatStringsSep "," (lib.attrNames os.config.janus.firewall.zones))} = lan,mgmt,wan
      test ${lib.escapeShellArg os.config.janus.firewall.zones.mgmt.input} = ssh
      test ${lib.escapeShellArg os.config.janus.firewall.zones.lan.input} = drop
      echo ok > "$out"
    '';
  eval-tailscale-key = fail "eval-tailscale-key" [
    base
    {janus.remoteAccess.tailscale.enable = true;}
  ];
  eval-tailscale-sops = let
    os = mk [
      base
      {
        sops.secrets.tailscale-eval.sopsFile = ./fixtures/sops-placeholder;
        janus.remoteAccess.tailscale = {
          enable = true;
          authKeySecret = "tailscale-eval";
        };
      }
    ];
    requires = os.config.systemd.services.tailscaled.requires or [];
  in
    pkgs.runCommand "eval-tailscale-sops" {} ''
      test ${lib.escapeShellArg os.config.services.tailscale.authKeyFile} = ${lib.escapeShellArg os.config.sops.secrets.tailscale-eval.path}
      test ${lib.escapeShellArg os.config.sops.secrets.tailscale-eval.key} = value
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " requires)} | grep -q sops-install-secrets.service
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " (os.config.systemd.services.janus-tailscale-auth.requiredBy or []))} | grep -q tailscaled.service
      echo ok > "$out"
    '';
  eval-wan-policy = let
    os = mk [
      base
      {
        janus.network.wans.main = {
          uplink = "wan";
          mode = "dhcp";
        };
      }
    ];
    script = os.config.systemd.services.janus-wan-policy.serviceConfig.ExecStart;
    policyAfter = os.config.systemd.services.janus-wan-policy.after or [];
    ipStub = pkgs.writeShellScript "wan-policy-ip-stub" ''
      printf '%s\n' "$*" >> "$JANUS_IP_LOG"
      if [ -n "''${JANUS_IP_FAIL:-}" ]; then
        exit 1
      fi
      case "$1 $2 $3" in
        "-4 -o addr")
          if [ -n "''${JANUS_IP_NOADDR:-}" ]; then
            exit 0
          fi
          if [ -n "''${JANUS_IP_ONEADDR:-}" ]; then
            printf '%s\n' "2: eth0 inet 10.0.0.2/24 scope global"
            exit 0
          fi
          printf '%s\n' "2: eth0 inet 10.0.0.2/24 scope global" "2: eth0 inet 10.0.0.3/24 scope global"
          ;;
        "-6 -o addr")
          if [ -n "''${JANUS_IP_ULA:-}" ]; then
            printf '%s\n' "2: eth0 inet6 fd00::2/64 scope global" "2: eth0 inet6 fe80::1/64 scope link"
          elif [ -n "''${JANUS_IP_NOTGUA:-}" ]; then
            printf '%s\n' "2: eth0 inet6 2::1/64 scope global" "2: eth0 inet6 200::1/64 scope global" "2: eth0 inet6 3::1/64 scope global" "2: eth0 inet6 fe80::1/64 scope link"
          elif [ -n "''${JANUS_IP_V6:-}" ]; then
            printf '%s\n' "2: eth0 inet6 2001:db8::2/64 scope global" "2: eth0 inet6 fe80::1/64 scope link"
          fi
          ;;
        "-6 route show")
          case " $* " in
            *" proto kernel "*)
              if [ -n "''${JANUS_IP_V6:-}" ]; then
                printf '%s\n' "2001:db8::/64 dev eth0 proto kernel metric 256 pref medium"
              fi
              ;;
            *" default "*)
              if [ -n "''${JANUS_IP_V6:-}" ]; then
                printf '%s\n' "default via fe80::1 dev eth0"
              fi
              ;;
          esac
          ;;
        "-4 route show")
          case " $* " in
            *" proto kernel scope link "*)
              if [ -n "''${JANUS_IP_NOADDR:-}" ]; then
                exit 0
              fi
              if [ -n "''${JANUS_IP_PREFIX:-}" ]; then
                printf '%s\n' "$JANUS_IP_PREFIX proto kernel scope link src 10.0.0.2"
              else
                printf '%s\n' "10.0.0.0/24 proto kernel scope link src 10.0.0.2"
              fi
              ;;
            *" table "*)
              if [ -n "''${JANUS_IP_STALE:-}" ]; then
                printf '%s\n' "10.0.0.0/24 dev eth0" "192.168.9.0/24 dev eth0" "default via 10.0.0.1 dev eth0" "224.0.0.0/4 dev eth0 scope link"
              elif [ -n "''${JANUS_IP_PREFIX:-}" ]; then
                printf '%s\n' "10.0.0.0/24 dev eth0" "$JANUS_IP_PREFIX dev eth0" "default via 10.0.0.1 dev eth0"
              else
                printf '%s\n' "10.0.0.0/24 dev eth0" "default via 10.0.0.1 dev eth0" "224.0.0.0/4 dev eth0 scope link"
              fi
              ;;
            *)
              if [ -n "''${JANUS_IP_ONLINK:-}" ]; then
                printf '%s\n' "default dev eth0 scope link"
              else
                printf '%s\n' "default via 10.0.0.1 dev eth0"
              fi
              ;;
          esac
          ;;
        "rule del from" | "-6 rule del")
          exit 1
          ;;
        "rule add from" | "route replace default" | "route replace "* | "route del "* | "-6 rule add" | "-6 route replace" | "-6 route del")
          ;;
        *)
          echo "unexpected ip: $*" >&2
          exit 1
          ;;
      esac
    '';
  in
    pkgs.runCommand "eval-wan-policy" {} ''
      set -eu
      test ${toString os.config.boot.kernel.sysctl."net.ipv4.conf.all.ignore_routes_with_linkdown"} = 1
      test ${toString os.config.boot.kernel.sysctl."net.ipv4.conf.default.ignore_routes_with_linkdown"} = 1
      test ${toString os.config.boot.kernel.sysctl."net.ipv6.conf.all.ignore_routes_with_linkdown"} = 1
      test ${toString os.config.boot.kernel.sysctl."net.ipv6.conf.default.ignore_routes_with_linkdown"} = 1
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep "\n" policyAfter)} | grep -qx systemd-networkd.service
      if printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep "\n" policyAfter)} | grep -qx network-online.target; then
        echo "wan policy waits for network-online" >&2
        exit 1
      fi
      test ${
        if os.config.systemd.network.wait-online.anyInterface
        then "yes"
        else "no"
      } = no
      test ${lib.escapeShellArg (os.config.systemd.network.networks."40-wan-main".linkConfig.RequiredForOnline or "yes")} = yes
      grep -q '/bin/ip ' ${script}
      grep -q '/bin/awk ' ${script}
      grep -q 'set -euo pipefail' ${script}
      grep -q 'while read -r cidr' ${script}
      if grep -q ' metric ' ${script}; then
        echo "dhcp policy installs a metric route" >&2
        exit 1
      fi
      if grep '/bin/ip route del default' ${script} | grep -v ' table '; then
        echo "dhcp policy deletes an IPv4 default route outside the WAN table" >&2
        exit 1
      fi
      if grep -E '(^|[^/[:alnum:]])ip -4' ${script}; then
        echo "janus-wan-policy calls ip from PATH" >&2
        exit 1
      fi
      if grep -E '(^|[^/[:alnum:]])awk ' ${script}; then
        echo "janus-wan-policy calls awk from PATH" >&2
        exit 1
      fi
      ip=$(grep -o '/nix/store/[^ ]*/bin/ip' ${script} | head -1)
      awk=$(grep -o '/nix/store/[^ ]*/bin/awk' ${script} | head -1)
      networkctl=$(grep -o '/nix/store/[^ ]*/bin/networkctl' ${script} | head -1)
      test -x "$ip"
      test -x "$awk"
      test -n "$networkctl"
      root=$TMPDIR/wan-policy
      mkdir -p "$root/sys/class/net/eth0" "$root/bin" "$root/leases"
      printf '9\n' > "$root/sys/class/net/eth0/ifindex"
      printf 'DNS=1.1.1.1\nDNS=9.9.9.9\n' > "$root/leases/9"
      printf '%s\n' '#!/bin/sh' 'exit 1' > "$root/bin/networkctl"
      chmod +x "$root/bin/networkctl"
      sed -e "s|$ip|${ipStub}|g" -e "s|$networkctl|$root/bin/networkctl|g" -e "s|/run/janus|$root/run|g" -e "s|/sys/class/net|$root/sys/class/net|g" -e "s|/run/systemd/netif/leases|$root/leases|g" ${script} > "$root/policy"
      chmod +x "$root/policy"
      export JANUS_IP_LOG=$root/ip.log
      if JANUS_IP_FAIL=1 "$root/policy"; then
        echo "a failed ip was treated as success" >&2
        exit 1
      fi
      : > "$JANUS_IP_LOG"
      unset JANUS_IP_FAIL
      "$root/policy"
      adds=$(grep -c 'rule add from ' "$JANUS_IP_LOG")
      test "$adds" = 2
      grep -q 'rule add from 10.0.0.2 ' "$JANUS_IP_LOG"
      grep -q 'rule add from 10.0.0.3 ' "$JANUS_IP_LOG"
      : > "$JANUS_IP_LOG"
      JANUS_IP_ONEADDR=1 "$root/policy"
      grep -q 'rule add from 10.0.0.2 ' "$JANUS_IP_LOG"
      grep -q 'rule del from 10.0.0.3 ' "$JANUS_IP_LOG"
      if grep -q 'rule add from 10.0.0.3 ' "$JANUS_IP_LOG"; then
        echo "a departed WAN address kept its from-address rule" >&2
        exit 1
      fi
      unset JANUS_IP_ONEADDR
      "$root/policy"
      grep -q 'route replace default via 10.0.0.1 ' "$JANUS_IP_LOG"
      grep -q 'route replace 10.0.0.0/24 dev eth0 table ' "$JANUS_IP_LOG"
      grep -q 'proto kernel scope link' ${script}
      grep -q 'grep -qxF' ${script}
      : > "$JANUS_IP_LOG"
      JANUS_IP_STALE=1 "$root/policy"
      grep -q 'route replace 10.0.0.0/24 dev eth0 table ' "$JANUS_IP_LOG"
      if grep -q 'route del 192.168.9.0/24' "$JANUS_IP_LOG"; then
        echo "a WAN table route this script did not copy was removed" >&2
        exit 1
      fi
      if grep -q '^route del default' "$JANUS_IP_LOG" || grep -q 'route del 224.0.0.0/4' "$JANUS_IP_LOG"; then
        echo "a default or multicast route was removed from the WAN table" >&2
        exit 1
      fi
      unset JANUS_IP_STALE
      : > "$JANUS_IP_LOG"
      JANUS_IP_PREFIX=192.168.9.0/24 "$root/policy"
      grep -q 'route replace 192.168.9.0/24 dev eth0 table ' "$JANUS_IP_LOG"
      grep -q 'route del 10.0.0.0/24 dev eth0 table ' "$JANUS_IP_LOG"
      unset JANUS_IP_PREFIX
      grep -qx '1.1.1.1' "$root/run/wan/main/dns"
      grep -qx '9.9.9.9' "$root/run/wan/main/dns"
      rm -f "$root/leases/9"
      "$root/policy"
      grep -qx '1.1.1.1' "$root/run/wan/main/dns"
      grep -qx '9.9.9.9' "$root/run/wan/main/dns"
      test "$(tr -d '\n' < "$root/run/wan/main/iface")" = eth0
      printf 'up\n' > "$root/sys/class/net/eth0/operstate"
      "$root/policy"
      stamp=$(cat "$root/run/wan/main/up-since")
      echo "$stamp" | grep -Eq '^[0-9]+$'
      sleep 1
      "$root/policy"
      test "$(cat "$root/run/wan/main/up-since")" = "$stamp"
      printf 'down\n' > "$root/sys/class/net/eth0/operstate"
      "$root/policy"
      test ! -e "$root/run/wan/main/up-since"
      printf 'unknown\n' > "$root/sys/class/net/eth0/operstate"
      "$root/policy"
      echo "$(cat "$root/run/wan/main/up-since")" | grep -Eq '^[0-9]+$'
      JANUS_IP_NOADDR=1 "$root/policy"
      test ! -e "$root/run/wan/main/up-since"
      unset JANUS_IP_NOADDR
      : > "$JANUS_IP_LOG"
      JANUS_IP_ONLINK=1 "$root/policy"
      grep -q 'route replace default dev eth0 table ' "$JANUS_IP_LOG"
      if grep -q 'route replace default via ' "$JANUS_IP_LOG"; then
        echo "a point-to-point default route was installed with via" >&2
        exit 1
      fi
      unset JANUS_IP_ONLINK
      : > "$JANUS_IP_LOG"
      JANUS_IP_V6=1 "$root/policy"
      grep -q -- '-6 rule add from 2001:db8::2 ' "$JANUS_IP_LOG"
      grep -q -- '-6 route replace 2001:db8::/64 dev eth0 table ' "$JANUS_IP_LOG"
      grep -q -- '-6 route replace default via fe80::1 dev eth0 table ' "$JANUS_IP_LOG"
      if grep -q -- '-6 rule add from fe80::1 ' "$JANUS_IP_LOG"; then
        echo "a link-local WAN address took a from-address rule" >&2
        exit 1
      fi
      unset JANUS_IP_V6
      : > "$JANUS_IP_LOG"
      JANUS_IP_ULA=1 "$root/policy"
      if grep -q -- '-6 rule add from fd00::2 ' "$JANUS_IP_LOG"; then
        echo "a unique-local WAN address took a from-address rule" >&2
        exit 1
      fi
      grep -q -- '-6 rule del from 2001:db8::2 ' "$JANUS_IP_LOG"
      unset JANUS_IP_ULA
      : > "$JANUS_IP_LOG"
      JANUS_IP_V6=1 "$root/policy"
      grep -q -- '-6 rule add from 2001:db8::2 ' "$JANUS_IP_LOG"
      unset JANUS_IP_V6
      : > "$JANUS_IP_LOG"
      JANUS_IP_NOTGUA=1 "$root/policy"
      if grep -q -- '-6 rule add from 2::1 ' "$JANUS_IP_LOG" || grep -q -- '-6 rule add from 200::1 ' "$JANUS_IP_LOG" || grep -q -- '-6 rule add from 3::1 ' "$JANUS_IP_LOG"; then
        echo "an IPv6 address outside 2000::/3 took a from-address rule" >&2
        exit 1
      fi
      grep -q -- '-6 rule del from 2001:db8::2 ' "$JANUS_IP_LOG"
      unset JANUS_IP_NOTGUA
      : > "$JANUS_IP_LOG"
      JANUS_IP_V6=1 "$root/policy"
      grep -q -- '-6 rule add from 2001:db8::2 ' "$JANUS_IP_LOG"
      printf '1\n' > "$root/run/wan/main/up-since"
      : > "$JANUS_IP_LOG"
      rm -rf "$root/sys/class/net/eth0"
      "$root/policy"
      test ! -e "$root/run/wan/main/up-since"
      grep -q 'route del 10.0.0.0/24 dev eth0 table ' "$JANUS_IP_LOG"
      grep -q 'route del default dev eth0 table ' "$JANUS_IP_LOG"
      grep -q -- '-6 route del default dev eth0 table ' "$JANUS_IP_LOG"
      grep -q 'rule del from 10.0.0.2 ' "$JANUS_IP_LOG"
      grep -q 'rule del from 10.0.0.3 ' "$JANUS_IP_LOG"
      grep -q -- '-6 route del 2001:db8::/64 dev eth0 table ' "$JANUS_IP_LOG"
      grep -q -- '-6 rule del from 2001:db8::2 ' "$JANUS_IP_LOG"
      grep -qx '1.1.1.1' "$root/run/wan/main/dns"
      filter='[.. | objects | .DNS? | arrays | .[]? | objects | .AddressString // empty | select(length > 0)] | reduce .[] as $s ([]; if index($s) then . else . + [$s] end) | join(" ")'
      grep -F -q "$filter" ${script}
      jqbin=$(grep -o '/nix/store/[^ ]*/bin/jq' ${script} | head -1)
      printf '%s\n' '{"Name":"eth0","DNS":[{"Address":[8,8,8,8],"AddressString":"8.8.8.8"},{"Address":[1,1,1,1],"AddressString":"1.1.1.1"}],"Nexthop":{"Gateway":[{"AddressString":"10.0.0.1"}]}}' > "$root/net.json"
      test "$("$jqbin" -r "$filter" "$root/net.json")" = "8.8.8.8 1.1.1.1"
      printf '%s\n' '{"Link":{"DNS":[{"Address":[9,9,9,9],"AddressString":"9.9.9.9"},{"Address":[1,0,0,1]}]}}' > "$root/nested.json"
      test "$("$jqbin" -r "$filter" "$root/nested.json")" = "9.9.9.9"
      echo ok > "$out"
    '';
  eval-pppoe-default = let
    pppoe = role: extra:
      mk [
        base
        {
          janus.network.wans.wan =
            {
              uplink = "wan";
              mode = "pppoe";
              inherit role;
              pppoe = {
                username = "alice";
                passwordFile = "/var/lib/janus/secrets/pppoe";
              };
            }
            // extra;
        }
      ];
    os = pppoe "default" {};
    backup = pppoe "backup" {};
    iptv = pppoe "iptv" {};
    custom = pppoe "custom" {};
    metric = pppoe "default" {metric = 50;};
    scriptOf = cfg: cfg.config.systemd.services.janus-wan-policy.serviceConfig.ExecStart;
    script = scriptOf os;
    prepOf = cfg: let
      pre = cfg.config.systemd.services.janus-pppoe-wan.serviceConfig.ExecStartPre;
    in
      if builtins.isList pre
      then builtins.head pre
      else pre;
    prep = prepOf os;
    silent = pppoe "default" {
      pppoe = {
        username = "alice";
        passwordFile = "/var/lib/janus/secrets/pppoe";
        lcpEchoInterval = null;
        lcpEchoFailure = null;
      };
    };
    tuned = pppoe "default" {
      pppoe = {
        username = "alice";
        passwordFile = "/var/lib/janus/secrets/pppoe";
        lcpEchoInterval = 30;
        lcpEchoFailure = 4;
      };
    };
    pppFiles = lib.filterAttrs (_: net: (net.matchConfig.Name or "") == "ppp-wan") os.config.systemd.network.networks;
    ipStub = pkgs.writeShellScript "pppoe-policy-ip-stub" ''
      printf '%s\n' "$*" >> "$JANUS_IP_LOG"
      case "$1 $2 $3" in
        "-4 -o addr")
          if [ -n "''${JANUS_IP_NOADDR:-}" ]; then
            exit 0
          fi
          printf '%s\n' "2: ppp-wan inet 100.64.0.2 peer 100.64.0.1/32 scope global"
          ;;
        "-6 -o addr")
          if [ -n "''${JANUS_IP_NOTGUA:-}" ]; then
            printf '%s\n' "2: ppp-wan inet6 2::1/64 scope global"
          elif [ -n "''${JANUS_IP_V6:-}" ]; then
            printf '%s\n' "2: ppp-wan inet6 2001:db8::1/64 scope global"
          fi
          ;;
        "-6 route show")
          case " $* " in
            *" proto kernel "*)
              if [ -n "''${JANUS_IP_V6:-}" ]; then
                printf '%s\n' "2001:db8::/64 dev ppp-wan proto kernel metric 256 pref medium"
              fi
              ;;
          esac
          ;;
        "-4 route show")
          case " $* " in
            *" proto kernel scope link "*)
              if [ -n "''${JANUS_IP_NOADDR:-}" ]; then
                exit 0
              fi
              printf '%s\n' "100.64.0.1 proto kernel scope link src 100.64.0.2"
              ;;
            *" table "*)
              printf '%s\n' "100.64.0.1 dev ppp-wan" "default dev ppp-wan" "224.0.0.0/4 dev ppp-wan scope link"
              ;;
          esac
          ;;
        "rule del from" | "-6 rule del")
          exit 1
          ;;
        "rule add from" | "route replace default" | "route del default" | "route replace "* | "route del "* | "-6 rule add" | "-6 route replace" | "-6 route del")
          ;;
        *)
          echo "unexpected ip: $*" >&2
          exit 1
          ;;
      esac
    '';
  in
    pkgs.runCommand "eval-pppoe-default" {
      nativeBuildInputs = [pkgs.jq];
    } ''
      set -eu
      test ${lib.escapeShellArg os.config.systemd.timers.janus-wan-policy.timerConfig.OnBootSec} = 10s
      test ${lib.escapeShellArg os.config.systemd.timers.janus-wan-policy.timerConfig.OnUnitActiveSec} = 15s
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep "\n" (os.config.systemd.timers.janus-wan-policy.wantedBy or []))} | grep -qx timers.target
      test ${lib.escapeShellArg (os.config.systemd.network.networks."40-wan-parent-wan".linkConfig.RequiredForOnline or "yes")} = yes
      grep -q nodefaultroute ${prep}
      grep -q 'lcp-echo-interval 10' ${prep}
      grep -q 'lcp-echo-failure 5' ${prep}
      if grep -q lcp-echo ${prepOf silent}; then
        echo "null lcp echo was emitted" >&2
        exit 1
      fi
      grep -q 'lcp-echo-interval 30' ${prepOf tuned}
      grep -q 'lcp-echo-failure 4' ${prepOf tuned}
      if grep -q 'lcp-echo-interval 10' ${prepOf tuned}; then
        echo "explicit lcp echo interval was ignored" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg os.config.environment.etc."janus/wans.json".text} > wans.json
      jq -e '.wan.mode == "pppoe" and .wan.role == "default" and .wan.link == "ppp-wan" and .wan.parent == "eth0"' wans.json >/dev/null
      if grep -E '^[[:space:]]*defaultroute$' ${prep}; then
        echo "pppd installs a metric-0 default" >&2
        exit 1
      fi
      test ${toString (builtins.length (lib.attrNames pppFiles))} = 0
      grep -q 'route replace default dev "$iface" metric 100' ${script}
      grep -q 'route replace default dev "$iface" table "$table"' ${script}
      grep -q 'route del default dev "$iface" metric 100' ${script}
      grep -q 'route del default dev "$iface" metric 50' ${script}
      if grep -q '/bin/ip -4 route show default' ${script} || grep -q '/bin/ip -4 route show default' ${scriptOf backup}; then
        echo "pppoe policy copies a leftover default" >&2
        exit 1
      fi
      if grep -q '/bin/ip -6 route show default' ${script} || grep -q '/bin/ip -6 route show default' ${scriptOf backup}; then
        echo "pppoe policy copies a leftover IPv6 default" >&2
        exit 1
      fi
      grep -q 'metric 1100' ${scriptOf backup}
      grep -q 'route del default dev "$iface" metric 50' ${scriptOf backup}
      if grep -q 'metric 100' ${scriptOf backup}; then
        echo "backup pppoe uses the default metric" >&2
        exit 1
      fi
      grep -q 'metric 50' ${scriptOf metric}
      if grep -q 'metric 100' ${scriptOf metric}; then
        echo "explicit pppoe metric was ignored" >&2
        exit 1
      fi
      if grep -q 'metric ' ${scriptOf iptv} || grep -q 'metric ' ${scriptOf custom}; then
        echo "iptv or custom pppoe installs a default" >&2
        exit 1
      fi
      ip=$(grep -o '/nix/store/[^ ]*/bin/ip' ${script} | head -1)
      networkctl=$(grep -o '/nix/store/[^ ]*/bin/networkctl' ${script} | head -1)
      test -x "$ip"
      test -n "$networkctl"
      root=$TMPDIR/pppoe-policy
      mkdir -p "$root/sys/class/net/ppp-wan" "$root/bin"
      printf '%s\n' '#!/bin/sh' 'exit 1' > "$root/bin/networkctl"
      chmod +x "$root/bin/networkctl"
      sed -e "s|$ip|${ipStub}|g" -e "s|$networkctl|$root/bin/networkctl|g" -e "s|/run/janus|$root/run|g" -e "s|/sys/class/net|$root/sys/class/net|g" -e "s|/run/systemd/netif/leases|$root/leases|g" ${script} > "$root/policy"
      chmod +x "$root/policy"
      sed -e "s|$ip|${ipStub}|g" -e "s|$networkctl|$root/bin/networkctl|g" -e "s|/run/janus|$root/run|g" -e "s|/sys/class/net|$root/sys/class/net|g" -e "s|/run/systemd/netif/leases|$root/leases|g" ${scriptOf iptv} > "$root/iptv"
      chmod +x "$root/iptv"
      sed -e "s|$ip|${ipStub}|g" -e "s|$networkctl|$root/bin/networkctl|g" -e "s|/run/janus|$root/run|g" -e "s|/sys/class/net|$root/sys/class/net|g" -e "s|/run/systemd/netif/leases|$root/leases|g" ${scriptOf backup} > "$root/backup"
      chmod +x "$root/backup"
      export JANUS_IP_LOG=$root/ip.log
      : > "$JANUS_IP_LOG"
      printf 'unknown\n' > "$root/sys/class/net/ppp-wan/operstate"
      "$root/policy"
      test "$(grep -c '^route replace default dev ppp-wan metric 100$' "$JANUS_IP_LOG")" = 1
      test "$(grep -c '^route replace default dev ppp-wan table 100$' "$JANUS_IP_LOG")" = 1
      if grep -q ' via ' "$JANUS_IP_LOG" || grep -q 'route show default' "$JANUS_IP_LOG"; then
        echo "pppoe default was installed with via" >&2
        exit 1
      fi
      grep -q 'route replace 100.64.0.1 dev ppp-wan table 100' "$JANUS_IP_LOG"
      : > "$JANUS_IP_LOG"
      "$root/policy"
      test "$(grep -c '^route replace default dev ppp-wan metric 100$' "$JANUS_IP_LOG")" = 1
      test "$(grep -c '^route replace default dev ppp-wan table 100$' "$JANUS_IP_LOG")" = 1
      : > "$JANUS_IP_LOG"
      printf 'down\n' > "$root/sys/class/net/ppp-wan/operstate"
      "$root/policy"
      test "$(grep -c '^route replace default dev ppp-wan metric 100$' "$JANUS_IP_LOG")" = 1
      test "$(grep -c '^route replace default dev ppp-wan table 100$' "$JANUS_IP_LOG")" = 1
      if grep -q '^route del default' "$JANUS_IP_LOG" || grep -q 'route show default' "$JANUS_IP_LOG"; then
        echo "an addressed down pppoe session lost its default" >&2
        exit 1
      fi
      : > "$JANUS_IP_LOG"
      JANUS_IP_NOADDR=1 "$root/policy"
      test "$(grep -c '^route del default dev ppp-wan metric 100$' "$JANUS_IP_LOG")" = 1
      test "$(grep -c '^route del default dev ppp-wan metric 50$' "$JANUS_IP_LOG")" = 1
      test "$(grep -c '^route del default dev ppp-wan table 100$' "$JANUS_IP_LOG")" = 1
      if grep -q '^route replace default' "$JANUS_IP_LOG" || grep -q 'route show default' "$JANUS_IP_LOG"; then
        echo "a down pppoe session kept its default" >&2
        exit 1
      fi
      : > "$JANUS_IP_LOG"
      printf 'up\n' > "$root/sys/class/net/ppp-wan/operstate"
      JANUS_IP_NOADDR=1 "$root/policy"
      test "$(grep -c '^route del default dev ppp-wan metric 100$' "$JANUS_IP_LOG")" = 1
      test "$(grep -c '^route del default dev ppp-wan metric 50$' "$JANUS_IP_LOG")" = 1
      test "$(grep -c '^route del default dev ppp-wan table 100$' "$JANUS_IP_LOG")" = 1
      if grep -q '^route replace default' "$JANUS_IP_LOG" || grep -q 'route show default' "$JANUS_IP_LOG"; then
        echo "operstate up without an address installed a default" >&2
        exit 1
      fi
      : > "$JANUS_IP_LOG"
      printf 'unknown\n' > "$root/sys/class/net/ppp-wan/operstate"
      JANUS_IP_NOADDR=1 JANUS_IP_V6=1 "$root/policy"
      test "$(grep -c '^route del default dev ppp-wan metric 100$' "$JANUS_IP_LOG")" = 1
      test "$(grep -c '^route del default dev ppp-wan metric 50$' "$JANUS_IP_LOG")" = 1
      test "$(grep -c '^route del default dev ppp-wan table 100$' "$JANUS_IP_LOG")" = 1
      grep -q -- '-6 rule add from 2001:db8::1 ' "$JANUS_IP_LOG"
      grep -q -- '-6 route replace 2001:db8::/64 dev ppp-wan table 100' "$JANUS_IP_LOG"
      grep -q -- '-6 route replace default dev ppp-wan table 100' "$JANUS_IP_LOG"
      if grep -q '^route replace default' "$JANUS_IP_LOG" || grep -q 'route show default' "$JANUS_IP_LOG"; then
        echo "pppoe with only ipv6 installed an ipv4 default" >&2
        exit 1
      fi
      unset JANUS_IP_V6
      : > "$JANUS_IP_LOG"
      JANUS_IP_NOADDR=1 JANUS_IP_NOTGUA=1 "$root/policy"
      if grep -q -- '-6 rule add from 2::1 ' "$JANUS_IP_LOG"; then
        echo "an IPv6 address outside 2000::/3 took a from-address rule" >&2
        exit 1
      fi
      grep -q -- '-6 rule del from 2001:db8::1 ' "$JANUS_IP_LOG"
      grep -q -- '-6 route del default dev ppp-wan table 100' "$JANUS_IP_LOG"
      if grep -q -- '-6 route replace default dev ppp-wan table 100' "$JANUS_IP_LOG"; then
        echo "pppoe treated an address outside 2000::/3 as a global IPv6 address" >&2
        exit 1
      fi
      unset JANUS_IP_NOADDR
      unset JANUS_IP_NOTGUA
      : > "$JANUS_IP_LOG"
      "$root/backup"
      test "$(grep -c '^route replace default dev ppp-wan metric 1100$' "$JANUS_IP_LOG")" = 1
      test "$(grep -c '^route replace default dev ppp-wan table 100$' "$JANUS_IP_LOG")" = 1
      if grep -q ' via ' "$JANUS_IP_LOG" || grep -q 'route show default' "$JANUS_IP_LOG"; then
        echo "backup pppoe copied a default" >&2
        exit 1
      fi
      : > "$JANUS_IP_LOG"
      JANUS_IP_NOADDR=1 "$root/backup"
      test "$(grep -c '^route del default dev ppp-wan metric 1100$' "$JANUS_IP_LOG")" = 1
      test "$(grep -c '^route del default dev ppp-wan metric 50$' "$JANUS_IP_LOG")" = 1
      if grep -q '^route replace default' "$JANUS_IP_LOG"; then
        echo "backup pppoe without an address installed a default" >&2
        exit 1
      fi
      unset JANUS_IP_NOADDR
      "$root/policy"
      : > "$JANUS_IP_LOG"
      rm -rf "$root/sys/class/net/ppp-wan"
      "$root/policy"
      if grep -q 'route replace' "$JANUS_IP_LOG"; then
        echo "a missing pppoe device was given a route" >&2
        exit 1
      fi
      grep -q 'route del 100.64.0.1 dev ppp-wan table 100' "$JANUS_IP_LOG"
      grep -q 'route del default dev ppp-wan table 100' "$JANUS_IP_LOG"
      grep -q 'rule del from 100.64.0.2 ' "$JANUS_IP_LOG"
      mkdir -p "$root/sys/class/net/ppp-wan"
      printf 'unknown\n' > "$root/sys/class/net/ppp-wan/operstate"
      : > "$JANUS_IP_LOG"
      "$root/policy"
      test "$(grep -c '^route replace default dev ppp-wan metric 100$' "$JANUS_IP_LOG")" = 1
      test "$(grep -c '^route replace default dev ppp-wan table 100$' "$JANUS_IP_LOG")" = 1
      : > "$JANUS_IP_LOG"
      "$root/iptv"
      if grep -q '^route replace default' "$JANUS_IP_LOG" || grep -q '^route del default' "$JANUS_IP_LOG"; then
        echo "iptv pppoe installed a default" >&2
        exit 1
      fi
      grep -q 'route replace 100.64.0.1 dev ppp-wan table 100' "$JANUS_IP_LOG"
      echo ok > "$out"
    '';
  eval-backup-health = let
    os = mk [
      base
      {
        janus.network.wans.main = {
          uplink = "wan";
          mode = "dhcp";
        };
        janus.network.wans.spare = {
          uplink = "lan";
          mode = "dhcp";
          role = "backup";
        };
      }
    ];
    script = os.config.systemd.services.janus-wan-health.serviceConfig.ExecStart;
    ipStub = pkgs.writeShellScript "wan-health-ip-stub" ''
      printf '%s\n' "$*" >> "$JANUS_IP_LOG"
      case "$1 $2 $3" in
        "-4 route show")
          if [ "$4" = dev ] && [ "$5" = eth0 ] && [ -n "''${JANUS_HEALTH_LINKDOWN:-}" ]; then
            printf '%s\n' "default via 10.0.0.1 dev eth0 proto dhcp metric 100 linkdown"
          elif [ -n "''${JANUS_HEALTH_ONLINK:-}" ]; then
            printf '%s\n' "default dev eth1 scope link metric 1100"
          else
            printf '%s\n' "default via 10.1.1.1 dev eth1 proto dhcp metric 1100"
          fi
          ;;
        "route del default" | "route replace default")
          ;;
        *)
          echo "unexpected ip: $*" >&2
          exit 1
          ;;
      esac
    '';
  in
    pkgs.runCommand "eval-backup-health" {} ''
      test ${
        if os.config.systemd.timers.janus-wan-health.enable or false
        then "yes"
        else "no"
      } = yes
      echo ${lib.escapeShellArg (lib.concatStringsSep " " os.config.janus.network.wans.spare.healthCheck.targets)} | grep -q 1.1.1.1
      grep -q 'iface=eth0' ${script}
      grep -q 'bif=eth1' ${script}
      grep -q 'role=default' ${script}
      grep -q 'healthy=' ${script}
      grep -q 'route replace default dev "$bif" metric 50' ${script}
      grep -q 'route replace default via "$gw" dev "$bif" metric 50' ${script}
      grep -q 'linkdown' ${script}
      grep -q '/sys/class/net/$iface/carrier' ${script}
      if grep -q 'print $3' ${script}; then
        echo "backup health treats field 3 as a gateway" >&2
        exit 1
      fi
      ip=$(grep -o '/nix/store/[^ ]*/bin/ip' ${script} | head -1)
      ping=$(grep -o '/nix/store/[^ ]*/bin/ping' ${script} | head -1)
      test -x "$ip"
      test -x "$ping"
      root=$TMPDIR/wan-health
      mkdir -p "$root/wan/main" "$root/bin"
      printf '%s\n' '#!/bin/sh' 'exit 1' > "$root/bin/ping"
      chmod +x "$root/bin/ping"
      sed -e "s|$ip|${ipStub}|g" -e "s|$ping|$root/bin/ping|g" -e "s|/run/janus|$root|g" -e "s|/sys/class/net|$root/sys/class/net|g" ${script} > "$root/health"
      chmod +x "$root/health"
      printf '2\n' > "$root/wan/main/fails"
      export JANUS_IP_LOG=$root/ip.log
      : > "$JANUS_IP_LOG"
      JANUS_HEALTH_ONLINK=1 "$root/health"
      grep -qx 'route replace default dev eth1 metric 50' "$JANUS_IP_LOG"
      if grep -q ' via ' "$JANUS_IP_LOG"; then
        echo "on-link backup was promoted with via" >&2
        exit 1
      fi
      : > "$JANUS_IP_LOG"
      unset JANUS_HEALTH_ONLINK
      "$root/health"
      grep -qx 'route replace default via 10.1.1.1 dev eth1 metric 50' "$JANUS_IP_LOG"
      if grep -qx 'route replace default dev eth1 metric 50' "$JANUS_IP_LOG"; then
        echo "a via backup was promoted on-link" >&2
        exit 1
      fi
      printf '2\n' > "$root/wan/main/fails"
      mkdir -p "$root/sys/class/net/eth0"
      : > "$JANUS_IP_LOG"
      JANUS_HEALTH_LINKDOWN=1 "$root/health"
      if grep -q 'route replace' "$JANUS_IP_LOG"; then
        echo "a linkdown default installed metric 50" >&2
        exit 1
      fi
      grep -qx 'route del default dev eth1 metric 50' "$JANUS_IP_LOG"
      test "$(cat "$root/wan/main/fails")" = 0
      unset JANUS_HEALTH_LINKDOWN
      printf '0\n' > "$root/sys/class/net/eth0/carrier"
      printf '2\n' > "$root/wan/main/fails"
      : > "$JANUS_IP_LOG"
      "$root/health"
      if grep -q 'route replace' "$JANUS_IP_LOG"; then
        echo "a carrier-down default installed metric 50" >&2
        exit 1
      fi
      grep -qx 'route del default dev eth1 metric 50' "$JANUS_IP_LOG"
      test "$(cat "$root/wan/main/fails")" = 0
      rm -f "$root/sys/class/net/eth0/carrier"
      : > "$JANUS_IP_LOG"
      "$root/health"
      if grep -q 'route replace' "$JANUS_IP_LOG"; then
        echo "one probe after carrier returned installed metric 50" >&2
        exit 1
      fi
      test "$(cat "$root/wan/main/fails")" = 1
      echo ok > "$out"
    '';
  eval-groups-explicit = let
    os = mk [
      base
      {
        janus.proxy = {
          enable = true;
          defaultTarget = {
            protocol = "vless";
          };
          nodes.demo = {
            protocol = "vless";
            server = "203.0.113.10";
            port = 443;
            vless.uuid = "b831381d-6324-4d53-ad4f-8cda48b30811";
          };
          subscriptions.vendor = {
            urlSecret = "subscription/vendor";
          };
        };
        sops.secrets."subscription/vendor".sopsFile = ./fixtures/sops-placeholder;
        janus.network.lans.home = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
          proxy.defaultTarget = {
            protocol = "vless";
          };
          proxy.rules = [
            {
              match.domains = ["example.com"];
              labels.protocol = "vless";
            }
          ];
        };
      }
    ];
    engine = os.config.system.build.janusEngineConfig;
    model = os.config.environment.etc."janus/proxy-model.json".source;
  in
    pkgs.runCommand "eval-groups-explicit" {
      nativeBuildInputs = [pkgs.sing-box pkgs.jq];
    } ''
      sing-box check -c ${engine}
      jq -e 'has("groups") | not' ${model} >/dev/null
      jq -e '.subscriptionNames == ["vendor"]' ${model} >/dev/null
      if jq -e 'any(.outbounds[]; .tag == "Auto" or (.tag | startswith("sub:")))' ${engine} >/dev/null; then
        echo "a selector still rendered a group tag" >&2
        exit 1
      fi
      jq -e 'any(.dns.servers[]; .detour != null and (.detour | startswith("sel-")))' ${engine} >/dev/null
      jq -e 'any(.outbounds[]; .type == "urltest" and (.tag | startswith("sel-")) and (.outbounds | index("demo")))' ${engine} >/dev/null
      echo ok > "$out"
    '';
  eval-groups-named-auto = let
    os = mk [
      base
      {
        janus.proxy = {
          enable = true;
          nodes.demo = {
            protocol = "vless";
            server = "203.0.113.10";
            port = 443;
            vless.uuid = "b831381d-6324-4d53-ad4f-8cda48b30811";
          };
        };
      }
    ];
    engine = os.config.system.build.janusEngineConfig;
  in
    pkgs.runCommand "eval-groups-named-auto" {
      nativeBuildInputs = [pkgs.sing-box pkgs.jq];
    } ''
      sing-box check -c ${engine}
      if jq -e 'any(.outbounds[]; .tag == "Auto")' ${engine} >/dev/null; then
        echo "the default selector is still named Auto" >&2
        exit 1
      fi
      jq -e 'any(.outbounds[]; .type == "urltest" and (.tag | startswith("sel-")))' ${engine} >/dev/null
      echo ok > "$out"
    '';
  eval-groups-xray-empty = let
    os = mk [
      base
      {
        janus.security.allowInlineSecrets = true;
        janus.proxy = {
          enable = true;
          engine = "xray";
          nodes.demo = {
            protocol = "trojan";
            server = "203.0.113.10";
            port = 443;
            trojan.password = "janus-build-check";
          };
          labels.region.type = "region";
          defaultTarget = "direct";
          rules = [
            {
              match.domains = ["empty.example"];
              labels.region = "zz";
            }
          ];
        };
      }
    ];
    engine = os.config.system.build.janusEngineConfig;
  in
    pkgs.runCommand "eval-groups-xray-empty" {
      nativeBuildInputs = [pkgs.jq pkgs.xray];
    } ''
      xray run -test -c ${engine}
      jq -e 'any(.routing.rules[]; ((.domain // []) | index("full:empty.example")) and .outboundTag == "direct")' ${engine} >/dev/null
      if jq -e 'any(.routing.balancers[]; .selector == ["direct"])' ${engine} >/dev/null; then
        echo "an empty selector became a balancer" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-latency-interval = let
    plain = mk [
      base
      {
        janus.proxy.enable = true;
        janus.proxy.defaultTarget.latency.below = 400;
      }
    ];
    tuned = mk [
      base
      {
        janus.proxy.enable = true;
        janus.proxy.labels.latency.interval = "10m";
        janus.proxy.defaultTarget.latency.below = 400;
      }
    ];
    modelOf = os: os.config.environment.etc."janus/proxy-model.json".source;
    timerOf = os: os.config.systemd.timers.janus-label-probe.timerConfig;
    inactiveOf = os: (timerOf os).OnUnitInactiveSec or "";
    activeOf = os: (timerOf os).OnUnitActiveSec or "";
  in
    pkgs.runCommand "eval-latency-interval" {
      nativeBuildInputs = [pkgs.jq];
    } ''
      test ${lib.escapeShellArg (inactiveOf plain)} = 1500s
      test ${lib.escapeShellArg (inactiveOf tuned)} = 600s
      test -z ${lib.escapeShellArg (activeOf plain)}
      test -z ${lib.escapeShellArg (activeOf tuned)}
      jq -e '.labels.latency.interval == "25m"' ${modelOf plain} >/dev/null
      jq -e '.labels.latency.interval == "10m"' ${modelOf tuned} >/dev/null
      echo ok > "$out"
    '';
  eval-groups-member-sub = fail "eval-groups-member-sub" [
    base
    {
      janus.proxy.labels.tier = {
        type = "string";
        rules = [
          {
            match.kind = "query";
            match.pattern = ".";
            value = "x";
          }
        ];
      };
    }
  ];
  eval-groups-member-auto = fail "eval-groups-member-auto" [
    base
    {
      janus.proxy.rules = [
        {
          labels.missing = "x";
        }
      ];
    }
  ];
  eval-groups-member-group = pass "eval-groups-member-group" [
    base
    {
      janus.proxy.labels.region.type = "region";
      janus.proxy.rules = [
        {
          labels.region = "qm";
        }
      ];
    }
  ];
  eval-groups-auto-off = fail "eval-groups-auto-off" [
    base
    {janus.proxy.groupsAuto = false;}
  ];
  eval-xray-kcp-seed-manual = fail "eval-xray-kcp-seed-manual" [
    base
    {
      janus.proxy = {
        enable = true;
        engine = "xray";
        defaultTarget = "direct";
        nodes.k = {
          protocol = "vless";
          server = "203.0.113.10";
          port = 443;
          vless.uuid = "b831381d-6324-4d53-ad4f-8cda48b30811";
          transport.type = "kcp";
          transport.seed = "secretseed";
        };
      };
    }
  ];
  eval-sing-grpc-multi-manual = fail "eval-sing-grpc-multi-manual" [
    base
    {
      janus.proxy = {
        enable = true;
        engine = "sing-box";
        defaultTarget = "direct";
        nodes.g = {
          protocol = "vless";
          server = "203.0.113.10";
          port = 443;
          vless.uuid = "b831381d-6324-4d53-ad4f-8cda48b30811";
          transport.type = "grpc";
          transport.mode = "multi";
        };
      };
    }
  ];
  eval-sing-quic-key-manual = fail "eval-sing-quic-key-manual" [
    base
    {
      janus.proxy = {
        enable = true;
        engine = "sing-box";
        defaultTarget = "direct";
        nodes.q = {
          protocol = "vless";
          server = "203.0.113.10";
          port = 443;
          vless.uuid = "b831381d-6324-4d53-ad4f-8cda48b30811";
          transport.type = "quic";
          transport.key = "quic-key";
        };
      };
    }
  ];
  eval-sing-xhttp-manual = fail "eval-sing-xhttp-manual" [
    base
    {
      janus.proxy = {
        enable = true;
        engine = "sing-box";
        defaultTarget = "direct";
        nodes.x = {
          protocol = "vless";
          server = "203.0.113.10";
          port = 443;
          vless.uuid = "b831381d-6324-4d53-ad4f-8cda48b30811";
          transport.type = "xhttp";
        };
      };
    }
  ];
  eval-sing-h3-manual = fail "eval-sing-h3-manual" [
    base
    {
      janus.proxy = {
        enable = true;
        engine = "sing-box";
        defaultTarget = "direct";
        nodes.h = {
          protocol = "vless";
          server = "203.0.113.10";
          port = 443;
          vless.uuid = "b831381d-6324-4d53-ad4f-8cda48b30811";
          transport.type = "h3";
        };
      };
    }
  ];
  eval-xray-quic-manual = fail "eval-xray-quic-manual" [
    base
    {
      janus.proxy = {
        enable = true;
        engine = "xray";
        defaultTarget = "direct";
        nodes.q = {
          protocol = "vless";
          server = "203.0.113.10";
          port = 443;
          vless.uuid = "b831381d-6324-4d53-ad4f-8cda48b30811";
          transport.type = "quic";
        };
      };
    }
  ];
  eval-groups-auto-xray = fail "eval-groups-auto-xray" [
    base
    {
      janus.proxy = {
        enable = true;
        engine = "xray";
        groupsAuto = false;
        defaultTarget = "direct";
      };
    }
  ];
  eval-groups-auto-lan = fail "eval-groups-auto-lan" [
    base
    {
      janus.proxy.labels.region.type = "region";
      janus.network.lans.home = {
        members = ["lan"];
        address = "192.168.10.1";
        prefixLength = 24;
        proxy.rules = [
          {
            match.domains = ["example.com"];
            labels.region = "uk";
          }
        ];
      };
    }
  ];
  eval-groups-empty-fallback = fail "eval-groups-empty-fallback" [
    base
    {
      janus.proxy.labels.gemini.type = "empty";
      janus.proxy.nodes.demo = {
        protocol = "vless";
        server = "203.0.113.10";
        port = 443;
        vless.uuid = "b831381d-6324-4d53-ad4f-8cda48b30811";
        labels.gemini = "yes";
      };
    }
  ];
  eval-groups-manual-default = fail "eval-groups-manual-default" [
    base
    {
      janus.proxy.labels.gemini = {
        type = "empty";
        rules = [
          {
            match.kind = "regex";
            match.pattern = ".";
          }
          {
            match.kind = "http";
            match.url = "https://example.com";
          }
        ];
      };
    }
  ];
  eval-groups-manual-match = pass "eval-groups-manual-match" [
    base
    {
      janus.proxy.labels.tier = {
        type = "string";
        rules = [
          {
            match.kind = "glob";
            match.pattern = "*";
            value = "all";
          }
        ];
      };
    }
  ];
  eval-proxy-fallback = fail "eval-proxy-fallback" [
    base
    {
      janus.proxy.labels.protocol.type = "enum";
    }
  ];
  eval-refresh-dow = let
    os = mk [
      base
      {
        janus.access.web = {
          enable = true;
          passphraseFile = "/var/lib/janus/secrets/web-passphrase";
        };
        janus.proxy = {
          enable = true;
          geodata.refresh = "0 4 * * 2,4,6";
          subscriptions.a = {
            urlSecret = "subscription/a";
            refresh = "0 4 * * *";
            nameFilter = "JP|HK";
            nameExclude = "到期|剩余流量|官网";
          };
          subscriptions.b = {
            urlSecret = "subscription/b";
            enable = false;
          };
          subscriptions.c = {
            urlSecret = "subscription/c";
            refresh = "30 3 * * 1,5";
          };
          subscriptions.d = {
            urlSecret = "subscription/d";
            refresh = "0 0 * * 0,7";
          };
        };
        sops.secrets."subscription/a".sopsFile = ./fixtures/sops-placeholder;
        sops.secrets."subscription/b".sopsFile = ./fixtures/sops-placeholder;
        sops.secrets."subscription/c".sopsFile = ./fixtures/sops-placeholder;
        sops.secrets."subscription/d".sopsFile = ./fixtures/sops-placeholder;
      }
    ];
    model = os.config.environment.etc."janus/proxy-model.json".source;
  in
    pkgs.runCommand "eval-refresh-dow" {
      nativeBuildInputs = [pkgs.jq];
    } ''
      test ${lib.escapeShellArg os.config.systemd.timers.janus-proxy-refresh-a.timerConfig.OnCalendar} = '*-*-* 04:00:00'
      test ${lib.escapeShellArg os.config.systemd.timers.janus-proxy-refresh-c.timerConfig.OnCalendar} = 'Mon,Fri *-*-* 03:30:00'
      test ${lib.escapeShellArg os.config.systemd.timers.janus-proxy-refresh-d.timerConfig.OnCalendar} = 'Sun *-*-* 00:00:00'
      test ${lib.escapeShellArg os.config.systemd.timers.janus-geodata-refresh.timerConfig.OnCalendar} = 'Tue,Thu,Sat *-*-* 04:00:00'
      echo ${lib.escapeShellArg (lib.concatStringsSep " " os.config.systemd.services."janus-proxy-refresh@".after)} | grep -q sops-install-secrets.service
      echo ${lib.escapeShellArg (lib.concatStringsSep " " (os.config.systemd.services."janus-proxy-refresh@".wants or []))} | grep -q sops-install-secrets.service
      if echo ${lib.escapeShellArg (lib.concatStringsSep " " (os.config.systemd.services."janus-proxy-refresh@".requires or []))} | grep -q sops-install-secrets.service; then
        echo "refresh must keep running when sops fails" >&2
        exit 1
      fi
      test ${
        if os.config.systemd.timers ? "janus-proxy-refresh-b"
        then "yes"
        else "no"
      } = no
      test ${lib.escapeShellArg os.config.janus.proxy.subscriptions.b.urlSecret} = subscription/b
      test ${lib.escapeShellArg os.config.sops.secrets."subscription/a".key} = value
      test ${
        if os.config.janus.proxy.subscriptions.b.enable
        then "yes"
        else "no"
      } = no
      echo ${lib.escapeShellArg os.config.environment.etc."janus/subscriptions.json".text} \
        | jq -e 'has("a") and has("c") and has("d") and (has("b") | not)' >/dev/null
      echo ${lib.escapeShellArg os.config.environment.etc."janus/subscriptions.json".text} \
        | jq -e '.a.nameFilter == "JP|HK" and .a.nameExclude == "到期|剩余流量|官网" and .c.nameFilter == null and .c.nameExclude == null' >/dev/null
      echo ${lib.escapeShellArg os.config.environment.etc."janus/web.json".text} \
        | jq -e '.subscriptions == ["a","c","d"]' >/dev/null
      jq -e '.subscriptionNames == ["a","c","d"]' ${model} >/dev/null
      echo ok > "$out"
    '';
  eval-refresh-dow-bad = fail "eval-refresh-dow-bad" [
    base
    {
      janus.proxy.enable = true;
      janus.proxy.geodata.refresh = "0 4 * * 8";
    }
  ];
  eval-refresh-dom = fail "eval-refresh-dom" [
    base
    {
      janus.proxy.enable = true;
      janus.proxy.geodata.refresh = "0 4 1 * *";
    }
  ];
  eval-subscription-dropped-group = let
    modules = [
      base
      {
        janus.proxy = {
          enable = true;
          labels.region.type = "region";
          rules = [
            {
              labels.region = "uk";
            }
          ];
        };
      }
    ];
    messages = lib.concatMapStringsSep "\n" (a: a.message) (
      lib.filter (a: !a.assertion) (mk modules).config.assertions
    );
  in
    pkgs.runCommand "eval-subscription-dropped-group" {} ''
      echo ${lib.escapeShellArg messages} | grep -F -q "uk is not a region code. The United Kingdom is gb."
      if [ "${
        if (bad modules).success
        then "yes"
        else "no"
      }" = yes ]; then
        echo "expected evaluation to fail" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-subscription-dropped-member = let
    modules = [
      base
      {
        janus.proxy = {
          enable = true;
          labels.gemini.type = "empty";
          nodes.demo = {
            protocol = "vless";
            server = "203.0.113.10";
            port = 443;
            vless.uuid = "b831381d-6324-4d53-ad4f-8cda48b30811";
            labels.gemini = "yes";
          };
        };
      }
    ];
    messages = lib.concatMapStringsSep "\n" (a: a.message) (
      lib.filter (a: !a.assertion) (mk modules).config.assertions
    );
  in
    pkgs.runCommand "eval-subscription-dropped-member" {} ''
      echo ${lib.escapeShellArg messages} | grep -F -q "must be the key written again."
      if [ "${
        if (bad modules).success
        then "yes"
        else "no"
      }" = yes ]; then
        echo "expected evaluation to fail" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-subscription-cache =
    pkgs.runCommand "eval-subscription-cache" {
      nativeBuildInputs = [pkgs.bash pkgs.jq pkgs.coreutils pkgs.util-linux];
    } ''
      set -eu
      root=$TMPDIR/root
      mkdir -p "$root/bin" "$root/etc/janus" "$root/var/lib/janus/subscriptions"
      cat > "$root/bin/janet" << 'EOF'
      #!/bin/sh
      nodes=""
      out=""
      prev=""
      for arg in "$@"; do
        if [ "$prev" = "--nodes" ]; then
          nodes=$arg
        fi
        if [ "$prev" = "--output" ]; then
          out=$arg
        fi
        prev=$arg
      done
      cp "$nodes" "$JANUS_NODES_OUT"
      printf '%s\n' '{}' > "$out"
      exit 0
      EOF
      cat > "$root/bin/sing-box" << 'EOF'
      #!/bin/sh
      exit 0
      EOF
      chmod +x "$root/bin/janet" "$root/bin/sing-box"
      printf '%s\n' '{"a":{"format":"auto"}}' > "$root/etc/janus/subscriptions.json"
      printf '%s\n' '{}' > "$root/etc/janus/proxy-model.json"
      printf '%s\n' '[]' > "$root/etc/janus/nodes-manual.json"
      printf '%s\n' '[{"name":"a/built"}]' > "$root/etc/janus/nodes-built.json"
      printf '%s\n' '[{"name":"a/live"}]' > "$root/var/lib/janus/subscriptions/a.json"
      printf '%s\n' '[{"name":"b/stale"}]' > "$root/var/lib/janus/subscriptions/b.json"
      {
        printf '%s\n' 'set -euo pipefail' 'JANUS_ENGINE=sing-box' 'JANUS_SCRIPT=unused' 'JANUS_FAIL_MODE=closed' 'JANUS_INTERCEPT=0' 'JANUS_DNS_TPROXY=0' 'JANUS_EGRESS_TABLE=' 'JANUS_NODES_OUT='"$TMPDIR/nodes.json"
        sed -e "s|/var/lib/janus|$root/var/lib/janus|g" -e "s|/etc/janus|$root/etc/janus|g" ${../pkgs/janus-engine.sh}
      } > "$root/run.sh"
      export PATH="$root/bin:$PATH"
      export JANUS_NODES_OUT=$TMPDIR/nodes.json
      bash "$root/run.sh" render
      jq -e '[.[].name] == ["a/live"]' "$TMPDIR/nodes.json" >/dev/null
      test -s "$root/var/lib/janus/subscriptions/b.json"
      echo ok > "$out"
    '';
  eval-subscription-armor =
    pkgs.runCommand "eval-subscription-armor" {
      nativeBuildInputs = [pkgs.bash pkgs.jq pkgs.coreutils];
    } ''
      set -eu
      root=$TMPDIR/root
      mkdir -p "$root/etc/janus" "$root/var/lib/janus/subscriptions" "$root/run/secrets"
      printf '%s\n' '{"vendor":{"urlSecret":"sub","format":"auto","via":"direct","minimumNodes":1}}' > "$root/etc/janus/subscriptions.json"
      printf '%s\n' 'age-encryption.org/v1' '->' > "$root/run/secrets/sub"
      {
        printf '%s\n' 'set -euo pipefail' 'JANUS_ENGINE=sing-box' 'JANUS_SCRIPT=unused' 'JANUS_FAIL_MODE=closed' 'JANUS_INTERCEPT=0' 'JANUS_DNS_TPROXY=0' 'JANUS_EGRESS_TABLE='
        sed -e "s|/var/lib/janus|$root/var/lib/janus|g" -e "s|/etc/janus|$root/etc/janus|g" -e "s|/run/secrets|$root/run/secrets|g" ${../pkgs/janus-engine.sh}
      } > "$root/run.sh"
      if bash "$root/run.sh" refresh vendor; then
        echo "age armor was accepted as a subscription url" >&2
        exit 1
      fi
      grep -q 'age armor' "$root/var/lib/janus/subscriptions/vendor.error"
      echo ok > "$out"
    '';
  janet-normalizer =
    pkgs.runCommand "janet-normalizer" {
      nativeBuildInputs = [pkgs.janet pkgs.sing-box pkgs.xray pkgs.jq pkgs.coreutils];
    } ''
      set -eu
      script=${../janet}/janus.janet
      test "$(janet "$script" match regex 'japan|jp' 'Tokyo JP')" = yes
      test "$(janet "$script" match regex 'japan|jp' 'London')" = no
      test "$(janet "$script" match regex ' ' Tokyo)" = no
      test "$(janet "$script" match regex 'yo ' Tokyo)" = no
      test "$(janet "$script" match regex '\bhk\b' 'HK Relay')" = yes
      test "$(janet "$script" match regex '\bhk\b' HKRelay)" = no
      test "$(janet "$script" match glob 'Premium*' 'Premium-HK')" = yes
      test "$(janet "$script" match peg '(some "a")' aaa)" = yes
      label_out=$(JANUS_PROBE_CONFIG=$TMPDIR/probe.json JANUS_XRAY_PROBE_CONFIG=$TMPDIR/probe-xray.json JANUS_WS_PROBE_CONFIG=$TMPDIR/probe-ws.json JANUS_WS_XRAY_PROBE_CONFIG=$TMPDIR/probe-ws-xray.json JANUS_GRPC_PROBE_CONFIG=$TMPDIR/probe-grpc.json JANUS_GRPC_XRAY_PROBE_CONFIG=$TMPDIR/probe-grpc-xray.json JANUS_HU_XRAY_PROBE_CONFIG=$TMPDIR/probe-hu-xray.json janet "$script" label-check)
      test "$label_out" = ok
      sing-box check -c "$TMPDIR/probe.json"
      jq -e '.route.default_domain_resolver == "probe-dns" and .dns.servers[0].server == "223.5.5.5" and .dns.servers[0].detour == "direct" and .outbounds[0].server == "203.0.113.10" and .outbounds[0].tls.server_name == "node.example"' "$TMPDIR/probe.json" >/dev/null
      xray run -test -c "$TMPDIR/probe-xray.json"
      jq -e '.outbounds[0].settings.servers[0].address == "203.0.113.10" and .outbounds[0].streamSettings.tlsSettings.serverName == "node.example" and .outbounds[0].streamSettings.sockopt.mark == 74 and .inbounds[0].protocol == "socks"' "$TMPDIR/probe-xray.json" >/dev/null
      sing-box check -c "$TMPDIR/probe-ws.json"
      jq -e '.outbounds[0].transport.headers.Host == "ws.example" and .outbounds[0].transport.host == null and .outbounds[0].transport.type == "ws"' "$TMPDIR/probe-ws.json" >/dev/null
      xray run -test -c "$TMPDIR/probe-ws-xray.json"
      jq -e '.outbounds[0].streamSettings.wsSettings.host == "ws.example" and .outbounds[0].streamSettings.wsSettings.headers == null' "$TMPDIR/probe-ws-xray.json" >/dev/null
      sing-box check -c "$TMPDIR/probe-grpc.json"
      jq -e '.outbounds[0].transport.service_name == "GunService" and .outbounds[0].transport.host == null and .outbounds[0].transport.type == "grpc"' "$TMPDIR/probe-grpc.json" >/dev/null
      xray run -test -c "$TMPDIR/probe-grpc-xray.json"
      jq -e '.outbounds[0].streamSettings.grpcSettings.serviceName == "GunService" and .outbounds[0].streamSettings.grpcSettings.authority == null and .outbounds[0].streamSettings.grpcSettings.headers == null and .outbounds[0].streamSettings.tlsSettings.serverName == "grpc.example"' "$TMPDIR/probe-grpc-xray.json" >/dev/null
      xray run -test -c "$TMPDIR/probe-hu-xray.json"
      jq -e '.outbounds[0].streamSettings.httpupgradeSettings.host == "hu.example" and .outbounds[0].streamSettings.httpupgradeSettings.headers == null' "$TMPDIR/probe-hu-xray.json" >/dev/null
      json='{"v":"2","ps":"Tokyo JP 1","add":"203.0.113.10","port":"443","id":"b831381d-6324-4d53-ad4f-8cda48b30811","aid":"0","scy":"auto","net":"tcp","tls":"tls","sni":"www.example.com"}'
      {
        printf 'vmess://'
        printf '%s' "$json" | base64 -w0
        printf '\n'
      } > share.txt
      janet "$script" normalize --format share-links --prefix provider --input share.txt --output nodes.json
      jq -e '.[0].protocol == "vmess" and .[0].name == "provider/Tokyo JP 1"' nodes.json >/dev/null
      vmess_ps() {
        jq -n --arg ps "$1" --arg add "$2" '{v:"2",ps:$ps,add:$add,port:"443",id:"b831381d-6324-4d53-ad4f-8cda48b30811",aid:"0",scy:"auto",net:"tcp",tls:"tls",sni:"www.example.com"}'
      }
      {
        printf 'vmess://'; vmess_ps "Tokyo JP 1" "203.0.113.10" | base64 -w0; printf '\n'
        printf 'vmess://'; vmess_ps "London" "203.0.113.11" | base64 -w0; printf '\n'
        printf 'vmess://'; vmess_ps "剩余流量：1024GB" "203.0.113.12" | base64 -w0; printf '\n'
        printf 'vmess://'; vmess_ps "官网" "203.0.113.13" | base64 -w0; printf '\n'
      } > names.txt
      janet "$script" normalize --format share-links --input names.txt --output kept.json
      jq -e 'length == 4' kept.json >/dev/null
      janet "$script" normalize --format share-links --input names.txt --exclude-kind regex --exclude-pattern '到期|剩余流量|官网' --output excluded.json
      jq -e '[.[].name] | sort == ["London","Tokyo JP 1"]' excluded.json >/dev/null
      janet "$script" normalize --format share-links --input names.txt --filter-kind regex --filter-pattern 'JP|剩余' --exclude-kind regex --exclude-pattern '剩余流量' --output both.json
      jq -e '[.[].name] == ["Tokyo JP 1"]' both.json >/dev/null
      janet "$script" normalize --format share-links --input names.txt --exclude-kind regex --exclude-pattern tokyo --output folded.json
      jq -e 'length == 3 and all(.[]; .name != "Tokyo JP 1")' folded.json >/dev/null
      janet "$script" normalize --format share-links --prefix provider --input names.txt --exclude-kind regex --exclude-pattern 'provider/' --output rawname.json
      jq -e 'length == 4 and .[0].name == "provider/Tokyo JP 1"' rawname.json >/dev/null
      janet "$script" normalize --format share-links --input names.txt --exclude-kind regex --exclude-pattern "" --output empty-ex.json
      jq -e 'length == 4' empty-ex.json >/dev/null
      janet "$script" normalize --format share-links --input names.txt --exclude-kind regex --exclude-pattern ' ' --output space-ex.json
      jq -e '[.[].name] | sort == ["London","剩余流量：1024GB","官网"]' space-ex.json >/dev/null
      printf '%s\n' '- {name: Premium-HK, type: vmess, server: 203.0.113.11, port: 443, uuid: b831381d-6324-4d53-ad4f-8cda48b30811, alterId: 0, cipher: auto}' > clash.txt
      janet "$script" normalize --format clash --prefix clash --input clash.txt --output clash.json
      jq -e '.[0].protocol == "vmess" and .[0].server == "203.0.113.11"' clash.json >/dev/null
      cat > model.json <<'EOF'
      {"mode":"rule-based","defaultTarget":{},"blockQuic":false,"rules":[],"subscriptionNames":["provider"],"dns":{"domestic":{"resolvers":["https://dns.alidns.com/dns-query"],"domains":[]},"remote":{"resolvers":["https://1.1.1.1/dns-query"],"via":"direct"},"fakeIp":{"enable":false,"exclude":[]},"hosts":{},"forwarders":{},"ipv6Answers":"keep"}}
      EOF
      janet "$script" render --model model.json --nodes nodes.json --rule-set remote --output engine.json
      jq -e 'any(.outbounds[]; .type == "urltest" and (.tag | startswith("sel-")))' engine.json >/dev/null
      sing-box check -c engine.json
      printf '%s\n' 'trojan://secret@edge.example:20062?sni=www.example.com&fp=chrome&allowInsecure=1#Argentina' > trojan.txt
      printf '%s\n' 'trojan://secret@plain.example:443?peer=peer.example#plain' >> trojan.txt
      printf '%s\n' 'trojan://secret@bare.example:443#bare' >> trojan.txt
      janet "$script" normalize --format share-links --input trojan.txt --output trojan.json
      jq -e '.[0].protocol == "trojan" and .[0].tls.enable == true and .[0].tls.serverName == "www.example.com" and .[0].tls.utls == "chrome" and .[0].tls.insecure == true' trojan.json >/dev/null
      jq -e '.[1].tls.enable == true and .[1].tls.serverName == "peer.example" and .[1].tls.insecure == false' trojan.json >/dev/null
      jq -e '.[2].tls.enable == true and .[2].tls.serverName == "bare.example"' trojan.json >/dev/null
      janet "$script" render --model model.json --nodes trojan.json --rule-set remote --output trojan-engine.json
      jq -e 'any(.outbounds[]; .type == "trojan" and .server == "edge.example" and .tls.enabled == true and .tls.server_name == "www.example.com" and .tls.utls.fingerprint == "chrome" and .tls.insecure == true)' trojan-engine.json >/dev/null
      jq -e 'any(.outbounds[]; .type == "trojan" and .server == "bare.example" and .tls.enabled == true and .tls.server_name == "bare.example")' trojan-engine.json >/dev/null
      sing-box check -c trojan-engine.json
      janet "$script" render --model model.json --nodes trojan.json --engine xray --rule-set remote --output trojan-xray.json
      jq -e 'any(.outbounds[]; .protocol == "trojan" and .settings.servers[0].address == "bare.example" and .streamSettings.security == "tls" and .streamSettings.tlsSettings.serverName == "bare.example")' trojan-xray.json >/dev/null
      jq -e 'any(.outbounds[]; .settings.servers[0].address == "edge.example" and .streamSettings.security == "tls" and (.streamSettings.tlsSettings | has("allowInsecure") | not))' trojan-xray.json >/dev/null
      xray run -test -c trojan-xray.json
      printf '%s\n' '- {name: clash-trojan, type: trojan, server: clash.example, port: 443, password: secret, fp: chrome, allowInsecure: true}' > clash-trojan.txt
      janet "$script" normalize --format clash --input clash-trojan.txt --output clash-trojan.json
      jq -e '.[0].tls.enable == true and .[0].tls.serverName == "clash.example" and .[0].tls.utls == "chrome" and .[0].tls.insecure == true' clash-trojan.json >/dev/null
      printf '%s\n' '- {name: clash-meta, type: trojan, server: meta.example, port: 443, password: secret, client-fingerprint: chrome, skip-cert-verify: true}' > clash-meta.txt
      janet "$script" normalize --format clash --input clash-meta.txt --output clash-meta.json
      jq -e '.[0].tls.enable == true and .[0].tls.serverName == "meta.example" and .[0].tls.utls == "chrome" and .[0].tls.insecure == true' clash-meta.json >/dev/null
      printf '%s\n' '{"outbounds":[{"type":"trojan","tag":"bare","server":"sb.example","server_port":443,"password":"secret"},{"type":"trojan","tag":"named","server":"sb.example","server_port":443,"password":"secret","tls":{"enabled":true,"server_name":"www.example.com","insecure":true}},{"type":"vless","tag":"open","server":"v.example","server_port":443,"uuid":"b831381d-6324-4d53-ad4f-8cda48b30811"}]}' > sb-trojan.json
      janet "$script" normalize --format sing-box --input sb-trojan.json --output sb-trojan-nodes.json
      jq -e '.[0].protocol == "trojan" and .[0].tls.enable == true and .[0].tls.serverName == "sb.example"' sb-trojan-nodes.json >/dev/null
      jq -e '.[1].tls.enable == true and .[1].tls.serverName == "www.example.com" and .[1].tls.insecure == true' sb-trojan-nodes.json >/dev/null
      jq -e '.[2].protocol == "vless" and .[2].tls.enable == false' sb-trojan-nodes.json >/dev/null
      janet "$script" render --model model.json --nodes sb-trojan-nodes.json --rule-set remote --output sb-trojan-engine.json
      jq -e 'any(.outbounds[]; .type == "trojan" and .server == "sb.example" and .tls.enabled == true and .tls.server_name == "sb.example")' sb-trojan-engine.json >/dev/null
      sing-box check -c sb-trojan-engine.json
      printf '%s\n' 'anytls://secret@any.example:443?sni=www.example.com&fp=chrome&allowInsecure=1#any' > any.txt
      printf '%s\n' 'anytls://secret@bare-any.example:443#bare-any' >> any.txt
      printf '%s\n' 'hysteria2://secret@hy.example:443#hy' >> any.txt
      printf '%s\n' 'hy2://secret@hy2.example:443#hy2' >> any.txt
      printf '%s\n' 'tuic://b831381d-6324-4d53-ad4f-8cda48b30811:secret@tuic.example:443#tuic' >> any.txt
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@keep.example:443?security=tls&sni=keep.example#keep' >> any.txt
      janet "$script" normalize --format share-links --input any.txt --output any.json
      jq -e '.[0].protocol == "anytls" and .[0].anytls.password == "secret" and .[0].tls.enable == true and .[0].tls.serverName == "www.example.com" and .[0].tls.utls == "chrome" and .[0].tls.insecure == true' any.json >/dev/null
      jq -e '.[1].protocol == "anytls" and .[1].tls.enable == true and .[1].tls.serverName == "bare-any.example"' any.json >/dev/null
      jq -e '.[2].protocol == "hysteria2" and .[2].hysteria2.password == "secret" and .[2].tls.enable == true and .[2].tls.serverName == "hy.example"' any.json >/dev/null
      jq -e '.[3].protocol == "hysteria2" and .[3].tls.enable == true and .[3].tls.serverName == "hy2.example"' any.json >/dev/null
      jq -e '.[4].protocol == "tuic" and .[4].tuic.password == "secret" and .[4].tls.enable == true and .[4].tls.serverName == "tuic.example"' any.json >/dev/null
      janet "$script" render --model model.json --nodes any.json --rule-set remote --labels any-labels.json --output any-engine.json
      jq -e 'any(.outbounds[]; .type == "anytls" and .server == "bare-any.example" and .password == "secret" and .tls.enabled == true and .tls.server_name == "bare-any.example")' any-engine.json >/dev/null
      jq -e 'any(.outbounds[]; .type == "hysteria2" and .tls.enabled == true and .tls.server_name == "hy2.example")' any-engine.json >/dev/null
      jq -e 'any(.outbounds[]; .type == "tuic" and .tls.enabled == true)' any-engine.json >/dev/null
      jq -e '.any.protocol == "anytls" and .hy2.protocol == "hysteria2" and .keep.protocol == "vless"' any-labels.json >/dev/null
      sing-box check -c any-engine.json
      janet "$script" render --model model.json --nodes any.json --engine xray --rule-set remote --labels any-xray-labels.json --output any-xray.json
      jq -e 'any(.outbounds[]; .protocol == "vless" and .settings.vnext[0].address == "keep.example")' any-xray.json >/dev/null
      jq -e 'all(.outbounds[]; .protocol != "anytls" and .protocol != "hysteria2" and .protocol != "tuic")' any-xray.json >/dev/null
      jq -e 'has("keep") and (has("any") | not) and (has("hy") | not) and (has("hy2") | not) and (has("tuic") | not) and (has("bare-any") | not)' any-xray-labels.json >/dev/null
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@ws.example:443?type=ws&path=/ray&host=ws.example&security=tls&sni=ws.example#ws' > trans.txt
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@hu.example:443?type=httpupgrade&path=/up&host=hu.example&security=tls&sni=hu.example#hu' >> trans.txt
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@grpc.example:443?type=grpc&serviceName=GunService&host=grpc.example&security=tls&sni=grpc.example#g' >> trans.txt
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@quic.example:443?type=quic&security=tls&sni=quic.example#q' >> trans.txt
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@http.example:443?type=http&path=/&host=http.example&security=tls&sni=http.example#h' >> trans.txt
      janet "$script" normalize --format share-links --input trans.txt --output trans.json
      janet "$script" render --model model.json --nodes trans.json --rule-set remote --output trans-engine.json
      jq -e 'any(.outbounds[]; .type == "vless" and .transport.type == "quic") and any(.outbounds[]; .type == "vless" and .transport.type == "http")' trans-engine.json >/dev/null
      sing-box check -c trans-engine.json
      janet "$script" render --model model.json --nodes trans.json --engine xray --rule-set remote --labels trans-xray-labels.json --output trans-xray.json
      jq -e 'any(.outbounds[]; .protocol == "vless" and .streamSettings.network == "ws" and .streamSettings.wsSettings.host == "ws.example" and .streamSettings.wsSettings.headers == null)' trans-xray.json >/dev/null
      jq -e 'any(.outbounds[]; .protocol == "vless" and .streamSettings.network == "httpupgrade" and .streamSettings.httpupgradeSettings.host == "hu.example" and .streamSettings.httpupgradeSettings.headers == null)' trans-xray.json >/dev/null
      jq -e 'any(.outbounds[]; .protocol == "vless" and .streamSettings.network == "grpc" and .streamSettings.grpcSettings.serviceName == "GunService" and .streamSettings.grpcSettings.authority == "grpc.example")' trans-xray.json >/dev/null
      jq -e 'all(.outbounds[]; .streamSettings.network != "quic" and .streamSettings.network != "http")' trans-xray.json >/dev/null
      jq -e 'has("ws") and has("hu") and has("g") and (has("q") | not) and (has("h") | not)' trans-xray-labels.json >/dev/null
      xray run -test -c trans-xray.json
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@only-quic.example:443?type=quic&security=tls#only-quic' > only-quic.txt
      janet "$script" normalize --format share-links --input only-quic.txt --output only-quic.json
      if janet "$script" render --model model.json --nodes only-quic.json --engine xray --rule-set remote --output only-quic-xray.json >only-quic.out 2>only-quic.err; then
        echo "xray render of only quic installed direct" >&2
        exit 1
      fi
      grep -q 'refusing direct' only-quic.err
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@h2.example:443?type=h2&path=/h2&host=h2.example&security=tls&sni=h2.example#h2' > h2.txt
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@keep.example:443?security=tls&sni=keep.example#keep' >> h2.txt
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@h3.example:443?type=h3&security=tls&sni=h3.example#h3' >> h2.txt
      janet "$script" normalize --format share-links --input h2.txt --output h2.json
      janet "$script" render --model model.json --nodes h2.json --rule-set remote --labels h2-labels.json --output h2-engine.json
      jq -e 'any(.outbounds[]; .tag == "h2" and .transport.type == "http" and .transport.host == "h2.example" and .transport.path == "/h2") and all(.outbounds[]; .transport.type != "h2" and .transport.type != "h3")' h2-engine.json >/dev/null
      jq -e 'has("h2") and has("keep") and (has("h3") | not)' h2-labels.json >/dev/null
      sing-box check -c h2-engine.json
      janet "$script" render --model model.json --nodes h2.json --engine xray --rule-set remote --labels h2-xray-labels.json --output h2-xray.json
      jq -e 'all(.outbounds[]; .streamSettings.network != "h2" and .streamSettings.network != "h3" and .streamSettings.network != "http")' h2-xray.json >/dev/null
      jq -e 'has("keep") and (has("h2") | not) and (has("h3") | not)' h2-xray-labels.json >/dev/null
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@only-h3.example:443?type=h3&security=tls#only-h3' > only-h3.txt
      janet "$script" normalize --format share-links --input only-h3.txt --output only-h3.json
      if janet "$script" render --model model.json --nodes only-h3.json --rule-set remote --output only-h3-engine.json >only-h3.out 2>only-h3.err; then
        echo "sing-box render of only h3 installed direct" >&2
        exit 1
      fi
      grep -q 'refusing direct' only-h3.err
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@ws.example:443?type=websocket&path=/ws&host=ws.example&security=tls&sni=ws.example#wslong' > gap.txt
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@xhttp.example:443?type=xhttp&path=/xh&host=xhttp.example&security=tls&sni=xhttp.example#xh' >> gap.txt
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@kcp.example:443?type=kcp#kcp' >> gap.txt
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@keep2.example:443?security=tls&sni=keep2.example#keep2' >> gap.txt
      janet "$script" normalize --format share-links --input gap.txt --output gap.json
      janet "$script" render --model model.json --nodes gap.json --rule-set remote --labels gap-labels.json --output gap-engine.json
      jq -e 'any(.outbounds[]; .tag == "wslong" and .transport.type == "ws" and .transport.headers.Host == "ws.example") and all(.outbounds[]; .transport.type != "xhttp" and .transport.type != "splithttp" and .transport.type != "kcp" and .transport.type != "mkcp" and .transport.type != "websocket" and .transport.type != "h2" and .transport.type != "h3")' gap-engine.json >/dev/null
      jq -e 'has("wslong") and has("keep2") and (has("xh") | not) and (has("kcp") | not)' gap-labels.json >/dev/null
      sing-box check -c gap-engine.json
      janet "$script" render --model model.json --nodes gap.json --engine xray --rule-set remote --labels gap-xray-labels.json --output gap-xray.json
      jq -e 'any(.outbounds[]; .streamSettings.network == "websocket" and .streamSettings.wsSettings.host == "ws.example") and any(.outbounds[]; .streamSettings.network == "xhttp" and .streamSettings.xhttpSettings.host == "xhttp.example") and any(.outbounds[]; .streamSettings.network == "kcp")' gap-xray.json >/dev/null
      jq -e 'has("wslong") and has("xh") and has("kcp") and has("keep2")' gap-xray-labels.json >/dev/null
      xray run -test -c gap-xray.json
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@only-xhttp.example:443?type=xhttp&security=tls#only-xh' > only-xhttp.txt
      janet "$script" normalize --format share-links --input only-xhttp.txt --output only-xhttp.json
      if janet "$script" render --model model.json --nodes only-xhttp.json --rule-set remote --output only-xhttp-engine.json >only-xhttp.out 2>only-xhttp.err; then
        echo "sing-box render of only xhttp installed direct" >&2
        exit 1
      fi
      grep -q 'refusing direct' only-xhttp.err
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@kcp-seed.example:443?type=kcp&headerType=srtp&seed=secretseed#kcpseed' > kcp-seed.txt
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@keep3.example:443?security=tls&sni=keep3.example#keep3' >> kcp-seed.txt
      janet "$script" normalize --format share-links --input kcp-seed.txt --output kcp-seed.json
      jq -e '.[0].transport.type == "kcp" and .[0].transport.headerType == "srtp" and .[0].transport.seed == "secretseed"' kcp-seed.json >/dev/null
      janet "$script" render --model model.json --nodes kcp-seed.json --engine xray --rule-set remote --labels kcp-seed-labels.json --output kcp-seed-xray.json
      jq -e 'all(.outbounds[]; .streamSettings.network != "kcp" and .streamSettings.network != "mkcp" and .streamSettings.kcpSettings == null) and any(.outbounds[]; .tag == "keep3")' kcp-seed-xray.json >/dev/null
      jq -e 'has("keep3") and (has("kcpseed") | not)' kcp-seed-labels.json >/dev/null
      xray run -test -c kcp-seed-xray.json
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@only-kcp.example:443?type=kcp&seed=secretseed#only-kcp' > only-kcp.txt
      janet "$script" normalize --format share-links --input only-kcp.txt --output only-kcp.json
      if janet "$script" render --model model.json --nodes only-kcp.json --engine xray --rule-set remote --output only-kcp-xray.json >only-kcp.out 2>only-kcp.err; then
        echo "xray render of seeded kcp installed direct" >&2
        exit 1
      fi
      grep -q 'refusing direct' only-kcp.err
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@qkey.example:443?type=quic&quicSecurity=srtp&key=quic-key&security=tls&sni=qkey.example#qkey' > quic-key.txt
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@keepq.example:443?security=tls&sni=keepq.example#keepq' >> quic-key.txt
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@plainq.example:443?type=quic&security=tls&sni=plainq.example#qplain' >> quic-key.txt
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@qhdr.example:443?type=quic&quicSecurity=none&headerType=srtp&security=tls&sni=qhdr.example#qhdr' >> quic-key.txt
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@qaes.example:443?type=quic&quicSecurity=aes-128-gcm&headerType=none&security=tls&sni=qaes.example#qaes' >> quic-key.txt
      janet "$script" normalize --format share-links --input quic-key.txt --output quic-key.json
      jq -e '.[0].transport.type == "quic" and .[0].transport.headerType == "srtp" and .[0].transport.key == "quic-key" and .[0].transport.path == null' quic-key.json >/dev/null
      jq -e '.[2].transport.type == "quic" and .[2].transport.key == null and .[2].transport.headerType == null' quic-key.json >/dev/null
      jq -e '.[3].transport.type == "quic" and .[3].transport.headerType == "srtp" and .[3].transport.key == null' quic-key.json >/dev/null
      jq -e '.[4].transport.type == "quic" and .[4].transport.headerType == "aes-128-gcm" and .[4].transport.key == null' quic-key.json >/dev/null
      janet "$script" render --model model.json --nodes quic-key.json --rule-set remote --labels quic-key-labels.json --output quic-key-engine.json
      jq -e 'all(.outbounds[]; .tag != "qkey" and .tag != "qhdr" and .tag != "qaes") and any(.outbounds[]; .tag == "qplain" and .transport.type == "quic") and any(.outbounds[]; .tag == "keepq")' quic-key-engine.json >/dev/null
      jq -e 'has("qplain") and has("keepq") and (has("qkey") | not) and (has("qhdr") | not) and (has("qaes") | not)' quic-key-labels.json >/dev/null
      sing-box check -c quic-key-engine.json
      janet "$script" render --model model.json --nodes quic-key.json --engine xray --rule-set remote --labels quic-key-xray-labels.json --output quic-key-xray.json
      jq -e 'all(.outbounds[]; .streamSettings.network != "quic") and any(.outbounds[]; .tag == "keepq")' quic-key-xray.json >/dev/null
      jq -e 'has("keepq") and (has("qkey") | not) and (has("qplain") | not)' quic-key-xray-labels.json >/dev/null
      xray run -test -c quic-key-xray.json
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@only-qkey.example:443?type=quic&key=quic-key&security=tls#only-qkey' > only-qkey.txt
      janet "$script" normalize --format share-links --input only-qkey.txt --output only-qkey.json
      if janet "$script" render --model model.json --nodes only-qkey.json --rule-set remote --output only-qkey-engine.json >only-qkey.out 2>only-qkey.err; then
        echo "sing-box render of keyed quic installed direct" >&2
        exit 1
      fi
      grep -q 'refusing direct' only-qkey.err
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@xhmode.example:443?type=xhttp&path=/xh&host=xh.example&mode=stream-up&extra=%7B%22xPaddingBytes%22%3A%22100-1000%22%7D&security=tls&sni=xh.example#xhmode' > xhttp-mode.txt
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@keepx.example:443?security=tls&sni=keepx.example#keepx' >> xhttp-mode.txt
      janet "$script" normalize --format share-links --input xhttp-mode.txt --output xhttp-mode.json
      jq -e '.[0].transport.type == "xhttp" and .[0].transport.mode == "stream-up" and .[0].transport.extra == "{\"xPaddingBytes\":\"100-1000\"}"' xhttp-mode.json >/dev/null
      janet "$script" render --model model.json --nodes xhttp-mode.json --rule-set remote --labels xhttp-mode-labels.json --output xhttp-mode-engine.json
      jq -e 'all(.outbounds[]; .tag != "xhmode") and any(.outbounds[]; .tag == "keepx")' xhttp-mode-engine.json >/dev/null
      jq -e 'has("keepx") and (has("xhmode") | not)' xhttp-mode-labels.json >/dev/null
      sing-box check -c xhttp-mode-engine.json
      janet "$script" render --model model.json --nodes xhttp-mode.json --engine xray --rule-set remote --labels xhttp-mode-xray-labels.json --output xhttp-mode-xray.json
      jq -e 'any(.outbounds[]; .tag == "xhmode" and .streamSettings.network == "xhttp" and .streamSettings.xhttpSettings.mode == "stream-up" and .streamSettings.xhttpSettings.extra.xPaddingBytes == "100-1000" and .streamSettings.xhttpSettings.path == "/xh" and .streamSettings.xhttpSettings.host == "xh.example")' xhttp-mode-xray.json >/dev/null
      jq -e 'has("xhmode") and has("keepx")' xhttp-mode-xray-labels.json >/dev/null
      xray run -test -c xhttp-mode-xray.json
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@badxh.example:443?type=xhttp&mode=sideways&security=tls#badxh' > xhttp-bad.txt
      printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@keepb.example:443?security=tls&sni=keepb.example#keepb' >> xhttp-bad.txt
      janet "$script" normalize --format share-links --input xhttp-bad.txt --output xhttp-bad.json
      janet "$script" render --model model.json --nodes xhttp-bad.json --engine xray --rule-set remote --labels xhttp-bad-labels.json --output xhttp-bad-xray.json
      jq -e 'all(.outbounds[]; .tag != "badxh") and any(.outbounds[]; .tag == "keepb")' xhttp-bad-xray.json >/dev/null
      jq -e 'has("keepb") and (has("badxh") | not)' xhttp-bad-labels.json >/dev/null
      xray run -test -c xhttp-bad-xray.json
      vmess_link() {
        jq -nc --arg ps "$1" --arg net "$2" --arg typ "$3" --arg path "$4" --arg host "$5" \
          '{v:"2",ps:$ps,add:"vmess.example",port:"443",id:"b831381d-6324-4d53-ad4f-8cda48b30811",aid:"0",scy:"auto",net:$net,type:$typ,host:$host,path:$path,tls:"tls",sni:"vmess.example"}' \
          | base64 -w0
      }
      vmess_empty() {
        jq -nc --arg ps "$1" --arg add "$2" --arg host "$3" --arg path "$4" --arg sni "$5" \
          '{v:"2",ps:$ps,add:$add,port:"443",id:"b831381d-6324-4d53-ad4f-8cda48b30811",aid:"0",scy:"auto",net:"ws",type:"none",host:$host,path:$path,tls:"tls",sni:$sni}' \
          | base64 -w0
      }
      {
        printf 'vmess://'; vmess_link vkcp kcp srtp secretseed ""; printf '\n'
        printf 'vmess://'; vmess_link vkcpnone kcp none secretseed ""; printf '\n'
        printf 'vmess://'; vmess_link vkcpplain kcp none "" ""; printf '\n'
        printf 'vmess://'; vmess_link vgrpc grpc gun GunService grpc.example; printf '\n'
        printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@grpc.example:443?type=grpc&path=GunService&security=tls&sni=grpc.example#vpgrpc'
        printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@kcp.example:443?type=kcp&path=secretseed#vpseed'
        printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@keep.example:443?security=tls&sni=keep.example#vkeep'
        printf 'vmess://'; vmess_link vws ws none /ws ws.example; printf '\n'
        printf 'vmess://'; vmess_empty vempty 1.2.3.4 cdn.example /ws ""; printf '\n'
        printf 'vmess://'; vmess_link vmulti grpc multi GunService grpc.example; printf '\n'
        printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@grpc.example:443?type=grpc&serviceName=GunService&mode=multi&security=tls&sni=grpc.example#vpmulti'
      } > vmess-trans.txt
      janet "$script" normalize --format share-links --input vmess-trans.txt --output vmess-trans.json
      jq -e '.[0].transport.type == "kcp" and .[0].transport.headerType == "srtp" and .[0].transport.seed == "secretseed" and .[0].transport.path == null' vmess-trans.json >/dev/null
      jq -e '.[1].transport.headerType == null and .[1].transport.seed == "secretseed" and .[1].transport.path == null' vmess-trans.json >/dev/null
      jq -e '.[2].transport.type == "kcp" and .[2].transport.headerType == null and .[2].transport.seed == null' vmess-trans.json >/dev/null
      jq -e '.[3].transport.type == "grpc" and .[3].transport.serviceName == "GunService" and .[3].transport.host == "grpc.example" and .[3].transport.path == null and .[3].transport.mode == "gun"' vmess-trans.json >/dev/null
      jq -e '.[4].transport.serviceName == "GunService" and .[4].transport.path == null' vmess-trans.json >/dev/null
      jq -e '.[5].transport.type == "kcp" and .[5].transport.seed == "secretseed" and .[5].transport.path == null' vmess-trans.json >/dev/null
      jq -e '.[7].transport.type == "ws" and .[7].transport.path == "/ws" and .[7].transport.host == "ws.example" and .[7].transport.headerType == null' vmess-trans.json >/dev/null
      jq -e '.[8].server == "1.2.3.4" and .[8].tls.serverName == "cdn.example" and .[8].transport.host == "cdn.example" and .[8].transport.path == "/ws"' vmess-trans.json >/dev/null
      jq -e '.[9].transport.mode == "multi" and .[9].transport.serviceName == "GunService"' vmess-trans.json >/dev/null
      jq -e '.[10].transport.mode == "multi" and .[10].transport.serviceName == "GunService"' vmess-trans.json >/dev/null
      janet "$script" render --model model.json --nodes vmess-trans.json --engine xray --rule-set remote --labels vmess-trans-xray-labels.json --output vmess-trans-xray.json
      jq -e 'all(.outbounds[]; .tag != "vkcp" and .tag != "vkcpnone" and .tag != "vpseed") and any(.outbounds[]; .tag == "vkcpplain" and .streamSettings.network == "kcp" and .streamSettings.kcpSettings == null) and any(.outbounds[]; .tag == "vgrpc" and .streamSettings.grpcSettings.serviceName == "GunService" and .streamSettings.grpcSettings.authority == "grpc.example" and .streamSettings.grpcSettings.multiMode == null) and any(.outbounds[]; .tag == "vpgrpc" and .streamSettings.grpcSettings.serviceName == "GunService") and any(.outbounds[]; .tag == "vkeep") and any(.outbounds[]; .tag == "vempty" and .streamSettings.tlsSettings.serverName == "cdn.example" and .streamSettings.wsSettings.host == "cdn.example") and any(.outbounds[]; .tag == "vmulti" and .streamSettings.grpcSettings.multiMode == true and .streamSettings.grpcSettings.serviceName == "GunService") and any(.outbounds[]; .tag == "vpmulti" and .streamSettings.grpcSettings.multiMode == true)' vmess-trans-xray.json >/dev/null
      jq -e 'has("vkcpplain") and has("vgrpc") and has("vpgrpc") and has("vkeep") and has("vempty") and has("vmulti") and has("vpmulti") and (has("vkcp") | not) and (has("vkcpnone") | not) and (has("vpseed") | not)' vmess-trans-xray-labels.json >/dev/null
      xray run -test -c vmess-trans-xray.json
      janet "$script" render --model model.json --nodes vmess-trans.json --rule-set remote --labels vmess-trans-labels.json --output vmess-trans-engine.json
      jq -e 'all(.outbounds[]; .transport.type != "kcp" and .transport.type != "mkcp" and .tag != "vmulti" and .tag != "vpmulti") and any(.outbounds[]; .tag == "vgrpc" and .transport.type == "grpc" and .transport.service_name == "GunService") and any(.outbounds[]; .tag == "vpgrpc" and .transport.service_name == "GunService") and any(.outbounds[]; .tag == "vkeep") and any(.outbounds[]; .tag == "vempty" and .tls.server_name == "cdn.example" and .transport.headers.Host == "cdn.example")' vmess-trans-engine.json >/dev/null
      jq -e '(has("vkcp") | not) and (has("vkcpplain") | not) and (has("vmulti") | not) and (has("vpmulti") | not) and has("vgrpc") and has("vpgrpc") and has("vempty")' vmess-trans-labels.json >/dev/null
      sing-box check -c vmess-trans-engine.json
      {
        printf 'vmess://'
        vmess_link onlykcp kcp srtp secretseed ""
        printf '\n'
      } > only-vmess-kcp.txt
      janet "$script" normalize --format share-links --input only-vmess-kcp.txt --output only-vmess-kcp.json
      if janet "$script" render --model model.json --nodes only-vmess-kcp.json --engine xray --rule-set remote --output only-vmess-kcp-xray.json >only-vmess-kcp.out 2>only-vmess-kcp.err; then
        echo "xray render of vmess seeded kcp installed direct" >&2
        exit 1
      fi
      grep -q 'refusing direct' only-vmess-kcp.err
      {
        printf 'vmess://'
        vmess_link onlymulti grpc multi GunService grpc.example
        printf '\n'
      } > only-vmess-multi.txt
      janet "$script" normalize --format share-links --input only-vmess-multi.txt --output only-vmess-multi.json
      if janet "$script" render --model model.json --nodes only-vmess-multi.json --rule-set remote --output only-vmess-multi-engine.json >only-vmess-multi.out 2>only-vmess-multi.err; then
        echo "sing-box render of vmess grpc multi installed direct" >&2
        exit 1
      fi
      grep -q 'refusing direct' only-vmess-multi.err
      {
        printf 'vmess://'; vmess_link vquic quic srtp quic-key ""; printf '\n'
        printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@keepq2.example:443?security=tls&sni=keepq2.example#keepq2'
      } > vmess-quic.txt
      janet "$script" normalize --format share-links --input vmess-quic.txt --output vmess-quic.json
      jq -e '.[0].transport.type == "quic" and .[0].transport.headerType == "srtp" and .[0].transport.key == "quic-key" and .[0].transport.path == null' vmess-quic.json >/dev/null
      janet "$script" render --model model.json --nodes vmess-quic.json --rule-set remote --labels vmess-quic-labels.json --output vmess-quic-engine.json
      jq -e 'all(.outbounds[]; .tag != "vquic") and any(.outbounds[]; .tag == "keepq2")' vmess-quic-engine.json >/dev/null
      jq -e 'has("keepq2") and (has("vquic") | not)' vmess-quic-labels.json >/dev/null
      sing-box check -c vmess-quic-engine.json
      janet "$script" render --model model.json --nodes vmess-quic.json --engine xray --rule-set remote --output vmess-quic-xray.json
      jq -e 'all(.outbounds[]; .streamSettings.network != "quic") and any(.outbounds[]; .tag == "keepq2")' vmess-quic-xray.json >/dev/null
      xray run -test -c vmess-quic-xray.json
      {
        printf 'vmess://'
        jq -nc '{v:"2",ps:"vqplain",add:"1.2.3.4",port:"443",id:"b831381d-6324-4d53-ad4f-8cda48b30811",aid:"0",scy:"auto",net:"quic",type:"none",host:"cdn.example",path:"",tls:"tls",sni:""}' | base64 -w0
        printf '\n'
        printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@keepq3.example:443?security=tls&sni=keepq3.example#keepq3'
      } > vmess-quic-sni.txt
      janet "$script" normalize --format share-links --input vmess-quic-sni.txt --output vmess-quic-sni.json
      jq -e '.[0].transport.type == "quic" and .[0].transport.host == "cdn.example" and .[0].transport.key == null and .[0].tls.serverName == "cdn.example"' vmess-quic-sni.json >/dev/null
      janet "$script" render --model model.json --nodes vmess-quic-sni.json --rule-set remote --output vmess-quic-sni-engine.json
      jq -e 'any(.outbounds[]; .tag == "vqplain" and .transport.type == "quic" and .transport.host == null and .tls.server_name == "cdn.example") and any(.outbounds[]; .tag == "keepq3")' vmess-quic-sni-engine.json >/dev/null
      sing-box check -c vmess-quic-sni-engine.json
      {
        printf 'vmess://'
        jq -nc '{v:"2",ps:"vxh",add:"xh.example",port:"443",id:"b831381d-6324-4d53-ad4f-8cda48b30811",aid:"0",scy:"auto",net:"xhttp",type:"stream-up",host:"xh.example",path:"/xh",tls:"tls",sni:"xh.example"}' | base64 -w0
        printf '\n'
        printf '%s\n' 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@keepx2.example:443?security=tls&sni=keepx2.example#keepx2'
      } > vmess-xhttp.txt
      janet "$script" normalize --format share-links --input vmess-xhttp.txt --output vmess-xhttp.json
      jq -e '.[0].transport.type == "xhttp" and .[0].transport.mode == "stream-up" and .[0].transport.path == "/xh" and .[0].transport.host == "xh.example"' vmess-xhttp.json >/dev/null
      janet "$script" render --model model.json --nodes vmess-xhttp.json --rule-set remote --output vmess-xhttp-engine.json
      jq -e 'all(.outbounds[]; .tag != "vxh") and any(.outbounds[]; .tag == "keepx2")' vmess-xhttp-engine.json >/dev/null
      sing-box check -c vmess-xhttp-engine.json
      janet "$script" render --model model.json --nodes vmess-xhttp.json --engine xray --rule-set remote --output vmess-xhttp-xray.json
      jq -e 'any(.outbounds[]; .tag == "vxh" and .streamSettings.xhttpSettings.mode == "stream-up" and .streamSettings.xhttpSettings.path == "/xh" and .streamSettings.xhttpSettings.host == "xh.example")' vmess-xhttp-xray.json >/dev/null
      xray run -test -c vmess-xhttp-xray.json
      {
        printf '%s\n' 'proxies:'
        printf '%s\n' '  - name: cws'
        printf '%s\n' '    type: vless'
        printf '%s\n' '    server: ws.example'
        printf '%s\n' '    port: 443'
        printf '%s\n' '    uuid: b831381d-6324-4d53-ad4f-8cda48b30811'
        printf '%s\n' '    network: ws'
        printf '%s\n' '    tls: true'
        printf '%s\n' '    servername: "sni.example"'
        printf '%s\n' '    ws-opts:'
        printf '%s\n' '      path: "/ws"'
        printf '%s\n' '      headers:'
        printf '%s\n' '        Host: "cdn.example"'
        printf '%s\n' '  - name: cgrpc'
        printf '%s\n' '    type: vless'
        printf '%s\n' '    server: grpc.example'
        printf '%s\n' '    port: 443'
        printf '%s\n' '    uuid: b831381d-6324-4d53-ad4f-8cda48b30811'
        printf '%s\n' '    network: grpc'
        printf '%s\n' '    tls: true'
        printf '%s\n' '    servername: "grpc.example"'
        printf '%s\n' '    grpc-opts:'
        printf '%s\n' '      grpc-service-name: GunService'
        printf '%s\n' '      grpc-mode: gun'
        printf '%s\n' '  - {name: qline, type: vless, server: "q.example", port: 443, uuid: b831381d-6324-4d53-ad4f-8cda48b30811, network: ws, tls: true, servername: '"'"'q.example'"'"', ws-opts: {path: "/q", headers: {Host: "q.example"}}}'
        printf '%s\n' '  - name: cmulti'
        printf '%s\n' '    type: vless'
        printf '%s\n' '    server: multi.example'
        printf '%s\n' '    port: 443'
        printf '%s\n' '    uuid: b831381d-6324-4d53-ad4f-8cda48b30811'
        printf '%s\n' '    network: grpc'
        printf '%s\n' '    tls: true'
        printf '%s\n' '    servername: "multi.example"'
        printf '%s\n' '    grpc-opts:'
        printf '%s\n' '      grpc-service-name: GunService'
        printf '%s\n' '      grpc-mode: multi'
        printf '%s\n' '  - name: cempty'
        printf '%s\n' '    type: vmess'
        printf '%s\n' '    server: 1.2.3.4'
        printf '%s\n' '    port: 443'
        printf '%s\n' '    uuid: b831381d-6324-4d53-ad4f-8cda48b30811'
        printf '%s\n' '    alterId: 0'
        printf '%s\n' '    cipher: auto'
        printf '%s\n' '    network: ws'
        printf '%s\n' '    tls: true'
        printf '%s\n' '    servername: ""'
        printf '%s\n' '    ws-opts:'
        printf '%s\n' '      path: "/empty"'
        printf '%s\n' '      headers:'
        printf '%s\n' '        Host: "cdn.example"'
        printf '%s\n' '  - name: cquic'
        printf '%s\n' '    type: vless'
        printf '%s\n' '    server: quic.example'
        printf '%s\n' '    port: 443'
        printf '%s\n' '    uuid: b831381d-6324-4d53-ad4f-8cda48b30811'
        printf '%s\n' '    network: quic'
        printf '%s\n' '    tls: true'
        printf '%s\n' '    quic-opts:'
        printf '%s\n' '      security: srtp'
        printf '%s\n' '      key: clash-key'
        printf '%s\n' '  - name: cxhttp'
        printf '%s\n' '    type: vless'
        printf '%s\n' '    server: xh.example'
        printf '%s\n' '    port: 443'
        printf '%s\n' '    uuid: b831381d-6324-4d53-ad4f-8cda48b30811'
        printf '%s\n' '    network: xhttp'
        printf '%s\n' '    tls: true'
        printf '%s\n' '    xhttp-opts:'
        printf '%s\n' '      path: /xh'
        printf '%s\n' '      host: xh.example'
        printf '%s\n' '      mode: stream-up'
        printf '%s\n' '      extra:'
        printf '%s\n' '        xPaddingBytes: "100-1000"'
      } > clash-ws.yml
      janet "$script" normalize --format clash --input clash-ws.yml --output clash-ws.json
      jq -e '.[0].transport.type == "ws" and .[0].transport.path == "/ws" and .[0].transport.host == "cdn.example" and .[0].tls.serverName == "sni.example"' clash-ws.json >/dev/null
      jq -e '.[1].transport.type == "grpc" and .[1].transport.serviceName == "GunService" and .[1].transport.mode == "gun"' clash-ws.json >/dev/null
      jq -e '.[2].name == "qline" and .[2].transport.path == "/q" and .[2].transport.host == "q.example" and .[2].tls.serverName == "q.example"' clash-ws.json >/dev/null
      jq -e '.[3].name == "cmulti" and .[3].transport.mode == "multi" and .[3].transport.serviceName == "GunService"' clash-ws.json >/dev/null
      jq -e '.[4].name == "cempty" and .[4].server == "1.2.3.4" and .[4].tls.serverName == "cdn.example" and .[4].transport.host == "cdn.example" and .[4].transport.path == "/empty"' clash-ws.json >/dev/null
      jq -e '.[5].name == "cquic" and .[5].transport.type == "quic" and .[5].transport.headerType == "srtp" and .[5].transport.key == "clash-key" and .[5].transport.path == null' clash-ws.json >/dev/null
      jq -e '.[6].name == "cxhttp" and .[6].transport.type == "xhttp" and .[6].transport.mode == "stream-up" and .[6].transport.path == "/xh" and .[6].transport.extra.xPaddingBytes == "100-1000"' clash-ws.json >/dev/null
      janet "$script" render --model model.json --nodes clash-ws.json --rule-set remote --labels clash-ws-labels.json --output clash-ws-engine.json
      jq -e 'any(.outbounds[]; .tag == "cws" and .transport.type == "ws" and .transport.path == "/ws" and .transport.headers.Host == "cdn.example") and any(.outbounds[]; .tag == "cgrpc" and .transport.type == "grpc" and .transport.service_name == "GunService") and all(.outbounds[]; .tag != "cmulti" and .tag != "cquic" and .tag != "cxhttp") and any(.outbounds[]; .tag == "cempty" and .tls.server_name == "cdn.example" and .transport.headers.Host == "cdn.example")' clash-ws-engine.json >/dev/null
      sing-box check -c clash-ws-engine.json
      janet "$script" render --model model.json --nodes clash-ws.json --engine xray --rule-set remote --labels clash-ws-xray-labels.json --output clash-ws-xray.json
      jq -e 'any(.outbounds[]; .streamSettings.network == "ws" and .streamSettings.wsSettings.path == "/ws" and .streamSettings.wsSettings.host == "cdn.example") and any(.outbounds[]; .streamSettings.network == "grpc" and .streamSettings.grpcSettings.serviceName == "GunService" and .tag == "cgrpc" and .streamSettings.grpcSettings.multiMode == null) and any(.outbounds[]; .tag == "cmulti" and .streamSettings.grpcSettings.multiMode == true) and any(.outbounds[]; .tag == "cempty" and .streamSettings.tlsSettings.serverName == "cdn.example" and .streamSettings.wsSettings.host == "cdn.example") and any(.outbounds[]; .tag == "cxhttp" and .streamSettings.xhttpSettings.mode == "stream-up" and .streamSettings.xhttpSettings.extra.xPaddingBytes == "100-1000") and all(.outbounds[]; .streamSettings.network != "quic")' clash-ws-xray.json >/dev/null
      xray run -test -c clash-ws-xray.json
      printf '%s\n' '{"outbounds":[{"type":"vless","tag":"sbws","server":"ws.example","server_port":443,"uuid":"b831381d-6324-4d53-ad4f-8cda48b30811","tls":{"enabled":true,"server_name":"sni.example"},"transport":{"type":"ws","path":"/ws","headers":{"Host":"cdn.example"}}}]}' > sb-ws.json
      janet "$script" normalize --format sing-box --input sb-ws.json --output sb-ws-nodes.json
      jq -e '.[0].transport.type == "ws" and .[0].transport.path == "/ws" and .[0].transport.host == "cdn.example" and .[0].tls.enable == true and .[0].tls.serverName == "sni.example"' sb-ws-nodes.json >/dev/null
      janet "$script" render --model model.json --nodes sb-ws-nodes.json --rule-set remote --output sb-ws-engine.json
      jq -e 'any(.outbounds[]; .tag == "sbws" and .transport.type == "ws" and .transport.headers.Host == "cdn.example" and .transport.path == "/ws")' sb-ws-engine.json >/dev/null
      sing-box check -c sb-ws-engine.json
      jq '.defaultTarget = {"protocol": ["hysteria2"]}' model.json > hy-target.json
      if janet "$script" render --model hy-target.json --nodes any.json --engine xray --rule-set remote --output hy-target-xray.json >hy-target.out 2>hy-target.err; then
        echo "hysteria2 defaultTarget became direct on xray" >&2
        exit 1
      fi
      grep -q 'refusing direct' hy-target.err
      printf '%s\n' 'anytls://secret@only.example:443#only' > only-any.txt
      janet "$script" normalize --format share-links --input only-any.txt --output only-any.json
      if janet "$script" render --model model.json --nodes only-any.json --engine xray --rule-set remote --output only-xray.json >only-xray.out 2>only-xray.err; then
        echo "xray render of only anytls installed direct" >&2
        exit 1
      fi
      grep -q 'refusing direct' only-xray.err
      ss_user=$(printf '%s' 'aes-256-gcm:secret' | base64 -w0)
      printf '%s\n' "ss://''${ss_user}@ss.example:8388#shadow" > ss.txt
      janet "$script" normalize --format share-links --input ss.txt --output ss.json
      jq -e '.[0].protocol == "shadowsocks" and .[0].shadowsocks.method == "aes-256-gcm" and .[0].shadowsocks.password == "secret"' ss.json >/dev/null
      janet "$script" render --model model.json --nodes ss.json --rule-set remote --output ss-engine.json
      jq -e 'any(.outbounds[]; .type == "shadowsocks" and .method == "aes-256-gcm" and .password == "secret")' ss-engine.json >/dev/null
      sing-box check -c ss-engine.json
      janet "$script" render --model model.json --nodes ss.json --engine xray --rule-set remote --labels ss-xray-labels.json --output ss-xray.json
      jq -e 'any(.outbounds[]; .protocol == "shadowsocks" and .settings.servers[0].method == "aes-256-gcm")' ss-xray.json >/dev/null
      jq -e '.shadow.protocol == "shadowsocks"' ss-xray-labels.json >/dev/null
      printf '%s\n' '- {name: clash-any, type: anytls, server: clash-any.example, port: 443, password: secret}' > clash-any.txt
      printf '%s\n' '- {name: clash-hy, type: hysteria2, server: clash-hy.example, port: 443, password: secret}' >> clash-any.txt
      janet "$script" normalize --format clash --input clash-any.txt --output clash-any.json
      jq -e '.[0].protocol == "anytls" and .[0].anytls.password == "secret" and .[0].tls.enable == true and .[0].tls.serverName == "clash-any.example"' clash-any.json >/dev/null
      jq -e '.[1].protocol == "hysteria2" and .[1].tls.enable == true and .[1].tls.serverName == "clash-hy.example"' clash-any.json >/dev/null
      printf '%s\n' '{"outbounds":[{"type":"anytls","tag":"sb-any","server":"sb-any.example","server_port":443,"password":"secret"},{"type":"hysteria2","tag":"sb-hy","server":"sb-hy.example","server_port":443,"password":"secret"},{"type":"tuic","tag":"sb-tuic","server":"sb-tuic.example","server_port":443,"uuid":"b831381d-6324-4d53-ad4f-8cda48b30811","password":"secret"},{"type":"vless","tag":"sb-keep","server":"keep.example","server_port":443,"uuid":"b831381d-6324-4d53-ad4f-8cda48b30811"}]}' > sb-any.json
      janet "$script" normalize --format sing-box --input sb-any.json --output sb-any-nodes.json
      jq -e '.[0].protocol == "anytls" and .[0].anytls.password == "secret" and .[0].tls.enable == true and .[0].tls.serverName == "sb-any.example"' sb-any-nodes.json >/dev/null
      jq -e '.[1].tls.enable == true and .[1].tls.serverName == "sb-hy.example" and .[2].tls.enable == true and .[2].tls.serverName == "sb-tuic.example" and .[3].protocol == "vless" and .[3].tls.enable == false' sb-any-nodes.json >/dev/null
      janet "$script" render --model model.json --nodes sb-any-nodes.json --rule-set remote --output sb-any-engine.json
      jq -e 'any(.outbounds[]; .type == "anytls" and .password == "secret" and .tls.enabled == true and .tls.server_name == "sb-any.example")' sb-any-engine.json >/dev/null
      sing-box check -c sb-any-engine.json
      cat > block.json <<'EOF'
      {"mode":"rule-based","defaultTarget":"block","blockQuic":false,"groups":{},"rules":[],"subscriptionNames":[],"dns":{"domestic":{"resolvers":[],"domains":[]},"remote":{"resolvers":[],"via":"direct"},"fakeIp":{"enable":false,"exclude":[]},"hosts":{},"forwarders":{},"ipv6Answers":"keep"}}
      EOF
      janet "$script" render --model block.json --nodes nodes.json --rule-set remote --output block-engine.json
      jq -e '.route.final == "direct" and any(.route.rules[]; .action == "reject")' block-engine.json >/dev/null
      sing-box check -c block-engine.json
      jq -e '.inbounds[] | select(.type == "tun") | .stack == "gvisor"' engine.json >/dev/null
      printf '%s\n' '{"outbounds":[{"type":"vless","tag":"a","server":"203.0.113.9","server_port":443,"uuid":"b831381d-6324-4d53-ad4f-8cda48b30811","tls":{"enabled":true,"server_name":"www.example.com","utls":{"enabled":true,"fingerprint":"chrome"}}}]}' > sb.json
      janet "$script" normalize --format sing-box --input sb.json --output utls.json
      jq -e '.[0].tls.utls == "chrome"' utls.json >/dev/null
      janet "$script" render --model model.json --nodes utls.json --engine xray --rule-set remote --output xray.json
      jq -e '.outbounds[] | select(.tag == "a") | .streamSettings.tlsSettings.fingerprint == "chrome"' xray.json >/dev/null
      jq '.rules = [
        {"match":{"port":[123],"protocol":"udp"},"target":"direct"},
        {"match":{"port":[80,443]},"target":"direct"},
        {"match":{"port":["1000-2000"]},"target":"direct"}
      ]' model.json > port-model.json
      janet "$script" render --model port-model.json --nodes nodes.json --engine xray --rule-set remote --output port-xray.json
      jq -e 'any(.routing.rules[]; .port == 123 and .network == "udp")' port-xray.json >/dev/null
      jq -e 'any(.routing.rules[]; .port == "80,443")' port-xray.json >/dev/null
      jq -e 'any(.routing.rules[]; .port == "1000-2000")' port-xray.json >/dev/null
      janet "$script" render --model port-model.json --nodes nodes.json --rule-set remote --output port-sing.json
      jq -e 'any(.route.rules[]; .port == [123] and .network == "udp")' port-sing.json >/dev/null
      jq -e 'any(.route.rules[]; .port == [80,443])' port-sing.json >/dev/null
      jq -e 'any(.route.rules[]; .port == ["1000-2000"])' port-sing.json >/dev/null
      jq 'del(.rules[] | select(.match.port == ["1000-2000"]))' port-model.json > port-num-model.json
      janet "$script" render --model port-num-model.json --nodes nodes.json --rule-set remote --output port-num.json
      sing-box check -c port-num.json
      printf '%s\n' '{"outbounds":[{"type":"vless","tag":"r","server":"203.0.113.8","server_port":443,"uuid":"b831381d-6324-4d53-ad4f-8cda48b30811","tls":{"enabled":true,"server_name":"www.example.com","reality":{"enabled":true,"public_key":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","short_id":"abcd"},"utls":{"enabled":true,"fingerprint":"chrome"}}}]}' > reality.json
      janet "$script" normalize --format sing-box --input reality.json --output reality-nodes.json
      janet "$script" render --model model.json --nodes reality-nodes.json --engine xray --rule-set remote --output reality-xray.json
      jq -e '.outbounds[] | select(.tag == "r") | .streamSettings.realitySettings.fingerprint == "chrome"' reality-xray.json >/dev/null
      jq '. + {engineSettings: {log: {level: "debug"}}}' model.json > merge-model.json
      janet "$script" render --model merge-model.json --nodes nodes.json --rule-set remote --output merged.json
      jq -e '.log.level == "debug" and any(.inbounds[]; .type == "tun" and .stack == "gvisor")' merged.json >/dev/null
      sing-box check -c merged.json
      mkdir -p "$TMPDIR/fake-bin"
      printf '%s\n' '#!/bin/sh' 'printf "%s\n" "$*" >> "$JANUS_GETENT_LOG"' 'printf "%s\n" "203.0.113.50 example.test"' > "$TMPDIR/fake-bin/getent"
      chmod +x "$TMPDIR/fake-bin/getent"
      # v2ray geoip: country us, CIDR 203.0.113.50/32. An unread address leaves region unset.
      printf '\012\016\012\002us\022\010\012\004\313\000\161\062\020\040' > geo.dat
      jq '. + {officialRegions: ["us"], labels: {region: {type: "region", rules: [{match: {kind: "geoip"}}]}}}' model.json > geo-model.json
      jq '[.[0] | .name = "cnix/a" | .server = "example.test"]' nodes.json > geo-nodes.json
      resolve_env=(env -u JANUS_DIG JANUS_GETENT_LOG="$TMPDIR/getent.log" PATH="$TMPDIR/fake-bin:$PATH")
      if "''${resolve_env[@]}" janet "$script" labels --model geo-model.json --nodes geo-nodes.json --resolve --geoip geo.dat > geo-labels.json; then
        :
      else
        echo "geoip resolve still passes :pipe to os/execute" >&2
        exit 1
      fi
      grep -F -q 'hosts example.test' "$TMPDIR/getent.log"
      jq -e '.["cnix/a"].region == "us"' geo-labels.json >/dev/null
      : > "$TMPDIR/getent.log"
      "''${resolve_env[@]}" janet "$script" render --model geo-model.json --nodes geo-nodes.json --engine sing-box --rule-set remote --resolve --geoip geo.dat --labels sing-labels.json --output sing-geo.json
      sing-box check -c sing-geo.json
      jq -e '.["cnix/a"].region == "us"' sing-labels.json >/dev/null
      "''${resolve_env[@]}" janet "$script" render --model geo-model.json --nodes geo-nodes.json --engine xray --rule-set remote --resolve --geoip geo.dat --labels xray-labels.json --output xray-geo.json
      jq -e '.["cnix/a"].region == "us"' xray-labels.json >/dev/null
      jq -e 'any(.outbounds[]; .protocol == "vmess")' xray-geo.json >/dev/null
      mkdir -p "$TMPDIR/empty-bin"
      janet_bin=$(dirname "$(command -v janet)")
      sync_bin=$(command -v sync)
      printf '%s\n' '#!/bin/sh' 'printf "%s\n" "203.0.113.50"' > "$TMPDIR/fake-dig"
      chmod +x "$TMPDIR/fake-dig"
      dig_env=(env JANUS_DIG="$TMPDIR/fake-dig" JANUS_SYNC="$sync_bin" PATH="$TMPDIR/empty-bin:$janet_bin")
      "''${dig_env[@]}" janet "$script" render --model geo-model.json --nodes geo-nodes.json --engine sing-box --rule-set remote --resolve --geoip geo.dat --labels dig-labels.json --output dig-geo.json
      jq -e '.["cnix/a"].region == "us"' dig-labels.json >/dev/null
      sing-box check -c dig-geo.json
      # A resolver that cannot be started is a failed lookup. The render still finishes.
      miss_env=(env -u JANUS_DIG JANUS_SYNC="$sync_bin" PATH="$TMPDIR/empty-bin:$janet_bin")
      if "''${miss_env[@]}" janet "$script" render --model geo-model.json --nodes geo-nodes.json --engine sing-box --rule-set remote --resolve --geoip geo.dat --labels miss-labels.json --output miss-geo.json; then
        :
      else
        echo "a missing resolver still aborts the render" >&2
        exit 1
      fi
      jq -e '.["cnix/a"] | has("region") | not' miss-labels.json >/dev/null
      sing-box check -c miss-geo.json
      bad_dig=(env JANUS_DIG="$TMPDIR/no-such-dig" JANUS_SYNC="$sync_bin" PATH="$TMPDIR/empty-bin:$janet_bin")
      "''${bad_dig[@]}" janet "$script" render --model geo-model.json --nodes geo-nodes.json --engine sing-box --rule-set remote --resolve --geoip geo.dat --labels bad-dig-labels.json --output bad-dig-geo.json
      jq -e '.["cnix/a"] | has("region") | not' bad-dig-labels.json >/dev/null
      echo ok > "$out"
    '';
  eval-boot-install =
    pkgs.runCommand "eval-boot-install" {
      nativeBuildInputs = [pkgs.bash pkgs.coreutils pkgs.gnused];
    } ''
      set -eu
      closure=$TMPDIR/closure
      mkdir -p "$closure" "$TMPDIR/boot/extlinux" "$TMPDIR/state"
      printf 'console=ttyS0\n' > "$closure/kernel-params"
      printf 'new-kernel\n' > "$closure/kernel"
      printf 'new-initrd\n' > "$closure/initrd"
      printf 'old-kernel\n' > "$TMPDIR/boot/vmlinuz"
      printf 'old-initrd\n' > "$TMPDIR/boot/initrd"
      printf 'old cmdline\n' > "$TMPDIR/boot/cmdline.txt"
      printf '%s\n' 'DEFAULT janus' 'LABEL janus' '  LINUX /vmlinuz' '  INITRD /initrd' '  APPEND old' '  FDT /board.dtb' '  FDTDIR /' > "$TMPDIR/boot/extlinux.conf"
      printf '%s\n' 'timeout: 0' '    cmdline: old' > "$TMPDIR/boot/limine.conf"
      mkdir -p "$TMPDIR/boot/EFI/BOOT" "$closure/etc/janus"
      printf 'old-efi\n' > "$TMPDIR/boot/EFI/BOOT/BOOTX64.EFI"
      printf 'new-efi\n' > "$closure/etc/janus/BOOTX64.EFI"
      JANUS_BOOT_DIR=$TMPDIR/boot JANUS_STATE_DIR=$TMPDIR/state bash ${self.packages.${pkgs.stdenv.hostPlatform.system}.bootInstall} install "$closure"
      grep -q "init=$closure/init" "$TMPDIR/boot/cmdline.txt"
      grep -q new-kernel "$TMPDIR/boot/vmlinuz"
      grep -q 'FDT /board.dtb' "$TMPDIR/boot/extlinux.conf"
      grep -q 'FDTDIR /' "$TMPDIR/boot/extlinux.conf"
      grep -q "cmdline: console=ttyS0 init=$closure/init" "$TMPDIR/boot/limine.conf"
      grep -q new-efi "$TMPDIR/boot/EFI/BOOT/BOOTX64.EFI"
      grep -q old-efi "$TMPDIR/state/boot-previous/EFI/BOOT/BOOTX64.EFI"
      grep -q old-kernel "$TMPDIR/state/boot-previous/vmlinuz"
      JANUS_BOOT_DIR=$TMPDIR/boot JANUS_STATE_DIR=$TMPDIR/state bash ${self.packages.${pkgs.stdenv.hostPlatform.system}.bootInstall} restore
      grep -q old-kernel "$TMPDIR/boot/vmlinuz"
      grep -q old-efi "$TMPDIR/boot/EFI/BOOT/BOOTX64.EFI"
      grep -q 'old cmdline' "$TMPDIR/boot/cmdline.txt"
      echo ok > "$out"
    '';
  eval-monitoring = let
    off = mk [base];
    flows = mk [
      base
      {
        janus.network.wans.main = {
          uplink = "wan";
          mode = "dhcp";
        };
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.monitoring.flows.export.collector = "192.0.2.10";
        janus.monitoring.flows.export.port = 4739;
        janus.monitoring.prometheus = {
          enable = true;
          zones = ["lan"];
        };
      }
    ];
    netflow = mk [
      base
      {
        janus.network.wans.main = {
          uplink = "wan";
          mode = "dhcp";
        };
        janus.monitoring.flows.export = {
          collector = "collector.example";
          protocol = "netflow9";
        };
      }
    ];
    scoped = mk [
      base
      {janus.monitoring.scope = "flows";}
    ];
    named = mk [
      base
      {
        janus.network.wans.main = {
          uplink = "wan";
          mode = "dhcp";
        };
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.monitoring.interfaces = ["main" "lan"];
        janus.monitoring.flows.export.collector = "192.0.2.10";
      }
    ];
    opened = mk [
      base
      {
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.monitoring.prometheus.enable = true;
      }
    ];
    start = flows.config.systemd.services.janus-flow-export.serviceConfig.ExecStart;
    namedStart = named.config.systemd.services.janus-flow-export.serviceConfig.ExecStart;
    metrics = lib.removeSuffix " collect" flows.config.systemd.services.janus-metrics.serviceConfig.ExecStart;
    rules = flows.config.networking.nftables.tables.janus.content;
    openedRules = opened.config.networking.nftables.tables.janus.content;
  in
    pkgs.runCommand "eval-monitoring" {
      nativeBuildInputs = [pkgs.jq];
    } ''
      set -eu
      test ${
        if off.config.services.prometheus.exporters.node.enable
        then "yes"
        else "no"
      } = no
      test ${
        if off.config.systemd.services ? janus-flow-export
        then "yes"
        else "no"
      } = no
      echo ${lib.escapeShellArg (lib.concatStringsSep "\n" scoped.config.warnings)} | grep -q 'flows.export.collector is unset'
      test ${lib.escapeShellArg flows.config.systemd.services.janus-flow-export.environment.JANUS_FLOW_VERSION} = 10
      test ${lib.escapeShellArg flows.config.systemd.services.janus-flow-export.environment.JANUS_COLLECTOR} = 192.0.2.10:4739
      echo ${lib.escapeShellArg start} | grep -q eth0
      echo ${lib.escapeShellArg start} | grep -q br-lan
      echo ${lib.escapeShellArg namedStart} | grep -q 'janus-flow-export eth0 br-lan'
      if echo ${lib.escapeShellArg namedStart} | grep -q 'janus-flow-export main'; then
        echo "configuration name main was passed to softflowd" >&2
        exit 1
      fi
      test ${lib.escapeShellArg netflow.config.systemd.services.janus-flow-export.environment.JANUS_FLOW_VERSION} = 9
      test ${
        if flows.config.services.prometheus.exporters.node.enable
        then "yes"
        else "no"
      } = yes
      test ${toString flows.config.services.prometheus.exporters.node.port} = 9100
      test ${lib.escapeShellArg flows.config.services.prometheus.exporters.node.listenAddress} = '[::]'
      echo ${lib.escapeShellArg (lib.concatStringsSep " " flows.config.services.prometheus.exporters.node.extraFlags)} | grep -q textfile
      cat > rules.nft <<'EOF'
      ${rules}
      EOF
      grep -q 9100 rules.nft
      grep -q br-lan rules.nft
      cat > opened.nft <<'EOF'
      ${openedRules}
      EOF
      grep 'tcp dport 9100 accept' opened.nft | grep -q tailscale0
      if grep 'tcp dport 9100 accept' opened.nft | grep -q br-lan; then
        echo "port 9100 is accepted on the LAN" >&2
        exit 1
      fi
      drop=$(grep -n 'tcp dport 9100 drop' opened.nft | head -1 | cut -d: -f1)
      test -n "$drop"
      if grep -q 'iifname { "br-lan" } accept' opened.nft; then
        echo "lan input drop still accepted every LAN packet to the router" >&2
        exit 1
      fi
      dir=$TMPDIR/metrics
      mkdir -p "$dir/subs"
      printf '%s\n' '2026-01-02T03:04:05Z' > "$dir/subs/main.stamp"
      printf '%s\n' 'fetch failed' > "$dir/subs/main.error"
      printf '%s\n' '2026-01-03T00:00:00Z' > "$dir/geo.stamp"
      printf '%s\n' '{"proxy":{"node":"fallback","default":"fallback"}}' > "$dir/selection.json"
      jq -n '{proxies:{"sel-abc":{now:"chosen",history:[]},chosen:{history:[{delay:42}]}}}' > "$dir/proxies.json"
      JANUS_ENGINE_UP=1 \
        JANUS_SUBSCRIPTION_DIR=$dir/subs \
        JANUS_GEODATA_STAMP=$dir/geo.stamp \
        JANUS_GEODATA_ERROR=$dir/no-such-error \
        JANUS_SELECTION=$dir/selection.json \
        JANUS_PROXIES=$dir/proxies.json \
        ${metrics} render > "$dir/metrics.prom"
      grep -q '^janus_engine_up 1$' "$dir/metrics.prom"
      grep -q 'janus_subscription_refresh_error{subscription="main"} 1' "$dir/metrics.prom"
      grep -q "janus_subscription_refresh_timestamp_seconds{subscription=\"main\"} $(date -u -d 2026-01-02T03:04:05Z +%s)" "$dir/metrics.prom"
      grep -q "janus_geodata_refresh_timestamp_seconds $(date -u -d 2026-01-03T00:00:00Z +%s)" "$dir/metrics.prom"
      grep -q '^janus_geodata_refresh_error 0$' "$dir/metrics.prom"
      grep -q 'janus_proxy_selected{node="chosen"} 1' "$dir/metrics.prom"
      grep -q 'janus_proxy_latency_milliseconds{node="chosen"} 42' "$dir/metrics.prom"
      if grep -q fallback "$dir/metrics.prom"; then
        echo "selection.json overrode the live engine choice" >&2
        exit 1
      fi
      printf 'chosen\t42\nother\t7\n' > "$dir/picked"
      JANUS_ENGINE_UP=1 \
        JANUS_SUBSCRIPTION_DIR=$dir/subs \
        JANUS_GEODATA_STAMP=$dir/geo.stamp \
        JANUS_GEODATA_ERROR=$dir/no-such-error \
        JANUS_PICKED=$dir/picked \
        ${metrics} render > "$dir/xray.prom"
      grep -q 'janus_proxy_selected{node="chosen"} 1' "$dir/xray.prom"
      grep -q 'janus_proxy_selected{node="other"} 1' "$dir/xray.prom"
      grep -q 'janus_proxy_latency_milliseconds{node="chosen"} 42' "$dir/xray.prom"
      grep -q 'janus_proxy_latency_milliseconds{node="other"} 7' "$dir/xray.prom"
      echo ok > "$out"
    '';
  eval-monitoring-collector = fail "eval-monitoring-collector" [
    base
    {janus.monitoring.flows.export.collector = "192.0.2.10:4739";}
  ];
  eval-monitoring-zone = fail "eval-monitoring-zone" [
    base
    {janus.monitoring.prometheus.enable = true;}
    {janus.monitoring.prometheus.zones = ["missing"];}
  ];
  eval-monitoring-iface = fail "eval-monitoring-iface" [
    base
    {janus.monitoring.interfaces = ["nope"];}
  ];
  eval-refresh-error =
    pkgs.runCommand "eval-refresh-error" {
      nativeBuildInputs = [pkgs.jq pkgs.util-linux];
    } ''
      set -eu
      root=$TMPDIR/root
      mkdir -p "$root/bin" "$root/etc/janus" "$root/var/lib/janus"
      cat > "$root/bin/janet" << 'EOF'
      #!/bin/sh
      exit 1
      EOF
      chmod +x "$root/bin/janet"
      printf '%s\n' '[]' > "$root/etc/janus/geodata-tags.json"
      printf '%s\n' '{}' > "$root/etc/janus/geodata-sources.json"
      printf '%s\n' '{}' > "$root/etc/janus/proxy-model.json"
      printf '%s\n' '[]' > "$root/etc/janus/nodes-manual.json"
      printf '%s\n' '[]' > "$root/etc/janus/nodes-built.json"
      {
        printf '%s\n' 'set -euo pipefail' 'compgen() { return 1; }' 'JANUS_ENGINE=sing-box' 'JANUS_SCRIPT=unused' 'JANUS_FAIL_MODE=closed' 'JANUS_INTERCEPT=0' 'JANUS_DNS_TPROXY=0' 'JANUS_EGRESS_TABLE='
        sed -e "s|/var/lib/janus|$root/var/lib/janus|g" -e "s|/etc/janus|$root/etc/janus|g" ${../pkgs/janus-engine.sh}
      } > "$root/run.sh"
      export PATH="$root/bin:$PATH"
      if bash "$root/run.sh" geodata-refresh; then
        echo "geo refresh succeeded despite a failed render" >&2
        exit 1
      fi
      grep -q 'render after geo refresh failed' "$root/var/lib/janus/geodata/refresh.error"
      echo ok > "$out"
    '';
  eval-build-host = pkgs.runCommand "eval-build-host" {} ''
    set -eu
    JANUS_BUILD_LIB=1
    # shellcheck disable=SC1091
    . ${../pkgs/janus-build.sh}
    bindir=$TMPDIR/bin
    mkdir -p "$bindir"
    cat > "$bindir/uname" << 'EOF'
    #!/bin/sh
    printf '%s\n' "$JANUS_UNAME"
    EOF
    cat > "$bindir/nix" << 'EOF'
    #!/bin/sh
    # aarch64 fleet eval is `nix eval --impure`. x86_64 is `nix eval`.
    if [ "$1" = eval ] && [ "$2" = --impure ]; then
      printf '%s\n' impure
      exit 0
    fi
    printf '%s\n' pure
    exit 0
    EOF
    chmod +x "$bindir/uname" "$bindir/nix"
    export PATH="$bindir:$PATH"
    export JANUS_UNAME=x86_64
    test "$(host_nix_system)" = x86_64-linux
    test "$(nix_fleet eval --raw x)" = pure
    JANUS_UNAME=aarch64
    test "$(host_nix_system)" = aarch64-linux
    test "$(nix_fleet eval --raw x)" = impure
    if refuse_build_host aarch64-linux potato x86_64-linux >"$TMPDIR/out" 2>"$TMPDIR/err"; then
      echo "expected a build-host mismatch to fail" >&2
      exit 1
    fi
    grep -q 'this machine is aarch64-linux' "$TMPDIR/err"
    grep -q "host 'potato' is set to build on x86_64-linux" "$TMPDIR/err"
    linkdir=$TMPDIR/links
    mkdir -p "$linkdir"
    (
      cd "$linkdir"
      ln -s /nix/store/old result
      prepare_image_link potato
      test -d result
      test ! -L result
      prepare_image_link other
      test -d result
    )
    if ( cd "$linkdir" && rm -rf result && echo x > result && prepare_image_link potato ); then
      echo "a file named result was accepted" >&2
      exit 1
    fi
    if ( cd "$linkdir" && prepare_image_link '../outside' ); then
      echo "host name '../outside' was accepted" >&2
      exit 1
    fi
    cat > "$bindir/nix" << 'EOF'
    #!/bin/sh
    printf '%s\n' "$*" >> "$JANUS_NIX_LOG"
    printf '%s\n' /nix/store/fake-image
    EOF
    export JANUS_NIX_LOG=$TMPDIR/nix-args
    export JANUS_UNAME=x86_64
    require_build_host() { return 0; }
    (
      cd "$linkdir"
      rm -rf result
      build_host_image potato
    )
    grep -F -q -- 'build --no-link --print-out-paths .#nixosConfigurations.potato.config.system.build.janusImage' "$JANUS_NIX_LOG"
    test -d "$linkdir/result"
    test ! -L "$linkdir/result"
    test -L "$linkdir/result/potato"
    test "$(readlink "$linkdir/result/potato")" = /nix/store/fake-image
    echo ok > "$out"
  '';
  eval-audit = let
    os = mk [
      base
      {
        janus.monitoring.audit.enable = true;
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
      }
    ];
    bin = os.config.environment.etc."janus/bin/janus-audit".source;
    spec = os.config.environment.etc."janus/audit.json".text;
  in
    pkgs.runCommand "eval-audit" {
      nativeBuildInputs = [pkgs.jq pkgs.util-linux];
    } ''
            set -eu
            printf '%s\n' ${lib.escapeShellArg spec} | jq -e '.enable == true and (.cidrs | index("192.168.10.1/24"))' >/dev/null
            printf '%s\n' '[DESTROY] tcp 6 src=192.168.10.20 dst=203.0.113.9 sport=40000 dport=443 packets=2 bytes=40 src=203.0.113.9 dst=192.168.10.20 sport=443 dport=40000 packets=2 bytes=60' | ${bin} parse > one.json
            jq -e '.proto == "tcp" and .src == "192.168.10.20" and .dst == "203.0.113.9" and .sport == 40000 and .dport == 443 and .bytes == 100 and .domain == null' one.json >/dev/null
            dir=$TMPDIR/audit
            mkdir -p "$dir"
            jq -nc --arg path "$dir/log.jsonl" '{enable:true, retention:"7d", path:$path, cidrs:["192.168.10.1/24"]}' > "$dir/audit.json"
            now=$(date +%s)
            {
              printf '{"proto":"tcp","src":"192.168.10.20","dst":"203.0.113.9","sport":1,"dport":443,"bytes":1,"start":"x","end":"x","domain":null,"end_unix":%s}\n' "$now"
              printf '%s\n' '{"proto":"tcp","src":"192.168.10.20","dst":"203.0.113.9","sport":1,"dport":443,"bytes":1,"start":"x","end":"x","domain":null,"end_unix":1}'
              printf '%s\n' '{"proto":"tcp","src":"192.168.10.20","dst":"203.0.113.9","sport":1,"dport":443,"bytes":1,"start":"x","end":"x","domain":null,"end_unix":"soon"}'
              printf '%s' '{"proto":"tcp","trunc'
            } > "$dir/log.jsonl"
            {
              printf '%s\n' '[DESTROY] tcp 6 src=10.0.0.8 dst=203.0.113.9 sport=1 dport=443 packets=1 bytes=1 src=203.0.113.9 dst=10.0.0.8 sport=443 dport=1 packets=1 bytes=1'
              printf '%s\n' '[DESTROY] tcp 6 src=192.168.10.20 dst=203.0.113.9 sport=40000 dport=443 packets=2 bytes=40 src=203.0.113.9 dst=192.168.10.20 sport=443 dport=40000 packets=2 bytes=60'
            } | JANUS_AUDIT_JSON=$dir/audit.json JANUS_AUDIT_FEED=1 ${bin} record
            test "$(wc -l < "$dir/log.jsonl" | tr -d '[:space:]')" = 2
            jq -e '.src == "192.168.10.20"' "$dir/log.jsonl" >/dev/null
            if grep -q trunc "$dir/log.jsonl"; then
              echo "a truncated audit line still fails startup" >&2
              exit 1
            fi
            if grep -q soon "$dir/log.jsonl"; then
              echo "a non-numeric end_unix still stays in the audit log" >&2
              exit 1
            fi
            jq -s -e 'map(select(.end_unix == 1)) | length == 0' "$dir/log.jsonl" >/dev/null
            grep -q 'end_unix | numbers' ${bin}
            real_sync=$(command -v sync)
            mkdir -p "$dir/spy"
            cat > "$dir/spy/sync" <<EOF
      #!/bin/sh
      printf '%s\n' "\$*" >> "$dir/sync.log"
      exec "$real_sync" "\$@"
      EOF
            chmod +x "$dir/spy/sync"
            sed -n '/^prune_log()/,/^}/p' ${../pkgs/janus-audit.sh} > "$dir/prune.sh"
            . "$dir/prune.sh"
            # prune_log assigns dir. Keep the paths from before that call.
            sync_log=$dir/sync.log
            beside=$dir/beside
            mkdir -p "$beside"
            printf '%s\n' '{"proto":"tcp","src":"192.168.10.20","dst":"203.0.113.9","sport":1,"dport":443,"bytes":1,"start":"x","end":"x","domain":null,"end_unix":9999999999}' > "$beside/connections.jsonl"
            : > "$sync_log"
            PATH="$dir/spy:$PATH" prune_log "$beside/connections.jsonl" 604800
            grep -F -- "-- $beside/.prune." "$sync_log" >/dev/null
            grep -qxF -- "-- $beside" "$sync_log"
            echo ok > "$out"
    '';
  eval-slots = let
    os = mk [
      base
      {janus.storage.slots.enable = true;}
    ];
    off = mk [base];
    slotRule = slot: key: uuid: link: "ACTION==\"add|change\", SUBSYSTEM==\"block\", ENV{janus.slot}${slot}, ENV{${key}}==\"${uuid}\", SYMLINK+=\"disk/by-janus/${link}\"";
    slotChecks = lib.concatMapStrings (key:
      lib.concatMapStrings ({
        slot,
        uuid,
        link,
      }: ''
        grep -qxF ${lib.escapeShellArg (slotRule slot key uuid link)} "$rules"
      '') [
        {
          slot = ''!="b"'';
          uuid = "4a414e55-5300-4000-8000-000000000002";
          link = "root";
        }
        {
          slot = ''!="b"'';
          uuid = "4a414e55-5300-4000-8000-000000000003";
          link = "nix";
        }
        {
          slot = ''=="b"'';
          uuid = "4a414e55-5300-4000-8000-000000000006";
          link = "root";
        }
        {
          slot = ''=="b"'';
          uuid = "4a414e55-5300-4000-8000-000000000007";
          link = "nix";
        }
      ]) ["PARTUUID" "ID_PART_ENTRY_UUID"];
    potato = mk [
      {
        janus.hardware.board = "le-potato";
        janus.access.ssh.authorizedKeys = [key];
        janus.storage.slots.enable = true;
      }
    ];
    potatoOff = mk [
      {
        janus.hardware.board = "le-potato";
        janus.access.ssh.authorizedKeys = [key];
      }
    ];
  in
    pkgs.runCommand "eval-slots" {
      nativeBuildInputs = [pkgs.systemd];
    } ''
      set -eu
      test ${lib.escapeShellArg os.config.fileSystems."/".device} = /dev/disk/by-janus/root
      test ${lib.escapeShellArg os.config.fileSystems."/nix".device} = /dev/disk/by-janus/nix
      test ${
        if os.config.system.build.janusImage.slots
        then "yes"
        else "no"
      } = yes
      test ${
        if lib.hasAttr "janus-slot-select" os.config.boot.initrd.systemd.services
        then "yes"
        else "no"
      } = no
      printf '%s\n' ${lib.escapeShellArg os.config.boot.initrd.services.udev.rules} > initrd.rules
      printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} > system.rules
      printf '%s\n' ${lib.escapeShellArg off.config.boot.initrd.services.udev.rules} > off-initrd.rules
      printf '%s\n' ${lib.escapeShellArg off.config.services.udev.extraRules} > off-system.rules
      grep -q by-janus off-initrd.rules && exit 1
      grep -q by-janus off-system.rules && exit 1
      for rules in initrd.rules system.rules; do
        grep -qxF 'ACTION=="add|change", SUBSYSTEM=="block", IMPORT{cmdline}="janus.slot"' "$rules"
        ${slotChecks}
      done
      udevadm verify --no-style --no-summary initrd.rules
      printf '%s\n' ${lib.escapeShellArg potato.config.boot.initrd.services.udev.rules} > potato-initrd.rules
      printf '%s\n' ${lib.escapeShellArg potato.config.services.udev.extraRules} > potato-system.rules
      for rules in potato-initrd.rules potato-system.rules; do
        udevadm verify --no-style --no-summary "$rules"
        ${slotChecks}
      done
      printf '%s\n' ${lib.escapeShellArg (builtins.unsafeDiscardStringContext potato.config.boot.initrd.systemd.services.janus-grow-state.script)} > potato-grow.sh
      printf '%s\n' ${lib.escapeShellArg (builtins.unsafeDiscardStringContext potatoOff.config.boot.initrd.systemd.services.janus-grow-state.script)} > potato-off-grow.sh
      printf '%s\n' ${lib.escapeShellArg (builtins.unsafeDiscardStringContext os.config.boot.initrd.systemd.services.janus-grow-state.script)} > gpt-grow.sh
      printf '%s\n' ${lib.escapeShellArg (builtins.unsafeDiscardStringContext off.config.boot.initrd.systemd.services.janus-grow-state.script)} > gpt-off-grow.sh
      bash -n potato-grow.sh potato-off-grow.sh gpt-grow.sh gpt-off-grow.sh
      grep -qxF 'wait_slot_links() { :; }' potato-off-grow.sh
      grep -qxF 'wait_slot_links() { :; }' gpt-off-grow.sh
      grep -q 'seq 1 600' potato-grow.sh
      grep -q 'seq 1 600' gpt-grow.sh
      if grep -q 'seq 1 50' potato-grow.sh || grep -q 'seq 1 50' gpt-grow.sh; then
        echo "slot grow still polls 50 times" >&2
        exit 1
      fi
      if grep -q '/dev/disk/by-janus/' potato-off-grow.sh || grep -q '/dev/disk/by-janus/' gpt-off-grow.sh; then
        echo "grow without slots waits for slot links" >&2
        exit 1
      fi
      # The set-end path is the first boot on a larger card. It ends with
      # exit 0, like the three early returns, and each of those returns
      # has called the real wait. A no-op function does not match.
      awk '
        /wait_slot_links\(\) \{ :; \}/ { noop = 1 }
        /for name in root nix/ { names = 1 }
        /link=\/dev\/disk\/by-janus\/\$name/ { link = 1 }
        /janus-gpt-fix set-end/ { phase = 1 }
        phase == 1 && /publish_state$/ { phase = 2 }
        phase == 2 && /^[[:space:]]*wait_slot_links$/ { phase = 3 }
        phase == 3 && /^[[:space:]]*exit 0$/ { setend = 1; phase = 0 }
        /wait_slot_links\(\)/ { next }
        /^[[:space:]]*wait_slot_links$/ { armed = 1; next }
        /^[[:space:]]*exit 0$/ && !armed { bad = 1 }
        /^[[:space:]]*exit 0$/ { armed = 0 }
        END { if (noop || !names || !link || !setend || bad) exit 1 }
      ' potato-grow.sh
      # GPT grow has the same early returns. The grow path ends after
      # the second publish_state, so the last wait must follow that call.
      awk '
        /wait_slot_links\(\) \{ :; \}/ { noop = 1 }
        /for name in root nix/ { names = 1 }
        /link=\/dev\/disk\/by-janus\/\$name/ { link = 1 }
        /wait_slot_links\(\)/ { next }
        /^[[:space:]]*publish_state$/ { last_publish = NR; armed = 0; next }
        /^[[:space:]]*wait_slot_links$/ { armed = 1; last_wait = NR; next }
        /^[[:space:]]*exit 0$/ && !armed { bad = 1 }
        /^[[:space:]]*exit 0$/ { armed = 0 }
        END { if (noop || !names || !link || !last_wait || last_wait < last_publish || bad) exit 1 }
      ' gpt-grow.sh
      echo ${lib.escapeShellArg os.config.environment.etc."janus/slots.json".text} | grep -q 4a414e55-5300-4000-8000-000000000007
      test -n ${lib.escapeShellArg os.config.system.build.janusSlotImages.name}
      echo ok > "$out"
    '';
  eval-boot-slot =
    pkgs.runCommand "eval-boot-slot" {
      nativeBuildInputs = [pkgs.bash pkgs.coreutils pkgs.gnused];
    } ''
      set -eu
      store=$TMPDIR/nix
      closure=/nix/store/closure
      kern=/nix/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-slotkern/Image
      kern_real=/nix/store/cccccccccccccccccccccccccccccccc-slotkern-real/Image
      initrd=/nix/store/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb-slotinit/initrd
      mkdir -p "$store''${closure#/nix}" "$TMPDIR/boot/extlinux" "$TMPDIR/state"
      printf 'console=ttyS0\n' > "$store''${closure#/nix}/kernel-params"
      # The kernel link hops through another /nix/store symlink. The files
      # exist only under the slot store, so following either link fails.
      ln -s "$kern" "$store''${closure#/nix}/kernel"
      ln -s "$initrd" "$store''${closure#/nix}/initrd"
      printf 'old-kernel\n' > "$TMPDIR/boot/vmlinuz"
      printf 'old-initrd\n' > "$TMPDIR/boot/initrd"
      printf 'a\n' > "$TMPDIR/boot/slot"
      printf '%s\n' 'DEFAULT slot-a' 'LABEL slot-a' '  LINUX /vmlinuz' '  INITRD /initrd' '  APPEND old-a' 'LABEL slot-b' '  LINUX /vmlinuz-b' '  INITRD /initrd-b' '  APPEND old-b' > "$TMPDIR/boot/extlinux.conf"
      printf '%s\n' 'timeout: 0' '/slot-a' '    cmdline: old-a' '/slot-b' '    cmdline: old-b' > "$TMPDIR/boot/limine.conf"
      printf '%s\n' 'kernel=vmlinuz' 'initramfs initrd followkernel' > "$TMPDIR/boot/config.txt"
      printf '%s\n' 'old-a' > "$TMPDIR/boot/cmdline-a.txt"
      boot_install=${self.packages.${pkgs.stdenv.hostPlatform.system}.bootInstall}
      src="$store''${closure#/nix}"
      run_install() {
        JANUS_BOOT_DIR=$TMPDIR/boot JANUS_STATE_DIR=$TMPDIR/state JANUS_SLOT_STORE=$store bash "$boot_install" install-slot "$closure" "$1"
      }
      refuse() {
        if run_install b >"$TMPDIR/slot-miss.out" 2>"$TMPDIR/slot-miss.err"; then
          echo "slot install accepted $1" >&2
          exit 1
        fi
        grep -q 'is not in the slot store' "$TMPDIR/slot-miss.err"
        if [ -e "$TMPDIR/boot/vmlinuz-b" ] || [ -e "$TMPDIR/boot/initrd-b" ] || [ -e "$TMPDIR/boot/cmdline.txt" ]; then
          echo "a refused slot install changed the boot entry" >&2
          exit 1
        fi
        grep -q old-kernel "$TMPDIR/boot/vmlinuz"
        test "$(tr -d '[:space:]' < "$TMPDIR/boot/slot")" = a
      }
      refuse "a kernel symlink whose target is not in the slot store"
      mkdir -p "$store/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-slotkern" "$store/store/cccccccccccccccccccccccccccccccc-slotkern-real" "$store/store/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb-slotinit" "$store/escaped"
      ln -s "$kern_real" "$store/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-slotkern/Image"
      printf 'new-kernel\n' > "$store/store/cccccccccccccccccccccccccccccccc-slotkern-real/Image"
      printf 'new-initrd\n' > "$store/store/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb-slotinit/initrd"
      printf 'outside-kernel\n' > "$TMPDIR/outside-kernel"
      ln -sf "$TMPDIR/outside-kernel" "$src/kernel"
      refuse "a kernel symlink that leaves /nix/store"
      printf 'escaped-kernel\n' > "$store/escaped/Image"
      ln -sf /nix/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-slotkern/../../escaped/Image "$src/kernel"
      refuse "a kernel symlink that climbs out of the slot store"
      ln -sf "$kern" "$src/kernel"
      printf 'leaked-params\n' > "$TMPDIR/leaked-params"
      ln -sf "$TMPDIR/leaked-params" "$src/kernel-params"
      refuse "a kernel-params symlink"
      rm -f "$src/kernel-params"
      printf 'console=ttyS0\n' > "$src/kernel-params"
      mkdir -p "$TMPDIR/boot/EFI/BOOT" "$src/etc/janus"
      printf 'old-efi\n' > "$TMPDIR/boot/EFI/BOOT/BOOTX64.EFI"
      printf 'new-efi\n' > "$src/etc/janus/BOOTX64.EFI"
      run_install b
      test ! -h "$TMPDIR/boot/vmlinuz-b"
      test ! -h "$TMPDIR/boot/initrd-b"
      grep -q new-kernel "$TMPDIR/boot/vmlinuz-b"
      grep -q new-initrd "$TMPDIR/boot/initrd-b"
      grep -q "init=$closure/init" "$TMPDIR/boot/cmdline.txt"
      grep -q old-kernel "$TMPDIR/boot/vmlinuz"
      grep -q old-initrd "$TMPDIR/boot/initrd"
      grep -q '^DEFAULT slot-b$' "$TMPDIR/boot/extlinux.conf"
      grep -q 'janus.slot=b' "$TMPDIR/boot/cmdline.txt"
      test "$(grep -m1 '^/slot-' "$TMPDIR/boot/limine.conf")" = /slot-b
      grep -q new-efi "$TMPDIR/boot/EFI/BOOT/BOOTX64.EFI"
      grep -q '^kernel=vmlinuz-b$' "$TMPDIR/boot/config.txt"
      grep -q '^initramfs initrd-b followkernel$' "$TMPDIR/boot/config.txt"
      test "$(tr -d '[:space:]' < "$TMPDIR/boot/slot")" = b
      JANUS_BOOT_DIR=$TMPDIR/boot JANUS_STATE_DIR=$TMPDIR/state bash ${self.packages.${pkgs.stdenv.hostPlatform.system}.bootInstall} restore-slot
      test "$(tr -d '[:space:]' < "$TMPDIR/boot/slot")" = a
      grep -q '^DEFAULT slot-a$' "$TMPDIR/boot/extlinux.conf"
      test "$(grep -m1 '^/slot-' "$TMPDIR/boot/limine.conf")" = /slot-a
      grep -q old-efi "$TMPDIR/boot/EFI/BOOT/BOOTX64.EFI"
      grep -q '^kernel=vmlinuz$' "$TMPDIR/boot/config.txt"
      grep -q '^initramfs initrd followkernel$' "$TMPDIR/boot/config.txt"
      run_install a
      test ! -h "$TMPDIR/boot/vmlinuz"
      test ! -h "$TMPDIR/boot/initrd"
      grep -q new-kernel "$TMPDIR/boot/vmlinuz"
      grep -q new-initrd "$TMPDIR/boot/initrd"
      grep -q new-kernel "$TMPDIR/boot/vmlinuz-b"
      grep -q new-initrd "$TMPDIR/boot/initrd-b"
      grep -q "init=$closure/init" "$TMPDIR/boot/cmdline.txt"
      grep -q 'janus.slot=a' "$TMPDIR/boot/cmdline.txt"
      grep -q '^DEFAULT slot-a$' "$TMPDIR/boot/extlinux.conf"
      test "$(grep -m1 '^/slot-' "$TMPDIR/boot/limine.conf")" = /slot-a
      grep -q '^kernel=vmlinuz$' "$TMPDIR/boot/config.txt"
      test "$(tr -d '[:space:]' < "$TMPDIR/boot/slot")" = a
      echo ok > "$out"
    '';
  eval-deploy-slots =
    pkgs.runCommand "eval-deploy-slots" {
      nativeBuildInputs = [pkgs.jq pkgs.bash];
    } ''
      set -eu
      dir=$TMPDIR/slot-deploy
      mkdir -p "$dir/imgs"
      printf '%s\n' /nix/store/closure > "$dir/imgs/toplevel"
      printf root-a > "$dir/imgs/root-a.img"
      printf nix-a > "$dir/imgs/nix-a.img"
      printf root-b > "$dir/imgs/root-b.img"
      printf nix-b > "$dir/imgs/nix-b.img"
      printf 'a\n' > "$dir/active"
      printf '1\n' > "$dir/install-rc"
      : > "$dir/ssh-log"
      printf '\n' > "$dir/boot-install"
      export JANUS_BOOT_INSTALL=$dir/boot-install
      JANUS_BUILD_LIB=1
      # shellcheck disable=SC1091
      . ${../pkgs/janus-build.sh}
      nix_fleet() {
        case "$*" in
          *slots.json*)
            printf '%s\n' '{"enable":true,"rootA":"4a414e55-5300-4000-8000-000000000002","nixA":"4a414e55-5300-4000-8000-000000000003","rootB":"4a414e55-5300-4000-8000-000000000006","nixB":"4a414e55-5300-4000-8000-000000000007"}'
            ;;
          *janusSlotImages*)
            printf '%s\n' "$dir/imgs"
            ;;
          *)
            echo "unexpected nix_fleet: $*" >&2
            return 1
            ;;
        esac
      }
      ssh_to() {
        printf '%s\n' "$2" >> "$dir/ssh-log"
        case "$2" in
          *'/boot/slot'*)
            cat "$dir/active"
            ;;
          'blockdev --getsize64 '*)
            printf '%s\n' 1000000
            ;;
          'dd of='*)
            cat >/dev/null
            ;;
          *install-slot*)
            return "$(tr -d '[:space:]' < "$dir/install-rc")"
            ;;
          *) ;;
        esac
      }
      if ( deploy_slots via 192.168.10.1 ); then
        echo "slot deploy continued after install-slot failed" >&2
        exit 1
      fi
      grep -q 'JANUS_SLOT_STORE=/run/janus-slot-nix' "$dir/ssh-log"
      grep -q 'mkdir -p /run/janus-slot-nix' "$dir/ssh-log"
      grep -q 'install-slot /nix/store/closure b' "$dir/ssh-log"
      grep -q 'dd of=/dev/disk/by-partuuid/4a414e55-5300-4000-8000-000000000006' "$dir/ssh-log"
      grep -q 'dd of=/dev/disk/by-partuuid/4a414e55-5300-4000-8000-000000000007' "$dir/ssh-log"
      if grep -q '/mnt/' "$dir/ssh-log"; then
        echo "slot deploy used a mount point on /" >&2
        exit 1
      fi
      if grep -q 'systemctl reboot' "$dir/ssh-log"; then
        echo "a failed slot deploy rebooted" >&2
        exit 1
      fi
      if grep -q deploy-pending "$dir/ssh-log"; then
        echo "a failed slot deploy marked the boot pending" >&2
        exit 1
      fi
      tail -n 1 "$dir/ssh-log" | grep -q 'umount /run/janus-slot-nix'
      tail -n 1 "$dir/ssh-log" | grep -q 'mount -o remount,ro /boot'
      : > "$dir/ssh-log"
      printf 'b\n' > "$dir/active"
      printf '0\n' > "$dir/install-rc"
      if ! ( deploy_slots via 192.168.10.1 ); then
        echo "slot deploy stopped after install-slot" >&2
        exit 1
      fi
      grep -q 'install-slot /nix/store/closure a' "$dir/ssh-log"
      grep -q 'dd of=/dev/disk/by-partuuid/4a414e55-5300-4000-8000-000000000002' "$dir/ssh-log"
      grep -q 'dd of=/dev/disk/by-partuuid/4a414e55-5300-4000-8000-000000000003' "$dir/ssh-log"
      if grep -q '/mnt/' "$dir/ssh-log"; then
        echo "slot deploy used a mount point on /" >&2
        exit 1
      fi
      tail -n 1 "$dir/ssh-log" | grep -q 'umount /run/janus-slot-nix'
      tail -n 1 "$dir/ssh-log" | grep -q deploy-pending
      tail -n 1 "$dir/ssh-log" | grep -q 'mount -o remount,ro /boot'
      tail -n 1 "$dir/ssh-log" | grep -q 'nohup sh -c'
      tail -n 1 "$dir/ssh-log" | grep -q 'sleep 1; systemctl reboot'
      tail -n 1 "$dir/ssh-log" | grep -q ' & exit 0'
      echo ok > "$out"
    '';

  eval-hmi = let
    os = mk [
      {
        janus.hardware.board = "rpi-zero-2w";
        janus.access.ssh.authorizedKeys = [key];
        janus.hardware.peripherals.panel = {
          class = "hmi";
          hmi.profile = "waveshare-1.3-oled-hat";
          hmi.keys.KEY2 = "factory-reset";
        };
      }
    ];
    # The Pi image carries an aarch64 panel. This check compiles and runs
    # the same sources for the machine evaluating it.
    conf = builtins.unsafeDiscardStringContext os.config.environment.etc."janus/hmi-panel.conf".text;
    start = builtins.unsafeDiscardStringContext os.config.systemd.services.janus-hmi-panel.serviceConfig.ExecStart;
    boot = builtins.unsafeDiscardStringContext os.config.system.build.janusBoardImage.bootExtra;
    janus = self.packages.${pkgs.stdenv.hostPlatform.system}.janus-cli;
    panel = pkgs.callPackage ../pkgs/hmi-panel.nix {};
    spi = pkgs.writeText "janus-spi.dts" os.config.system.build.janusSpiDts;
    kernelSrc = os.config.boot.kernelPackages.kernel.src;
    snap = pkgs.writeShellApplication {
      name = "janus-hmi-snapshot";
      runtimeInputs = with pkgs; [gawk jq iproute2 curl systemd coreutils];
      text = builtins.readFile ../pkgs/janus-hmi-snapshot.sh;
    };
  in
    pkgs.runCommand "eval-hmi" {
      nativeBuildInputs = [pkgs.janet pkgs.dtc];
    } ''
      janet ${../janet/hmi.janet} check
      cat > conf << 'ENDCONF'
      ${conf}
      ENDCONF
      grep -q $'control\tleft\tpage-prev\t5' conf
      grep -q $'control\tKEY1\trefresh\t21' conf
      grep -q $'control\tKEY2\tfactory-reset\t20' conf
      grep -q $'control\tKEY3\treboot-hold\t16' conf
      cat > boot << 'ENDBOOT'
      ${boot}
      ENDBOOT
      dtc -@ -I dts -O dtb -o spi.dtbo ${spi}
      test -s spi.dtbo
      grep -q 'target = <&spi>' ${spi}
      grep -q 'target = <&alt0>' ${spi}
      grep -q 'target = <&gpioout>' ${spi}
      grep -q 'brcm,pins = <4>' ${spi}
      grep -q 'brcm,pins = <5 6>' ${spi}
      grep -q 'brcm,function = <0>' ${spi}
      grep -q 'brcm,pull = <2>' ${spi}
      grep -q 'rohm,dh2228fv' ${spi}
      grep -q 'spi0 = "/soc/spi@7e204000"' ${spi}
      grep -q 'brcm,bcm2711' ${spi}
      grep -q 'brcm,bcm2837' ${spi}
      # gpioout and alt0 come from the kernel tree. The firmware drops
      # the whole overlay when either label is missing.
      tar -tJf ${kernelSrc} > "$TMPDIR/kernel-files"
      kdt() {
        member=$(grep -m1 "$1\$" "$TMPDIR/kernel-files")
        test -n "$member"
        tar -xJf ${kernelSrc} -O "$member"
      }
      kdt arch/arm/boot/dts/broadcom/bcm2835-rpi.dtsi > "$TMPDIR/bcm2835-rpi.dtsi"
      grep -q 'gpioout: gpioout' "$TMPDIR/bcm2835-rpi.dtsi"
      grep -q 'brcm,pins = <6>;' "$TMPDIR/bcm2835-rpi.dtsi"
      grep -q 'alt0: alt0' "$TMPDIR/bcm2835-rpi.dtsi"
      grep -q 'brcm,pins = <4 5 7 8 9 10 11>;' "$TMPDIR/bcm2835-rpi.dtsi"
      kdt arch/arm/boot/dts/broadcom/bcm2836-rpi.dtsi > "$TMPDIR/bcm2836-rpi.dtsi"
      grep -q '#include "bcm2835-rpi.dtsi"' "$TMPDIR/bcm2836-rpi.dtsi"
      kdt arch/arm/boot/dts/broadcom/bcm2711-rpi.dtsi > "$TMPDIR/bcm2711-rpi.dtsi"
      grep -q '#include "bcm2835-rpi.dtsi"' "$TMPDIR/bcm2711-rpi.dtsi"
      kdt arch/arm/boot/dts/broadcom/bcm2837-rpi-zero-2-w.dts > "$TMPDIR/zero.dts"
      grep -q 'pinctrl-0 = <&gpioout &alt0>;' "$TMPDIR/zero.dts"
      kdt arch/arm64/boot/dts/broadcom/bcm2837-rpi-zero-2-w.dts > "$TMPDIR/zero-arm64.dts"
      grep -q 'arm/broadcom/bcm2837-rpi-zero-2-w.dts' "$TMPDIR/zero-arm64.dts"
      kdt arch/arm/boot/dts/broadcom/bcm2837-rpi-3-b.dts > "$TMPDIR/pi3.dts"
      kdt arch/arm/boot/dts/broadcom/bcm2837-rpi-3-b-plus.dts > "$TMPDIR/pi3plus.dts"
      grep -q '#include "bcm2836-rpi.dtsi"' "$TMPDIR/pi3.dts"
      grep -q '#include "bcm2836-rpi.dtsi"' "$TMPDIR/pi3plus.dts"
      kdt arch/arm/boot/dts/broadcom/bcm2711-rpi-4-b.dts > "$TMPDIR/pi4.dts"
      kdt arch/arm/boot/dts/broadcom/bcm2711-rpi-cm4.dtsi > "$TMPDIR/cm4.dtsi"
      kdt arch/arm/boot/dts/broadcom/bcm2711-rpi-cm4-io.dts > "$TMPDIR/cm4-io.dts"
      grep -q '#include "bcm2711-rpi.dtsi"' "$TMPDIR/pi4.dts"
      grep -q '#include "bcm2711-rpi.dtsi"' "$TMPDIR/cm4.dtsi"
      grep -q '#include "bcm2711-rpi-cm4.dtsi"' "$TMPDIR/cm4-io.dts"
      cat > base.dts << 'ENDDTS'
      /dts-v1/;
      / {
          soc {
              spi: spi@7e204000 {
                  status = "disabled";
              };
              gpio: gpio@7e200000 {
                  pinctrl-names = "default";
                  pinctrl-0 = <&gpioout &alt0>;
                  gpioout: gpioout {
                      brcm,pins = <6>;
                      brcm,function = <1>;
                  };
                  alt0: alt0 {
                      brcm,pins = <4 5 7 8 9 10 11>;
                      brcm,function = <4>;
                  };
                  spi0_gpio7: spi0-gpio7 {
                      brcm,pins = <7 8 9 10 11>;
                      brcm,function = <4>;
                  };
              };
          };
          aliases {
          };
      };
      ENDDTS
      dtc -@ -I dts -O dtb -o base.dtb base.dts
      fdtoverlay -i base.dtb -o merged.dtb spi.dtbo
      dtc -I dtb -O dts -o merged.dts merged.dtb
      node_of() {
        # dtc prints "label: name {" when the label differs from the name.
        awk -v node="$1" '
          $0 ~ ("(^|[[:space:]])" node "[[:space:]]*\{") {
            grab = 1
            depth = 0
          }
          grab {
            print
            line = $0
            opens = gsub(/\{/, "{", line)
            closes = gsub(/\}/, "}", line)
            depth += opens - closes
            if (depth <= 0) {
              grab = 0
            }
          }
        ' merged.dts
      }
      node_of alt0 > alt0.dts
      node_of gpioout > gpioout.dts
      node_of spi0-gpio7 > spi0.dts
      grep -E -q 'brcm,pins = <(0x0*4|4)>;' alt0.dts
      if grep -E -q 'brcm,pins = <[^;]*(0x0*7|7)([[:space:]]|>)' alt0.dts; then
        echo "alt0 still lists BCM 7" >&2
        exit 1
      fi
      grep -E -q 'brcm,pins = <(0x0*5 0x0*6|5 6)>;' gpioout.dts
      grep -E -q 'brcm,function = <(0x0+|0)>;' gpioout.dts
      grep -E -q 'brcm,pull = <(0x0*2|2)>;' gpioout.dts
      grep -E -q 'brcm,pins = <[^;]*(0x0*7|7)[[:space:]]' spi0.dts
      grep -q 'status = "okay"' merged.dts
      grep -q 'dtoverlay=janus-spi' boot
      grep -q 'overlays/janus-spi.dtbo' boot
      if grep -q 'dtparam=spi=on' boot; then
        echo "panel still uses firmware dtparam=spi" >&2
        exit 1
      fi
      grep -q 'gpio=6,19,5,26,13,21,20,16=pu' boot
      test ${os.config.janus.hardware.peripherals.panel.hmi.driver} = sh1106
      test ${
        if lib.elem "multi-user.target" os.config.systemd.services.janus-hmi-panel.wantedBy
        then "yes"
        else "no"
      } = yes
      printf '%s\n' ${lib.escapeShellArg start} > unit
      grep -q '/bin/janus-hmi ' unit
      ${panel}/bin/janus-hmi-panel --self-test
      ${snap}/bin/janus-hmi-snapshot conf > snap.out
      grep -q $'uptime\t' snap.out
      grep -q $'tunnel-error\t0' snap.out
      set +e
      ${janus}/bin/janus reset --state
      code=$?
      set -e
      test "$code" = 2
      echo ok > "$out"
    '';

  eval-hmi-board = fail "eval-hmi-board" [
    base
    {
      janus.hardware.peripherals.panel = {
        class = "hmi";
        hmi.profile = "waveshare-1.3-oled-hat";
      };
    }
  ];
  eval-hmi-profile = fail "eval-hmi-profile" [
    {
      janus.hardware.board = "rpi-zero-2w";
      janus.access.ssh.authorizedKeys = [key];
      janus.hardware.peripherals.panel.class = "hmi";
    }
  ];
  eval-hmi-key = fail "eval-hmi-key" [
    {
      janus.hardware.board = "rpi-zero-2w";
      janus.access.ssh.authorizedKeys = [key];
      janus.hardware.peripherals.panel = {
        class = "hmi";
        hmi.profile = "waveshare-1.3-oled-hat";
        hmi.keys.up = "refresh";
      };
    }
  ];

  eval-power = let
    os = mk [
      {
        janus.hardware.board = "rpi-zero-2w";
        janus.access.ssh.authorizedKeys = [key];
        janus.hardware.peripherals.ups = {
          class = "power";
          match.i2cAddress = "0x40";
        };
        janus.hardware.peripherals.panel = {
          class = "hmi";
          hmi.profile = "waveshare-1.3-oled-hat";
        };
      }
    ];
    conf = builtins.unsafeDiscardStringContext os.config.environment.etc."janus/power.conf".text;
    boot = builtins.unsafeDiscardStringContext os.config.system.build.janusBoardImage.bootExtra;
    dts = pkgs.writeText "ina219.dts" os.config.system.build.janusIna219Dts;
    powerBin = pkgs.writeShellApplication {
      name = "janus-power";
      runtimeInputs = with pkgs; [gawk coreutils systemd];
      text = builtins.readFile ../pkgs/janus-power.sh;
    };
  in
    pkgs.runCommand "eval-power" {
      nativeBuildInputs = [pkgs.dtc];
    } ''
      dtc -@ -I dts -O dtb -o overlay.dtbo ${dts}
      test -s overlay.dtbo
      cp ${dts} overlay.dts
      cat > conf << 'ENDCONF'
      ${conf}
      ENDCONF
      grep -q $'sign\tnegative' conf
      grep -q $'armed\t1' conf
      cat > boot << 'ENDBOOT'
      ${boot}
      ENDBOOT
      if grep -q 'dtparam=i2c_arm\|i2c_arm' boot overlay.dts; then
        echo "INA219 overlay still targets the firmware symbol i2c_arm" >&2
        exit 1
      fi
      grep -q 'target = <&i2c1>' overlay.dts
      grep -q 'brcm,bcm2711' overlay.dts
      grep -q 'brcm,bcm2837' overlay.dts
      grep -q 'dtoverlay=janus-ina219' boot
      grep -q 'overlays/janus-ina219.dtbo' boot
      grep -q 'dtoverlay=janus-spi' boot
      test ${
        if os.config.janus.hardware.peripherals.ups.power.shutdown.enable
        then "yes"
        else "no"
      } = yes
      test ${
        if lib.elem "network-pre.target" os.config.systemd.services.janus-power-guard.before
        then "yes"
        else "no"
      } = yes
      test ${
        if lib.elem "network-pre.target" os.config.systemd.services.janus-power-guard.wants
        then "yes"
        else "no"
      } = yes
      test ${
        if lib.elem "multi-user.target" os.config.systemd.services.janus-power-guard.wantedBy
        then "yes"
        else "no"
      } = yes
      test ${
        if os.config.systemd.services.janus-power-guard.serviceConfig.TimeoutStartSec == "infinity"
        then "yes"
        else "no"
      } = yes
      test ${
        if lib.elem "multi-user.target" os.config.systemd.services.janus-power.wantedBy
        then "yes"
        else "no"
      } = yes
      bin=${powerBin}/bin/janus-power
      field() {
        printf '%s\n' "$1" | awk -F '\t' -v k="$2" '$1 == k { print $2 }'
      }
      decide() {
        VOLTS=$1 MA=$2 SIGN=$3 ARMED=$4 LOW_MS=$5 CRITICAL_MS=$6 DT_MS=$7 \
          WARN=3.60 SHUTDOWN=3.50 CRITICAL=3.30 \
          "$bin" step
      }
      got=$(decide 3.40 -40 negative 1 59000 0 1000)
      test "$(field "$got" action)" = poweroff
      got=$(decide 3.40 -40 negative 1 58000 0 1000)
      test "$(field "$got" action)" = none
      test "$(field "$got" low-ms)" = 59000
      got=$(decide 3.20 -40 negative 1 0 9000 1000)
      test "$(field "$got" action)" = poweroff
      got=$(decide 3.00 40 negative 1 0 9000 1000)
      test "$(field "$got" action)" = none
      test "$(field "$got" direction)" = charge
      got=$(decide 3.00 -4 negative 1 59000 9000 1000)
      test "$(field "$got" action)" = none
      test "$(field "$got" low-ms)" = 0
      got=$(decide 3.00 -5 negative 1 59000 9000 1000)
      test "$(field "$got" direction)" = idle
      test "$(field "$got" low-ms)" = 0
      got=$(decide 3.00 5 negative 1 59000 9000 1000)
      test "$(field "$got" direction)" = idle
      got=$(decide 3.00 -6 negative 1 0 0 1000)
      test "$(field "$got" direction)" = discharge
      got=$(decide 3.00 -40 negative 0 59000 9000 1000)
      test "$(field "$got" action)" = none
      test "$(field "$got" warning)" = 1
      got=$(decide 3.60 -40 negative 1 0 0 1000)
      test "$(field "$got" warning)" = 1
      test "$(field "$got" action)" = none
      got=$(decide 3.61 -40 negative 1 0 0 1000)
      test "$(field "$got" warning)" = 0
      got=$(VOLTS=3.54 MA=-40 SIGN=negative ARMED=1 "$bin" boot-step)
      test "$(field "$got" action)" = poweroff
      got=$(VOLTS=3.55 MA=-40 SIGN=negative ARMED=1 "$bin" boot-step)
      test "$(field "$got" action)" = none
      got=$(VOLTS=3.40 MA=40 SIGN=negative ARMED=1 "$bin" boot-step)
      test "$(field "$got" action)" = none
      got=$(VOLTS=3.40 MA=-40 SIGN=negative ARMED=0 "$bin" boot-step)
      test "$(field "$got" action)" = none
      sys=$(mktemp -d)
      mkdir -p "$sys/hwmon0"
      printf '%s\n' ina219 > "$sys/hwmon0/name"
      printf '%s\n' 4108 > "$sys/hwmon0/in1_input"
      printf '%s\n' -33 > "$sys/hwmon0/curr1_input"
      JANUS_POWER_SYS=$sys "$bin" status conf | grep -q '4.11 V, -33 mA, discharge, shutdown armed'
      flag=$sys/off
      printf '%s\n' 3540 > "$sys/hwmon0/in1_input"
      printf '%s\n' -40 > "$sys/hwmon0/curr1_input"
      rm -f "$flag"
      set +e
      JANUS_POWER_SYS=$sys JANUS_POWER_OFF="touch $flag" timeout 2 "$bin" guard conf
      code=$?
      set -e
      test "$code" = 124
      test -f "$flag"
      rm -f "$flag"
      printf '%s\n' 3550 > "$sys/hwmon0/in1_input"
      JANUS_POWER_SYS=$sys JANUS_POWER_OFF="touch $flag" "$bin" guard conf
      test ! -f "$flag"
      printf '%s\n' 3000 > "$sys/hwmon0/in1_input"
      printf '%s\n' 40 > "$sys/hwmon0/curr1_input"
      JANUS_POWER_SYS=$sys JANUS_POWER_OFF="touch $flag" "$bin" guard conf
      test ! -f "$flag"
      printf '%s\n' -5 > "$sys/hwmon0/curr1_input"
      JANUS_POWER_SYS=$sys JANUS_POWER_OFF="touch $flag" "$bin" guard conf
      test ! -f "$flag"
      empty=$(mktemp -d)
      JANUS_POWER_SYS=$empty JANUS_POWER_PAUSE=true JANUS_POWER_OFF="touch $flag" "$bin" guard conf
      test ! -f "$flag"
      printf '%s\n' 3000 > "$sys/hwmon0/in1_input"
      printf '%s\n' -40 > "$sys/hwmon0/curr1_input"
      printf '%s\n' 1000 > "$sys/clock"
      : > "$sys/ticks"
      cat > "$sys/now" << 'EOF'
      #!/bin/sh
      n=$(cat "$1")
      printf '%s\n' "$n"
      printf '%s\n' $((n + 10)) > "$1"
      printf 'x\n' >> "$2"
      EOF
      chmod +x "$sys/now"
      JANUS_POWER_SYS=$sys JANUS_POWER_OFF="touch $flag" JANUS_POWER_PAUSE=true \
        JANUS_POWER_NOW="$sys/now $sys/clock $sys/ticks" "$bin" watch conf
      test -f "$flag"
      test "$(grep -c x "$sys/ticks")" = 11
      echo ok > "$out"
    '';

  eval-power-unarmed = let
    os = mk [
      {
        janus.hardware.board = "rpi-zero-2w";
        janus.access.ssh.authorizedKeys = [key];
        janus.hardware.peripherals.ups = {
          class = "power";
          match.i2cAddress = "0x43";
        };
      }
    ];
    boot = builtins.unsafeDiscardStringContext os.config.system.build.janusBoardImage.bootExtra;
  in
    pkgs.runCommand "eval-power-unarmed" {} ''
      test ${
        if os.config.janus.hardware.peripherals.ups.power.shutdown.enable
        then "yes"
        else "no"
      } = no
      test ${
        if os.config.environment.etc ? "janus/power.conf"
        then "yes"
        else "no"
      } = no
      test ${
        if os.config.systemd.services ? "janus-power"
        then "yes"
        else "no"
      } = no
      cat > boot << 'ENDBOOT'
      ${boot}
      ENDBOOT
      if grep -q 'dtoverlay=janus-ina219' boot; then
        echo "unarmed profile installed an INA219 overlay" >&2
        exit 1
      fi
      echo ok > "$out"
    '';

  eval-power-x86 = let
    os = mk [
      base
      {
        janus.hardware.peripherals.ups = {
          class = "power";
          match.i2cAddress = "0x40";
        };
      }
    ];
    boot = builtins.unsafeDiscardStringContext (os.config.system.build.janusBoardImage.bootExtra or "");
    conf = os.config.environment.etc."janus/power.conf".text;
  in
    pkgs.runCommand "eval-power-x86" {} ''
      test ${
        if (builtins.tryEval os.config.system.build.janusIna219Dtbo).success
        then "yes"
        else "no"
      } = no
      cat > conf << 'ENDCONF'
      ${conf}
      ENDCONF
      grep -q $'sign\tnegative' conf
      grep -q $'armed\t1' conf
      cat > boot << 'ENDBOOT'
      ${boot}
      ENDBOOT
      if grep -q dtoverlay=janus-ina219 boot; then
        echo "x86 image installed an INA219 overlay" >&2
        exit 1
      fi
      test ${
        if lib.elem "multi-user.target" os.config.systemd.services.janus-power-guard.wantedBy
        then "yes"
        else "no"
      } = yes
      echo ok > "$out"
    '';
  eval-power-low = fail "eval-power-low" [
    base
    {
      janus.hardware.peripherals.ups = {
        class = "power";
        match.i2cAddress = "0x40";
        power.shutdown.volts = 3.40;
      };
    }
  ];
  eval-power-arm = fail "eval-power-arm" [
    base
    {
      janus.hardware.peripherals.ups = {
        class = "power";
        match.i2cAddress = "0x43";
        power.shutdown.enable = true;
      };
    }
  ];
  eval-web = let
    off = mk [base];
    os = mk [
      base
      {
        janus.system.hostName = "router";
        janus.network.lans.home = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
          zone = "lan";
        };
        janus.access.web = {
          enable = true;
          passphraseFile = "/var/lib/janus/secrets/web-passphrase";
        };
      }
    ];
    web = os.config.environment.etc."janus/bin/janus-web".source;
    run = os.config.environment.etc."janus/bin/janus-web-run".source;
    spec = os.config.environment.etc."janus/web.json".text;
    stunnel = os.config.environment.etc."janus/stunnel.conf".text;
    rules = os.config.networking.nftables.tables.janus.content;
    tmpfiles = builtins.concatStringsSep "\n" os.config.systemd.tmpfiles.rules;
    execCondition = let
      value = os.config.systemd.services.janus-web.serviceConfig.ExecCondition;
    in
      if builtins.isList value
      then builtins.concatStringsSep " " value
      else toString value;
    nets = os.config.environment.etc."janus/lan-nets.json".text;
  in
    pkgs.runCommand "eval-web" {
      nativeBuildInputs = [pkgs.janet pkgs.openssl pkgs.jq pkgs.stunnel];
    } ''
      set -eu
      export JANUS_WEB_HTML=${../janet/web.html}
      test ${
        if off.config.systemd.services ? janus-web
        then "yes"
        else "no"
      } = no
      janet ${../janet/web.janet} check
      printf '%s\n' ${lib.escapeShellArg spec} > web.json
      jq -e '.enable == true and .port == 8443 and .passphraseFile == "/var/lib/janus/secrets/web-passphrase" and (.san | index("DNS:router")) and (.san | index("IP:192.168.10.1")) and .hostname == "router"' web.json >/dev/null
      printf '%s\n' ${lib.escapeShellArg stunnel} > stunnel.conf
      grep -q 'IPV6_V6ONLY=0' stunnel.conf
      grep -q 'accept = :::8443' stunnel.conf
      grep -q 'connect = /run/janus-web/http.sock' stunnel.conf
      printf '%s\n' ${lib.escapeShellArg rules} > rules.nft
      grep 'tcp dport 8443 accept' rules.nft | grep -q br-home
      grep -q 'tcp dport 8443 drop' rules.nft
      grep -q 'iifname { "br-home" } tcp dport 53 accept' rules.nft
      grep -q 'iifname { "br-home" } udp dport 53 accept' rules.nft
      test ${lib.escapeShellArg (lib.concatStringsSep "," os.config.janus.firewall.services.dns.zones)} = lan
      test ${
        if lib.elem "multi-user.target" os.config.systemd.services.janus-web.wantedBy
        then "yes"
        else "no"
      } = yes
      test ${lib.escapeShellArg os.config.systemd.services.janus-web.unitConfig.ConditionPathExists} = '!/var/lib/janus/web/paused'
      test ${lib.escapeShellArg os.config.systemd.services.janus-web.serviceConfig.User} = janus-web
      test ${lib.escapeShellArg os.config.systemd.services.janus-web.serviceConfig.Group} = janus-web
      test ${lib.escapeShellArg os.config.systemd.services.janus-web.serviceConfig.Type} = notify
      test ${lib.escapeShellArg os.config.systemd.services.janus-web.serviceConfig.NotifyAccess} = main
      test ${
        if os.config.systemd.services.janus-web.serviceConfig.NoNewPrivileges or false
        then "yes"
        else "no"
      } = no
      test ${lib.escapeShellArg os.config.systemd.services.janus-web.serviceConfig.CapabilityBoundingSet} = '~CAP_SYS_ADMIN'
      test ${lib.escapeShellArg os.config.systemd.services.janus-web.serviceConfig.RuntimeDirectoryMode} = 0750
      test ${lib.escapeShellArg os.config.systemd.services.janus-web.serviceConfig.ReadWritePaths} = /var/lib/janus
      test ${lib.escapeShellArg os.config.systemd.services.janus-web.environment.JANUS_WEB_SUDO_BIN} = ${lib.escapeShellArg "${os.config.security.wrapperDir}/sudo"}
      test ${lib.escapeShellArg os.config.systemd.services.janus-web-tls.serviceConfig.User} = janus-web-tls
      test ${lib.escapeShellArg os.config.systemd.services.janus-web-tls.serviceConfig.Group} = janus-web-tls
      # janus-web-tls reaches the runtime directory through group janus-web.
      # The directory is mode 0750 and the socket is mode 0660. The key is
      # mode 0640 and group janus-web-tls.
      test ${
        if lib.elem "janus-web" os.config.users.users.janus-web-tls.extraGroups
        then "yes"
        else "no"
      } = yes
      grep -q 'exec janet "$JANUS_WEB_JANET" serve' ${../pkgs/janus-web.sh}
      grep -q '(notify-ready)' ${../janet/web.janet}
      if grep -q systemd-notify ${../pkgs/janus-web.sh}; then
        echo "readiness must be sent by the main process" >&2
        exit 1
      fi
      grep -q 'os/chmod sock 8r660' ${../janet/web.janet}
      grep -q 'chmod 0640 "$key"' ${../pkgs/janus-web.sh}
      grep -q 'chown root:janus-web-tls "$key" "$cert"' ${../pkgs/janus-web.sh}
      printf '%s\n' ${lib.escapeShellArg os.config.systemd.services.janus-web.environment.JANUS_WEB_EXEC} | grep -q janus-web-run
      printf '%s\n' ${lib.escapeShellArg tmpfiles} | grep -q 'd /var/lib/janus 0755 root root -'
      printf '%s\n' ${lib.escapeShellArg tmpfiles} | grep -q 'd /var/lib/janus/web 0751 root janus-web-tls -'
      printf '%s\n' ${lib.escapeShellArg execCondition} | grep -q 'janus-web ready'
      printf '%s\n' ${lib.escapeShellArg nets} > lan-nets.json
      jq -e '.home.address == "192.168.10.1" and .home.prefixLength == 24' lan-nets.json >/dev/null

      dir=$TMPDIR/state
      mkdir -p "$dir"
      printf 'phrase\n' > "$dir/pass"
      jq -n --arg pass "$dir/pass" --arg cert "$dir/cert.pem" --arg key "$dir/key.pem" --arg paused "$dir/paused" \
        '{enable:true, port:8443, zones:["lan","mgmt"], passphraseFile:$pass, cert:$cert, key:$key, paused:$paused, hostname:"router", san:["DNS:router","IP:192.168.10.1"], socket:"/run/janus-web/http.sock"}' > "$dir/web.json"
      JANUS_WEB_JSON=$dir/web.json ${web} cert
      test -s "$dir/cert.pem"
      test "$(stat -c %a "$dir")" = 751
      test "$(stat -c %a "$dir/cert.pem")" = 644
      test "$(stat -c %a "$dir/key.pem")" = 640
      JANUS_WEB_JSON=$dir/web.json ${web} ready
      fp=$(JANUS_WEB_JSON=$dir/web.json ${web} fingerprint)
      openssl x509 -in "$dir/cert.pem" -noout -fingerprint -sha256 | grep -q "$fp"
      sed \
        -e "s|/var/lib/janus/web/cert.pem|$dir/cert.pem|" \
        -e "s|/var/lib/janus/web/key.pem|$dir/key.pem|" \
        -e "s|/run/janus-web/http.sock|$dir/http.sock|" \
        stunnel.conf > "$dir/stunnel.conf"
      cat > "$dir/http.janet" << 'EOF'
      (def path (os/getenv "SOCK"))
      (def server (net/listen :unix path))
      (defn serve [conn]
        (net/read conn 4096)
        (net/write conn "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
        (:close conn))
      (net/accept-loop server serve)
      EOF
      SOCK=$dir/http.sock janet "$dir/http.janet" > "$dir/http.log" 2>&1 &
      http_pid=$!
      for _ in 1 2 3 4 5 6 7 8 9 10; do
        if test -S "$dir/http.sock"; then
          break
        fi
        sleep 0.1
      done
      test -S "$dir/http.sock"
      stunnel "$dir/stunnel.conf" > "$dir/stunnel.log" 2>&1 &
      tls_pid=$!
      answered=no
      for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        if ! kill -0 "$tls_pid" 2>/dev/null; then
          echo "stunnel exited during configuration" >&2
          cat "$dir/stunnel.log" >&2
          kill "$http_pid" 2>/dev/null || true
          exit 1
        fi
        if printf 'GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n' | openssl s_client -connect 127.0.0.1:8443 -quiet -ign_eof > "$dir/v4.out" 2>"$dir/v4.err"; then
          :
        fi
        if grep -q 'HTTP/1.1 200' "$dir/v4.out"; then
          answered=yes
          break
        fi
        sleep 0.1
      done
      if test "$answered" != yes; then
        echo "stunnel did not answer https://127.0.0.1:8443" >&2
        cat "$dir/stunnel.log" "$dir/v4.err" >&2
        kill "$tls_pid" "$http_pid" 2>/dev/null || true
        exit 1
      fi
      if printf 'GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n' | openssl s_client -connect '[::1]:8443' -quiet -ign_eof > "$dir/v6.out" 2>"$dir/v6.err"; then
        :
      fi
      if ! grep -q 'HTTP/1.1 200' "$dir/v6.out"; then
        echo "stunnel did not answer https://[::1]:8443" >&2
        cat "$dir/stunnel.log" "$dir/v6.err" >&2
        kill "$tls_pid" "$http_pid" 2>/dev/null || true
        exit 1
      fi
      kill "$tls_pid" "$http_pid" 2>/dev/null || true
      wait "$tls_pid" 2>/dev/null || true
      wait "$http_pid" 2>/dev/null || true
      jq -n '{enable:false}' > "$dir/off.json"
      if JANUS_WEB_JSON=$dir/off.json ${web} start; then
        echo "disabled image should exit 2" >&2
        exit 1
      fi
      : > "$dir/empty"
      jq -n --arg pass "$dir/empty" '{enable:true, passphraseFile:$pass, paused:"/no/such", cert:"/no/such", key:"/no/such", port:8443, zones:["lan"]}' > "$dir/empty.json"
      if JANUS_WEB_JSON=$dir/empty.json ${web} start; then
        echo "empty passphrase should exit 1" >&2
        exit 1
      fi
      if JANUS_WEB_JSON=$dir/empty.json ${web} ready; then
        echo "empty passphrase should not pass the service condition" >&2
        exit 1
      fi
      touch "$dir/paused"
      cat > "$dir/systemctl" << 'EOF'
      #!/bin/sh
      exit 0
      EOF
      chmod +x "$dir/systemctl"
      JANUS_WEB_JSON=$dir/web.json JANUS_SYSTEMCTL=$dir/systemctl ${web} stop
      test -f "$dir/paused"
      JANUS_WEB_JSON=$dir/web.json JANUS_SYSTEMCTL=$dir/systemctl ${web} start
      test ! -f "$dir/paused"
      JANUS_WEB_JSON=$dir/web.json JANUS_SYSTEMCTL=$dir/systemctl ${web} status > "$dir/status.out"
      grep -q 'listener: on' "$dir/status.out"
      cat > "$dir/systemctl-fail" << 'EOF'
      #!/bin/sh
      exit 1
      EOF
      chmod +x "$dir/systemctl-fail"
      if JANUS_WEB_JSON=$dir/web.json JANUS_SYSTEMCTL=$dir/systemctl-fail ${web} stop; then
        echo "stop should report systemctl failure" >&2
        exit 1
      fi
      test -f "$dir/paused"
      rm -f "$dir/paused"
      mkdir -p "$dir/etc"
      printf '%s\n' '["home","guest"]' > "$dir/etc/lans.json"
      jq -n '{"home":{"address":"192.168.10.1","prefixLength":24},"guest":{"address":"192.168.11.1","prefixLength":24}}' > "$dir/etc/lan-nets.json"
      printf '%s\n' '1 aa:bb:cc:dd:ee:ff 192.168.10.50 nas *' > "$dir/leases"
      printf '%s\n' '1 aa:bb:cc:dd:ee:f0 192.168.11.50 cam *' >> "$dir/leases"
      wrapper_path=$(sed -n 's/^export PATH="\([^"]*\)".*/\1/p' ${run})
      janus_bin=$(PATH="$wrapper_path" command -v janus)
      JANUS_ETC=$dir/etc JANUS_LEASES=$dir/leases "$janus_bin" lan leases home > "$dir/home-leases"
      grep -q 192.168.10.50 "$dir/home-leases"
      if grep -q 192.168.11.50 "$dir/home-leases"; then
        echo "guest lease was included for home" >&2
        exit 1
      fi
      if JANUS_ETC=$dir/etc JANUS_LEASES=$dir/leases "$janus_bin" lan leases missing; then
        echo "unknown LAN should exit 2" >&2
        exit 1
      fi

      mkdir -p "$dir/out"
      cat > "$dir/janus" << 'EOF'
      #!/bin/sh
      printf '%s\n' "$@" > "$JANUS_OUT/args"
      cat > "$JANUS_OUT/stdin"
      printf '%s\n' '{"ok":true}'
      EOF
      chmod +x "$dir/janus"
      printf '%s\n' 'https://example.invalid/secret' | JANUS_BIN=$dir/janus JANUS_OUT=$dir/out ${run} override-set proxy.subscriptions.a.url
      grep -q 'override' "$dir/out/args"
      grep -q 'proxy.subscriptions.a.url' "$dir/out/args"
      if grep -q secret "$dir/out/args"; then
        echo "subscription URL was placed on the command line" >&2
        exit 1
      fi
      grep -q 'https://example.invalid/secret' "$dir/out/stdin"
      if JANUS_BIN=$dir/janus JANUS_OUT=$dir/out ${run} override-set firewall.x; then
        echo "off-allowlist key should exit 2" >&2
        exit 1
      fi
      : > "$dir/out/args"
      : > "$dir/out/stdin"
      printf '%s\n' 'secret-phrase' | JANUS_BIN=$dir/janus JANUS_OUT=$dir/out ${run} override-set network.wifi.ap.passphrase
      grep -q 'network.wifi.ap.passphrase' "$dir/out/args"
      if grep -q secret-phrase "$dir/out/args"; then
        echo "wifi passphrase was placed on the command line" >&2
        exit 1
      fi
      grep -q secret-phrase "$dir/out/stdin"
      if JANUS_BIN=$dir/janus JANUS_OUT=$dir/out ${run} override-set 'proxy.subscriptions.a/b.url'; then
        echo "slash key should exit 2" >&2
        exit 1
      fi
      if JANUS_BIN=$dir/janus JANUS_OUT=$dir/out ${run} override-set network.lans.home.dhcp.staticLeases.nas aa:bb:cc:dd:ee:ff '10.0.0.5,1.2.3.4'; then
        echo "loose ip should exit 2" >&2
        exit 1
      fi
      JANUS_BIN=$dir/janus JANUS_OUT=$dir/out ${run} override-set network.lans.home.dhcp.staticLeases.nas aa:bb:cc:dd:ee:ff 10.0.0.5
      grep -q -- '--mac' "$dir/out/args"
      grep -q 10.0.0.5 "$dir/out/args"

      # A sops path must install secrets before the listener. The file is still
      # absent here, so start exits 1 and does not reach janus-web.
      mkdir -p "$dir/sops"
      cat > "$dir/sops/systemctl" << 'EOF'
      #!/bin/sh
      printf '%s\n' "$*" >> "$JANUS_LOG"
      if [ "$1" = cat ] && [ "$2" = janus-web-secret.service ]; then
        exit 1
      fi
      exit 0
      EOF
      chmod +x "$dir/sops/systemctl"
      : > "$dir/sops/log"
      jq -n --arg pass /run/secrets/web-router '{enable:true, passphraseFile:$pass, paused:"/no/such", cert:"/no/such", key:"/no/such", port:8443, zones:["lan"]}' > "$dir/sops/web.json"
      if JANUS_WEB_JSON=$dir/sops/web.json JANUS_SYSTEMCTL=$dir/sops/systemctl JANUS_LOG=$dir/sops/log ${web} start 2>"$dir/sops/err"; then
        echo "missing sops passphrase should exit 1" >&2
        exit 1
      fi
      grep -q 'start sops-install-secrets.service' "$dir/sops/log"
      if grep -q 'start janus-web.service' "$dir/sops/log"; then
        echo "listener started before the sops passphrase existed" >&2
        exit 1
      fi
      grep -q 'janus web passphrase file is missing or empty.' "$dir/sops/err"
      if grep -q 'could not install the passphrase secret' "$dir/sops/err"; then
        echo "a finished install is not an install failure" >&2
        exit 1
      fi
      cat > "$dir/sops/systemctl-secret" << 'EOF'
      #!/bin/sh
      printf '%s\n' "$*" >> "$JANUS_LOG"
      if [ "$1" = start ] && [ "$2" = janus-web-secret.service ]; then
        exit 1
      fi
      exit 0
      EOF
      chmod +x "$dir/sops/systemctl-secret"
      : > "$dir/sops/log"
      if JANUS_WEB_JSON=$dir/sops/web.json JANUS_SYSTEMCTL=$dir/sops/systemctl-secret JANUS_LOG=$dir/sops/log ${web} start 2>"$dir/sops/err"; then
        echo "failed passphrase unit should exit 1" >&2
        exit 1
      fi
      grep -q 'start janus-web-secret.service' "$dir/sops/log"
      grep -q 'janus web could not install the passphrase secret.' "$dir/sops/err"
      if grep -q 'passphrase file is missing or empty' "$dir/sops/err"; then
        echo "a failed install was reported as an empty file" >&2
        exit 1
      fi
      if grep -q 'start sops-install-secrets.service' "$dir/sops/log"; then
        echo "passphrase unit should be what pulls sops in" >&2
        exit 1
      fi
      if grep -q 'start janus-web.service' "$dir/sops/log"; then
        echo "listener started after the passphrase unit failed" >&2
        exit 1
      fi
      cat > "$dir/sops/systemctl-ok" << EOF
      #!/bin/sh
      printf '%s\n' "\$*" >> "\$JANUS_LOG"
      if [ "\$1" = start ] && [ "\$2" = janus-web-secret.service ]; then
        printf '%s\n' secret > "$dir/sops/pass"
      fi
      exit 0
      EOF
      chmod +x "$dir/sops/systemctl-ok"
      jq -n --arg pass "$dir/sops/pass" '{enable:true, passphraseFile:$pass, paused:"/no/such", cert:"/no/such", key:"/no/such", port:8443, zones:["lan"]}' > "$dir/sops/web-ok.json"
      : > "$dir/sops/log"
      JANUS_WEB_JSON=$dir/sops/web-ok.json JANUS_SYSTEMCTL=$dir/sops/systemctl-ok JANUS_LOG=$dir/sops/log ${web} start 2>"$dir/sops/err"
      grep -q 'start janus-web-secret.service' "$dir/sops/log"
      grep -q 'start janus-web.service' "$dir/sops/log"
      test -s "$dir/sops/pass"
      echo ok > "$out"
    '';
  eval-web-wan = fail "eval-web-wan" [
    base
    {
      janus.access.web.enable = true;
      janus.access.web.passphraseFile = "/var/lib/janus/secrets/web-passphrase";
      janus.access.web.zones = ["wan"];
    }
  ];
  eval-web-pass = fail "eval-web-pass" [
    base
    {janus.access.web.enable = true;}
  ];
  eval-soloist-off = let
    os = mk [
      base
      {
        janus.system.kernelProfile = "compact";
        janus.soloist.enable = false;
        janus.soloist.apiKeySecret = "soloist-router";
        janus.soloist.sopsFile = ./fixtures/sops-placeholder;
        janus.soloist.zones = ["wan"];
      }
    ];
    rules = os.config.networking.nftables.tables.janus.content;
    reload = lib.concatStringsSep " " (lib.toList os.config.systemd.services.nftables.serviceConfig.ExecReload);
  in
    pkgs.runCommand "eval-soloist-off" {} ''
      test ${
        if os.config.environment.etc ? "janus/soloist.json"
        then "yes"
        else "no"
      } = no
      test ${
        if os.config.systemd.services ? soloist
        then "yes"
        else "no"
      } = no
      test ${
        if os.config.systemd.services ? janus-soloist-port
        then "yes"
        else "no"
      } = no
      test ${
        if os.config.sops.secrets ? soloist-router
        then "present"
        else "absent"
      } = absent
      test ${
        if os.config.services.pipewire.enable
        then "yes"
        else "no"
      } = no
      test ${
        if os.config.hardware.bluetooth.enable
        then "yes"
        else "no"
      } = no
      test ${
        if soloistPkg os == null
        then "absent"
        else "present"
      } = absent
      printf '%s\n' ${lib.escapeShellArg rules} > rules.txt
      if grep -q janus_soloist_port rules.txt; then
        echo "disabled Soloist still declares the Connect TCP set" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg reload} > reload.txt
      if grep -q janus-soloist-port reload.txt; then
        echo "disabled Soloist still reloads the Connect TCP set" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-soloist-on = let
    os = mk [
      base
      {
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.audio.enable = true;
        janus.audio.playback.output = "embedded";
        janus.audio.playback.node = "alsa_output.platform-analog";
        janus.soloist.enable = true;
        janus.soloist.name = "Living Room";
        janus.soloist.apiKeySecret = "soloist-router";
        janus.soloist.sopsFile = ./fixtures/sops-placeholder;
        janus.hardware.peripherals.speaker = {
          class = "bluetooth";
          match.usbVendorProduct = "0a12:0001";
        };
      }
    ];
    pkg = soloistPkg os;
    text = os.config.environment.etc."janus/soloist.json".text;
    rules = os.config.networking.nftables.tables.janus.content;
    start = os.config.systemd.services.soloist.serviceConfig.ExecStart;
    pre = lib.concatStringsSep " " (lib.toList os.config.systemd.services.soloist.serviceConfig.ExecStartPre);
    portStart = os.config.systemd.services.janus-soloist-port.serviceConfig.ExecStart;
    helper = lib.removeSuffix " open" portStart;
    reload = lib.concatStringsSep " " (lib.toList os.config.systemd.services.nftables.serviceConfig.ExecReload);
  in
    pkgs.runCommand "eval-soloist-on" {
      nativeBuildInputs = [pkgs.jq pkgs.python3 pkgs.coreutils pkgs.iproute2];
    } ''
      set -eu
      printf '%s\n' ${lib.escapeShellArg text} > soloist.json
      jq -e --arg key ${lib.escapeShellArg os.config.sops.secrets.soloist-router.path} '.apiKeyFile == $key' soloist.json >/dev/null
      jq -e '.zones == ["lan"] and .websocket == "off" and .discovery == "mdns" and .name == "Living Room" and .playback.output == "embedded" and .playback.node == "alsa_output.platform-analog"' soloist.json >/dev/null
      jq -e --arg bin ${pkg}/bin/soloist '.bin == $bin' soloist.json >/dev/null
      test ${lib.escapeShellArg os.config.sops.secrets.soloist-router.key} = value
      test ${
        if os.config.services.pipewire.systemWide && os.config.services.pipewire.audio.enable && os.config.services.pipewire.pulse.enable
        then "yes"
        else "no"
      } = yes
      test ${
        if os.config.hardware.bluetooth.enable
        then "yes"
        else "no"
      } = no
      test ${lib.escapeShellArg os.config.systemd.services.soloist.environment.SOLOIST_NAME} = "Living Room"
      test ${lib.escapeShellArg os.config.systemd.services.soloist.environment.SOLOIST_DEVICE} = alsa_output.platform-analog
      test ${lib.escapeShellArg os.config.systemd.services.soloist.environment.PIPEWIRE_RUNTIME_DIR} = /run
      grep -F -- '-d "$SOLOIST_DEVICE"' ${start}
      test ${toString os.config.janus.firewall.services.soloist.port} = 5353
      test ${os.config.janus.firewall.services.soloist.protocol} = udp
      test ${
        if os.config.janus.firewall.services.soloist.confine
        then "yes"
        else "no"
      } = yes
      printf '%s\n' ${lib.escapeShellArg rules} > rules.txt
      grep -q 'set janus_soloist_port' rules.txt
      grep -q 'iifname { "br-lan" } udp dport 5353 accept' rules.txt
      grep -q 'udp dport 5353 drop' rules.txt
      grep -q 'iifname { "br-lan" } tcp dport @janus_soloist_port accept' rules.txt
      grep -q 'tcp dport @janus_soloist_port drop' rules.txt
      if grep 'tcp dport @janus_soloist_port accept' rules.txt | grep -q 'eth0'; then
        echo "LAN Soloist also accepts the Connect TCP port on the WAN" >&2
        exit 1
      fi
      test ${lib.escapeShellArg portStart} = ${lib.escapeShellArg "${helper} open"}
      printf '%s\n' ${lib.escapeShellArg reload} | grep -q 'try-restart janus-soloist-port.service'
      # wrapProgram leaves the running name as .soloist-wrappe (T-0239).
      grep -F -q '"soloist"' ${helper}
      grep -F -q '.soloist-wrappe' ${helper}
      grep -F -q '.soloist-wrapped' ${helper}
      printf '%s\n' \
        'LISTEN 0 12 0.0.0.0:53465 0.0.0.0:* users:(("soloist",pid=613,fd=23))' \
        | ${helper} ports > ports-soloist.txt
      test "$(cat ports-soloist.txt)" = 53465
      printf '%s\n' \
        'LISTEN 0 12 0.0.0.0:53466 0.0.0.0:* users:((".soloist-wrapped",pid=613,fd=23))' \
        | ${helper} ports > ports-wrapped.txt
      test "$(cat ports-wrapped.txt)" = 53466
      printf '%s\n' \
        'LISTEN 0 12 0.0.0.0:53465 0.0.0.0:* users:((".soloist-wrappe",pid=613,fd=23))' \
        'LISTEN 0 12 127.0.0.1:9090 0.0.0.0:* users:((".soloist-wrappe",pid=613,fd=24))' \
        'LISTEN 0 12 [::1]:9091 [::]:* users:((".soloist-wrappe",pid=613,fd=25))' \
        'LISTEN 0 12 [::]:53465 [::]:* users:((".soloist-wrappe",pid=613,fd=26))' \
        | ${helper} ports > ports.txt
      test "$(cat ports.txt)" = 53465
      printf '%s\n' ${lib.escapeShellArg pre} | grep -q '/run/soloist/api-key'
      grep -q 'cat --' ${start}
      grep -q -- '-n' ${start}
      grep -q -- '-k' ${start}
      if grep -q -- '-w' ${start}; then exit 1; fi
      if grep -q placeholder ${start}; then exit 1; fi
      test ${lib.escapeShellArg (toString os.config.systemd.services.soloist.serviceConfig.RestartPreventExitStatus)} = 10
      test ${pkg.passthru.system} = x86_64-linux
      test -x ${pkg}/bin/soloist
      ${pkg}/bin/soloist --version
      # The official binary dlopens PipeWire and Pulse. The wrapper
      # names those directories (T-0233).
      test -e ${pkg}/bin/.soloist-wrapped
      grep -F -q LD_LIBRARY_PATH ${pkg}/bin/soloist
      grep -F -q ${lib.escapeShellArg "${lib.getLib pkgs.pipewire}/lib"} ${pkg}/bin/soloist
      grep -F -q ${lib.escapeShellArg "${lib.getLib pkgs.libpulseaudio}/lib"} ${pkg}/bin/soloist
      grep -F -q ${lib.escapeShellArg "${pkgs.pipewire}/lib/spa-0.2"} ${pkg}/bin/soloist
      grep -F -q ${lib.escapeShellArg "${pkgs.pipewire}/lib/pipewire-0.3"} ${pkg}/bin/soloist
      # Soloist skips native PipeWire unless client.conf is visible (T-0240).
      # Read the directory the wrapper actually exports, then open that file.
      confdir=$(sed -n "s/^export PIPEWIRE_CONFIG_DIR=.*'\(.*\)'}$/\1/p" ${pkg}/bin/soloist)
      test -n "$confdir"
      test -r "$confdir/client.conf"
      python3 - << 'PY'
      import ctypes
      for name in ("libpipewire-0.3.so.0", "libpulse.so.0"):
          try:
              ctypes.CDLL(name)
          except OSError:
              print(name, "is not on the default loader path")
          else:
              raise SystemExit(name + " loaded without the wrapper path")
      PY
      # The wrapper prefixes the library path. Load the same names the
      # way the wrapped binary does.
      LD_LIBRARY_PATH=${lib.escapeShellArg (lib.makeLibraryPath [pkgs.pipewire pkgs.libpulseaudio])} python3 - << 'PY'
      import ctypes
      ctypes.CDLL("libpipewire-0.3.so.0")
      ctypes.CDLL("libpulse.so.0")
      PY
      # Soloist loads those libraries at playback. --version and a start
      # without a Spotify session do not. This start still has to get
      # past the loader with the wrapper in place.
      mkdir -p "$TMPDIR/soloist-data" "$TMPDIR/soloist-cache"
      ${pkg}/bin/soloist -n eval-check \
        -D "$TMPDIR/soloist-data" -C "$TMPDIR/soloist-cache" -k dummy \
        > "$TMPDIR/soloist-comm.out" 2> "$TMPDIR/soloist-comm.err" &
      comm_pid=$!
      live_ports=
      i=0
      while [ "$i" -lt 30 ]; do
        if [ -r "/proc/$comm_pid/comm" ] && [ "$(cat /proc/$comm_pid/comm)" = .soloist-wrappe ]; then
          ss -H -lntp > "$TMPDIR/soloist-ss.txt"
          live_ports=$(${helper} ports < "$TMPDIR/soloist-ss.txt")
          if [ -n "$live_ports" ]; then
            break
          fi
        fi
        i=$((i + 1))
        sleep 1
      done
      test "$(cat /proc/$comm_pid/comm)" = .soloist-wrappe
      grep -F '.soloist-wrappe' "$TMPDIR/soloist-ss.txt"
      test -n "$live_ports"
      for port in $live_ports; do
        grep -F '.soloist-wrappe' "$TMPDIR/soloist-ss.txt" | grep -F ":$port"
      done
      kill "$comm_pid" || true
      wait "$comm_pid" || true
      set +e
      timeout 2 ${pkg}/bin/soloist -n eval-check \
        -D "$TMPDIR/soloist-data" -C "$TMPDIR/soloist-cache" -k dummy \
        > "$TMPDIR/soloist-start.out" 2> "$TMPDIR/soloist-start.err"
      start_status=$?
      set -e
      if grep -q 'cannot open shared object file' "$TMPDIR/soloist-start.err"; then
        echo "Soloist missed a runtime library" >&2
        cat "$TMPDIR/soloist-start.err" >&2
        exit 1
      fi
      test "$start_status" = 124 -o "$start_status" = 1
      echo ok > "$out"
    '';
  eval-soloist-secret = fail "eval-soloist-secret" [
    base
    {
      janus.audio.enable = true;
      janus.audio.playback.output = "embedded";
      janus.audio.playback.node = "alsa_output.platform-analog";
      janus.soloist.enable = true;
      janus.hardware.peripherals.speaker.class = "bluetooth";
    }
  ];
  eval-soloist-sops = fail "eval-soloist-sops" [
    base
    {
      janus.audio.enable = true;
      janus.audio.playback.output = "embedded";
      janus.audio.playback.node = "alsa_output.platform-analog";
      janus.soloist.enable = true;
      janus.soloist.apiKeySecret = "soloist-router";
      janus.hardware.peripherals.speaker.class = "bluetooth";
    }
  ];
  eval-soloist-compact = fail "eval-soloist-compact" [
    base
    {
      janus.system.kernelProfile = "compact";
      janus.audio.enable = true;
      janus.audio.playback.output = "embedded";
      janus.audio.playback.node = "alsa_output.platform-analog";
      janus.soloist.enable = true;
      janus.soloist.apiKeySecret = "soloist-router";
      janus.soloist.sopsFile = ./fixtures/sops-placeholder;
      janus.hardware.peripherals.speaker.class = "bluetooth";
    }
  ];
  eval-soloist-matched = fail "eval-soloist-matched" [
    base
    {
      janus.system.kernelProfile = "matched";
      janus.soloist.enable = true;
      janus.soloist.apiKeySecret = "soloist-router";
      janus.soloist.sopsFile = ./fixtures/sops-placeholder;
      janus.hardware.peripherals.speaker.class = "bluetooth";
    }
  ];
  eval-audio-while-off = fail "eval-audio-while-off" [
    base
    {
      janus.audio.enable = false;
      janus.audio.playback.output = "usb";
    }
  ];
  eval-audio-record-bluetooth = fail "eval-audio-record-bluetooth" [
    base
    {
      janus.audio.enable = true;
      janus.audio.recording.input = "bluetooth";
    }
  ];
  eval-audio-same-node = fail "eval-audio-same-node" [
    base
    {
      janus.audio.enable = true;
      janus.audio.playback.output = "embedded";
      janus.audio.playback.node = "alsa_output.platform-analog";
      janus.audio.recording.input = "embedded";
      janus.audio.recording.node = "alsa_output.platform-analog";
    }
  ];
  eval-audio-playback-source = fail "eval-audio-playback-source" [
    base
    {
      janus.audio.enable = true;
      janus.audio.playback.output = "usb";
      janus.audio.playback.node = "alsa_input.usb-device";
    }
  ];
  eval-audio-playback-monitor = fail "eval-audio-playback-monitor" [
    base
    {
      janus.audio.enable = true;
      janus.audio.playback.output = "embedded";
      janus.audio.playback.node = "alsa_output.platform-analog.monitor";
    }
  ];
  eval-audio-record-sink = fail "eval-audio-record-sink" [
    base
    {
      janus.audio.enable = true;
      janus.audio.recording.input = "usb";
      janus.audio.recording.node = "alsa_output.usb-device";
    }
  ];
  eval-audio-nodes = let
    os = mk [
      base
      {
        janus.audio.enable = true;
        janus.audio.playback.output = "embedded";
        janus.audio.playback.node = "room-speaker";
        janus.audio.recording.input = "usb";
        janus.audio.recording.node = "alsa_input.usb-device";
      }
    ];
  in
    pkgs.runCommand "eval-audio-nodes" {} ''
      test ${lib.escapeShellArg os.config.janus.audio.playback.node} = room-speaker
      test ${lib.escapeShellArg os.config.janus.audio.recording.node} = alsa_input.usb-device
      echo ok > "$out"
    '';
  eval-audio-matched-yanyu = let
    os = mk [
      {
        janus.hardware.board = "yanyu-stx-r19f";
        janus.access.ssh.authorizedKeys = [key];
        janus.system.kernelProfile = "matched";
        janus.audio.enable = true;
        janus.audio.playback.output = "embedded";
        janus.audio.playback.node = "alsa_output.pci-analog";
      }
    ];
    patch = lib.findFirst (p: p.name == "janus-kernel-matched") (throw "missing matched kernel patch") os.config.boot.kernelPatches;
    tri = v:
      if v ? content
      then v.content.tristate or ""
      else v.tristate or "";
    sym = name: tri patch.structuredExtraConfig.${name};
  in
    pkgs.runCommand "eval-audio-matched-yanyu" {} ''
      set -eu
      test ${lib.escapeShellArg (sym "SND_HDA_INTEL")} = m
      test ${lib.escapeShellArg (sym "SND_HDA_HWDEP")} = y
      test ${lib.escapeShellArg (sym "SND_HDA_GENERIC")} = m
      test ${lib.escapeShellArg (sym "SND_HDA_CODEC_REALTEK")} = m
      test ${lib.escapeShellArg (sym "SND_HDA_CODEC_ALC269")} = m
      test ${lib.escapeShellArg (sym "SND_USB_AUDIO")} = n
      echo ok > "$out"
    '';
  eval-audio-r4s-embedded = fail "eval-audio-r4s-embedded" [
    {
      janus.hardware.board = "nanopi-r4s";
      janus.access.ssh.authorizedKeys = [key];
      janus.audio.enable = true;
      janus.audio.playback.output = "embedded";
      janus.audio.playback.node = "alsa_output.platform-analog";
    }
  ];
  eval-audio-matched-quiet = let
    os = mk [
      base
      {
        janus.system.kernelProfile = "matched";
        janus.audio.enable = true;
      }
    ];
    patch = lib.findFirst (p: p.name == "janus-kernel-matched") (throw "missing matched kernel patch") os.config.boot.kernelPatches;
    tri = v:
      if v ? content
      then v.content.tristate or ""
      else v.tristate or "";
  in
    pkgs.runCommand "eval-audio-matched-quiet" {} ''
      set -eu
      test ${lib.escapeShellArg (tri patch.structuredExtraConfig.SOUND)} = n
      test ${
        if os.config.services.pipewire.enable
        then "yes"
        else "no"
      } = no
      test ${
        if os.config.hardware.bluetooth.enable
        then "yes"
        else "no"
      } = no
      echo ok > "$out"
    '';
  eval-audio-matched-usb = let
    os = mk [
      base
      {
        janus.system.kernelProfile = "matched";
        janus.audio.enable = true;
        janus.audio.playback.output = "usb";
        janus.audio.playback.node = "alsa_output.usb";
      }
    ];
    patch = lib.findFirst (p: p.name == "janus-kernel-matched") (throw "missing matched kernel patch") os.config.boot.kernelPatches;
    tri = v:
      if v ? content
      then v.content.tristate or ""
      else v.tristate or "";
    sym = name: tri patch.structuredExtraConfig.${name};
  in
    pkgs.runCommand "eval-audio-matched-usb" {} ''
      set -eu
      test ${lib.escapeShellArg (sym "SOUND")} = m
      test ${lib.escapeShellArg (sym "SND")} = m
      test ${lib.escapeShellArg (sym "SND_USB_AUDIO")} = m
      test ${lib.escapeShellArg (sym "SND_HDA_INTEL")} = n
      test ${lib.escapeShellArg (sym "SND_VIRTIO")} = n
      test ${lib.escapeShellArg (sym "SND_SOC_MT8183")} = n
      test ${
        if os.config.services.pipewire.enable
        then "yes"
        else "no"
      } = no
      echo ok > "$out"
    '';
  eval-audio-hdmi = let
    one = board: extra:
      mk [
        {
          janus.hardware.board = board;
          janus.access.ssh.authorizedKeys = [key];
          janus.system.kernelProfile = "matched";
          janus.audio.enable = true;
          janus.audio.playback.output = "hdmi";
          janus.audio.playback.node = "alsa_output.platform-hdmi";
        }
        extra
      ];
    patchOf = os:
      lib.findFirst (p: p.name == "janus-kernel-matched") (throw "missing matched kernel patch") os.config.boot.kernelPatches;
    tri = v:
      if v ? content
      then v.content.tristate or ""
      else v.tristate or "";
    sym = os: name: tri (patchOf os).structuredExtraConfig.${name};
    quiet = board: let
      os = one board {};
    in ''
      echo ${lib.escapeShellArg "hdmi-audio ${board}"}
      test ${
        if os.config.janus.video.enable
        then "yes"
        else "no"
      } = no
      test ${
        if os.config.services.pipewire.enable
        then "yes"
        else "no"
      } = no
    '';
    jiesai = one "jiesai-s65" {};
    jiesaiPicture = one "jiesai-s65" {
      janus.video.enable = true;
      janus.video.output = "hdmi";
    };
    pi = one "rpi4" {};
    rock = one "rockpi-4c" {};
  in
    pkgs.runCommand "eval-audio-hdmi" {} ''
      set -eu
      ${quiet "jiesai-s65"}
      test ${lib.escapeShellArg (sym jiesai "DRM")} = y
      test ${lib.escapeShellArg (sym jiesai "DRM_FBDEV_EMULATION")} = y
      test ${lib.escapeShellArg (sym jiesai "DRM_MESON")} = m
      test ${lib.escapeShellArg (sym jiesai "DRM_MESON_DW_HDMI")} = m
      test ${lib.escapeShellArg (sym jiesai "DRM_DW_HDMI_I2S_AUDIO")} = m
      test ${lib.escapeShellArg (sym jiesai "SOUND")} = m
      test ${lib.escapeShellArg (sym jiesai "SND_SOC_HDMI_CODEC")} = m
      test ${lib.escapeShellArg (sym jiesai "SND_MESON_AIU")} = n
      test ${lib.escapeShellArg (sym jiesaiPicture "DRM_DW_HDMI_I2S_AUDIO")} = m
      test ${lib.escapeShellArg (sym jiesaiPicture "SND_MESON_AIU")} = n
      ${quiet "rpi4"}
      test ${lib.escapeShellArg (sym pi "DRM_VC4")} = m
      test ${lib.escapeShellArg (sym pi "SOUND")} = m
      test ${lib.escapeShellArg (sym pi "SND_SOC_HDMI_CODEC")} = m
      test ${lib.escapeShellArg (sym pi "SND_BCM2835")} = n
      ${quiet "rockpi-4c"}
      test ${lib.escapeShellArg (sym rock "DRM_ROCKCHIP")} = m
      test ${lib.escapeShellArg (sym rock "DRM_DW_HDMI_I2S_AUDIO")} = m
      test ${lib.escapeShellArg (sym rock "SND_SOC_ES8316")} = n
      echo ok > "$out"
    '';
  eval-audio-hdmi-yanyu = fail "eval-audio-hdmi-yanyu" [
    {
      janus.hardware.board = "yanyu-stx-r19f";
      janus.access.ssh.authorizedKeys = [key];
      janus.audio.enable = true;
      janus.audio.playback.output = "hdmi";
      janus.audio.playback.node = "alsa_output.platform-hdmi";
    }
  ];
  eval-audio-hdmi-r4s = fail "eval-audio-hdmi-r4s" [
    {
      janus.hardware.board = "nanopi-r4s";
      janus.access.ssh.authorizedKeys = [key];
      janus.audio.enable = true;
      janus.audio.playback.output = "hdmi";
      janus.audio.playback.node = "alsa_output.platform-hdmi";
    }
  ];
  eval-audio-hdmi-compact = fail "eval-audio-hdmi-compact" [
    {
      janus.hardware.board = "jiesai-s65";
      janus.access.ssh.authorizedKeys = [key];
      janus.system.kernelProfile = "compact";
      janus.audio.enable = true;
      janus.audio.playback.output = "hdmi";
      janus.audio.playback.node = "alsa_output.platform-hdmi";
    }
  ];
  eval-audio-hdmi-node = fail "eval-audio-hdmi-node" [
    {
      janus.hardware.board = "le-potato";
      janus.access.ssh.authorizedKeys = [key];
      janus.audio.enable = true;
      janus.audio.playback.output = "hdmi";
    }
  ];
  eval-audio-matched-pi = let
    os = mk [
      {
        janus.hardware.board = "rpi4";
        janus.access.ssh.authorizedKeys = [key];
        janus.system.kernelProfile = "matched";
        janus.audio.enable = true;
        janus.audio.playback.output = "embedded";
        janus.audio.playback.node = "alsa_output.platform-analog";
      }
    ];
    patch = lib.findFirst (p: p.name == "janus-kernel-matched") (throw "missing matched kernel patch") os.config.boot.kernelPatches;
    tri = v:
      if v ? content
      then v.content.tristate or ""
      else v.tristate or "";
    sym = name: tri patch.structuredExtraConfig.${name};
  in
    pkgs.runCommand "eval-audio-matched-pi" {} ''
      set -eu
      test ${lib.escapeShellArg (sym "SOUND")} = m
      test ${lib.escapeShellArg (sym "SND_BCM2835")} = m
      test ${lib.escapeShellArg (sym "SND_USB_AUDIO")} = n
      test ${lib.escapeShellArg (sym "SND_SOC_ES8316")} = n
      test ${lib.escapeShellArg (sym "DRM_VC4")} = n
      test ${
        if os.config.services.pipewire.enable
        then "yes"
        else "no"
      } = no
      echo ok > "$out"
    '';
  eval-audio-matched-potato = let
    os = mk [
      {
        janus.hardware.board = "le-potato";
        janus.access.ssh.authorizedKeys = [key];
        janus.system.kernelProfile = "matched";
        janus.audio.enable = true;
        janus.audio.recording.input = "embedded";
        janus.audio.recording.node = "alsa_input.platform-analog";
      }
    ];
    patch = lib.findFirst (p: p.name == "janus-kernel-matched") (throw "missing matched kernel patch") os.config.boot.kernelPatches;
    tri = v:
      if v ? content
      then v.content.tristate or ""
      else v.tristate or "";
    sym = name: tri patch.structuredExtraConfig.${name};
  in
    pkgs.runCommand "eval-audio-matched-potato" {} ''
      set -eu
      test ${lib.escapeShellArg (sym "SOUND")} = m
      test ${lib.escapeShellArg (sym "SND_MESON_GX_SOUND_CARD")} = m
      test ${lib.escapeShellArg (sym "SND_MESON_AIU")} = m
      test ${lib.escapeShellArg (sym "SND_DYNAMIC_MINORS")} = y
      test ${lib.escapeShellArg (sym "SND_USB_AUDIO")} = n
      echo ok > "$out"
    '';
  eval-audio-matched-rock = let
    os = mk [
      {
        janus.hardware.board = "rockpi-4c";
        janus.access.ssh.authorizedKeys = [key];
        janus.system.kernelProfile = "matched";
        janus.audio.enable = true;
        janus.audio.playback.output = "embedded";
        janus.audio.playback.node = "alsa_output.platform-analog";
        janus.audio.recording.input = "usb";
        janus.audio.recording.node = "alsa_input.usb";
      }
    ];
    patch = lib.findFirst (p: p.name == "janus-kernel-matched") (throw "missing matched kernel patch") os.config.boot.kernelPatches;
    tri = v:
      if v ? content
      then v.content.tristate or ""
      else v.tristate or "";
    sym = name: tri patch.structuredExtraConfig.${name};
    mods = lib.concatStringsSep " " os.config.boot.blacklistedKernelModules;
  in
    pkgs.runCommand "eval-audio-matched-rock" {} ''
      set -eu
      test ${lib.escapeShellArg (sym "SOUND")} = m
      test ${lib.escapeShellArg (sym "SND_USB_AUDIO")} = m
      test ${lib.escapeShellArg (sym "SND_SOC_ES8316")} = m
      test ${lib.escapeShellArg (sym "SND_SOC_ROCKCHIP_I2S")} = m
      test ${lib.escapeShellArg (sym "SND_SOC_MT8183")} = n
      test ${lib.escapeShellArg (sym "BT_HCIUART")} = n
      printf '%s\n' ${lib.escapeShellArg mods} | grep -qw hci_uart
      echo ok > "$out"
    '';
  eval-soloist-bluetooth = let
    os = mk [
      base
      {
        janus.audio.enable = true;
        janus.audio.playback.output = "bluetooth";
        janus.soloist.enable = true;
        janus.soloist.apiKeySecret = "soloist-router";
        janus.soloist.sopsFile = ./fixtures/sops-placeholder;
        janus.hardware.peripherals.speaker = {
          class = "bluetooth";
          match.usbVendorProduct = "0a12:0001";
        };
      }
    ];
    roles = os.config.services.pipewire.wireplumber.extraConfig."10-janus-bluez"."monitor.bluez.properties"."bluez5.roles";
  in
    pkgs.runCommand "eval-soloist-bluetooth" {} ''
      set -eu
      test ${
        if os.config.hardware.bluetooth.enable
        then "yes"
        else "no"
      } = yes
      test ${
        if os.config.hardware.bluetooth.settings.General ? Enable
        then "yes"
        else "no"
      } = no
      test ${lib.escapeShellArg (lib.concatStringsSep " " roles)} = a2dp_source
      test ${lib.escapeShellArg os.config.services.pipewire.wireplumber.extraConfig."10-janus-bluez"."monitor.bluez.properties"."bluez5.hfphsp-backend"} = none
      test ${
        if os.config.systemd.services ? janus-bluetooth-reconnect
        then "yes"
        else "no"
      } = yes
      test ${
        if os.config.environment.etc ? "janus/bin/janus-bluetooth"
        then "yes"
        else "no"
      } = yes
      test -x ${lib.escapeShellArg os.config.environment.etc."janus/bin/janus-bluetooth".source}
      grep -q janus-bt-agent ${lib.escapeShellArg os.config.environment.etc."janus/bin/janus-bluetooth".source}
      test ${
        if os.config.systemd.services.soloist.environment ? SOLOIST_DEVICE
        then "yes"
        else "no"
      } = no
      test ${lib.escapeShellArg os.config.systemd.services.soloist.environment.PIPEWIRE_RUNTIME_DIR} = /run
      test ${lib.escapeShellArg os.config.systemd.services.janus-bluetooth-reconnect.environment.PIPEWIRE_RUNTIME_DIR} = /run
      echo ok > "$out"
    '';
  eval-soloist-bluetooth-compact = let
    os = mk [
      base
      {
        janus.system.kernelProfile = "compact";
        janus.audio.enable = true;
        janus.audio.playback.output = "bluetooth";
        janus.soloist.enable = true;
        janus.soloist.apiKeySecret = "soloist-router";
        janus.soloist.sopsFile = ./fixtures/sops-placeholder;
        janus.hardware.peripherals.speaker = {
          class = "bluetooth";
          match.usbVendorProduct = "0a12:0001";
        };
      }
    ];
  in
    pkgs.runCommand "eval-soloist-bluetooth-compact" {} ''
      set -eu
      test ${
        if os.config.hardware.bluetooth.enable
        then "yes"
        else "no"
      } = yes
      test ${os.config.janus.system.kernelProfile} = compact
      echo ok > "$out"
    '';
  eval-soloist-bluetooth-matched = let
    os = mk [
      {
        janus.hardware.board = "rockpi-4c";
        janus.access.ssh.authorizedKeys = [key];
        janus.system.kernelProfile = "matched";
        janus.audio.enable = true;
        janus.audio.playback.output = "bluetooth";
        janus.soloist.enable = true;
        janus.soloist.apiKeySecret = "soloist-router";
        janus.soloist.sopsFile = ./fixtures/sops-placeholder;
      }
    ];
    patch = lib.findFirst (p: p.name == "janus-kernel-matched") (throw "missing matched kernel patch") os.config.boot.kernelPatches;
    tri = v:
      if v ? content
      then v.content.tristate or ""
      else v.tristate or "";
    sym = name: tri patch.structuredExtraConfig.${name};
    mods = lib.concatStringsSep " " os.config.boot.blacklistedKernelModules;
  in
    pkgs.runCommand "eval-soloist-bluetooth-matched" {} ''
      set -eu
      test ${lib.escapeShellArg (sym "BT")} = y
      test ${lib.escapeShellArg (sym "BT_HCIUART")} = m
      test ${lib.escapeShellArg (sym "BT_HCIUART_BCM")} = y
      test ${lib.escapeShellArg (sym "BT_HCIUART_SERDEV")} = y
      test ${lib.escapeShellArg (sym "BT_HCIBTUSB")} = n
      test ${lib.escapeShellArg (sym "SOUND")} = n
      test ${
        if os.config.hardware.bluetooth.enable
        then "yes"
        else "no"
      } = yes
      if printf '%s\n' ${lib.escapeShellArg mods} | grep -qw hci_uart; then
        echo "ROCK Pi 4C still blacklists hci_uart while Bluetooth playback is on" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-soloist-bluetooth-none = fail "eval-soloist-bluetooth-none" [
    base
    {
      janus.audio.enable = true;
      janus.audio.playback.output = "bluetooth";
      janus.soloist.enable = true;
      janus.soloist.apiKeySecret = "soloist-router";
      janus.soloist.sopsFile = ./fixtures/sops-placeholder;
    }
  ];
  cli-bluetooth =
    pkgs.runCommand "cli-bluetooth" {
      nativeBuildInputs = [pkgs.jq pkgs.bash pkgs.coreutils pkgs.gnugrep pkgs.gnused];
    } ''
      set -eu
      dir=$TMPDIR/bt
      mkdir -p "$dir/bin" "$dir/state" "$dir/run"
      cat > "$dir/bin/bluetoothctl" << 'EOF'
      #!/bin/sh
      printf '%s\n' "$*" >> "$JANUS_BT_LOG"
      case "$*" in
        *'scan on'*)
          if [ -n "''${JANUS_BT_SCAN:-}" ]; then
            printf '%s\n' "''${JANUS_BT_SCAN}"
          else
            printf '%s\n' '[NEW] Device AA:BB:CC:DD:EE:FF Desk Speaker'
          fi
          exit 0
          ;;
      esac
      if [ "$1" = devices ]; then
        if [ -n "''${JANUS_BT_DEVICES:-}" ]; then
          printf '%s\n' "''${JANUS_BT_DEVICES}"
        else
          printf '%s\n' 'Device AA:BB:CC:DD:EE:FF Desk Speaker'
        fi
        exit 0
      fi
      if [ "$1" = info ]; then
        if [ -n "''${JANUS_BT_NONAME:-}" ]; then
          printf '%s\n' '	Paired: no'
          exit 0
        fi
        printf '%s\n' '	Name: Desk Speaker'
        printf '%s\n' '	Paired: yes'
        printf '%s\n' '	Trusted: yes'
        printf '%s\n' '	Connected: yes'
        exit 0
      fi
      exit 0
      EOF
      chmod +x "$dir/bin/bluetoothctl"
      cat > "$dir/bin/janus-bt-agent" << 'EOF'
      #!/bin/sh
      printf 'agent %s\n' "$*" >> "$JANUS_BT_LOG"
      pin=$(cat)
      printf 'pin=%s\n' "$pin" >> "$JANUS_BT_LOG"
      exec sleep 30
      EOF
      chmod +x "$dir/bin/janus-bt-agent"
      cat > "$dir/bin/wpctl" << 'EOF'
      #!/bin/sh
      printf 'runtime=%s\n' "''${PIPEWIRE_RUNTIME_DIR:-}" >> "$JANUS_BT_LOG"
      if [ "$1" = status ]; then
        printf '%s\n' ' *   45. bluez_output.AA_BB.1'
      fi
      exit 0
      EOF
      chmod +x "$dir/bin/wpctl"
      export PATH="$dir/bin:$PATH"
      export JANUS_BT_STATE="$dir/state"
      export JANUS_BT_RUN="$dir/run"
      export JANUS_BT_LOG="$dir/log"
      : > "$dir/log"
      script=${../pkgs/janus-bluetooth.sh}
      bash "$script" --json list | jq -e '.devices[0].address == "AA:BB:CC:DD:EE:FF" and .devices[0].name == "Desk Speaker" and .devices[0].paired and .devices[0].connected and .devices[0].trusted' >/dev/null
      bash "$script" --json discover | jq -e '.devices[0].address == "AA:BB:CC:DD:EE:FF" and .devices[0].name == "Desk Speaker"' >/dev/null
      bash "$script" pair AA:BB:CC:DD:EE:FF >/dev/null
      grep -F -- '--agent NoInputNoOutput' "$dir/log" | grep -F 'pair AA:BB:CC:DD:EE:FF' >/dev/null
      grep -F 'scan on' "$dir/log" >/dev/null
      grep -F 'runtime=/run' "$dir/log" >/dev/null
      test "$(tr -d '[:space:]' < "$dir/state/last")" = AA:BB:CC:DD:EE:FF
      bash "$script" disconnect AA:BB:CC:DD:EE:FF >/dev/null
      test "$(tr -d '[:space:]' < "$dir/run/hold")" = AA:BB:CC:DD:EE:FF
      bash "$script" disconnect BB:BB:BB:BB:BB:BB >/dev/null
      test "$(tr -d '[:space:]' < "$dir/run/hold")" = BB:BB:BB:BB:BB:BB
      test "$(tr -d '[:space:]' < "$dir/state/last")" = AA:BB:CC:DD:EE:FF
      bash "$script" connect AA:BB:CC:DD:EE:FF >/dev/null
      test ! -f "$dir/run/hold"
      bash "$script" remove AA:BB:CC:DD:EE:FF >/dev/null
      test ! -f "$dir/state/last"
      bash "$script" connect "Desk Speaker" >/dev/null
      test "$(tr -d '[:space:]' < "$dir/state/last")" = AA:BB:CC:DD:EE:FF
      bash "$script" pair "Desk Speaker" >/dev/null
      if grep -F 'pair Desk Speaker' "$dir/log" >/dev/null; then
        echo "name was passed to bluetoothctl" >&2
        exit 1
      fi
      JANUS_BT_NONAME=1
      JANUS_BT_DEVICES='Device CC:CC:CC:CC:CC:CC Desk Speaker'
      JANUS_BT_SCAN=$(printf '%s\n' '[CHG] Device BB:BB:BB:BB:BB:BB RSSI: -70' '[CHG] Device BB:BB:BB:BB:BB:BB Name: Hall Speaker')
      export JANUS_BT_NONAME JANUS_BT_DEVICES JANUS_BT_SCAN
      bash "$script" --json discover | jq -e '.devices[0].address == "BB:BB:BB:BB:BB:BB" and .devices[0].name == "Hall Speaker"' >/dev/null
      if bash "$script" pair "Desk Speaker" >/dev/null 2>"$dir/err"; then
        echo "cached name was paired" >&2
        exit 1
      fi
      grep -F 'no device named' "$dir/err" >/dev/null
      test "$(tr -d '[:space:]' < "$dir/state/last")" = AA:BB:CC:DD:EE:FF
      unset JANUS_BT_NONAME JANUS_BT_DEVICES JANUS_BT_SCAN
      JANUS_BT_DEVICES='Device AA:BB:CC:DD:EE:FF Desk Speaker
      Device BB:BB:BB:BB:BB:BB Desk Speaker'
      export JANUS_BT_DEVICES
      if bash "$script" disconnect "Desk Speaker" >/dev/null 2>"$dir/err"; then
        echo "ambiguous name was accepted" >&2
        exit 1
      fi
      grep -F 'more than one' "$dir/err" >/dev/null
      test "$(tr -d '[:space:]' < "$dir/state/last")" = AA:BB:CC:DD:EE:FF
      unset JANUS_BT_DEVICES
      bash "$script" pair AA:BB:CC:DD:EE:FF 0000 >/dev/null
      last_pair=$(grep -F 'pair AA:BB:CC:DD:EE:FF' "$dir/log" | tail -n 1)
      case "$last_pair" in
        *--agent*)
          echo "code pair registered a bluetoothctl agent" >&2
          exit 1
          ;;
      esac
      grep -F 'agent AA:BB:CC:DD:EE:FF' "$dir/log" >/dev/null
      grep -F 'pin=0000' "$dir/log" >/dev/null
      if grep -F 'agent AA:BB:CC:DD:EE:FF 0000' "$dir/log" >/dev/null; then
        echo "code was a process argument" >&2
        exit 1
      fi
      if bash "$script" pair nope >/dev/null 2>"$dir/err"; then
        echo "bad address was accepted" >&2
        exit 1
      fi
      grep -F 'no device named' "$dir/err" >/dev/null
      if bash "$script" pair AA:BB:CC:DD:EE:FF '12 34' >/dev/null 2>"$dir/err"; then
        echo "bad code was accepted" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-soloist-usb = fail "eval-soloist-usb" [
    base
    {
      janus.audio.enable = true;
      janus.audio.playback.output = "usb";
      janus.soloist.enable = true;
      janus.soloist.apiKeySecret = "soloist-router";
      janus.soloist.sopsFile = ./fixtures/sops-placeholder;
    }
  ];
  eval-soloist-blank = fail "eval-soloist-blank" [
    base
    {
      janus.audio.enable = true;
      janus.audio.playback.output = "embedded";
      janus.audio.playback.node = "";
      janus.soloist.enable = true;
      janus.soloist.apiKeySecret = "soloist-router";
      janus.soloist.sopsFile = ./fixtures/sops-placeholder;
    }
  ];
  eval-soloist-blank-usb = fail "eval-soloist-blank-usb" [
    base
    {
      janus.audio.enable = true;
      janus.audio.playback = {
        output = "usb";
        node = "   ";
      };
      janus.soloist.enable = true;
      janus.soloist.apiKeySecret = "soloist-router";
      janus.soloist.sopsFile = ./fixtures/sops-placeholder;
    }
  ];
  eval-soloist-usb-node = let
    os = mk [
      base
      {
        janus.audio.enable = true;
        janus.audio.playback = {
          output = "usb";
          node = "alsa_output.usb";
        };
        janus.soloist.enable = true;
        janus.soloist.apiKeySecret = "soloist-router";
        janus.soloist.sopsFile = ./fixtures/sops-placeholder;
      }
    ];
    text = os.config.environment.etc."janus/soloist.json".text;
  in
    pkgs.runCommand "eval-soloist-usb-node" {
      nativeBuildInputs = [pkgs.jq];
    } ''
      set -eu
      test ${
        if os.config.hardware.bluetooth.enable
        then "yes"
        else "no"
      } = no
      test ${lib.escapeShellArg os.config.systemd.services.soloist.environment.SOLOIST_DEVICE} = alsa_output.usb
      printf '%s\n' ${lib.escapeShellArg text} > soloist.json
      jq -e '.playback.output == "usb" and .playback.node == "alsa_output.usb"' soloist.json >/dev/null
      echo ok > "$out"
    '';
  eval-soloist-arch = fail "eval-soloist-arch" [
    {
      janus.hardware.board = "visionfive2";
      janus.access.ssh.authorizedKeys = [key];
      janus.audio.enable = true;
      janus.audio.playback.output = "embedded";
      janus.audio.playback.node = "alsa_output.platform-analog";
      janus.soloist.enable = true;
      janus.soloist.apiKeySecret = "soloist-router";
      janus.soloist.sopsFile = ./fixtures/sops-placeholder;
      janus.hardware.peripherals.speaker.class = "bluetooth";
    }
  ];
  eval-soloist-arm64 = let
    os = mk [
      {
        janus.hardware.board = "rpi4";
        janus.access.ssh.authorizedKeys = [key];
        janus.audio.enable = true;
        janus.audio.playback.output = "embedded";
        janus.audio.playback.node = "alsa_output.platform-analog";
        janus.soloist.enable = true;
        janus.soloist.apiKeySecret = "soloist-router";
        janus.soloist.sopsFile = ./fixtures/sops-placeholder;
        janus.hardware.peripherals.speaker.class = "bluetooth";
      }
    ];
    pkg = soloistPkg os;
    # rpi4 stays emulated, so this builder is aarch64 (docs/09 §4).
    # autoPatchelf skips an ELF whose architecture is not that builder's.
    # An x86_64 check that interpolates the store path asks Nix to run
    # that builder and stops: platform mismatch, required system
    # aarch64-linux. The eval runner has no binfmt. T-0025.
    # eval-soloist-on still runs the x86_64 binary.
    runBinary = pkgs.stdenv.buildPlatform.system == "aarch64-linux";
  in
    pkgs.runCommand "eval-soloist-arm64" {} (
      ''
        test ${pkg.passthru.system} = aarch64-linux
      ''
      + lib.optionalString runBinary ''
        test -x ${pkg}/bin/soloist
      ''
      + ''
        echo ok > "$out"
      ''
    );
  eval-soloist-arm32 = let
    os = mk [
      {
        janus.hardware.board = "rpi2";
        janus.access.ssh.authorizedKeys = [key];
        janus.audio.enable = true;
        janus.audio.playback.output = "embedded";
        janus.audio.playback.node = "alsa_output.platform-analog";
        janus.soloist.enable = true;
        janus.soloist.apiKeySecret = "soloist-router";
        janus.soloist.sopsFile = ./fixtures/sops-placeholder;
        janus.hardware.peripherals.speaker.class = "bluetooth";
      }
    ];
    pkg = soloistPkg os;
  in
    pkgs.runCommand "eval-soloist-arm32" {} ''
      test ${pkg.passthru.system} = armv7l-linux
      test -x ${pkg}/bin/soloist
      # The measured pause is on rpi2. The wrapper names the runtime
      # libraries there as well (T-0233).
      test -e ${pkg}/bin/.soloist-wrapped
      grep -F -q LD_LIBRARY_PATH ${pkg}/bin/soloist
      grep -F -q spa-0.2 ${pkg}/bin/soloist
      grep -F -q pipewire-0.3 ${pkg}/bin/soloist
      grep -F -q PIPEWIRE_CONFIG_DIR ${pkg}/bin/soloist
      # Same client.conf check as eval-soloist-on, from the armv7l wrapper (T-0240).
      confdir=$(sed -n "s/^export PIPEWIRE_CONFIG_DIR=.*'\(.*\)'}$/\1/p" ${pkg}/bin/soloist)
      test -n "$confdir"
      test -r "$confdir/client.conf"
      echo ok > "$out"
    '';
  eval-soloist-zones = fail "eval-soloist-zones" [
    base
    {
      janus.audio.enable = true;
      janus.audio.playback.output = "embedded";
      janus.audio.playback.node = "alsa_output.platform-analog";
      janus.soloist.enable = true;
      janus.soloist.apiKeySecret = "soloist-router";
      janus.soloist.sopsFile = ./fixtures/sops-placeholder;
      janus.soloist.zones = [];
      janus.hardware.peripherals.speaker.class = "bluetooth";
    }
  ];
  eval-soloist-guest = fail "eval-soloist-guest" [
    base
    {
      janus.audio.enable = true;
      janus.audio.playback.output = "embedded";
      janus.audio.playback.node = "alsa_output.platform-analog";
      janus.soloist.enable = true;
      janus.soloist.apiKeySecret = "soloist-router";
      janus.soloist.sopsFile = ./fixtures/sops-placeholder;
      janus.soloist.zones = ["guest"];
      janus.hardware.peripherals.speaker.class = "bluetooth";
    }
  ];
  # A player whose only Ethernet port is the WAN. UDP 5353 is accepted
  # on that link and still dropped elsewhere (D-0094).
  eval-soloist-wan = let
    os = mk [
      base
      {
        janus.network.wans.main = {
          uplink = "wan";
          mode = "dhcp";
        };
        janus.audio.enable = true;
        janus.audio.playback.output = "embedded";
        janus.audio.playback.node = "alsa_output.platform-analog";
        janus.soloist.enable = true;
        janus.soloist.apiKeySecret = "soloist-router";
        janus.soloist.sopsFile = ./fixtures/sops-placeholder;
        janus.soloist.zones = ["wan"];
        janus.hardware.peripherals.speaker.class = "bluetooth";
      }
    ];
    rules = os.config.networking.nftables.tables.janus.content;
  in
    pkgs.runCommand "eval-soloist-wan" {} ''
      set -eu
      printf '%s\n' ${lib.escapeShellArg rules} > rules.txt
      grep -q 'set janus_soloist_port' rules.txt
      grep -q 'iifname { "eth0" } udp dport 5353 accept' rules.txt
      grep -q 'udp dport 5353 drop' rules.txt
      grep -q 'iifname { "eth0" } tcp dport @janus_soloist_port accept' rules.txt
      grep -q 'tcp dport @janus_soloist_port drop' rules.txt
      if grep 'udp dport 5353 accept' rules.txt | grep -q 'br-lan'; then
        echo "wan discovery also accepts the LAN bridge" >&2
        exit 1
      fi
      if grep 'tcp dport @janus_soloist_port accept' rules.txt | grep -q 'br-lan'; then
        echo "wan Connect TCP also accepts the LAN bridge" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  cli-age-key =
    pkgs.runCommand "cli-age-key" {
      nativeBuildInputs = [pkgs.python3];
    } ''
      set -eu
      dir=$TMPDIR/root
      mkdir -p "$dir/bin" "$dir/secrets"
      cat > "$dir/bin/systemctl" << 'EOF'
      #!/bin/sh
      printf '%s\n' "$*" >> "$JANUS_LOG"
      if [ "$1" = list-units ]; then
        printf '%s\n' 'janus-web-tls.service loaded failed'
        printf '%s\n' 'janus-wireguard-secret-uplink.service loaded failed'
        printf '%s\n' 'janus-pppoe-main.service loaded failed'
        printf '%s\n' 'janus-web.service loaded failed'
        printf '%s\n' 'janus-hostapd-home.service loaded failed'
        printf '%s\n' 'janus-tailscale-auth.service loaded failed'
        printf '%s\n' 'tailscaled.service loaded failed'
      fi
      exit 0
      EOF
      chmod +x "$dir/bin/systemctl"
      cat > "$dir/bin/networkctl" << 'EOF'
      #!/bin/sh
      printf '%s\n' "$*" >> "$JANUS_LOG"
      exit 0
      EOF
      chmod +x "$dir/bin/networkctl"
      printf '%s\n' 'AGE-SECRET-KEY-1test' | JANUS_SECRETS_DIR="$dir/secrets" JANUS_LOG="$dir/log" PATH="$dir/bin:$PATH" bash ${../pkgs/janus.sh} secrets install-age-key 2>"$dir/err"
      test ! -s "$dir/err"
      printf '%s\n' 'AGE-SECRET-KEY-1test' | cmp - "$dir/secrets/age.key"
      test "$(stat -c %a "$dir/secrets/age.key")" = 600
      awk '
        $1 == "restart" && $2 == "sops-install-secrets.service" { sops = NR }
        $1 == "restart" && $2 == "janus-pppoe-main.service" { pppoe = NR }
        $1 == "restart" && $2 == "janus-hostapd-home.service" { ap = NR }
        $1 == "restart" && $2 == "janus-tailscale-auth.service" { auth = NR }
        $1 == "restart" && $2 == "tailscaled.service" { tail = NR }
        $1 == "restart" && $2 == "janus-web-secret.service" { page = NR }
        $1 == "restart" && $2 == "janus-web.service" { web = NR }
        $1 == "restart" && $2 == "janus-web-tls.service" { tls = NR }
        $1 == "restart" && $2 == "janus-wireguard-secret-uplink.service" { wg = NR }
        $1 == "reconfigure" && $2 == "wg-uplink" { re = NR }
        $1 == "reload" { reload = NR }
        END {
          if (!(sops && pppoe && ap && auth && tail && page && web && tls && wg && re && !reload && sops < pppoe && sops < ap && sops < auth && auth < tail && page < web && web < tls && wg < re)) exit 1
        }
      ' "$dir/log"
      mkdir -p "$dir/wgfail"
      cat > "$dir/wgfail/systemctl" << 'EOF'
      #!/bin/sh
      printf '%s\n' "$*" >> "$JANUS_LOG"
      if [ "$1" = list-units ]; then
        printf '%s\n' 'janus-wireguard-secret-uplink.service loaded failed'
      fi
      if [ "$1" = restart ] && [ "$2" = janus-wireguard-secret-uplink.service ]; then
        exit 1
      fi
      exit 0
      EOF
      cat > "$dir/wgfail/networkctl" << 'EOF'
      #!/bin/sh
      printf '%s\n' "$*" >> "$JANUS_LOG"
      exit 0
      EOF
      chmod +x "$dir/wgfail/systemctl" "$dir/wgfail/networkctl"
      : > "$dir/wgfail-log"
      printf '%s\n' 'AGE-SECRET-KEY-1test' | JANUS_SECRETS_DIR="$dir/secrets" JANUS_LOG="$dir/wgfail-log" PATH="$dir/wgfail:$PATH" bash ${../pkgs/janus.sh} secrets install-age-key 2>"$dir/wgfail-err"
      if grep -q reconfigure "$dir/wgfail-log" || grep -q '^reload$' "$dir/wgfail-log"; then
        echo "networkctl ran after a failed wireguard secret" >&2
        exit 1
      fi
      mkdir -p "$dir/wgreload"
      cat > "$dir/wgreload/systemctl" << 'EOF'
      #!/bin/sh
      printf '%s\n' "$*" >> "$JANUS_LOG"
      if [ "$1" = list-units ]; then
        printf '%s\n' 'janus-wireguard-secret-uplink.service loaded failed'
      fi
      exit 0
      EOF
      cat > "$dir/wgreload/networkctl" << 'EOF'
      #!/bin/sh
      printf '%s\n' "$*" >> "$JANUS_LOG"
      if [ "$1" = reconfigure ]; then
        exit 1
      fi
      exit 0
      EOF
      chmod +x "$dir/wgreload/systemctl" "$dir/wgreload/networkctl"
      : > "$dir/wgreload-log"
      printf '%s\n' 'AGE-SECRET-KEY-1test' | JANUS_SECRETS_DIR="$dir/secrets" JANUS_LOG="$dir/wgreload-log" PATH="$dir/wgreload:$PATH" bash ${../pkgs/janus.sh} secrets install-age-key 2>"$dir/wgreload-err"
      grep -q '^reconfigure wg-uplink$' "$dir/wgreload-log"
      grep -q '^reload$' "$dir/wgreload-log"
      printf '%s\n' 'AGE-SECRET-KEY-1old' > "$dir/secrets/age.key"
      if printf '%s' "" | JANUS_SECRETS_DIR="$dir/secrets" JANUS_LOG="$dir/empty-log" PATH="$dir/bin:$PATH" bash ${../pkgs/janus.sh} secrets install-age-key 2>"$dir/empty-err"; then
        echo "an empty age key was installed" >&2
        exit 1
      fi
      if printf '\n' | JANUS_SECRETS_DIR="$dir/secrets" JANUS_LOG="$dir/empty-log" PATH="$dir/bin:$PATH" bash ${../pkgs/janus.sh} secrets install-age-key 2>"$dir/nl-err"; then
        echo "a blank age key was installed" >&2
        exit 1
      fi
      grep -q 'Refusing an age key that has no AGE-SECRET-KEY-1 line.' "$dir/empty-err"
      grep -q 'Refusing an age key that has no AGE-SECRET-KEY-1 line.' "$dir/nl-err"
      printf '%s\n' 'AGE-SECRET-KEY-1old' | cmp - "$dir/secrets/age.key"
      test ! -e "$dir/empty-log"
      python3 - ${../pkgs/janus.sh} "$dir" << 'PY'
      import os, pty, select, subprocess, sys
      script, root = sys.argv[1], sys.argv[2]
      env = os.environ.copy()
      env["JANUS_SECRETS_DIR"] = os.path.join(root, "tty-secrets")
      env["JANUS_LOG"] = os.path.join(root, "tty-log")
      env["PATH"] = os.path.join(root, "bin") + os.pathsep + env["PATH"]
      os.makedirs(env["JANUS_SECRETS_DIR"])
      master, slave = pty.openpty()
      proc = subprocess.Popen(["bash", script, "secrets", "install-age-key"], stdin=slave, stdout=slave, stderr=slave, env=env)
      os.close(slave)
      buf = b""
      def pump(timeout):
          global buf
          while True:
              ready, _, _ = select.select([master], [], [], timeout)
              if not ready:
                  return
              try:
                  chunk = os.read(master, 4096)
              except OSError:
                  return
              if not chunk:
                  return
              buf += chunk
      pump(2)
      if b"Paste the age private key, then press Enter and Ctrl-D." not in buf:
          sys.stderr.write(buf.decode("utf-8", "replace"))
          sys.exit(1)
      os.write(master, b"AGE-SECRET-KEY-1tty\n\x04")
      pump(2)
      rc = proc.wait(timeout=5)
      if rc != 0:
          sys.exit(rc)
      PY
      printf '%s\n' 'AGE-SECRET-KEY-1tty' | cmp - "$dir/tty-secrets/age.key"
      test "$(stat -c %a "$dir/tty-secrets/age.key")" = 600
      cat > "$dir/bin/ssh" << 'EOF'
      #!/bin/sh
      printf '%s\n' "$*" >> "$JANUS_SSH_LOG"
      probe=0
      for arg in "$@"; do
        if [ "$arg" = -n ]; then
          probe=1
        fi
      done
      if [ "$probe" = 1 ]; then
        if [ "''${JANUS_SSH_FAIL:-}" = 1 ]; then
          exit 1
        fi
        exit 0
      fi
      cat > "$JANUS_KEY_OUT"
      EOF
      chmod +x "$dir/bin/ssh"
      JANUS_BUILD_LIB=1
      # shellcheck disable=SC1091
      . ${../pkgs/janus-build.sh}
      test "$(ssh_dest potato)" = root@potato
      test "$(ssh_dest 192.168.10.1)" = root@192.168.10.1
      test "$(ssh_dest 'fd7a:115c:a1e0::1')" = 'root@[fd7a:115c:a1e0::1]'
      test "$(ssh_dest '[fd7a:115c:a1e0::1]')" = 'root@[fd7a:115c:a1e0::1]'
      test "$(ssh_dest 'root@[fd7a:115c:a1e0::1]')" = 'root@[fd7a:115c:a1e0::1]'
      export JANUS_SSH_LOG=$dir/ssh-log JANUS_KEY_OUT=$dir/key-out
      export PATH="$dir/bin:$PATH"
      printf '%s\n' 'AGE-SECRET-KEY-1ssh' | install_age_key_over_ssh 'fd7a:115c:a1e0::1' 2>"$dir/ssh-err"
      test ! -s "$dir/ssh-err"
      printf '%s\n' 'AGE-SECRET-KEY-1ssh' | cmp - "$dir/key-out"
      head -n 1 "$dir/ssh-log" | grep -q -- '-n'
      grep -q 'root@\[fd7a:115c:a1e0::1\] janus secrets install-age-key' "$dir/ssh-log"
      : > "$dir/ssh-log"
      rm -f "$dir/key-out"
      if printf '\n' | install_age_key_over_ssh 192.168.10.1 2>"$dir/ssh-empty"; then
        echo "an empty key was sent over ssh" >&2
        exit 1
      fi
      grep -q 'Refusing an age key that has no AGE-SECRET-KEY-1 line.' "$dir/ssh-empty"
      test ! -e "$dir/key-out"
      test "$(wc -l < "$dir/ssh-log")" -eq 1
      : > "$dir/ssh-log"
      rest=$(printf '%s\n' 'AGE-SECRET-KEY-1keep' | (JANUS_SSH_FAIL=1 install_age_key_over_ssh 192.168.10.1 >/dev/null 2>"$dir/ssh-fail" || true; cat))
      test "$rest" = "AGE-SECRET-KEY-1keep"
      if grep -q 'Paste the age private key' "$dir/ssh-fail"; then
        echo "a failed probe printed the paste prompt" >&2
        exit 1
      fi
      python3 - ${../pkgs/janus-build.sh} "$dir" << 'PY'
      import os, pty, select, subprocess, sys
      script, root = sys.argv[1], sys.argv[2]
      env = os.environ.copy()
      env["JANUS_BUILD_LIB"] = "1"
      env["JANUS_SSH_LOG"] = os.path.join(root, "tty-ssh-log")
      env["JANUS_KEY_OUT"] = os.path.join(root, "tty-remote-key")
      env["PATH"] = os.path.join(root, "bin") + os.pathsep + env["PATH"]
      env.pop("JANUS_SSH_FAIL", None)
      master, slave = pty.openpty()
      proc = subprocess.Popen(
          ["bash", "-c", '. "$1"; install_age_key_over_ssh "$2"', "bash", script, "192.168.10.1"],
          stdin=slave, stdout=slave, stderr=slave, env=env,
      )
      os.close(slave)
      buf = b""
      def pump(timeout):
          global buf
          while True:
              ready, _, _ = select.select([master], [], [], timeout)
              if not ready:
                  return
              try:
                  chunk = os.read(master, 4096)
              except OSError:
                  return
              if not chunk:
                  return
              buf += chunk
      pump(2)
      if b"Paste the age private key, then press Enter and Ctrl-D." not in buf:
          sys.stderr.write(buf.decode("utf-8", "replace"))
          sys.exit(1)
      os.write(master, b"AGE-SECRET-KEY-1tty\n\x04")
      pump(2)
      rc = proc.wait(timeout=5)
      if rc != 0:
          sys.exit(rc)
      PY
      printf '%s\n' 'AGE-SECRET-KEY-1tty' | cmp - "$dir/tty-remote-key"
      echo ok > "$out"
    '';
  eval-web-sops = let
    os = mk [
      base
      {
        sops.secrets.web-router.sopsFile = ./fixtures/sops-placeholder;
        janus.access.web = {
          enable = true;
          passphraseSecret = "web-router";
        };
      }
    ];
    spec = os.config.environment.etc."janus/web.json".text;
    requires = os.config.systemd.services.janus-web.requires or [];
    after = os.config.systemd.services.janus-web.after or [];
    secretRequires = os.config.systemd.services.janus-web-secret.requires or [];
    secretStart = os.config.systemd.services.janus-web-secret.serviceConfig.ExecStart;
  in
    pkgs.runCommand "eval-web-sops" {
      nativeBuildInputs = [pkgs.jq];
    } ''
      set -eu
      printf '%s\n' ${lib.escapeShellArg spec} > web.json
      jq -e '.passphraseFile == "/run/secrets/web-router"' web.json >/dev/null
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " requires)} | grep -q sops-install-secrets.service
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " requires)} | grep -q janus-web-secret.service
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " after)} | grep -q sops-install-secrets.service
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " secretRequires)} | grep -q sops-install-secrets.service
      printf '%s\n' ${lib.escapeShellArg secretStart} | grep -q ${lib.escapeShellArg os.config.sops.secrets.web-router.path}
      test ${
        if lib.elem pkgs.sops os.config.environment.systemPackages
        then "yes"
        else "no"
      } = yes
      echo ok > "$out"
    '';
  eval-sops-file-paths = let
    os = mk [
      base
      {
        sops.secrets.pppoe-eval.sopsFile = ./fixtures/sops-placeholder;
        sops.secrets.wg-eval.sopsFile = ./fixtures/sops-placeholder;
        sops.secrets.wg-kept = {
          sopsFile = ./fixtures/sops-placeholder;
          key = "kept";
        };
        sops.secrets.node-eval.sopsFile = ./fixtures/sops-placeholder;
        sops.secrets.web-file.sopsFile = ./fixtures/sops-placeholder;
        janus.network.wans.main = {
          uplink = "wan";
          mode = "pppoe";
          pppoe = {
            username = "alice";
            passwordFile = "/run/secrets/pppoe-eval";
          };
        };
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.remoteAccess.wireguard.uplink = {
          privateKeyFile = "/run/secrets/wg-eval";
          address = "10.9.0.2/32";
          peer.publicKey = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa=";
          peer.allowedIPs = ["0.0.0.0/0"];
        };
        janus.remoteAccess.wireguard.kept = {
          privateKeyFile = "/run/secrets/wg-kept";
          address = "10.9.0.3/32";
          peer.publicKey = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa=";
          peer.allowedIPs = ["0.0.0.0/0"];
        };
        janus.proxy = {
          enable = true;
          nodes.secret = {
            protocol = "trojan";
            server = "203.0.113.10";
            port = 443;
            trojan.passwordFile = "/run/secrets/node-eval";
          };
        };
        janus.access.web = {
          enable = true;
          passphraseFile = "/run/secrets/web-file";
        };
      }
    ];
  in
    pkgs.runCommand "eval-sops-file-paths" {} ''
      set -eu
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " (os.config.systemd.services.janus-pppoe-main.requires or []))} | grep -q sops-install-secrets.service
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " (os.config.systemd.services.janus-engine-prepare.requires or []))} | grep -q sops-install-secrets.service
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " (os.config.systemd.services.systemd-networkd.after or []))} | grep -q sops-install-secrets.service
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " (os.config.systemd.services.systemd-networkd.wants or []))} | grep -q janus-wireguard-secret-uplink.service
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " (os.config.systemd.services.janus-wireguard-secret-uplink.requires or []))} | grep -q sops-install-secrets.service
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " (os.config.systemd.services.janus-web.requires or []))} | grep -q janus-web-secret.service
      if printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " (os.config.systemd.services.systemd-networkd.requires or []))} | grep -q janus-wireguard-secret-uplink.service; then
        echo "a wireguard key must not be required by all of networkd" >&2
        exit 1
      fi
      test ${lib.escapeShellArg os.config.sops.secrets.wg-eval.key} = value
      test ${lib.escapeShellArg os.config.sops.secrets.wg-kept.key} = kept
      test ${lib.escapeShellArg os.config.sops.secrets.web-file.key} = value
      test ${lib.escapeShellArg os.config.sops.secrets.pppoe-eval.key} = value
      test ${lib.escapeShellArg os.config.sops.secrets.node-eval.key} = ""
      if printf '%s\n' ${lib.escapeShellArg (lib.concatMapStringsSep "\n" (a: a.message) (lib.filter (a: !a.assertion && lib.hasPrefix "A file at /run/secrets/" a.message) os.config.assertions))} | grep -q .; then
        echo "a declared sops path was missing its sopsFile" >&2
        exit 1
      fi
      sed -n '/^password_from_file()/,/^}/p' ${../pkgs/janus-engine.sh} > password.fn
      # The function is sourced for this check. The engine script is not executed.
      . ./password.fn
      printf '%s\n' 'uuid: abc' 'password: "node-secret"' > node.yaml
      test "$(password_from_file node.yaml)" = node-secret
      printf '%s' 'raw-secret' > raw.pw
      test "$(password_from_file raw.pw)" = raw-secret
      echo ok > "$out"
    '';
  eval-sops-path-missing = fail "eval-sops-path-missing" [
    base
    {
      janus.remoteAccess.wireguard.uplink = {
        privateKeyFile = "/run/secrets/wg-missing";
        address = "10.9.0.2/32";
        peer.publicKey = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa=";
        peer.allowedIPs = ["0.0.0.0/0"];
      };
    }
  ];
  eval-web-secret = fail "eval-web-secret" [
    base
    {
      janus.access.web.enable = true;
      janus.access.web.passphraseSecret = "missing";
    }
  ];
  eval-web-both = fail "eval-web-both" [
    base
    {
      janus.access.web.enable = true;
      janus.access.web.passphraseSecret = "web-eval";
      janus.access.web.passphraseFile = "/var/lib/janus/secrets/web-passphrase";
    }
  ];
  eval-web-zone = fail "eval-web-zone" [
    base
    {
      janus.access.web.enable = true;
      janus.access.web.passphraseFile = "/var/lib/janus/secrets/web-passphrase";
      janus.access.web.zones = ["missing"];
    }
  ];
  eval-region-ru = let
    os = mk [
      base
      {
        janus.system.region = "ru";
        janus.proxy.enable = true;
      }
    ];
    model = os.config.environment.etc."janus/proxy-model.json".source;
  in
    pkgs.runCommand "eval-region-ru" {
      nativeBuildInputs = [pkgs.jq];
    } ''
      jq -e '.blockQuic == true' ${model} >/dev/null
      jq -e '.dns.domestic.resolvers == ["https://common.dot.dns.yandex.net/dns-query","tls://common.dot.dns.yandex.net"]' ${model} >/dev/null
      jq -e '.dns.domestic.domains == ["ru","su","xn--p1ai","geosite:category-ru"]' ${model} >/dev/null
      jq -e '.rules | length == 0' ${model} >/dev/null
      echo ${lib.escapeShellArg os.config.environment.etc."janus/dns-policy.json".text} | jq -e '.domesticProbe == "ya.ru"' >/dev/null
      echo ok > "$out"
    '';
  eval-region-ir = let
    os = mk [
      base
      {
        janus.system.region = "ir";
        janus.dns.domestic.resolvers = ["https://dns.example.ir/dns-query"];
        janus.dns.bootstrap = ["192.0.2.53"];
        janus.proxy.enable = true;
      }
    ];
    model = os.config.environment.etc."janus/proxy-model.json".source;
    sources = os.config.environment.etc."janus/geodata-sources.json".text;
    engine = os.config.system.build.janusEngineConfig;
  in
    pkgs.runCommand "eval-region-ir" {
      nativeBuildInputs = [pkgs.jq];
    } ''
      jq -e '.blockQuic == false' ${model} >/dev/null
      jq -e '.dns.domestic.resolvers == ["https://dns.example.ir/dns-query"]' ${model} >/dev/null
      jq -e '.dns.bootstrap == ["192.0.2.53"]' ${model} >/dev/null
      jq -e '.dns.domestic.domains == ["ir","geosite:ir"]' ${model} >/dev/null
      jq -e '.rules | length == 0' ${model} >/dev/null
      jq -e '.geodataSources.tags["geosite-ir"] | test("Chocolate4U/Iran-sing-box-rules")' ${model} >/dev/null
      echo ${lib.escapeShellArg sources} | grep -q ${lib.escapeShellArg "Chocolate4U/Iran-sing-box-rules/${self.inputs.iran-sing-box-rules.rev}/geosite-ir.srs"}
      if grep -q 'raw.githubusercontent.com' ${../janet/janus.janet}; then
        echo "janet hardcodes a geo URL; the model carries geodataSources" >&2
        exit 1
      fi
      jq -e '.route.rule_set[] | select(.tag == "geosite-ir") | .url | test("Chocolate4U/Iran-sing-box-rules")' ${engine} >/dev/null
      echo ok > "$out"
    '';
  eval-region-ir-off = pass "eval-region-ir-off" [
    base
    {janus.system.region = "ir";}
  ];
  eval-region-ir-empty = failMsg "eval-region-ir-empty" "domestic.resolvers is empty" [
    base
    {
      janus.system.region = "ir";
      janus.proxy.enable = true;
    }
  ];
  eval-region-ir-lan = failMsg "eval-region-ir-lan" "domestic.resolvers is empty" [
    base
    {
      janus.system.region = "ir";
      janus.network.lans.lan = {
        members = ["lan"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
    }
  ];
  eval-region-replace = let
    os = mk [
      base
      {
        janus.system.region = "ru";
        janus.proxy.enable = true;
        janus.proxy.rules = [
          {
            match.geosite = ["cn"];
            target = "direct";
          }
        ];
      }
    ];
    model = os.config.environment.etc."janus/proxy-model.json".source;
    engine = os.config.system.build.janusEngineConfig;
  in
    pkgs.runCommand "eval-region-replace" {
      nativeBuildInputs = [pkgs.jq];
    } ''
      jq -e '.rules | length == 1 and .[0].match.geosite == ["cn"]' ${model} >/dev/null
      if jq -e 'any(.rules[]; .match.geosite == ["category-ru"])' ${model} >/dev/null; then
        echo "explicit rules were merged with the ru preset" >&2
        exit 1
      fi
      jq -e '
        .route.rules as $r
        | ($r | to_entries | map(select(any((.value.rule_set // [])[]; . == "geosite-cn"))) | .[0].key) as $direct
        | ($r | to_entries | map(select(.value.network == "udp" and .value.action == "reject")) | .[0].key) as $quic
        | ($direct != null) and ($quic != null) and ($direct < $quic)
      ' ${engine} >/dev/null
      echo ok > "$out"
    '';
  eval-state-boot = let
    os = mk [base];
    capped = mk [
      base
      {janus.storage.state.maximumSize = "1G";}
    ];
    monthly = mk [
      base
      {
        janus.system.reboot.schedule = "monthly";
        janus.system.reboot.fsck = true;
      }
    ];
    yearly = mk [
      base
      {janus.system.reboot.schedule = "0 4 1 1 *";}
    ];
    padded = mk [
      base
      {janus.system.reboot.schedule = "00 04 08 * *";}
    ];
    recover = os.config.boot.initrd.systemd.services.janus-state-recover;
    full = os.config.boot.initrd.systemd.services.janus-state-fsck-full;
    growSvc = os.config.boot.initrd.systemd.services.janus-grow-state;
    grow = growSvc.script;
    grow1 = capped.config.boot.initrd.systemd.services.janus-grow-state.script;
  in
    pkgs.runCommand "eval-state-boot" {} ''
      test ${lib.escapeShellArg os.config.janus.storage.state.maximumSize} = 4G
      test ${lib.escapeShellArg (toString os.config.janus.system.reboot.schedule)} = ""
      test ${
        if os.config.systemd.timers ? janus-reboot
        then "yes"
        else "no"
      } = no
      test ${lib.escapeShellArg recover.serviceConfig.TimeoutStartSec} = 15min
      test ${lib.escapeShellArg full.serviceConfig.TimeoutStartSec} = 30min
      test ${lib.escapeShellArg growSvc.serviceConfig.TimeoutStartSec} = 10min
      grep -F -q -- 'seq 1 600' <<'EOF'
      ${grow}
      EOF
      grep -F -q -- 'seq 1 600' <<'EOF'
      ${recover.script}
      EOF
      grep -F -q -- 'seq 1 600' <<'EOF'
      ${full.script}
      EOF
      if grep -F -q -- 'seq 1 50' <<'EOF'
      ${grow}
      EOF
      then
        echo "grow still polls 50 times" >&2
        exit 1
      fi
      if grep -F -q -- 'seq 1 50' <<'EOF'
      ${recover.script}
      EOF
      then
        echo "recover still polls 50 times" >&2
        exit 1
      fi
      if grep -F -q -- 'seq 1 50' <<'EOF'
      ${full.script}
      EOF
      then
        echo "full fsck still polls 50 times" >&2
        exit 1
      fi
      test ${lib.escapeShellArg full.unitConfig.ConditionPathExists} = /run/janus/full-fsck
      grep -F -q -- '--no-kernel-check' <<'EOF'
      ${recover.script}
      EOF
      if grep -F -q -- 'timeout 30' <<'EOF'
      ${recover.script}
      EOF
      then
        echo "boot fsck still has a 30s timeout" >&2
        exit 1
      fi
      grep -F -q -- 'fsck.f2fs -f' <<'EOF'
      ${full.script}
      EOF
      drop=$(grep -n 'rm -f "$probe/lib/janus/full-fsck"' <<'EOF' | sed -n '1s/:.*//p'
      ${full.script}
      EOF
      )
      fsckat=$(grep -n 'fsck.f2fs -f' <<'EOF' | sed -n '1s/:.*//p'
      ${full.script}
      EOF
      )
      if [ -z "$drop" ] || [ -z "$fsckat" ] || [ "$drop" -ge "$fsckat" ]; then
        echo "the full-fsck request is not dropped before the check" >&2
        exit 1
      fi
      grep -F -q -- 'max_sectors=8388608' <<'EOF'
      ${grow}
      EOF
      grep -F -q -- 'max_sectors=2097152' <<'EOF'
      ${grow1}
      EOF
      bash -n <<'EOF'
      ${grow}
      EOF
      bash -n <<'EOF'
      ${recover.script}
      EOF
      bash -n <<'EOF'
      ${full.script}
      EOF
      awk '
        /sgdisk -e/ { seen = 1 }
        seen && /publish_state/ { published = 1 }
        /exit 0/ && !published { bad = 1 }
        END { if (bad) exit 1 }
      ' <<'EOF'
      ${grow}
      EOF
      wanted=${lib.escapeShellArg (lib.concatStringsSep " " growSvc.wantedBy)}
      required=${lib.escapeShellArg (lib.concatStringsSep " " growSvc.requiredBy)}
      case " $wanted " in
        *" janus-state-recover.service "*) ;;
        *)
          echo "recover does not want grow" >&2
          exit 1
          ;;
      esac
      case " $required " in
        *" janus-state-recover.service "*)
          echo "recover requires grow, so a partx failure skips fsck" >&2
          exit 1
          ;;
      esac
      if grep -F -q -- 'settle --timeout=10 || true' <<'EOF'
      ${grow}
      EOF
      then
        echo "udev settle failure is ignored" >&2
        exit 1
      fi
      awk '
        /partx did not update/ { partx_msg = NR }
        /did not return after the partition reread/ { missing = NR }
        /exit 1/ { exits[++nexit] = NR }
        END {
          if (!partx_msg || !missing || missing < partx_msg) {
            print "partx failure is not followed by the missing-node path" > "/dev/stderr"
            exit 1
          }
          for (i = 1; i <= nexit; i++) {
            if (exits[i] > partx_msg && exits[i] < missing) {
              print "partx failure exits before the node is known to be gone" > "/dev/stderr"
              exit 1
            }
          }
        }
      ' <<'EOF'
      ${grow}
      EOF
      # Every mkfs must sit in the same small window as a missing-node exit.
      check_reformat() {
        awk '
          {
            line[NR] = $0
          }
          END {
            mkfs_n = 0
            for (i = 1; i <= NR; i++) {
              if (line[i] !~ /mkfs\.f2fs/) continue
              mkfs_n++
              guard = 0
              exited = 0
              from = i - 25
              if (from < 1) from = 1
              for (j = i - 1; j >= from; j--) {
                if (line[j] ~ /! -b "\$dev"/) {
                  guard = j
                  break
                }
              }
              if (!guard) {
                print "mkfs has no missing-node test in the preceding window" > "/dev/stderr"
                exit 1
              }
              for (j = guard; j < i; j++) {
                if (line[j] ~ /exit 1/) exited = 1
              }
              if (!exited) {
                print "mkfs is reached when the missing-node branch does not exit" > "/dev/stderr"
                exit 1
              }
            }
            if (mkfs_n < 1) {
              print "reformat command is missing" > "/dev/stderr"
              exit 1
            }
          }
        '
      }
      awk '
        {
          line[NR] = $0
        }
        END {
          calls = 0
          broken = 0
          calls_before = 0
          for (i = 1; i <= NR; i++) {
            if (line[i] ~ /^[[:space:]]*run_fsck[[:space:]]*$/) {
              calls++
              if (!broken) calls_before = calls
            }
            if (line[i] ~ /^[[:space:]]*probe_once[[:space:]]*$/) probes++
            if (!broken && line[i] ~ /action=broken/) broken = i
          }
          if (calls_before < 2 || !broken) {
            print "status 4 or 255 selects reformat without a second fsck" > "/dev/stderr"
            exit 1
          }
          if (probes < 2) {
            print "the probe mount is not repeated" > "/dev/stderr"
            exit 1
          }
        }
      ' <<'EOF'
      ${recover.script}
      EOF
      check_reformat <<'EOF'
      ${recover.script}
      EOF
      awk '
        /fsck\.f2fs -f/ { fsck++ }
        /4\|255\)/ && !case_at { case_at = 1; fsck_before = fsck }
        /^[[:space:]]*probe_rw[[:space:]]*$/ { probes++ }
        END {
          if (fsck_before < 2) {
            print "full fsck status 4 or 255 is not repeated" > "/dev/stderr"
            exit 1
          }
          if (probes < 4) {
            print "full fsck does not retry the mount when the node returns" > "/dev/stderr"
            exit 1
          }
        }
      ' <<'EOF'
      ${full.script}
      EOF
      check_reformat <<'EOF'
      ${full.script}
      EOF
      test ${lib.escapeShellArg monthly.config.systemd.timers.janus-reboot.timerConfig.OnCalendar} = '*-*-01 04:00:00'
      test ${lib.escapeShellArg yearly.config.systemd.timers.janus-reboot.timerConfig.OnCalendar} = '*-01-01 04:00:00'
      test ${lib.escapeShellArg padded.config.systemd.timers.janus-reboot.timerConfig.OnCalendar} = '*-*-08 04:00:00'
      grep -F -q -- 'systemctl reboot' <<'EOF'
      ${monthly.config.systemd.services.janus-reboot.script}
      EOF
      if grep -F -q -- 'full-fsck' <<'EOF'
      ${monthly.config.systemd.services.janus-reboot.script}
      EOF
      then
        echo "the reboot service itself requests a full check" >&2
        exit 1
      fi
      grep -F -q -- '/var/lib/janus/full-fsck' <<'EOF'
      ${monthly.config.systemd.services.janus-reboot-fsck.script}
      EOF
      test ${
        if yearly.config.systemd.services ? janus-reboot-fsck
        then "yes"
        else "no"
      } = no
      echo ok > "$out"
    '';
  eval-rpi1-goarm = let
    rpi1 = mk [
      {
        janus.hardware.board = "rpi1";
        janus.access.ssh.authorizedKeys = [key];
      }
    ];
    sopsBin = "${rpi1.pkgs.sops}/bin/sops";
    sisBin = "${rpi1.config.sops.package}/bin/sops-install-secrets";
    # wrapProgram leaves a shell wrapper at bin/tailscaled. The Go
    # binary is the hidden wrapped file (T-0208).
    tailscaledBin = "${rpi1.pkgs.tailscale}/bin/.tailscaled-wrapped";
  in
    pkgs.runCommand "eval-rpi1-goarm" {} ''
      grep -a -q 'GOARM=6' ${lib.escapeShellArg sopsBin}
      if grep -a -q 'GOARM=7' ${lib.escapeShellArg sopsBin}; then
        echo "rpi1 sops still records GOARM=7" >&2
        exit 1
      fi
      grep -a -q 'GOARM=6' ${lib.escapeShellArg sisBin}
      if grep -a -q 'GOARM=7' ${lib.escapeShellArg sisBin}; then
        echo "rpi1 sops-install-secrets still records GOARM=7" >&2
        exit 1
      fi
      grep -a -q 'GOARM=6' ${lib.escapeShellArg tailscaledBin}
      if grep -a -q 'GOARM=7' ${lib.escapeShellArg tailscaledBin}; then
        echo "rpi1 tailscaled still records GOARM=7" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-state-reboot-fsck = fail "eval-state-reboot-fsck" [
    base
    {janus.system.reboot.fsck = true;}
  ];
  eval-state-reboot-cron = fail "eval-state-reboot-cron" [
    base
    {janus.system.reboot.schedule = "0 4 * * 1";}
  ];
  eval-state-reboot-fields = fail "eval-state-reboot-fields" [
    base
    {janus.system.reboot.schedule = "0 4 1 *";}
  ];
  eval-kernel-profile-matched = let
    one = board: peripherals:
      mk [
        {
          janus.hardware.board = board;
          janus.access.ssh.authorizedKeys = [key];
          janus.system.kernelProfile = "matched";
          janus.hardware.peripherals = peripherals;
        }
      ];
    patchOf = os:
      lib.findFirst (p: p.name == "janus-kernel-matched") (throw "missing matched kernel patch") os.config.boot.kernelPatches;
    tri = v:
      if v ? content
      then v.content.tristate or ""
      else v.tristate or "";
    sym = os: name: tri (patchOf os).structuredExtraConfig.${name};
    eq = os: name: value: "test ${lib.escapeShellArg (sym os name)} = ${value}";
    bare = board: one board {};
    vm = bare "x86_64-test";
    yanyu = bare "yanyu-stx-r19f";
    nuc = bare "intel-nuc-d54250wyk";
    vim1 = bare "khadas-vim1";
    r4s = bare "nanopi-r4s";
    r4sPlus = one "nanopi-r4s" {
      nic = {
        class = "nic";
        match.usbVendorProduct = "0bda:8153";
      };
      wifi = {
        class = "wifi";
        match.usbVendorProduct = "0e8d:7612";
      };
    };
    rock = bare "rockpi-4c";
    rockRadio = one "rockpi-4c" {
      radio = {
        class = "wifi";
        match.onboard = true;
      };
    };
    zero = bare "rpi-zero-2w";
    zeroFull = one "rpi-zero-2w" {
      radio = {
        class = "wifi";
        match.onboard = true;
      };
      nic = {
        class = "nic";
        match.usbVendorProduct = "0bda:8156";
      };
      ups = {
        class = "power";
        match.i2cAddress = "0x40";
      };
      panel = {
        class = "hmi";
        hmi.profile = "waveshare-1.3-oled-hat";
      };
    };
    potato = bare "le-potato";
    potatoFull = one "le-potato" {
      stick = {
        class = "wifi";
        match.usbVendorProduct = "0bda:8176";
      };
      cell = {
        class = "wwan";
        match.usbVendorProduct = "2c7c:0125";
      };
      bt = {
        class = "bluetooth";
        match.usbVendorProduct = "0a12:0001";
      };
    };
    potatoSta = one "le-potato" {
      cafe0 = {
        class = "wifi";
        match.usbVendorProduct = "0bda:8176";
      };
    };
    potatoPair = one "le-potato" {
      cafe0 = {
        class = "wifi";
        match.usbVendorProduct = "0bda:8176";
        match.usbPath = "1-1.3";
      };
      ap0 = {
        class = "wifi";
        match.usbVendorProduct = "0bda:818b";
        match.usbPath = "1-1.2";
      };
    };
    pi2 = bare "rpi2";
    pi3 = bare "rpi3";
    pi4 = bare "rpi4";
    pi4Wifi = one "rpi4" {
      wifi = {
        class = "wifi";
        match.usbVendorProduct = "0e8d:7961";
      };
    };
    vf2 = bare "visionfive2";
    potatoHuawei = one "le-potato" {
      cell = {
        class = "wwan";
        match.usbVendorProduct = "12d1:1506";
        wwan.mode = "ncm";
      };
    };
    potatoDell = one "le-potato" {
      cell = {
        class = "wwan";
        match.usbVendorProduct = "413c:818d";
      };
    };
    potatoEc20 = one "le-potato" {
      cell = {
        class = "wwan";
        match.usbVendorProduct = "05c6:9215";
      };
    };
    potatoAir = one "le-potato" {
      cell = {
        class = "wwan";
        match.usbVendorProduct = "19d1:0001";
        wwan.mode = "rndis";
      };
    };
    listed = os: lib.concatStringsSep " " os.config.boot.initrd.availableKernelModules;
    # Names NixOS appends while includeDefaultModules stays true. T-0027.
    nixDefaults = [
      "ahci"
      "ata_piix"
      "nvme"
      "sata_nv"
      "sata_via"
      "sata_sis"
      "sata_uli"
      "pata_marvell"
      "usbhid"
    ];
    reject = os: names: ''
      mods=${lib.escapeShellArg (listed os)}
      for name in ${lib.concatMapStringsSep " " lib.escapeShellArg names}; do
        if printf '%s\n' "$mods" | grep -qw "$name"; then
          echo "initrd lists $name" >&2
          exit 1
        fi
      done
    '';
    off = os: attr: ''
      test ${
        if os.config.boot.initrd.${attr}
        then "yes"
        else "no"
      } = no
    '';
  in
    pkgs.runCommand "eval-kernel-profile-matched" {} ''
      ${eq vm "VIRTIO_NET" "m"}
      ${eq vm "E1000E" "n"}
      ${eq vm "R8169" "n"}
      ${eq vm "SOUND" "n"}
      ${eq vm "WLAN" "n"}
      ${eq vm "BT" "n"}
      ${eq vm "SATA_AHCI" "n"}
      ${eq yanyu "E1000E" "m"}
      ${eq yanyu "R8169" "n"}
      ${eq yanyu "VIRTIO_NET" "n"}
      ${eq yanyu "SATA_AHCI" "m"}
      ${eq yanyu "USB_STORAGE" "m"}
      ${eq yanyu "BLK_DEV_NVME" "n"}
      ${eq yanyu "DRM" "n"}
      ${eq nuc "E1000E" "m"}
      ${eq nuc "SATA_AHCI" "m"}
      ${eq nuc "USB_STORAGE" "m"}
      ${eq nuc "BLK_DEV_NVME" "n"}
      ${eq nuc "VIRTIO_NET" "n"}
      ${eq nuc "DRM" "n"}
      ${eq vim1 "DWMAC_MESON" "m"}
      ${eq vim1 "MESON_GXL_PHY" "m"}
      ${eq vim1 "MMC_MESON_GX" "y"}
      ${eq vim1 "ARCH_MESON" "y"}
      ${eq vim1 "PINCTRL" "y"}
      ${eq vim1 "RESET_CONTROLLER" "y"}
      ${eq vim1 "E1000E" "n"}
      ${eq vim1 "DRM" "n"}
      ${eq r4s "R8169" "m"}
      ${eq r4s "DWMAC_ROCKCHIP" "m"}
      ${eq r4s "REALTEK_PHY" "m"}
      ${eq r4s "E1000E" "n"}
      ${eq r4s "BCMGENET" "n"}
      ${eq r4s "BRCMFMAC" "n"}
      ${eq r4s "USB_RTL8152" "n"}
      ${eq r4s "BLK_DEV_NVME" "n"}
      ${eq r4s "SATA_AHCI" "n"}
      ${eq r4s "DRM_ROCKCHIP" "n"}
      ${eq r4s "ARCH_ROCKCHIP" "y"}
      ${eq r4s "ARCH_BCM2835" "n"}
      ${eq r4s "DRM" "n"}
      ${eq r4s "PCI_TEGRA" "n"}
      ${eq r4s "VIRTIO_NET" "n"}
      ${eq r4s "WLAN" "n"}
      ${eq r4sPlus "USB_RTL8152" "m"}
      ${eq r4sPlus "USB_USBNET" "m"}
      ${eq r4sPlus "R8169" "m"}
      ${eq r4sPlus "MT76x2U" "m"}
      ${eq r4sPlus "WLAN" "y"}
      ${eq r4sPlus "BRCMFMAC" "n"}
      ${eq r4sPlus "USB_NET_CDC_NCM" "n"}
      ${eq rock "BRCMFMAC" "n"}
      ${eq rock "BLK_DEV_NVME" "m"}
      ${eq rock "R8169" "n"}
      ${eq rock "DWMAC_ROCKCHIP" "m"}
      ${eq rockRadio "BRCMFMAC" "m"}
      ${eq rockRadio "BRCMFMAC_SDIO" "y"}
      ${eq rockRadio "BRCMFMAC_USB" "n"}
      ${eq zero "BRCMFMAC" "n"}
      ${eq zero "MMC_SDHCI_IPROC" "n"}
      ${eq zero "MMC_BCM2835" "y"}
      ${eq zero "ARCH_ROCKCHIP" "n"}
      ${eq zero "ARCH_QCOM" "n"}
      ${eq zero "ARCH_APPLE" "n"}
      ${eq zero "DRM" "n"}
      ${eq zero "SPMI" "n"}
      ${eq zero "USB_RTL8152" "n"}
      ${eq zeroFull "BRCMFMAC" "m"}
      ${eq zeroFull "MMC_SDHCI_IPROC" "m"}
      ${eq zeroFull "MMC_BCM2835" "y"}
      ${eq zeroFull "USB_RTL8152" "m"}
      ${eq zeroFull "SENSORS_INA2XX" "m"}
      ${eq zeroFull "I2C_BCM2835" "m"}
      ${eq zeroFull "SPI_BCM2835" "m"}
      ${eq zeroFull "SPI_SPIDEV" "m"}
      ${eq potato "DWMAC_MESON" "m"}
      ${eq potato "MESON_GXL_PHY" "m"}
      ${eq potato "MMC_MESON_GX" "y"}
      ${eq potato "ARCH_MESON" "y"}
      ${eq potato "PINCTRL" "y"}
      ${eq potato "RESET_CONTROLLER" "y"}
      ${eq potato "DRM" "n"}
      ${eq potato "USB_NET_HUAWEI_CDC_NCM" "n"}
      ${eq potato "R8169" "n"}
      ${eq potato "RTL8192CU" "n"}
      ${eq potato "RTL8XXXU" "n"}
      ${eq potato "BT" "n"}
      ${eq potatoFull "RTL8XXXU" "m"}
      ${eq potatoFull "RTL8192CU" "n"}
      ${eq potatoSta "RTL8XXXU" "m"}
      ${eq potatoSta "RTL8192CU" "n"}
      ${eq potatoSta "WLAN_VENDOR_REALTEK" "y"}
      ${eq potatoPair "RTL8XXXU" "m"}
      ${eq potatoPair "RTL8192CU" "n"}
      ${eq potatoFull "USB_NET_QMI_WWAN" "m"}
      ${eq potatoFull "USB_WDM" "m"}
      ${eq potatoFull "USB_SERIAL_QUALCOMM" "n"}
      ${eq potatoDell "USB_ACM" "m"}
      ${eq potatoDell "USB_NET_CDC_NCM" "m"}
      ${eq potatoDell "USB_NET_CDCETHER" "m"}
      ${eq potatoDell "USB_SERIAL_QUALCOMM" "n"}
      ${eq potatoEc20 "USB_SERIAL_QUALCOMM" "m"}
      ${eq potatoEc20 "USB_NET_QMI_WWAN" "m"}
      ${eq potatoEc20 "USB_WDM" "m"}
      ${eq potatoAir "USB_ACM" "m"}
      ${eq potatoAir "USB_NET_RNDIS_HOST" "m"}
      ${eq potatoAir "USB_SERIAL_QUALCOMM" "n"}
      ${eq potatoFull "USB_NET_CDCETHER" "n"}
      ${eq potatoFull "BT" "y"}
      ${eq potatoFull "BT_HCIBTUSB" "m"}
      ${eq potatoFull "BT_HCIUART" "n"}
      ${eq potatoFull "DWMAC_MESON" "m"}
      ${eq pi2 "USB_NET_SMSC95XX" "m"}
      ${eq pi2 "USB_LAN78XX" "n"}
      ${eq pi2 "MMC_BCM2835" "m"}
      ${eq pi2 "BCMGENET" "n"}
      ${eq pi3 "USB_NET_SMSC95XX" "m"}
      ${eq pi3 "USB_LAN78XX" "m"}
      ${eq pi3 "MMC_BCM2835" "y"}
      ${eq pi3 "MMC_SDHCI_IPROC" "n"}
      ${eq pi3 "USB_NET_CDC_NCM" "n"}
      ${eq pi3 "BCMGENET" "n"}
      ${eq pi4 "BCMGENET" "m"}
      ${eq pi4 "PCIE_BRCMSTB" "m"}
      ${eq pi3 "PCIE_BRCMSTB" "n"}
      ${eq zero "PCIE_BRCMSTB" "n"}
      ${eq pi4 "USB_LAN78XX" "n"}
      ${eq pi4 "R8169" "n"}
      ${eq pi4 "MT7921U" "n"}
      ${eq pi4Wifi "MT7921U" "m"}
      ${eq pi4Wifi "WLAN_VENDOR_MEDIATEK" "y"}
      ${eq pi4Wifi "BCMGENET" "m"}
      ${eq vf2 "SOC_STARFIVE" "y"}
      ${eq vf2 "ARCH_SIFIVE" "n"}
      ${eq vf2 "DRM" "n"}
      ${eq vf2 "DWMAC_STARFIVE" "m"}
      ${eq vf2 "MOTORCOMM_PHY" "m"}
      ${eq vf2 "E1000E" "n"}
      ${eq vf2 "R8169" "n"}
      ${eq vf2 "BLK_DEV_NVME" "m"}
      ${eq vf2 "VIRTIO_NET" "n"}
      ${eq potatoHuawei "USB_NET_HUAWEI_CDC_NCM" "m"}
      ${eq potatoHuawei "USB_NET_CDC_NCM" "m"}
      ${eq potatoHuawei "USB_NET_CDCETHER" "m"}
      ${eq potatoHuawei "USB_WDM" "m"}
      ${eq potatoHuawei "MMC_MESON_GX" "y"}
      # The platform string is after structuredExtraConfig. The patch
      # repeats the override. A Pi keeps the firmware answers. T-0041.
      printf '%s\n' ${lib.escapeShellArg (patchOf r4s).extraConfig} | grep -qx 'PCI_TEGRA? n'
      printf '%s\n' ${lib.escapeShellArg (patchOf r4s).extraConfig} | grep -qx 'RASPBERRYPI_FIRMWARE? n'
      printf '%s\n' ${lib.escapeShellArg (patchOf zero).extraConfig} | grep -qx 'PCI_TEGRA? n'
      if printf '%s\n' ${lib.escapeShellArg (patchOf zero).extraConfig} | grep -qx 'RASPBERRYPI_FIRMWARE? n'; then
        echo "zero overrides the Pi firmware" >&2
        exit 1
      fi
      test -z ${lib.escapeShellArg (patchOf vm).extraConfig}
      if printf '%s\n' ${lib.escapeShellArg (listed potato)} | grep -qw meson-gx-mmc; then
        echo "le potato initrd lists meson-gx-mmc" >&2
        exit 1
      fi
      if printf '%s\n' ${lib.escapeShellArg (listed zero)} | grep -Eq 'sdhci_iproc|bcm2835'; then
        echo "zero initrd lists a host that is not a module" >&2
        exit 1
      fi
      if printf '%s\n' ${lib.escapeShellArg (listed pi3)} | grep -Eq 'sdhci_iproc|bcm2835'; then
        echo "pi3 initrd lists a host that is not a module" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg (listed pi2)} | grep -qw bcm2835
      printf '%s\n' ${lib.escapeShellArg (listed pi2)} | grep -qw sdhci_iproc
      ${off zero "includeDefaultModules"}
      ${off zero "allowMissingModules"}
      ${off yanyu "includeDefaultModules"}
      ${off vf2 "includeDefaultModules"}
      ${off vm "includeDefaultModules"}
      ${reject zero nixDefaults}
      ${reject potato nixDefaults}
      ${reject pi4 nixDefaults}
      ${reject vm nixDefaults}
      ${reject yanyu (lib.remove "ahci" nixDefaults)}
      ${reject vf2 (lib.remove "nvme" nixDefaults)}
      printf '%s\n' ${lib.escapeShellArg (listed zero)} | grep -qw mmc_block
      printf '%s\n' ${lib.escapeShellArg (listed zero)} | grep -qw dwc2
      printf '%s\n' ${lib.escapeShellArg (listed zero)} | grep -qw f2fs
      printf '%s\n' ${lib.escapeShellArg (listed zero)} | grep -qw vfat
      printf '%s\n' ${lib.escapeShellArg (listed potato)} | grep -qw mmc_block
      printf '%s\n' ${lib.escapeShellArg (listed yanyu)} | grep -qw ahci
      printf '%s\n' ${lib.escapeShellArg (listed vf2)} | grep -qw nvme
      printf '%s\n' ${lib.escapeShellArg (listed vm)} | grep -qw virtio_blk
      echo ok > "$out"
    '';
  eval-kernel-profile = let
    standard = mk [base];
    compact = mk [
      base
      {janus.system.kernelProfile = "compact";}
    ];
    r4s = mk [
      {
        janus.hardware.board = "nanopi-r4s";
        janus.access.ssh.authorizedKeys = [key];
        janus.system.kernelProfile = "compact";
      }
    ];
    patchOf = os:
      lib.findFirst (p: p.name == "janus-kernel-compact") null os.config.boot.kernelPatches;
    compactPatch = patchOf compact;
    r4sPatch = patchOf r4s;
    tri = v:
      if v ? content
      then v.content.tristate or ""
      else v.tristate or "";
    sym = name: tri compactPatch.structuredExtraConfig.${name};
    gone = name:
      if compactPatch.structuredExtraConfig ? ${name}
      then "yes"
      else "no";
    led = lib.findFirst (p: p.name == "janus-r4s-netdev-led") (throw "missing R4S netdev LED patch") r4s.config.boot.kernelPatches;
  in
    pkgs.runCommand "eval-kernel-profile" {} ''
      test ${lib.escapeShellArg standard.config.janus.system.kernelProfile} = standard
      test ${
        if standard.config.boot.initrd.includeDefaultModules
        then "yes"
        else "no"
      } = no
      test ${
        if compact.config.boot.initrd.includeDefaultModules
        then "yes"
        else "no"
      } = no
      if printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " standard.config.boot.initrd.availableKernelModules)} | grep -Eq '(^| )(ahci|ata_piix|sata_nv)( |$)'; then
        echo "standard initrd still lists a NixOS default block module" >&2
        exit 1
      fi
      test ${
        if patchOf standard == null
        then "yes"
        else "no"
      } = yes
      test ${sym "SOUND"} = n
      test ${sym "DRM_AMDGPU"} = n
      test ${sym "DRM_I915"} = n
      test ${sym "MEDIA_SUPPORT"} = n
      test ${sym "IIO"} = n
      test ${sym "COMEDI"} = n
      test ${sym "INFINIBAND"} = n
      test ${sym "NVME_TARGET"} = n
      test ${sym "SCSI_QLA_FC"} = n
      # Not named in the off-list. The built .config is eval-kernel-config.
      # DRM_VC4 is also unnamed and is still absent: it depends on SND.
      test ${gone "DRM"} = no
      test ${gone "DRM_SIMPLEDRM"} = no
      test ${gone "DRM_ROCKCHIP"} = no
      test ${gone "DRM_MESON"} = no
      test ${gone "SCSI_VIRTIO"} = no
      test ${gone "BLK_DEV_NVME"} = no
      test ${gone "F2FS_FS"} = no
      test ${gone "E1000E"} = no
      test ${
        if r4sPatch.structuredExtraConfig ? DRM_I915
        then "yes"
        else "no"
      } = no
      test ${tri r4sPatch.structuredExtraConfig.SOUND} = n
      test ${tri led.structuredExtraConfig.LEDS_TRIGGER_NETDEV} = y
      test ${tri led.structuredExtraConfig.LEDS_TRIGGER_HEARTBEAT} = y
      echo ok > "$out"
    '';
  eval-label-prune =
    pkgs.runCommand "eval-label-prune" {
      nativeBuildInputs = [pkgs.bash pkgs.jq pkgs.coreutils pkgs.janet pkgs.sing-box pkgs.util-linux];
    } ''
          set -euo pipefail
          # Sourced helpers assign out. The derivation output has to stay put.
          result=$out
          root=$TMPDIR/state
          mkdir -p "$root/engine"
          latency=$root/engine/latency.json
          probes=$root/engine/probes.json
          sed -n '/^prune_label_state()/,/^}/p' ${../pkgs/janus-engine.sh} > fn.sh
          if grep -q 'next=$(mktemp)$' fn.sh; then
            echo "label prune still writes the replacement on /tmp" >&2
            exit 1
          fi
          grep -q 'mktemp "$state_dir/.prune.' fn.sh
          grep -q 'sync -- "$next"' fn.sh
          grep -q 'sync -- "$state_dir"' fn.sh
          awk '
            /^probe_labels\(\)/ { on = 1; next }
            on && /^}/ { exit }
            on && /prune_label_state/ { pruned = 1 }
            on && /JANUS_SCRIPT/ && /probe/ && !pruned {
              print "probe reads the cache before prune" > "/dev/stderr"
              exit 1
            }
          ' ${../pkgs/janus-engine.sh}
          # shellcheck disable=SC1091
          . ./fn.sh
          printf '%s\n' '[{"name":"cnix/a"}]' > nodes.json
          printf '%s' '{"cnix/a":12' > "$latency"
          printf '%s' '{"region":{"cnix/a":true,"gone":false}}' > "$probes"
          prune_label_state nodes.json
          if [ -f "$latency" ]; then
            echo "a truncated latency cache still fails the render" >&2
            exit 1
          fi
          jq -e '.region["cnix/a"] == true and (.region | has("gone") | not)' "$probes" >/dev/null
          printf '%s' '{"cnix/a":12' > "$latency"
          printf '%s' '{' > "$probes"
          prune_label_state nodes.json
          if [ -f "$latency" ] || [ -f "$probes" ]; then
            echo "a truncated label cache still fails the render" >&2
            exit 1
          fi
          printf '%s' '{"cnix/a":40,"gone":9}' > "$latency"
          printf '%s' '{"region":{"cnix/a":true,"gone":false}}' > "$probes"
          prune_label_state nodes.json
          jq -e '.["cnix/a"] == 40 and (has("gone") | not)' "$latency" >/dev/null
          jq -e '.region["cnix/a"] == true and (.region | has("gone") | not)' "$probes" >/dev/null
          test "$(stat -c %a "$latency")" = 600
          test "$(stat -c %a "$probes")" = 600
          printf '%s' '"keep"' > "$latency"
          printf '%s' '{}' > "$probes"
          if ( prune_label_state nodes.json ); then
            echo "a parsed cache that the filter rejects was replaced" >&2
            exit 1
          fi
          test "$(cat "$latency")" = '"keep"'
          test "$(cat "$probes")" = '{}'
          if grep -q 'mv "$out" "$cfg"' ${../pkgs/janus-engine.sh}; then
            echo "render still moves the config across mounts" >&2
            exit 1
          fi
          if grep -q 'mv "$nodes" "$dest"' ${../pkgs/janus-engine.sh}; then
            echo "refresh still moves the subscription across mounts" >&2
            exit 1
          fi
          grep -q 'mktemp "$publish_dir/.tmp.' ${../pkgs/janus-engine.sh}
          grep -q 'sync -- "$publish_dir"' ${../pkgs/janus-engine.sh}
          sed -n '/^publish_state()/,/^}/p' ${../pkgs/janus-engine.sh} > publish.sh
          sed -e "s|/var/lib/janus|$root/var/lib/janus|g" -e "s|/etc/janus|$root/etc/janus|g" ${../pkgs/janus-engine.sh} > engine.sed
          sed -n '/^ensure_dirs()/,/^}/p' engine.sed > ensure.sh
          sed -n '/^merge_nodes()/,/^}/p' engine.sed > merge.sh
          sed -n '/^show_nodes()/,/^}/p' engine.sed > show.sh
          sed -n '/^picked_nodes()/,/^}/p' engine.sed > picked.sh
          # shellcheck disable=SC1091
          . ./publish.sh
          . ./ensure.sh
          . ./merge.sh
          . ./picked.sh
          . ./show.sh
          mkdir -p "$root/bin" "$root/var/lib/janus/subscriptions" "$root/var/lib/janus/engine" "$root/etc/janus" "$root/hmi"
          cat > "$root/bin/sync" << 'EOF'
      #!/bin/sh
      printf '%s\n' "$*" >> "$SYNC_LOG"
      exit 0
      EOF
          chmod +x "$root/bin/sync"
          (
            export SYNC_LOG=$root/sync.log
            printf 'v' > "$root/src"
            PATH="$root/bin:$PATH" publish_state "$root/src" "$root/engine/out.json" 0640
          )
          test "$(stat -c %a "$root/engine/out.json")" = 640
          test "$(cat "$root/engine/out.json")" = v
          grep -qxF -- "-- $root/engine" "$root/sync.log"
          grep -q '\.tmp\.' "$root/sync.log"
          printf '%s\n' '{"a":{"format":"auto"}}' > "$root/etc/janus/subscriptions.json"
          printf '%s\n' '[{"name":"manual"}]' > "$root/etc/janus/nodes-built.json"
          meta=$root/etc/janus/subscriptions.json
          built=$root/etc/janus/nodes-built.json
          sub=$root/var/lib/janus/subscriptions/a.json
          printf '%s' '[{"name":"a/broken"' > "$sub"
          printf '%s\n' '[{"name":"a/prev"}]' > "''${sub}.prev"
          merged=$(merge_nodes)
          jq -e '.[0].name == "a/prev"' "$sub" >/dev/null
          jq -e 'any(.[]; .name == "a/prev") and any(.[]; .name == "manual")' "$merged" >/dev/null
          rm -f "''${sub}.prev"
          printf '%s' '{"broken' > "$sub"
          merged=$(merge_nodes)
          if [ -e "$sub" ]; then
            echo "a corrupt subscription with no previous cache was kept" >&2
            exit 1
          fi
          jq -e 'any(.[]; .name == "manual") and all(.[]; .name != "a/prev")' "$merged" >/dev/null
          labels=$root/var/lib/janus/engine/node-labels.json
          printf '%s' '{"a/one":' > "$labels"
          printf '%s\n' '{}' > "$root/proxies.json"
          JANUS_ENGINE=sing-box JANUS_JSON=1 JANUS_PROXIES=$root/proxies.json show_nodes > "$root/nodes.out"
          jq -e '.nodes == []' "$root/nodes.out" >/dev/null
          printf 'proxy\t1\nmode\trule-based\n' > "$root/hmi/conf"
          : > "$root/hmi/picked"
          sed "s|/var/lib/janus/engine/node-labels.json|$labels|g" ${../pkgs/janus-hmi-snapshot.sh} > "$root/hmi/snap.sh"
          JANUS_PICKED=$root/hmi/picked bash "$root/hmi/snap.sh" "$root/hmi/conf" > "$root/hmi/bad.out"
          if grep -q $'node\t' "$root/hmi/bad.out"; then
            echo "a corrupt label document still reaches the HMI snapshot" >&2
            exit 1
          fi
          printf '%s\n' '{"a/one":{"vendor":"a"}}' > "$labels"
          JANUS_PICKED=$root/hmi/picked bash "$root/hmi/snap.sh" "$root/hmi/conf" > "$root/hmi/good.out"
          grep -q $'node\ta/one\t0\tvendor=a' "$root/hmi/good.out"
          # render_config and refresh_one have to run. A grep for the old mv
          # strings stays green if those functions publish some other way.
          pub=$root/publish
          eng=$pub/var/lib/janus/engine
          sub=$pub/var/lib/janus/subscriptions
          mkdir -p "$pub/etc/janus" "$eng" "$sub" "$pub/var/lib/janus/subscription-urls" "$pub/bin"
          cat > "$pub/etc/janus/proxy-model.json" <<'EOF'
      {"mode":"rule-based","defaultTarget":{},"blockQuic":false,"rules":[],"subscriptionNames":["a"],"dns":{"domestic":{"resolvers":["https://dns.alidns.com/dns-query"],"domains":[]},"remote":{"resolvers":["https://1.1.1.1/dns-query"],"via":"direct"},"fakeIp":{"enable":false,"exclude":[]},"hosts":{},"forwarders":{},"ipv6Answers":"keep"}}
      EOF
          printf '%s\n' '[{"name":"a/seed","protocol":"vmess","server":"203.0.113.10","port":443,"vmess":{"uuid":"b831381d-6324-4d53-ad4f-8cda48b30811","alterId":0,"security":"auto"}}]' > "$pub/etc/janus/nodes-built.json"
          printf '%s\n' '{}' > "$pub/etc/janus/subscriptions.json"
          {
            printf '%s\n' 'set -euo pipefail'
            sed \
              -e "s|/var/lib/janus|$pub/var/lib/janus|g" \
              -e "s|/etc/janus|$pub/etc/janus|g" \
              ${../pkgs/janus-engine.sh}
          } > "$pub/engine.sh"
          # grep -q in a pipeline exits early. Under pipefail that SIGPIPE fails the
          # test even when the call is present (T-0064).
          render_body=$(sed -n '/^render_config()/,/^}/p' "$pub/engine.sh")
          refresh_body=$(sed -n '/^refresh_one()/,/^}/p' "$pub/engine.sh")
          grep -q 'publish_cfg "$out" "$cfg"' <<< "$render_body"
          grep -q 'publish_state "$nodes" "$dest" 0600' <<< "$refresh_body"
          real_sync=$(command -v sync)
          cat > "$pub/bin/sync" <<EOF
      #!/bin/sh
      printf '%s\n' "\$*" >> "$pub/sync.log"
      exec "$real_sync" "\$@"
      EOF
          chmod +x "$pub/bin/sync"
          : > "$pub/sync.log"
          PATH="$pub/bin:$PATH" \
            JANUS_SCRIPT=${../janet}/janus.janet \
            JANUS_ENGINE=sing-box \
            JANUS_SYNC="$pub/bin/sync" \
            bash "$pub/engine.sh" render
          cfg=$eng/config.json
          labels=$eng/node-labels.json
          test -f "$cfg"
          test -f "$labels"
          test ! -e "$labels.tmp"
          if [ -n "$(find "$eng" -name '.tmp.*' -print)" ]; then
            echo "render left a temporary file in the engine directory" >&2
            exit 1
          fi
          jq -e 'any(.outbounds[]; .type == "vmess" and .server == "203.0.113.10")' "$cfg" >/dev/null
          jq -e 'has("a/seed")' "$labels" >/dev/null
          grep -F -- "-- $eng/.tmp." "$pub/sync.log" >/dev/null
          grep -F -- "-- $labels.tmp" "$pub/sync.log" >/dev/null
          grep -qxF -- "-- $eng" "$pub/sync.log"
          test "$(stat -c %a "$labels")" = 600
          cfg_mode=$(stat -c %a "$cfg")
          if grep -q '^janus-engine:' /etc/group; then
            test "$cfg_mode" = 640
          else
            test "$cfg_mode" = 600
          fi
          printf '%s\n' '{"a":{"format":"auto","via":"direct","minimumNodes":1}}' > "$pub/etc/janus/subscriptions.json"
          printf '%s\n' 'https://example.test/sub' > "$pub/var/lib/janus/subscription-urls/a"
          printf '%s\n' '[{"name":"a/old","protocol":"vmess","server":"203.0.113.11","port":443,"vmess":{"uuid":"b831381d-6324-4d53-ad4f-8cda48b30811","alterId":0,"security":"auto"}}]' > "$sub/a.json"
          share_json='{"v":"2","ps":"Tokyo JP 1","add":"203.0.113.12","port":"443","id":"b831381d-6324-4d53-ad4f-8cda48b30811","aid":"0","scy":"auto","net":"tcp","tls":"tls","sni":"www.example.com"}'
          {
            printf 'vmess://'
            printf '%s' "$share_json" | base64 -w0
            printf '\n'
          } > "$pub/share.txt"
          cat > "$pub/bin/curl" <<EOF
      #!/bin/sh
      out=""
      prev=""
      for arg in "\$@"; do
        if [ "\$prev" = -o ]; then
          out=\$arg
        fi
        prev=\$arg
      done
      [ -n "\$out" ]
      cp "$pub/share.txt" "\$out"
      EOF
          cat > "$pub/bin/systemctl" <<'EOF'
      #!/bin/sh
      exit 0
      EOF
          chmod +x "$pub/bin/curl" "$pub/bin/systemctl"
          : > "$pub/sync.log"
          PATH="$pub/bin:$PATH" \
            JANUS_SCRIPT=${../janet}/janus.janet \
            JANUS_ENGINE=sing-box \
            JANUS_SYNC="$pub/bin/sync" \
            bash "$pub/engine.sh" refresh a
          jq -e 'any(.[]; .name == "a/Tokyo JP 1" and .server == "203.0.113.12")' "$sub/a.json" >/dev/null
          jq -e 'any(.[]; .name == "a/old")' "$sub/a.json.prev" >/dev/null
          test "$(stat -c %a "$sub/a.json")" = 600
          test "$(stat -c %a "$sub/a.json.prev")" = 600
          grep -F -- "-- $sub/.tmp." "$pub/sync.log" >/dev/null
          grep -qxF -- "-- $sub" "$pub/sync.log"
          if [ -n "$(find "$sub" -name '.tmp.*' -print)" ]; then
            echo "refresh left a temporary file in the subscription directory" >&2
            exit 1
          fi
          jq -e 'any(.outbounds[]; .server == "203.0.113.12")' "$cfg" >/dev/null
          vmess_ps() {
            jq -n --arg ps "$1" --arg add "$2" '{v:"2",ps:$ps,add:$add,port:"443",id:"b831381d-6324-4d53-ad4f-8cda48b30811",aid:"0",scy:"auto",net:"tcp",tls:"tls",sni:"www.example.com"}'
          }
          {
            printf 'vmess://'; vmess_ps "Tokyo JP 1" "203.0.113.12" | base64 -w0; printf '\n'
            printf 'vmess://'; vmess_ps "剩余流量：1024GB" "203.0.113.20" | base64 -w0; printf '\n'
            printf 'vmess://'; vmess_ps "官网" "203.0.113.21" | base64 -w0; printf '\n'
          } > "$pub/share.txt"
          printf '%s\n' '{"a":{"format":"auto","via":"direct","minimumNodes":1,"nameExclude":"到期|剩余流量|官网"}}' > "$pub/etc/janus/subscriptions.json"
          PATH="$pub/bin:$PATH" \
            JANUS_SCRIPT=${../janet}/janus.janet \
            JANUS_ENGINE=sing-box \
            JANUS_SYNC="$pub/bin/sync" \
            bash "$pub/engine.sh" refresh a
          jq -e '[.[].name] == ["a/Tokyo JP 1"]' "$sub/a.json" >/dev/null
          printf '%s\n' '{"a":{"format":"auto","via":"direct","minimumNodes":1,"nameFilter":"JP|剩余","nameExclude":"剩余流量"}}' > "$pub/etc/janus/subscriptions.json"
          PATH="$pub/bin:$PATH" \
            JANUS_SCRIPT=${../janet}/janus.janet \
            JANUS_ENGINE=sing-box \
            JANUS_SYNC="$pub/bin/sync" \
            bash "$pub/engine.sh" refresh a
          jq -e '[.[].name] == ["a/Tokyo JP 1"]' "$sub/a.json" >/dev/null
          printf '%s\n' '{"a":{"format":"auto","via":"direct","minimumNodes":1,"nameFilter":"Tokyo","nameExclude":"Tokyo"}}' > "$pub/etc/janus/subscriptions.json"
          if PATH="$pub/bin:$PATH" \
            JANUS_SCRIPT=${../janet}/janus.janet \
            JANUS_ENGINE=sing-box \
            JANUS_SYNC="$pub/bin/sync" \
            bash "$pub/engine.sh" refresh a
          then
            echo "a refresh below minimumNodes was kept" >&2
            exit 1
          fi
          jq -e '[.[].name] == ["a/Tokyo JP 1"]' "$sub/a.json" >/dev/null
          grep -q 'returned 0 nodes, minimum is 1' "$sub/a.error"
          {
            printf 'vmess://'; vmess_ps "Tokyo" "203.0.113.30" | base64 -w0; printf '\n'
            printf 'vmess://'; vmess_ps "剩余流量：1024GB" "203.0.113.31" | base64 -w0; printf '\n'
          } > "$pub/share.txt"
          printf '%s\n' '{"a":{"format":"auto","via":"direct","minimumNodes":1,"nameExclude":""}}' > "$pub/etc/janus/subscriptions.json"
          PATH="$pub/bin:$PATH" \
            JANUS_SCRIPT=${../janet}/janus.janet \
            JANUS_ENGINE=sing-box \
            JANUS_SYNC="$pub/bin/sync" \
            bash "$pub/engine.sh" refresh a
          jq -e '[.[].name] | sort == ["a/Tokyo","a/剩余流量：1024GB"]' "$sub/a.json" >/dev/null
          echo ok > "$result"
    '';
  eval-engine-reentry = pkgs.runCommand "eval-engine-reentry" {} ''
    set -eu
    awk '
      /^tun_up\(\)/ { on = 1 }
      on && /^}/ { exit }
      on && /tproxy_route/ { seen = 1 }
      on && /JANUS_ENGINE/ && /xray/ && !seen {
        print "xray returns before DNS tproxy is restored" > "/dev/stderr"
        exit 1
      }
      on && /JANUS_INTERCEPT/ && !seen {
        print "DNS tproxy is installed after the intercept return" > "/dev/stderr"
        exit 1
      }
      END { if (!seen) exit 1 }
    ' ${../pkgs/janus-engine.sh}
    grep -q '"\$BASH" "\$0" render-internal' ${../pkgs/janus-engine.sh}
    if grep -q 'bash "\$0" render-internal' ${../pkgs/janus-engine.sh}; then
      echo "render still looks up bash on PATH" >&2
      exit 1
    fi
    echo ok > "$out"
  '';
  eval-wan-show =
    pkgs.runCommand "eval-wan-show" {
      nativeBuildInputs = [pkgs.bash pkgs.jq pkgs.gawk pkgs.gnused pkgs.coreutils pkgs.gnugrep];
    } ''
      set -eu
      set -o pipefail
      root=$TMPDIR/wan
      mkdir -p "$root/run/janus/wan/main" "$root/sys/class/net/eth0" "$root/bin"
      printf 'eth0\n' > "$root/run/janus/wan/main/iface"
      printf '1.1.1.1\n9.9.9.9\n' > "$root/run/janus/wan/main/dns"
      printf 'up\n' > "$root/run/janus/wan/main/health"
      now=$(date +%s)
      printf '%s\n' "$((now - 125))" > "$root/run/janus/wan/main/up-since"
      printf 'up\n' > "$root/sys/class/net/eth0/operstate"
      printf '1\n' > "$root/sys/class/net/eth0/carrier"
      printf '%s\n' '#!/bin/sh' \
        'case "$1 $2 $3" in' \
        '  "-4 -o addr") printf "%s\n" "2: eth0 inet 10.0.0.2/24 brd 10.0.0.255 scope global dynamic eth0 valid_lft 3661sec preferred_lft 3661sec" ;;' \
        '  "-6 -o addr") printf "%s\n" "2: eth0 inet6 2001:db8::2/64 scope global valid_lft forever preferred_lft forever" ;;' \
        '  "-4 route show") printf "%s\n" "default via 10.0.0.1 dev eth0" ;;' \
        '  *) echo "unexpected ip: $*" >&2; exit 1 ;;' \
        'esac' > "$root/bin/ip"
      chmod +x "$root/bin/ip"
      export PATH="$root/bin:$PATH"
      {
        printf '%s\n' 'set -u' 'set -o pipefail'
        sed -e "s|/run/janus/wan|$root/run/janus/wan|g" -e "s|/sys/class/net|$root/sys/class/net|g" ${../pkgs/janus.sh}
      } > "$root/janus.sh"
      outj=$(bash "$root/janus.sh" --json wan show main)
      printf '%s\n' "$outj" | jq -e '.name == "main" and .link == "eth0" and .state == "up" and .carrier == "1" and .gateway == "10.0.0.1" and .health == "up" and .dns == ["1.1.1.1","9.9.9.9"] and .addresses == ["10.0.0.2/24","2001:db8::2/64"] and .leaseSeconds == 3661' >/dev/null
      up=$(printf '%s\n' "$outj" | jq '.uptimeSeconds')
      test "$up" -ge 125
      test "$up" -le 130
      text=$(bash "$root/janus.sh" wan show main)
      printf '%s\n' "$text" | grep -q 'Health:   up'
      printf '%s\n' "$text" | grep -q 'Uptime:'
      printf '%s\n' "$text" | grep -q '1h 1m remaining'
      sed -i 's/default via 10.0.0.1 dev eth0/default dev eth0 scope link/' "$root/bin/ip"
      outp=$(bash "$root/janus.sh" --json wan show main)
      printf '%s\n' "$outp" | jq -e '.gateway == null' >/dev/null
      textp=$(bash "$root/janus.sh" wan show main)
      printf '%s\n' "$textp" | grep -q 'Gateway:  none'
      set +e
      bash "$root/janus.sh" wan show missing >/dev/null 2>"$root/err"
      code=$?
      set -e
      test "$code" = 2
      echo ok > "$out"
    '';
  eval-status-wans =
    pkgs.runCommand "eval-status-wans" {
      nativeBuildInputs = [pkgs.bash pkgs.jq pkgs.coreutils pkgs.gnugrep];
    } ''
      set -eu
      set -o pipefail
      root=$TMPDIR/status
      mkdir -p "$root/etc" "$root/sys/class/net/ppp-wan" "$root/bin"
      printf '%s\n' '{"wan":{"mode":"pppoe","role":"default","link":"ppp-wan","parent":"eth0"},"cell":{"mode":"wwan","role":"backup","link":"wwan-lte"}}' > "$root/etc/wans.json"
      printf 'unknown\n' > "$root/sys/class/net/ppp-wan/operstate"
      printf '%s\n' '#!/bin/sh' 'printf "%s\n" "IDX LINK TYPE OPERATIONAL SETUP" "10 ppp-wan ppp routable unmanaged"' > "$root/bin/networkctl"
      printf '%s\n' '#!/bin/sh' 'case " $* " in *" ppp-wan "*) printf "%s\n" "2: ppp-wan inet 100.64.1.2/32 scope global ppp-wan" ;; esac' > "$root/bin/ip"
      chmod +x "$root/bin/ip"
      chmod +x "$root/bin/networkctl"
      {
        printf '%s\n' 'set -u' 'set -o pipefail'
        sed -e "s|/sys/class/net|$root/sys/class/net|g" ${../pkgs/janus.sh}
      } > "$root/janus.sh"
      export PATH="$root/bin:$PATH"
      text=$(JANUS_ETC="$root/etc" bash "$root/janus.sh" status)
      printf '%s\n' "$text" | grep -q 'wan  mode pppoe  role default  link ppp-wan  parent eth0  operstate=unknown  session=up'
      printf '%s\n' "$text" | grep -q 'cell  mode wwan  role backup  link wwan-lte  operstate=absent'
      printf '%s\n' "$text" | grep -q '^Links:$'
      printf '%s\n' "$text" | grep -q 'ppp-wan ppp routable unmanaged'
      wan_line=$(printf '%s\n' "$text" | grep -n 'link ppp-wan' | cut -d: -f1)
      link_line=$(printf '%s\n' "$text" | grep -n '^Links:$' | cut -d: -f1)
      test "$wan_line" -lt "$link_line"
      bare=$(JANUS_ETC="$root/missing" bash "$root/janus.sh" status)
      if printf '%s\n' "$bare" | grep -q '^Links:$'; then
        echo "missing WAN manifest invented a link section" >&2
        exit 1
      fi
      printf '%s\n' "$bare" | grep -q '^WANs:$'
      printf '%s\n' "$bare" | grep -q 'ppp-wan ppp routable unmanaged'
      printf '%s\n' '#!/bin/sh' 'exit 0' > "$root/bin/ip"
      chmod +x "$root/bin/ip"
      quiet=$(JANUS_ETC="$root/etc" bash "$root/janus.sh" status)
      printf '%s\n' "$quiet" | grep -q 'operstate=unknown  session=down'
      rm -rf "$root/sys/class/net/ppp-wan"
      gone=$(JANUS_ETC="$root/etc" bash "$root/janus.sh" status)
      printf '%s\n' "$gone" | grep -q 'operstate=absent  session=absent'
      echo ok > "$out"
    '';
  cli-runtime-deps = let
    system = pkgs.stdenv.hostPlatform.system;
  in
    pkgs.runCommand "cli-runtime-deps" {
      nativeBuildInputs = [pkgs.bash pkgs.coreutils pkgs.gnugrep];
    } ''
      set -eu
      wrapper=${self.packages.${system}.janus-cli}/bin/janus
      script=${../pkgs/janus.sh}
      path=$(sed -n 's/^export PATH="\(.*\)"$/\1/p' "$wrapper" | head -1)
      path=''${path%:\$PATH}
      if [ -z "$path" ]; then
        echo "no PATH line in the janus wrapper" >&2
        exit 1
      fi
      # Walk the wrapper directories. Do not search the ambient PATH:
      # a command present only in the sandbox would hide a missing input.
      IFS=':' read -r -a dirs <<< "$path"
      have() {
        for d in "''${dirs[@]}"; do
          if [ -n "$d" ] && [ -x "$d/$1" ]; then
            return 0
          fi
        done
        return 1
      }
      # External utilities pkgs/janus.sh calls. Builtins and functions are
      # not on this list. A new utility has to be added here and to the
      # shared runtimeInputs.
      for cmd in awk sed grep find head mktemp install cat tr ls wc basename date sync rm cp mv chmod tar jq ip nft systemctl networkctl journalctl findmnt vnstat; do
        if ! grep -qE "(^|[^A-Za-z0-9_-])''${cmd}([^A-Za-z0-9_-]|\$)" "$script"; then
          continue
        fi
        if ! have "$cmd"; then
          echo "janus CLI runtime lacks $cmd" >&2
          exit 1
        fi
      done
      if ! grep -qE '(^|[^A-Za-z0-9_-])find([^A-Za-z0-9_-]|$)' "$script"; then
        echo "janus reset no longer calls find" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  cli-plan =
    pkgs.runCommand "cli-plan" {
      nativeBuildInputs = [pkgs.bash pkgs.jq pkgs.gnused pkgs.git pkgs.gnugrep pkgs.gawk pkgs.coreutils];
    } ''
      set -eu
      set -u
      set -o pipefail
      JANUS_BUILD_LIB=1
      # shellcheck disable=SC1091
      . ${../pkgs/janus-build.sh}

      nix_fleet() {
        jq -n --arg repo "$PWD" '{
          "sub-a": "\($repo)/secrets/subscription/shared.yaml",
          "wifi-a": "/nix/store/xxx-source/secrets/wifi/h1/living.yaml",
          "stolen": "/outside/not-in-repo.yaml"
        }'
      }
      printf 'sub-a\tsecrets/subscription/shared.yaml\nwifi-a\tsecrets/wifi/h1/living.yaml\n' > expected
      secret_files h1 >got 2>skipped.log || { echo "secret_files failed" >&2; exit 1; }
      if ! cmp expected got; then
        echo "secret file map differed" >&2
        echo "expected:" >&2
        cat -A expected >&2
        echo "got:" >&2
        cat -A got >&2
        exit 1
      fi
      if ! grep -q '/outside/not-in-repo.yaml' skipped.log; then
        echo "an outside path was not reported" >&2
        cat skipped.log >&2
        exit 1
      fi

      row=$(printf 'subscription\th1\tsecrets/subscription/shared.yaml\tmy sub')
      if ! parse_plan_row "$row"; then
        echo "a good plan row was rejected" >&2
        exit 1
      fi
      test "$kind" = subscription
      test "$host" = h1
      test "$name" = "my sub"
      for row in "$(printf 'subscription\th1\tfile')" "$(printf 'subscription\th1\tfile\tfile')" "$(printf 'subscription\th1\tfile\tbad\trow')"; do
        if parse_plan_row "$row"; then
          echo "a bad plan row was accepted: $row" >&2
          exit 1
        fi
      done
      if parse_plan_row "$(printf 'subscription\th1\tfile\tb\rname')"; then
        echo "a carriage return was accepted" >&2
        exit 1
      fi

      repo=$(mktemp -d)
      cd "$repo"
      git init -q
      mkdir -p hosts/h1 secrets/subscription secrets/wifi/h1 secrets/keys
      printf '{}\n' > flake.nix
      printf '{ ... }: {}\n' > hosts/h1/configuration.nix
      printf '{ ... }: {}\n' > hosts/h1/overrides.nix
      printf 'cipher-v1\n' > secrets/subscription/shared.yaml
      printf 'age1fake\n' > secrets/keys/h1.pub
      git add .
      git -c user.email=t@t -c user.name=t commit -qm baseline
      printf 'cipher-v2\n' > secrets/subscription/shared.yaml
      git add .
      git -c user.email=t@t -c user.name=t commit -qm rotate
      host_address() { printf '%s\n' 10.0.0.1; }
      ssh_to() {
        shift
        if [ "$*" = "janus version --json" ]; then
          printf '{"configRevision":"%s"}\n' "$(git rev-parse HEAD~1)"
        else
          printf '%s\n' "$*" >> "$PWD/applied.log"
        fi
      }
      nix_fleet() {
        case "$*" in
          *.config.janus.proxy.subscriptions*) printf '%s' '{"my sub":{"urlSecret":"sub-a"}}' ;;
          *.config.janus.network.wifi*) printf '%s' '{}' ;;
          *sops.secrets*.config*) printf '%s' "{\"sub-a\":\"$PWD/secrets/subscription/shared.yaml\"}" ;;
          *) return 1 ;;
        esac
      }
      if ! (fleet_apply h1); then
        echo "fleet_apply failed" >&2
        exit 1
      fi
      grep -q "sops decrypt --extract" applied.log
      grep -q "proxy.subscriptions.'my sub'.url" applied.log
      if grep -q 'age -d' applied.log; then
        echo "fleet apply still decrypts with age" >&2
        exit 1
      fi
      rm -f applied.log
      git rm -q secrets/subscription/shared.yaml
      git -c user.email=t@t -c user.name=t commit -qm 'drop cipher'
      rc=0
      scratch=''${TMPDIR:-/tmp}
      err=$scratch/cli-plan-err
      (fleet_apply h1) >"$scratch/cli-plan-out" 2>"$err" || rc=$?
      if [ "$rc" -ne 2 ]; then
        echo "a deleted cipher exited $rc, want 2" >&2
        cat "$err" >&2
        exit 1
      fi
      grep -q 'outside the hot-override projection' "$err"
      grep -q 'secrets/subscription/shared.yaml' "$err"
      if grep -q 'proxy.subscriptions' applied.log 2>/dev/null; then
        echo "a deleted cipher was applied" >&2
        exit 1
      fi
      weird='secrets/$(touch pwned)'
      printf 'x\n' > "$weird"
      git add -- "$weird"
      git -c user.email=t@t -c user.name=t commit -qm 'odd path'
      rm -f pwned
      rc=0
      (fleet_apply h1) >"$scratch/cli-plan-out" 2>"$err" || rc=$?
      if [ -e pwned ]; then
        echo "a diff path was executed" >&2
        exit 1
      fi
      if [ "$rc" -ne 2 ]; then
        echo "a shell-looking path exited $rc, want 2" >&2
        cat "$err" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-http-off = let
    os = mk [
      base
      {
        janus.edge.api.enable = false;
        janus.edge.api.zones = ["wan"];
        janus.edge.speech.asr.language = "nope";
      }
    ];
  in
    pkgs.runCommand "eval-http-off" {} ''
      test ${
        if os.config.systemd.services ? janus-http
        then "yes"
        else "no"
      } = no
      test ${
        if os.config.sops.secrets ? edge-api-router
        then "present"
        else "absent"
      } = absent
      echo ok > "$out"
    '';
  eval-http-on = let
    os = mk [
      base
      {
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.edge.api.enable = true;
        janus.edge.api.tokenSecret = "edge-api-router";
        janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
      }
    ];
    rules = os.config.networking.nftables.tables.janus.content;
  in
    pkgs.runCommand "eval-http-on" {} ''
      test ${lib.escapeShellArg os.config.sops.secrets.edge-api-router.key} = value
      test ${toString os.config.janus.firewall.services.http.port} = 8473
      test ${os.config.janus.firewall.services.http.protocol} = tcp
      test ${os.config.systemd.services.janus-http.serviceConfig.UMask} = 0077
      test ${os.config.systemd.services.janus-http.serviceConfig.MemoryMax} = 128M
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " (lib.toList os.config.systemd.services.janus-http.serviceConfig.ExecStartPre))} | grep -q 'install -d -m 0700 -o janus-http -g janus-http /run/janus-http/lock'
      test ${os.config.systemd.services.janus-http-tls.serviceConfig.MemoryMax} = 128M
      test ${
        if os.config.janus.firewall.services.http.confine
        then "yes"
        else "no"
      } = yes
      test ${
        if os.config.systemd.services ? janus-http-tls
        then "yes"
        else "no"
      } = yes
      printf '%s\n' ${lib.escapeShellArg rules} | grep -q 'tcp dport 8473 accept'
      printf '%s\n' ${lib.escapeShellArg rules} | grep -q 'tcp dport 8473 drop'
      echo ok > "$out"
    '';
  eval-network-online = let
    os = mk [
      base
      {
        janus.network.lans.lan = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.access.web.enable = true;
        janus.access.web.passphraseFile = "/var/lib/janus/secrets/web-passphrase";
        janus.edge.api.enable = true;
        janus.edge.api.tokenSecret = "edge-api-router";
        janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
        janus.monitoring.audit.enable = true;
        janus.monitoring.prometheus.enable = true;
      }
    ];
    warns = lib.concatStringsSep "\n" os.config.warnings;
    wantsOf = unit: lib.concatStringsSep " " (os.config.systemd.services.${unit}.wants or []);
  in
    pkgs.runCommand "eval-network-online" {} ''
      for unit in janus-web janus-http janus-audit janus-metrics; do
        case "$unit" in
          janus-web) wants=${lib.escapeShellArg (wantsOf "janus-web")} ;;
          janus-http) wants=${lib.escapeShellArg (wantsOf "janus-http")} ;;
          janus-audit) wants=${lib.escapeShellArg (wantsOf "janus-audit")} ;;
          janus-metrics) wants=${lib.escapeShellArg (wantsOf "janus-metrics")} ;;
        esac
        printf '%s\n' "$wants" | grep -F -q network-online.target
      done
      if printf '%s\n' ${lib.escapeShellArg warns} | grep -F -q "doesn't depend on it"; then
        echo "a unit orders network-online.target without a dependency" >&2
        printf '%s\n' ${lib.escapeShellArg warns} >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-http-wan = fail "eval-http-wan" [
    base
    {
      janus.edge.api.enable = true;
      janus.edge.api.tokenSecret = "edge-api-router";
      janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
      janus.edge.api.zones = ["wan"];
    }
  ];
  eval-http-no-token = fail "eval-http-no-token" [
    base
    {janus.edge.api.enable = true;}
  ];
  eval-http-both-tokens = fail "eval-http-both-tokens" [
    base
    {
      janus.edge.api.enable = true;
      janus.edge.api.tokenSecret = "edge-api-router";
      janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
      janus.edge.api.tokenFile = "/run/secrets/edge-api-router";
    }
  ];
  eval-speech-needs-http = fail "eval-speech-needs-http" [
    base
    {janus.edge.speech.asr.enable = true;}
  ];
  eval-speech-asr-rpi3 = fail "eval-speech-asr-rpi3" [
    {
      janus.hardware.board = "rpi3";
      janus.access.ssh.authorizedKeys = [key];
      janus.edge.api.enable = true;
      janus.edge.api.tokenSecret = "edge-api-router";
      janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
      janus.edge.speech.asr.enable = true;
    }
  ];
  eval-speech-asr-jiesai = fail "eval-speech-asr-jiesai" [
    {
      janus.hardware.board = "jiesai-s65";
      janus.access.ssh.authorizedKeys = [key];
      janus.edge.api.enable = true;
      janus.edge.api.tokenSecret = "edge-api-router";
      janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
      janus.edge.speech.asr.enable = true;
    }
  ];
  eval-speech-toybrick = let
    os = mk [
      {
        janus.hardware.board = "toybrick-tb-rk3399prod";
        janus.access.ssh.authorizedKeys = [key];
        janus.edge.api.enable = true;
        janus.edge.api.tokenSecret = "edge-api-router";
        janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
        janus.edge.speech.asr.enable = true;
        janus.edge.speech.asr.language = "zh";
        janus.edge.speech.tts.enable = true;
        janus.edge.speech.tts.voice = "en_US-lessac-medium";
      }
    ];
  in
    pkgs.runCommand "eval-speech-toybrick" {} ''
      test ${
        if os.config.environment.etc ? "janus/speech.json"
        then "yes"
        else "no"
      } = yes
      echo ${lib.escapeShellArg os.config.system.build.toplevel.name}
      echo ok > "$out"
    '';
  eval-speech-tts-bestv = let
    os = mk [
      {
        janus.hardware.board = "bestv-r3300-l";
        janus.access.ssh.authorizedKeys = [key];
        janus.edge.api.enable = true;
        janus.edge.api.tokenSecret = "edge-api-router";
        janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
        janus.edge.speech.tts.enable = true;
        janus.edge.speech.tts.voice = "en_US-lessac-medium";
      }
    ];
  in
    pkgs.runCommand "eval-speech-tts-bestv" {} ''
      test ${
        if os.config.environment.etc ? "janus/speech.json"
        then "yes"
        else "no"
      } = yes
      echo ${lib.escapeShellArg os.config.system.build.toplevel.name}
      echo ok > "$out"
    '';
  eval-speech-tts-zero = fail "eval-speech-tts-zero" [
    {
      janus.hardware.board = "rpi-zero-2w";
      janus.access.ssh.authorizedKeys = [key];
      janus.edge.api.enable = true;
      janus.edge.api.tokenSecret = "edge-api-router";
      janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
      janus.edge.speech.tts.enable = true;
      janus.edge.speech.tts.voice = "en_US-lessac-medium";
    }
  ];
  eval-speech-bad-voice = fail "eval-speech-bad-voice" [
    base
    {
      janus.edge.api.enable = true;
      janus.edge.api.tokenSecret = "edge-api-router";
      janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
      janus.edge.speech.tts.enable = true;
      janus.edge.speech.tts.voice = "en_US-missing-medium";
    }
  ];
  eval-speech-bad-language = fail "eval-speech-bad-language" [
    base
    {
      janus.edge.api.enable = true;
      janus.edge.api.tokenSecret = "edge-api-router";
      janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
      janus.edge.speech.asr.enable = true;
      janus.edge.speech.asr.language = "english";
    }
  ];
  eval-speech-tts-rpi3 = let
    os = mk [
      {
        janus.hardware.board = "rpi3";
        janus.access.ssh.authorizedKeys = [key];
        janus.edge.api.enable = true;
        janus.edge.api.tokenSecret = "edge-api-router";
        janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
        janus.edge.speech.tts.enable = true;
        janus.edge.speech.tts.voice = "en_US-lessac-medium";
      }
    ];
  in
    pkgs.runCommand "eval-speech-tts-rpi3" {} ''
      test ${
        if os.config.environment.etc ? "janus/speech.json"
        then "yes"
        else "no"
      } = yes
      test ${
        if os.config.services.pipewire.enable
        then "yes"
        else "no"
      } = no
      echo ok > "$out"
    '';
  eval-speech-asr-quiet = let
    os = mk [
      base
      {
        janus.edge.api.enable = true;
        janus.edge.api.tokenSecret = "edge-api-router";
        janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
        janus.edge.speech.asr.enable = true;
        janus.edge.speech.asr.language = "zh";
      }
    ];
  in
    pkgs.runCommand "eval-speech-asr-quiet" {} ''
      test ${
        if os.config.services.pipewire.enable
        then "yes"
        else "no"
      } = no
      test ${
        if os.config.hardware.bluetooth.enable
        then "yes"
        else "no"
      } = no
      test ${os.config.systemd.services.janus-http.serviceConfig.MemoryMax} = 1536M
      echo ok > "$out"
    '';
  eval-bluetooth-without-soloist = let
    os = mk [
      base
      {
        janus.audio.enable = true;
        janus.audio.playback.output = "bluetooth";
        janus.hardware.peripherals.speaker = {
          class = "bluetooth";
          match.usbVendorProduct = "0a12:0001";
        };
      }
    ];
  in
    pkgs.runCommand "eval-bluetooth-without-soloist" {} ''
      test ${
        if os.config.hardware.bluetooth.enable
        then "yes"
        else "no"
      } = yes
      test ${
        if os.config.services.pipewire.enable
        then "yes"
        else "no"
      } = yes
      test ${
        if os.config.systemd.services ? soloist
        then "yes"
        else "no"
      } = no
      test ${
        if os.config.environment.etc ? "janus/bin/janus-bluetooth"
        then "yes"
        else "no"
      } = yes
      test ${yesno os.config.hardware.enableRedistributableFirmware} = no
      btnames=${lib.escapeShellArg (
        lib.concatMapStringsSep " " (p: p.name) (
          lib.filter (p: lib.isAttrs p && lib.isDerivation p) (
            lib.flatten os.options.hardware.firmware.definitions
          )
        )
      )}
      if printf '%s\n' "$btnames" | grep -q linux-firmware; then
        echo "CSR dongle still installs linux-firmware (T-0203)" >&2
        exit 1
      fi
      if printf '%s\n' "$btnames" | grep -q janus-bt-; then
        echo "CSR dongle installed a Broadcom patch file (T-0203)" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  # Onboard Bluetooth copies the chip files. A CSR dongle on a board
  # without that controller copies none. T-0203.
  eval-bt-hcd = let
    onboard = board:
      mk [
        {
          janus.hardware.board = board;
          janus.access.ssh.authorizedKeys = [key];
          janus.audio.enable = true;
          janus.audio.playback.output = "bluetooth";
        }
      ];
    dongle = board:
      mk [
        {
          janus.hardware.board = board;
          janus.access.ssh.authorizedKeys = [key];
          janus.audio.enable = true;
          janus.audio.playback.output = "bluetooth";
          janus.hardware.peripherals.speaker = {
            class = "bluetooth";
            match.usbVendorProduct = "0a12:0001";
          };
        }
      ];
    namesOf = os:
      lib.concatMapStringsSep " " (p: p.name) (
        lib.filter (p: lib.isAttrs p && lib.isDerivation p) (
          lib.flatten os.options.hardware.firmware.definitions
        )
      );
    pkgOf = os:
      lib.findFirst (
        p: lib.isAttrs p && lib.isDerivation p && lib.hasInfix "janus-bt-" (p.name or "")
      ) (throw "missing onboard Bluetooth firmware") (
        lib.flatten os.options.hardware.firmware.definitions
      );
    chip = board: files: count: let
      os = onboard board;
      pkg = pkgOf os;
    in ''
      echo ${lib.escapeShellArg board}
      test ${yesno os.config.hardware.bluetooth.enable} = yes
      test ${yesno os.config.hardware.enableRedistributableFirmware} = no
      test ${yesno os.config.hardware.enableAllFirmware} = no
      names=${lib.escapeShellArg (namesOf os)}
      printf '%s\n' "$names" | grep -q ${lib.escapeShellArg (pkg.name)}
      if printf '%s\n' "$names" | grep -q linux-firmware; then
        echo ${lib.escapeShellArg "${board} bluetooth still installs linux-firmware"} >&2
        exit 1
      fi
      n=$(find ${pkg}/lib/firmware -type f | wc -l)
      test "$((n + 0))" = ${toString count}
      ${lib.concatMapStrings (file: ''
          test -s ${pkg}/lib/firmware/brcm/${file}
        '')
        files}
    '';
    csr = board: let
      os = dongle board;
    in ''
      echo ${lib.escapeShellArg "csr ${board}"}
      test ${yesno os.config.hardware.bluetooth.enable} = yes
      test ${yesno os.config.hardware.enableRedistributableFirmware} = no
      names=${lib.escapeShellArg (namesOf os)}
      if printf '%s\n' "$names" | grep -q linux-firmware; then
        echo ${lib.escapeShellArg "${board} CSR dongle still installs linux-firmware"} >&2
        exit 1
      fi
      if printf '%s\n' "$names" | grep -q janus-bt-; then
        echo ${lib.escapeShellArg "${board} CSR dongle installed a Broadcom patch file"} >&2
        exit 1
      fi
    '';
  in
    pkgs.runCommand "eval-bt-hcd" {} ''
      set -eu
      ${chip "rpi-zero-2w" ["BCM43430A1.hcd" "BCM43430B0.hcd"] 2}
      ${chip "rpi3" ["BCM43430A1.hcd" "BCM4345C0.hcd"] 2}
      ${chip "rpi4" ["BCM4345C0.hcd" "BCM4345C5.hcd"] 2}
      ${chip "rockpi-4c" ["BCM4345C5.hcd"] 1}
      ${csr "rpi1"}
      ${csr "rpi2"}
      ${csr "le-potato"}
      echo ok > "$out"
    '';
  speech-janet =
    pkgs.runCommand "speech-janet" {
      nativeBuildInputs = [pkgs.janet];
    } ''
      janet ${../janet/speech.janet} check
      echo ok > "$out"
    '';
  speech-run =
    pkgs.runCommand "speech-run" {
      nativeBuildInputs = [pkgs.jq pkgs.sox pkgs.util-linux pkgs.bash pkgs.coreutils];
    } ''
      set -eu
      dir=$TMPDIR/speech
      mkdir -p "$dir/voices" "$dir/bin" "$dir/lock"
      printf '%s\n' '#!/bin/sh' 'printf hello' > "$dir/bin/whisper"
      chmod +x "$dir/bin/whisper"
      printf '%s\n' '#!/bin/sh' 'while [ $# -gt 0 ]; do if [ "$1" = -f ]; then printf RIFF > "$2"; exit 0; fi; shift; done' > "$dir/bin/piper"
      chmod +x "$dir/bin/piper"
      jq -n --arg w "$dir/bin/whisper" --arg p "$dir/bin/piper" --arg v "$dir/voices" \
        '{asr:true,tts:true,language:null,voice:"en_US-lessac-medium",whisper:$w,model:$w,piper:$p,voices:$v,recordBin:$w,playBin:$w,playback:{output:null,node:null},recording:{input:"usb",node:"alsa_input.usb"}}' \
        > "$dir/speech.json"
      printf '{}\n' > "$dir/voices/en_US-lessac-medium.onnx"
      printf '{}\n' > "$dir/voices/en_US-lessac-medium.onnx.json"
      export JANUS_SPEECH_JSON=$dir/speech.json
      export JANUS_SPEECH_LOCKDIR=$dir/lock
      run=${../pkgs/janus-speech-run.sh}
      sox -n -r 16000 -c 1 -b 16 "$dir/short.wav" trim 0 1
      bash "$run" recognize --body "$dir/short.wav" --ctype audio/wav --out "$dir/out.json" --meta "$dir/meta"
      jq -e '.text == "hello"' "$dir/out.json" >/dev/null
      sox -n -r 16000 -c 1 -b 16 "$dir/long.wav" trim 0 31
      rc=0
      bash "$run" recognize --body "$dir/long.wav" --ctype audio/wav --out "$dir/out.json" --meta "$dir/meta" || rc=$?
      test "$rc" = 4
      printf '%s\n' '{"text":"hi","output":"network"}' > "$dir/say.json"
      bash "$run" synthesize --body "$dir/say.json" --ctype application/json --out "$dir/out.wav" --meta "$dir/meta"
      grep -q RIFF "$dir/out.wav"
      mkdir -p -m 0750 "$dir/run"
      export JANUS_SPEECH_LOCKDIR=$dir/run/lock
      mkdir -p "$dir/run/lock"
      exec 9>"$dir/run/lock/microphone"
      flock -n 9
      printf '%s\n' '{"input":"microphone","seconds":1}' > "$dir/mic.json"
      rc=0
      bash "$run" recognize --body "$dir/mic.json" --ctype application/json --out "$dir/out.json" --meta "$dir/meta" || rc=$?
      test "$rc" = 5
      test "$(stat -c %a "$dir/run")" = 750
      test "$(stat -c %a "$dir/run/lock")" = 700
      printf '%s\n' '{"input":"microphone"}' > "$dir/mic.json"
      rc=0
      bash "$run" recognize --body "$dir/mic.json" --ctype application/json --out "$dir/out.json" --meta "$dir/meta" || rc=$?
      test "$rc" = 4
      printf '%s\n' '{"input":"microphone","seconds":31}' > "$dir/mic.json"
      rc=0
      bash "$run" recognize --body "$dir/mic.json" --ctype application/json --out "$dir/out.json" --meta "$dir/meta" || rc=$?
      test "$rc" = 4
      printf '%s\n' '{' > "$dir/bad.json"
      rc=0
      bash "$run" synthesize --body "$dir/bad.json" --ctype application/json --out "$dir/out.wav" --meta "$dir/meta" || rc=$?
      test "$rc" = 4
      dd if=/dev/zero of="$dir/pcm" bs=2 count=1600 status=none
      rc=0
      bash "$run" recognize --body "$dir/pcm" --ctype audio/raw --out "$dir/out.json" --meta "$dir/meta" || rc=$?
      test "$rc" = 4
      bash "$run" recognize --body "$dir/pcm" --ctype audio/raw --rate 16000 --channels 1 --out "$dir/out.json" --meta "$dir/meta"
      jq -e '.text == "hello"' "$dir/out.json" >/dev/null
      jq '.playback.output = "usb"' "$dir/speech.json" > "$dir/play.json.cfg"
      export JANUS_SPEECH_JSON=$dir/play.json.cfg
      exec 8>"$dir/run/lock/playback"
      flock -n 8
      printf '%s\n' '{"text":"hi","output":"playback"}' > "$dir/play.json"
      rc=0
      bash "$run" synthesize --body "$dir/play.json" --ctype application/json --out "$dir/out.wav" --meta "$dir/meta" || rc=$?
      test "$rc" = 5
      echo ok > "$out"
    '';
  speech-cli =
    pkgs.runCommand "speech-cli" {
      nativeBuildInputs = [pkgs.jq pkgs.bash pkgs.coreutils];
    } ''
            set -eu
            dir=$TMPDIR/cli
            mkdir -p "$dir"
            printf '%s\n' '#!/bin/sh' 'printf "%s\n" "$*" > "$JANUS_SPEECH_ARGS"; exit 4' > "$dir/fail"
            chmod +x "$dir/fail"
            printf '%s\n' '#!/bin/sh
      args=$*
      printf "%s\n" "$args" > "$JANUS_SPEECH_ARGS"
      out=
      while [ $# -gt 0 ]; do
        case "$1" in
          --out) out=$2; shift 2 ;;
          *) shift ;;
        esac
      done
      printf hi > "$out"
      exit 0
      ' > "$dir/ok"
            chmod +x "$dir/ok"
            jq -n '{asr:true,tts:true,playback:{output:null}}' > "$dir/speech.json"
            export JANUS_SPEECH_JSON=$dir/speech.json
            export JANUS_SPEECH_ARGS=$dir/args
            cli=${../pkgs/janus-speech.sh}
            export JANUS_SPEECH_RUN=$dir/fail
            rc=0
            printf 'RIFFxxxx' | bash "$cli" asr || rc=$?
            test "$rc" = 4
            rc=0
            bash "$cli" tts hello || rc=$?
            test "$rc" = 4
            export JANUS_SPEECH_RUN=$dir/ok
            got=$(printf 'RIFFxxxx' | bash "$cli" asr)
            test "$got" = hi
            grep -q audio/wav "$dir/args"
            got=$(printf 'xxxx' | bash "$cli" asr)
            test "$got" = hi
            grep -q audio/raw "$dir/args"
            grep -q -- '--rate 16000' "$dir/args"
            grep -q -- '--channels 1' "$dir/args"
            echo ok > "$out"
    '';
  speech-bins = let
    os = mk [
      base
      {
        janus.edge.api.enable = true;
        janus.edge.api.tokenSecret = "edge-api-router";
        janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
        janus.edge.speech.asr.enable = true;
        janus.edge.speech.tts.enable = true;
        janus.edge.speech.tts.voice = "en_US-lessac-medium";
      }
    ];
    json = os.config.environment.etc."janus/speech.json".text;
  in
    pkgs.runCommand "speech-bins" {
      nativeBuildInputs = [pkgs.jq];
    } ''
      json=${lib.escapeShellArg json}
      whisper=$(printf '%s\n' "$json" | jq -r .whisper)
      piper=$(printf '%s\n' "$json" | jq -r .piper)
      test -n "$whisper"
      test -n "$piper"
      test -x "$whisper"
      test -x "$piper"
      "$whisper" --help >/dev/null
      "$piper" --help >/dev/null
      echo ok > "$out"
    '';
  eval-serial-autologin = let
    off = mk [base];
    on = mk [
      base
      {janus.debug.serialAutologin = true;}
    ];
    text = v:
      if builtins.isList v
      then lib.concatStringsSep "\n" v
      else toString v;
    serial = os: text os.config.systemd.services."serial-getty@".serviceConfig.ExecStart;
    dropName = "systemd/system/serial-getty@ttyS0.service.d/autologin.conf";
    drop = on.config.environment.etc.${dropName}.text;
    vtRaw = on.config.systemd.services."getty@".serviceConfig.ExecStart;
    vtScript =
      if builtins.isList vtRaw
      then lib.last vtRaw
      else vtRaw;
    yesNo = v:
      if v
      then "yes"
      else "no";
    vtOnly = mk [
      base
      {
        janus.debug.serialAutologin = true;
        boot.kernelParams = lib.mkForce ["console=tty0"];
      }
    ];
  in
    pkgs.runCommand "eval-serial-autologin" {} ''
      test ${yesNo off.config.janus.debug.serialAutologin} = no
      test ${yesNo on.config.janus.debug.serialAutologin} = yes
      test ${yesNo on.config.services.openssh.settings.PasswordAuthentication} = no
      test ${lib.escapeShellArg on.config.services.openssh.settings.PermitRootLogin} = prohibit-password
      printf '%s\n' ${lib.escapeShellArg (serial off)} > off.txt
      printf '%s\n' ${lib.escapeShellArg (serial on)} > on.txt
      printf '%s\n' ${lib.escapeShellArg drop} > drop.txt
      grep -q agetty off.txt
      if grep -q -- '--autologin' off.txt || grep -q -- '--autologin' on.txt; then
        echo "the serial-getty template logs in" >&2
        exit 1
      fi
      grep -q -- '--autologin root' drop.txt
      grep -q -- '--keep-baud' drop.txt
      grep -q -- '--login-program' drop.txt
      sed -n 's/^ExecStart=//p' drop.txt | sed 's/ --autologin root / /' > restored.txt
      grep -F -x -f restored.txt on.txt
      test ${yesNo (on.config.environment.etc ? "systemd/system/serial-getty@tty0.service.d/autologin.conf")} = no
      if grep -q -- '--autologin' ${vtScript}; then
        echo "virtual console also autologins" >&2
        exit 1
      fi
      echo ${lib.escapeShellArg (lib.concatStringsSep "\n" on.config.warnings)} | grep -q 'janus.debug.serialAutologin is on'
      if echo ${lib.escapeShellArg (lib.concatStringsSep "\n" off.config.warnings)} | grep -q 'janus.debug.serialAutologin is on'; then
        echo "warning without the option" >&2
        exit 1
      fi
      echo ${lib.escapeShellArg (lib.concatStringsSep "\n" vtOnly.config.warnings)} | grep -q 'no serial console='
      test ${yesNo (builtins.hasAttr dropName vtOnly.config.environment.etc)} = no
      echo ok > "$out"
    '';
  eval-debug = let
    off = mk [
      base
      {janus.proxy.enable = true;}
    ];
    on = mk [
      base
      {
        janus.proxy.enable = true;
        janus.debug = {
          initrdShell = true;
          kernelLogLevel = 7;
          tools = true;
          engineLog = true;
        };
      }
    ];
    quiet = mk [
      base
      {janus.debug.kernelLogLevel = 3;}
    ];
    yesNo = v:
      if v
      then "yes"
      else "no";
    names = os: map lib.getName os.config.environment.systemPackages;
    has = name: os: lib.elem name (names os);
    levels = os: lib.filter (p: lib.hasPrefix "loglevel=" p) os.config.boot.kernelParams;
    shown = v:
      if v == null
      then ""
      else if builtins.isList v
      then lib.concatStringsSep " " v
      else toString v;
    failure = os: unit: shown (os.config.boot.initrd.systemd.services.${unit}.unitConfig.OnFailure or null);
    warns = os: lib.concatStringsSep "\n" os.config.warnings;
  in
    pkgs.runCommand "eval-debug" {
      nativeBuildInputs = [pkgs.jq pkgs.janet pkgs.xray];
    } ''
      test ${yesNo off.config.janus.system.journal.persistent} = no
      test ${yesNo off.config.janus.debug.initrdShell} = no
      test ${yesNo off.config.janus.debug.tools} = no
      test ${yesNo off.config.janus.debug.engineLog} = no
      test ${yesNo (lib.elem "f2fs-tools" (map lib.getName off.config.boot.initrd.systemd.initrdBin))} = yes
      test ${lib.escapeShellArg (shown off.config.janus.debug.kernelLogLevel)} = ""
      test ${toString off.config.boot.consoleLogLevel} = 4
      test ${toString (lib.length (levels off))} = 1
      test ${yesNo (lib.elem "loglevel=4" (levels off))} = yes
      test ${yesNo (has "tcpdump" off)} = no
      test ${yesNo (has "ethtool" off)} = no
      test ${yesNo (has "iw" off)} = no
      test ${yesNo (has "conntrack-tools" off)} = no
      test ${yesNo (has "strace" off)} = no
      test ${yesNo off.config.boot.initrd.systemd.emergencyAccess} = no
      test ${lib.escapeShellArg (failure off "janus-state-recover")} = ""
      test ${lib.escapeShellArg (failure off "janus-grow-state")} = ""
      jq -e 'has("logLevel") | not' ${off.config.environment.etc."janus/proxy-model.json".source} >/dev/null
      jq -e '.log.level == "info"' ${off.config.system.build.janusEngineConfig} >/dev/null

      test ${yesNo on.config.janus.debug.initrdShell} = yes
      test ${toString on.config.janus.debug.kernelLogLevel} = 7
      test ${toString on.config.boot.consoleLogLevel} = 7
      test ${toString (lib.length (levels on))} = 1
      test ${yesNo (lib.elem "loglevel=7" (levels on))} = yes
      test ${yesNo (has "tcpdump" on)} = yes
      test ${yesNo (has "ethtool" on)} = yes
      test ${yesNo (has "iw" on)} = yes
      test ${yesNo (has "conntrack-tools" on)} = yes
      test ${yesNo (has "strace" on)} = yes
      test ${yesNo (lib.elem "f2fs-tools" (map lib.getName on.config.boot.initrd.systemd.initrdBin))} = yes
      test ${yesNo on.config.boot.initrd.systemd.shell.enable} = yes
      test ${yesNo on.config.boot.initrd.systemd.emergencyAccess} = no
      test ${lib.escapeShellArg (failure on "janus-state-recover")} = janus-debug-shell.service
      test ${lib.escapeShellArg (failure on "janus-state-fsck-full")} = janus-debug-shell.service
      test ${lib.escapeShellArg (failure on "janus-grow-state")} = ""
      test ${lib.escapeShellArg on.config.boot.initrd.systemd.services.janus-state-recover.unitConfig.OnFailureJobMode} = replace-irreversibly
      test ${lib.escapeShellArg on.config.boot.initrd.systemd.services.janus-debug-shell.unitConfig.ConditionPathExists} = /run/janus/state-check-failed
      test ${lib.escapeShellArg on.config.boot.initrd.systemd.services.janus-debug-shell.serviceConfig.ExecStart} = /bin/sh
      test ${yesNo (on.config.boot.initrd.systemd.contents ? "/etc/systemd/system/initrd.target.d/janus-debug.conf")} = yes
      test ${yesNo (off.config.boot.initrd.systemd.contents ? "/etc/systemd/system/initrd.target.d/janus-debug.conf")} = no
      test ${toString quiet.config.boot.consoleLogLevel} = 3
      if echo ${lib.escapeShellArg (lib.concatStringsSep "\n" quiet.config.warnings)} | grep -q 'janus.debug.kernelLogLevel is 3'; then
        echo "a quieter loglevel warns" >&2
        exit 1
      fi
      check_stamp() {
        awk '
          /mark_check\(\)/ { next }
          /(^|[[:space:]])mark_check$/ { marked = 1; next }
          /^[[:space:]]*fsck\.f2fs / { if (!marked) bad = 1; marked = 0; next }
          /not a block device/ || /did not return/ { msg = 1; next }
          /clear_check/ { if (msg) cleared++; msg = 0; next }
          { if (msg) bad = 1; msg = 0 }
          END { if (bad || cleared < 1) exit 1 }
        ' || return 1
      }
      check_stamp <<'EOF'
      ${on.config.boot.initrd.systemd.services.janus-state-recover.script}
      EOF
      check_stamp <<'EOF'
      ${on.config.boot.initrd.systemd.services.janus-state-fsck-full.script}
      EOF
      awk '
        /clear_check\(\)/ { next }
        /(^|[[:space:]])clear_check$/ { if (prev == "resize") ok = 1; prev = "clear"; next }
        /resize\.f2fs/ { if (prev == "clear") bad = 1; prev = "resize"; next }
        { prev = "" }
        END { if (bad || !ok) exit 1 }
      ' <<'EOF'
      ${on.config.boot.initrd.systemd.services.janus-state-recover.script}
      EOF
      awk '
        /probe_rw\(\)/ { fn = 1 }
        fn && /mark_check\(\)/ { next }
        fn && /(^|[[:space:]])mark_check$/ { marked = 1 }
        fn && /stayed mounted/ { if (!marked) bad = 1; seen = 1 }
        END { if (bad || !seen) exit 1 }
      ' <<'EOF'
      ${on.config.boot.initrd.systemd.services.janus-state-fsck-full.script}
      EOF
      jq -e '.logLevel == "debug"' ${on.config.environment.etc."janus/proxy-model.json".source} >/dev/null
      jq -e '.log.level == "debug"' ${on.config.system.build.janusEngineConfig} >/dev/null
      printf '%s\n' '[]' > nodes.json
      mkdir -p janet
      cp ${../janet}/janus.janet ${../janet}/labels.janet janet/
      janet janet/janus.janet render \
        --model ${on.config.environment.etc."janus/proxy-model.json".source} \
        --nodes nodes.json \
        --engine xray \
        --output xray.json
      jq -e '.log.loglevel == "debug"' xray.json >/dev/null
      xray run -test -c xray.json
      echo ${lib.escapeShellArg (warns on)} | grep -q 'janus.debug.initrdShell is on'
      echo ${lib.escapeShellArg (warns on)} | grep -q 'janus.debug.kernelLogLevel is 7'
      echo ${lib.escapeShellArg (warns on)} | grep -q 'janus.debug.tools is on'
      echo ${lib.escapeShellArg (warns on)} | grep -q 'janus.debug.engineLog is on'
      if echo ${lib.escapeShellArg (warns off)} | grep -q 'janus.debug.initrdShell is on'; then
        echo "initrd shell warns while off" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-closed-fail-log = let
    lan = {
      janus.network.lans.lan = {
        members = ["lan"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.proxy.enable = true;
    };
    off = mk [base lan];
    on = mk [
      base
      lan
      {janus.debug.closedFailLog = true;}
    ];
    xray = mk [
      base
      lan
      {
        janus.proxy.engine = "xray";
        janus.debug.closedFailLog = true;
      }
    ];
    yesNo = v:
      if v
      then "yes"
      else "no";
    table = os: os.config.networking.nftables.tables.janus_closed_log.content or "";
  in
    pkgs.runCommand "eval-closed-fail-log" {} ''
      test ${yesNo (off.config.networking.nftables.tables ? janus_closed_log)} = no
      printf '%s\n' ${lib.escapeShellArg (table on)} > sing.txt
      grep -q 'fib daddr . mark type blackhole' sing.txt
      grep -q 'log prefix "janus closed-fail "' sing.txt
      if grep -q 'dev janus-closed' ${../pkgs/janus-engine.sh}; then
        echo "the closed route is no longer a blackhole" >&2
        exit 1
      fi
      grep -q 'blackhole default table 2022' ${../pkgs/janus-engine.sh}
      grep -q 'nft delete table inet janus_closed_log' ${../pkgs/janus-engine.sh}
      grep -q 'systemctl is-active --quiet janus-engine' ${../pkgs/janus-engine.sh}
      grep -q 'JANUS_CLOSED_LOG=1' ${on.config.environment.etc."janus/bin/janus-proxy".source}
      grep -q 'JANUS_CLOSED_LOG=0' ${off.config.environment.etc."janus/bin/janus-proxy".source}
      printf '%s\n' ${lib.escapeShellArg xray.config.environment.etc."janus/closed-fail-log.nft".text} > xray.txt
      grep -q 'priority -100' xray.txt
      grep -q 'meta mark 0x00004a02' xray.txt
      grep -q 'th dport != 53' xray.txt
      grep -q 'log prefix "janus closed-fail "' xray.txt
      if grep -q 'dport 12345' xray.txt || grep -q tproxy xray.txt; then
        echo "the xray log rule matches the tproxy port" >&2
        exit 1
      fi
      echo ${lib.escapeShellArg (lib.concatStringsSep "\n" on.config.warnings)} | grep -q 'janus.debug.closedFailLog is on'
      echo ok > "$out"
    '';
  eval-debug-loglevel = fail "eval-debug-loglevel" [
    base
    {janus.debug.kernelLogLevel = 8;}
  ];
  eval-debug-journal = fail "eval-debug-journal" [
    base
    {janus.debug.journal.persistent = true;}
  ];
  eval-debug-firewall = fail "eval-debug-firewall" [
    base
    {janus.debug.firewallTrace = true;}
  ];
  eval-probe-workers = let
    def = mk [
      base
      {janus.proxy.enable = true;}
    ];
    low = mk [
      base
      {
        janus.proxy.enable = true;
        janus.proxy.probe.workers = 4;
      }
    ];
    model = os: os.config.environment.etc."janus/proxy-model.json".source;
    script = os: os.config.environment.etc."janus/bin/janus-proxy".source;
  in
    pkgs.runCommand "eval-probe-workers" {
      nativeBuildInputs = [pkgs.jq];
    } ''
      jq -e '.probeWorkers == 16' ${model def} >/dev/null
      jq -e '.probeWorkers == 4' ${model low} >/dev/null
      grep -q 'JANUS_CURL=' ${script def}
      echo ok > "$out"
    '';
  eval-probe-workers-zero = fail "eval-probe-workers-zero" [
    base
    {
      janus.proxy.enable = true;
      janus.proxy.probe.workers = 0;
    }
  ];
  eval-probe-workers-high = fail "eval-probe-workers-high" [
    base
    {
      janus.proxy.enable = true;
      janus.proxy.probe.workers = 65;
    }
  ];
  # T-0053. networkd can drop the 0x4a01 lookup before tun-up. closed
  # must put that rule back, then point table 2022 at tun0. open still
  # removes it on the way down. xray never installs it. T-0137. Mark
  # 0x4a02 is one rule per bridge, and the unscoped add stays absent.
  # xray restores that rule on tun-up when plaintext DNS is off.
  eval-tun-fwmark =
    pkgs.runCommand "eval-tun-fwmark" {
      nativeBuildInputs = [pkgs.bash pkgs.coreutils pkgs.gnused pkgs.gawk pkgs.gnugrep];
    } ''
      set -eu
      set -o pipefail
      root=$TMPDIR/tun
      mkdir -p "$root/bin" "$root/sys/class/net/tun0"
      printf '%s\n' '0x1003' > "$root/sys/class/net/tun0/flags"
      cat > "$root/bin/ip" << 'EOF'
      #!/bin/sh
      printf '%s\n' "$*" >> "$IP_LOG"
      exit 0
      EOF
      chmod +x "$root/bin/ip"
      export PATH="$root/bin:$PATH"
      export IP_LOG=$root/ip.log
      sed -e "s|/sys/class/net/tun0|$root/sys/class/net/tun0|g" ${../pkgs/janus-engine.sh} > "$root/janus-engine.sh"
      run() {
        : > "$IP_LOG"
        bash -eu -o pipefail "$root/janus-engine.sh" "$1"
      }
      line_before() {
        awk -v early="$1" -v late="$2" '
          $0 == early { if (!e) e = NR }
          $0 == late { if (!l) l = NR }
          END { if (!e || !l || e > l) exit 1 }
        ' "$IP_LOG"
      }
      absent() {
        if grep -q -F -e "$1" "$IP_LOG"; then
          echo "unexpected: $1" >&2
          cat "$IP_LOG" >&2
          exit 1
        fi
      }
      present() {
        if ! grep -qx -F -e "$1" "$IP_LOG"; then
          echo "missing: $1" >&2
          cat "$IP_LOG" >&2
          exit 1
        fi
      }
      export JANUS_SCRIPT=unused JANUS_CLOSED_LOG=0 JANUS_EGRESS_TABLE=
      export JANUS_ENGINE=sing-box JANUS_FAIL_MODE=closed JANUS_INTERCEPT=1 JANUS_DNS_TPROXY=1
      export JANUS_TPROXY_IIF=br-lan
      run tun-up
      present 'rule del fwmark 0x4a02 iif br-lan lookup 2023 priority 109'
      present '-6 rule del fwmark 0x4a02 iif br-lan lookup 2023 priority 109'
      present 'rule del fwmark 0x4a02 lookup 2023 priority 109'
      present '-6 rule del fwmark 0x4a02 lookup 2023 priority 109'
      line_before 'rule del fwmark 0x4a02 iif br-lan lookup 2023 priority 109' 'rule del fwmark 0x4a02 lookup 2023 priority 109'
      line_before 'rule del fwmark 0x4a02 lookup 2023 priority 109' 'rule add fwmark 0x4a02 iif br-lan lookup 2023 priority 109'
      present 'rule add fwmark 0x4a02 iif br-lan lookup 2023 priority 109'
      present '-6 rule add fwmark 0x4a02 iif br-lan lookup 2023 priority 109'
      absent 'rule add fwmark 0x4a02 lookup 2023 priority 109'
      absent '-6 rule add fwmark 0x4a02 lookup 2023 priority 109'
      present 'rule add fwmark 0x4a01 lookup 2022 priority 110'
      present '-6 rule add fwmark 0x4a01 lookup 2022 priority 110'
      present 'route replace default dev tun0 table 2022'
      present '-6 route replace default dev tun0 table 2022'
      line_before 'rule add fwmark 0x4a01 lookup 2022 priority 110' 'route replace default dev tun0 table 2022'
      line_before '-6 rule add fwmark 0x4a01 lookup 2022 priority 110' '-6 route replace default dev tun0 table 2022'
      absent blackhole
      export JANUS_EGRESS_TABLE=2024
      run tun-up
      present 'rule add fwmark 0x4a lookup 2024 priority 100'
      line_before 'rule add fwmark 0x4a lookup 2024 priority 100' 'route replace default dev tun0 table 2022'
      export JANUS_EGRESS_TABLE=
      export JANUS_DNS_TPROXY=0
      run tun-up
      present 'rule add fwmark 0x4a01 lookup 2022 priority 110'
      present '-6 rule add fwmark 0x4a01 lookup 2022 priority 110'
      absent 'fwmark 0x4a02'
      export JANUS_FAIL_MODE=open JANUS_DNS_TPROXY=1
      run tun-up
      present 'rule add fwmark 0x4a01 lookup 2022 priority 110'
      present 'route replace default dev tun0 table 2022'
      absent blackhole
      run tun-down
      present 'rule del fwmark 0x4a01 lookup 2022 priority 110'
      present '-6 rule del fwmark 0x4a01 lookup 2022 priority 110'
      present 'route del default table 2022'
      present '-6 route del default table 2022'
      absent blackhole
      if grep -qx -F -e 'rule add fwmark 0x4a01 lookup 2022 priority 110' "$IP_LOG"; then
        echo "open tun-down installed the lookup rule" >&2
        exit 1
      fi
      export JANUS_FAIL_MODE=closed
      run tun-down
      present 'route replace blackhole default table 2022'
      present '-6 route replace blackhole default table 2022'
      absent '0x4a01'
      absent 'dev tun0'
      run intercept-up
      present 'rule add fwmark 0x4a01 lookup 2022 priority 110'
      present '-6 rule add fwmark 0x4a01 lookup 2022 priority 110'
      present 'route replace blackhole default table 2022'
      line_before 'rule add fwmark 0x4a01 lookup 2022 priority 110' 'route replace blackhole default table 2022'
      absent 'dev tun0'
      export JANUS_FAIL_MODE=open
      run intercept-up
      present 'rule add fwmark 0x4a01 lookup 2022 priority 110'
      absent blackhole
      export JANUS_INTERCEPT=0 JANUS_FAIL_MODE=closed
      run tun-up
      absent '0x4a01'
      present 'rule add fwmark 0x4a02 iif br-lan lookup 2023 priority 109'
      absent 'rule add fwmark 0x4a02 lookup 2023 priority 109'
      run tun-down
      if [ -s "$IP_LOG" ]; then
        echo "tun-down changed routes with intercept off" >&2
        cat "$IP_LOG" >&2
        exit 1
      fi
      export JANUS_ENGINE=xray JANUS_INTERCEPT=1 JANUS_FAIL_MODE=closed
      run tun-up
      absent '0x4a01'
      absent 'table 2022'
      present 'rule add fwmark 0x4a02 iif br-lan lookup 2023 priority 109'
      absent 'rule add fwmark 0x4a02 lookup 2023 priority 109'
      export JANUS_FAIL_MODE=open
      run tun-up
      absent '0x4a01'
      run tun-down
      absent '0x4a01'
      absent blackhole
      export JANUS_ENGINE=sing-box JANUS_DNS_TPROXY=1 JANUS_INTERCEPT=1 JANUS_FAIL_MODE=closed
      export JANUS_TPROXY_IIF='br-guest br-home'
      run tun-up
      present 'rule add fwmark 0x4a02 iif br-guest lookup 2023 priority 109'
      present 'rule add fwmark 0x4a02 iif br-home lookup 2023 priority 109'
      present '-6 rule add fwmark 0x4a02 iif br-guest lookup 2023 priority 109'
      present '-6 rule add fwmark 0x4a02 iif br-home lookup 2023 priority 109'
      line_before 'rule del fwmark 0x4a02 iif br-home lookup 2023 priority 109' 'rule del fwmark 0x4a02 lookup 2023 priority 109'
      line_before 'rule del fwmark 0x4a02 lookup 2023 priority 109' 'rule add fwmark 0x4a02 iif br-guest lookup 2023 priority 109'
      absent 'rule add fwmark 0x4a02 lookup 2023 priority 109'
      absent 'rule add fwmark 0x4a02 iif br-lan lookup 2023 priority 109'
      export JANUS_ENGINE=xray JANUS_DNS_TPROXY=0 JANUS_INTERCEPT=1 JANUS_FAIL_MODE=closed
      export JANUS_TPROXY_IIF=br-lan
      run tun-up
      present 'rule add fwmark 0x4a02 iif br-lan lookup 2023 priority 109'
      present '-6 rule add fwmark 0x4a02 iif br-lan lookup 2023 priority 109'
      absent 'rule add fwmark 0x4a02 lookup 2023 priority 109'
      absent '0x4a01'
      # T-0193. The directory exists before IFF_UP. The route waits for
      # bit 0 of flags. A clear bit fails before the route is installed.
      export JANUS_ENGINE=sing-box JANUS_DNS_TPROXY=1 JANUS_INTERCEPT=1 JANUS_FAIL_MODE=closed
      export JANUS_TPROXY_IIF=br-lan
      printf '%s\n' '0x1002' > "$root/sys/class/net/tun0/flags"
      : > "$IP_LOG"
      if bash -eu -o pipefail "$root/janus-engine.sh" tun-up >"$root/up.out" 2>"$root/up.err"; then
        echo "tun0 without IFF_UP installed the route" >&2
        exit 1
      fi
      grep -q 'tun0 did not come up' "$root/up.err"
      if grep -qx -F -e 'route replace default dev tun0 table 2022' "$IP_LOG"; then
        echo "route installed before IFF_UP" >&2
        exit 1
      fi
      rm -rf "$root/sys/class/net/tun0"
      if bash -eu -o pipefail "$root/janus-engine.sh" tun-up >"$root/missing.out" 2>"$root/missing.err"; then
        echo "missing tun0 was accepted" >&2
        exit 1
      fi
      grep -q 'tun0 did not appear' "$root/missing.err"
      echo ok > "$out"
    '';
  # T-0137. Plaintext DNS names every LAN bridge for both engines,
  # including a bypass LAN while the engine is xray. Xray without that
  # path names the proxied bridges. sing-box without plaintext DNS names none.
  eval-tproxy-iif = let
    lans = {
      janus.network.vlans.guest-vlan = {
        port = "lan";
        id = 20;
      };
      janus.network.lans.home = {
        members = ["lan"];
        address = "192.168.10.1";
        prefixLength = 24;
      };
      janus.network.lans.guest = {
        members = ["lan.20"];
        address = "192.168.20.1";
        prefixLength = 24;
        proxy.mode = "bypass";
      };
      janus.proxy.enable = true;
    };
    script = os: os.config.environment.etc."janus/bin/janus-proxy".source;
    dns = mk [base lans];
    xray = mk [
      base
      lans
      {
        janus.proxy.engine = "xray";
        janus.dns.interceptPlaintext = false;
      }
    ];
    # Issue 60: xray, plaintext DNS on, one proxied LAN and one bypass LAN.
    xrayDns = mk [
      base
      lans
      {janus.proxy.engine = "xray";}
    ];
    nodns = mk [
      base
      lans
      {janus.dns.interceptPlaintext = false;}
    ];
    line = s: lib.escapeShellArg s;
    iif = names: "JANUS_TPROXY_IIF=${lib.escapeShellArg names}";
  in
    pkgs.runCommand "eval-tproxy-iif" {} ''
      grep -qx -F -e ${line (iif "br-guest br-home")} ${script dns}
      grep -qx -F -e ${line "JANUS_DNS_TPROXY=1"} ${script dns}
      if ! grep -qx -F -e ${line (iif "br-guest br-home")} ${script xrayDns}; then
        echo "xray with plaintext DNS dropped the bypass bridge" >&2
        exit 1
      fi
      grep -qx -F -e ${line "JANUS_DNS_TPROXY=1"} ${script xrayDns}
      grep -qx -F -e ${line (iif "br-home")} ${script xray}
      if grep -qx -F -e ${line (iif "br-guest br-home")} ${script xray}; then
        echo "xray without plaintext DNS names the bypass bridge" >&2
        exit 1
      fi
      grep -qx -F -e ${line (iif "")} ${script nodns}
      grep -qx -F -e ${line "JANUS_DNS_TPROXY=0"} ${script nodns}
      if grep -q 'ip rule add fwmark 0x4a02 lookup 2023 priority 109' ${../pkgs/janus-engine.sh}; then
        echo "tproxy_route still adds the unscoped rule" >&2
        exit 1
      fi
      echo ok > "$out"
    '';

  eval-heartbeat-rpi1 = fail "eval-heartbeat-rpi1" [
    {
      janus.hardware.board = "rpi1";
      janus.access.ssh.authorizedKeys = [key];
      janus.hardware.heartbeat.enable = true;
    }
  ];
  eval-heartbeat-yanyu = fail "eval-heartbeat-yanyu" [
    {
      janus.hardware.board = "yanyu-stx-r19f";
      janus.access.ssh.authorizedKeys = [key];
      janus.hardware.heartbeat.enable = true;
    }
  ];
  eval-heartbeat-nanopi = fail "eval-heartbeat-nanopi" [
    {
      janus.hardware.board = "nanopi-r4s";
      janus.access.ssh.authorizedKeys = [key];
      janus.hardware.heartbeat.enable = true;
    }
  ];
  eval-heartbeat-vm = fail "eval-heartbeat-vm" [
    {
      janus.hardware.board = "x86_64-test";
      janus.access.ssh.authorizedKeys = [key];
      janus.hardware.heartbeat.enable = true;
    }
  ];
  eval-heartbeat-pin = fail "eval-heartbeat-pin" [
    {
      janus.hardware.board = "rpi4";
      janus.access.ssh.authorizedKeys = [key];
      janus.hardware.heartbeat.enable = true;
      janus.hardware.heartbeat.pin = 8;
    }
  ];
  eval-heartbeat-potato-cec = fail "eval-heartbeat-potato-cec" [
    {
      janus.hardware.board = "le-potato";
      janus.access.ssh.authorizedKeys = [key];
      janus.hardware.heartbeat.enable = true;
      janus.hardware.heartbeat.pin = 11;
    }
  ];
  eval-heartbeat = let
    rpi4 = mk [
      {
        janus.hardware.board = "rpi4";
        janus.access.ssh.authorizedKeys = [key];
        janus.hardware.heartbeat.enable = true;
      }
    ];
    rpi4off = mk [
      {
        janus.hardware.board = "rpi4";
        janus.access.ssh.authorizedKeys = [key];
      }
    ];
    zero = mk [
      {
        janus.hardware.board = "rpi-zero-2w";
        janus.access.ssh.authorizedKeys = [key];
        janus.hardware.heartbeat.enable = true;
        janus.hardware.peripherals.panel = {
          class = "hmi";
          hmi.profile = "waveshare-1.3-oled-hat";
        };
      }
    ];
    rpi2 = mk [
      {
        janus.hardware.board = "rpi2";
        janus.access.ssh.authorizedKeys = [key];
        janus.hardware.heartbeat.enable = true;
        janus.hardware.heartbeat.pin = 12;
      }
    ];
    rpi2pin7 = mk [
      {
        janus.hardware.board = "rpi2";
        janus.access.ssh.authorizedKeys = [key];
        janus.hardware.heartbeat.enable = true;
      }
    ];
    rock = mk [
      {
        janus.hardware.board = "rockpi-4c";
        janus.access.ssh.authorizedKeys = [key];
        janus.hardware.heartbeat.enable = true;
      }
    ];
    potato = mk [
      {
        janus.hardware.board = "le-potato";
        janus.access.ssh.authorizedKeys = [key];
        janus.hardware.heartbeat.enable = true;
        janus.hardware.heartbeat.pin = 16;
      }
    ];
    potatoOff = mk [
      {
        janus.hardware.board = "le-potato";
        janus.access.ssh.authorizedKeys = [key];
        janus.hardware.heartbeat.pin = 11;
      }
    ];
    vf2 = mk [
      {
        janus.hardware.board = "visionfive2";
        janus.access.ssh.authorizedKeys = [key];
        janus.hardware.heartbeat.enable = true;
        janus.hardware.heartbeat.pin = 12;
      }
    ];
    vf2off = mk [
      {
        janus.hardware.board = "visionfive2";
        janus.access.ssh.authorizedKeys = [key];
      }
    ];
    vim13 = mk [
      {
        janus.hardware.board = "khadas-vim1";
        janus.access.ssh.authorizedKeys = [key];
        janus.hardware.heartbeat.enable = true;
        janus.hardware.heartbeat.pin = 13;
      }
    ];
    vim15 = mk [
      {
        janus.hardware.board = "khadas-vim1";
        janus.access.ssh.authorizedKeys = [key];
        janus.hardware.heartbeat.enable = true;
        janus.hardware.heartbeat.pin = 15;
      }
    ];
    plain = value: builtins.unsafeDiscardStringContext value;
    ledPatch = os:
      lib.findFirst (p: p.name == "janus-heartbeat-led") (throw "missing heartbeat patch") os.config.boot.kernelPatches;
  in
    pkgs.runCommand "eval-heartbeat" {
      nativeBuildInputs = [pkgs.dtc];
    } ''
      test ${toString rpi4.config.janus.hardware.heartbeat.pin} = 7
      test ${toString potatoOff.config.janus.hardware.heartbeat.pin} = 11
      test ${
        if potatoOff.config.janus.hardware.heartbeat.enable
        then "yes"
        else "no"
      } = no
      test ${
        if (lib.findFirst (p: p.name == "janus-heartbeat-led") null rpi4off.config.boot.kernelPatches) == null
        then "yes"
        else "no"
      } = yes
      test ${(ledPatch rpi4).structuredExtraConfig.LEDS_TRIGGER_HEARTBEAT.tristate} = y
      test ${(ledPatch rpi4).structuredExtraConfig.LEDS_GPIO.tristate} = y

      write_boot() {
        printf '%s\n' "$1" > "$2"
      }
      write_boot ${lib.escapeShellArg (plain rpi4.config.system.build.janusBoardImage.bootExtra)} rpi4.boot
      write_boot ${lib.escapeShellArg (plain rpi4off.config.system.build.janusBoardImage.bootExtra)} rpi4-off.boot
      write_boot ${lib.escapeShellArg (plain vf2.config.system.build.janusBoardImage.bootExtra)} vf2.boot
      write_boot ${lib.escapeShellArg (plain vf2off.config.system.build.janusBoardImage.bootExtra)} vf2-off.boot
      grep -q 'dtoverlay=janus-heartbeat' rpi4.boot
      grep -q 'overlays/janus-heartbeat.dtbo' rpi4.boot
      if grep -q 'janus-heartbeat' rpi4-off.boot; then
        echo "heartbeat overlay is installed while the switch is off" >&2
        exit 1
      fi
      grep -q -- '-o starfive/jh7110-starfive-visionfive-2-v1.2a.dtb' vf2.boot
      grep -q -- '-o starfive/jh7110-starfive-visionfive-2-v1.3b.dtb' vf2.boot
      grep -q 'FDTDIR /' vf2.boot
      if grep -q 'mv v1.2a.dtb' vf2.boot; then
        echo "heartbeat overlay replaces the FAT-root DTB U-Boot does not boot" >&2
        exit 1
      fi
      if grep -q 'FDTDIR /' vf2-off.boot || grep -q fdtoverlay vf2-off.boot; then
        echo "VisionFive 2 names a DTB while the heartbeat switch is off" >&2
        exit 1
      fi

      printf '%s\n' ${lib.escapeShellArg (plain rpi4.config.system.build.janusHeartbeatDts)} > rpi4.dts
      printf '%s\n' ${lib.escapeShellArg (plain zero.config.system.build.janusHeartbeatDts)} > zero.dts
      printf '%s\n' ${lib.escapeShellArg (plain zero.config.system.build.janusSpiDts)} > spi.dts
      printf '%s\n' ${lib.escapeShellArg (plain rpi2.config.system.build.janusHeartbeatDts)} > rpi2.dts
      printf '%s\n' ${lib.escapeShellArg (plain rpi2pin7.config.system.build.janusHeartbeatDts)} > rpi2-pin7.dts
      printf '%s\n' ${lib.escapeShellArg (plain rock.config.system.build.janusHeartbeatDts)} > rock.dts
      printf '%s\n' ${lib.escapeShellArg (plain potato.config.system.build.janusHeartbeatDts)} > potato.dts
      printf '%s\n' ${lib.escapeShellArg (plain vf2.config.system.build.janusHeartbeatDts)} > vf2.dts
      printf '%s\n' ${lib.escapeShellArg (plain vim13.config.system.build.janusHeartbeatDts)} > vim13.dts
      printf '%s\n' ${lib.escapeShellArg (plain vim15.config.system.build.janusHeartbeatDts)} > vim15.dts

      grep -q 'gpios = <&gpio 4 0>;' rpi4.dts
      if grep -q 'pinctrl-0' rpi4.dts; then
        echo "Pi 4 heartbeat overlay rewrites the GPIO controller pinctrl" >&2
        exit 1
      fi
      grep -q 'pinctrl-0 = <&gpioout>;' zero.dts
      grep -q 'gpios = <&gpio 4 0>;' zero.dts
      grep -q 'pinctrl-0 = <&gpioout &alt0>;' rpi2.dts
      grep -q 'gpios = <&gpio 18 0>;' rpi2.dts
      grep -q 'pinctrl-0 = <&gpioout &i2s_alt0>;' rpi2-pin7.dts
      grep -q 'gpios = <&gpio 4 0>;' rpi2-pin7.dts
      grep -q 'gpios = <&gpio2 11 0>;' rock.dts
      grep -q 'gpios = <&gpio 93 0>;' potato.dts
      grep -q 'gpios = <&sysgpio 38 0>;' vf2.dts
      grep -q 'gpios = <&gpio 20 0>;' vim13.dts
      if grep -q 'uart_AO_B' vim13.dts; then
        echo "VIM1 pin 13 disables the UART" >&2
        exit 1
      fi
      grep -q 'target = <&uart_AO_B>;' vim15.dts
      grep -q 'status = "disabled";' vim15.dts
      grep -q 'gpios = <&gpio_ao 5 0>;' vim15.dts
      grep -q 'linux,default-trigger = "heartbeat"' rock.dts

      dtc -@ -I dts -O dtb -o zero.dtbo zero.dts
      dtc -@ -I dts -O dtb -o spi.dtbo spi.dts
      cat > base.dts << 'ENDDTS'
      /dts-v1/;
      / {
          compatible = "raspberrypi,model-zero-2-w", "brcm,bcm2837";
          soc {
              gpio: gpio@7e200000 {
                  #gpio-cells = <2>;
                  gpio-controller;
                  pinctrl-names = "default";
                  pinctrl-0 = <&gpioout &alt0>;
                  gpioout: gpioout {
                      brcm,pins = <6>;
                      brcm,function = <1>;
                  };
                  alt0: alt0 {
                      brcm,pins = <4 5 7 8 9 10 11>;
                      brcm,function = <4>;
                  };
                  spi0_gpio7: spi0-gpio7 {
                      brcm,pins = <7 8 9 10 11>;
                      brcm,function = <4>;
                  };
              };
              spi: spi@7e204000 {
                  status = "disabled";
              };
          };
          aliases {
          };
      };
      ENDDTS
      dtc -@ -I dts -O dtb -o base.dtb base.dts
      fdtoverlay -i base.dtb -o with-spi.dtb spi.dtbo
      fdtoverlay -i with-spi.dtb -o merged.dtb zero.dtbo
      dtc -I dtb -O dts -o merged.dts merged.dtb
      node_of() {
        awk -v node="$1" '
          index($0, node " {") || index($0, node "{") {
            grab = 1
            depth = 0
          }
          grab {
            print
            line = $0
            opens = gsub(/\{/, "{", line)
            closes = gsub(/\}/, "}", line)
            depth += opens - closes
            if (depth <= 0) grab = 0
          }
        ' merged.dts
      }
      node_of "gpio@7e200000" > gpio.dts
      pinctrl=$(sed -n 's/.*pinctrl-0 = <\(.*\)>;/\1/p' gpio.dts | head -n 1)
      cells=$(printf '%s\n' "$pinctrl" | wc -w)
      test "$cells" = 1
      grep -q 'linux,default-trigger = "heartbeat"' merged.dts
      grep -q 'status = "okay"' merged.dts

      dtc -@ -I dts -O dtb -o rock.dtbo rock.dts
      cat > rock-base.dts << 'ENDDTS'
      /dts-v1/;
      / {
          compatible = "radxa,rockpi4c", "radxa,rockpi4", "rockchip,rk3399";
          gpio2: gpio@ff790000 {
              #gpio-cells = <2>;
              gpio-controller;
          };
      };
      ENDDTS
      dtc -@ -I dts -O dtb -o rock-base.dtb rock-base.dts
      fdtoverlay -i rock-base.dtb -o rock-merged.dtb rock.dtbo
      dtc -I dtb -O dts -o rock-merged.dts rock-merged.dtb
      grep -q 'linux,default-trigger = "heartbeat"' rock-merged.dts
      echo ok > "$out"
    '';
  # Bestv R3300-L and Jiesai S65. One eth0, untagged DHCP WAN, and SSH.
  # p212 FIP at sector 1, p212 device tree, 7456 MiB. No RAM or CMA size.
  # FR-STB-007, D-0088.
  eval-amlogic-tv = let
    one = board: extra:
      mk [
        {
          janus.hardware.board = board;
          janus.access.ssh.authorizedKeys = [key];
          janus.network.wans.uplink = {
            uplink = "eth0";
            mode = "dhcp";
            role = "default";
          };
        }
        extra
      ];
    matched = board:
      mk [
        {
          janus.hardware.board = board;
          janus.access.ssh.authorizedKeys = [key];
          janus.system.kernelProfile = "matched";
        }
      ];
    patchOf = os:
      lib.findFirst (p: p.name == "janus-kernel-matched") (throw "missing matched kernel patch") os.config.boot.kernelPatches;
    tri = v:
      if v ? content
      then v.content.tristate or ""
      else v.tristate or "";
    sym = os: name: tri (patchOf os).structuredExtraConfig.${name};
    boards = ["bestv-r3300-l" "jiesai-s65"];
    script =
      lib.concatMapStrings (board: let
        os = one board {};
        kern = matched board;
        wan = os.config.systemd.network.networks."40-wan-uplink";
        listed = lib.concatStringsSep " " os.config.boot.initrd.availableKernelModules;
        params = lib.concatStringsSep " " os.config.boot.kernelParams;
        modules = lib.concatStringsSep " " os.config.boot.kernelModules;
        image = os.config.system.build.janusBoardImage;
      in ''
        echo ${lib.escapeShellArg board}
        echo ${lib.escapeShellArg os.config.system.build.toplevel.name}
        echo ${lib.escapeShellArg os.config.system.build.toplevel.type}
        test ${
          if os.config.janus.network.ports.eth0.device == null
          then "yes"
          else "no"
        } = yes
        test ${lib.escapeShellArg wan.matchConfig.Name} = eth0
        test ${lib.escapeShellArg wan.networkConfig.DHCP} = ipv4
        test ${
          if os.config.services.openssh.enable
          then "yes"
          else "no"
        } = yes
        test ${
          if os.config.services.openssh.settings.PasswordAuthentication == false
          then "yes"
          else "no"
        } = yes
        test ${lib.escapeShellArg (lib.concatStringsSep "," os.config.janus.access.ssh.zones)} = lan,mgmt
        test ${lib.escapeShellArg (image.dtbName or "")} = meson-gxl-s905x-p212.dtb
        printf '%s\n' ${lib.escapeShellArg (builtins.unsafeDiscardStringContext (toString image.dtbSource))} | grep -q /dtbs/amlogic/meson-gxl-s905x-p212.dtb
        fw=${lib.escapeShellArg (builtins.unsafeDiscardStringContext (image.firmwareInstall or ""))}
        printf '%s\n' "$fw" | grep -q u-boot.gxl.sd.bin
        printf '%s\n' "$fw" | grep -q p212_defconfig
        printf '%s\n' "$fw" | grep -q 'skip=1 seek=1'
        printf '%s\n' "$fw" | grep -q 'count=444'
        if printf '%s\n' "$fw" | grep -q libretech; then
          echo ${lib.escapeShellArg "${board} installs the Le Potato FIP"} >&2
          exit 1
        fi
        if printf '%s\n' "$fw" | grep -q lepotato; then
          echo ${lib.escapeShellArg "${board} installs the lepotato FIP inputs"} >&2
          exit 1
        fi
        test ${
          if image.amlogicSd or false
          then "yes"
          else "no"
        } = yes
        edit=${lib.escapeShellArg (builtins.unsafeDiscardStringContext (image.bootExtra or ""))}
        printf '%s\n' "$edit" | grep -q mmc-hs200-1_8v
        printf '%s\n' "$edit" | grep -q mmc-ddr-1_8v
        printf '%s\n' "$edit" | grep -q 50000000
        printf '%s\n' "$edit" | grep -q 1800000
        if printf '%s\n' "$edit" | grep -q 3300000; then
          echo "p212 tree pins VDDIO_BOOT at 3.3 V" >&2
          exit 1
        fi
        printf '%s\n' "$edit" | grep -q /reserved-memory/linux,cma
        test ${toString os.config.janus.storage.firmwareOffsetMiB} = 3
        test ${toString (image.emmcLimitMiB or 0)} = 7456
        printf '%s\n' ${lib.escapeShellArg params} | grep -qw net.ifnames=0
        printf '%s\n' ${lib.escapeShellArg params} | grep -qw console=ttyAML0,115200n8
        printf '%s\n' ${lib.escapeShellArg params} | grep -qw gpt
        if printf '%s\n' ${lib.escapeShellArg params} | grep -Eq '(^|[^A-Za-z])(cma|mem)='; then
          echo ${lib.escapeShellArg "${board} sets a RAM or CMA size"} >&2
          exit 1
        fi
        printf '%s\n' ${lib.escapeShellArg listed} | grep -qw mmc_block
        if printf '%s\n' ${lib.escapeShellArg listed} | grep -qw meson-gx-mmc; then
          echo ${lib.escapeShellArg "${board} initrd lists meson-gx-mmc"} >&2
          exit 1
        fi
        if printf '%s\n' ${lib.escapeShellArg modules} | grep -q rtl8189; then
          echo ${lib.escapeShellArg "${board} loads rtl8189"} >&2
          exit 1
        fi
        test ${lib.escapeShellArg (sym kern "DWMAC_MESON")} = m
        test ${lib.escapeShellArg (sym kern "MESON_GXL_PHY")} = m
        test ${lib.escapeShellArg (sym kern "MMC_MESON_GX")} = y
        test ${lib.escapeShellArg (sym kern "ARCH_MESON")} = y
        test ${lib.escapeShellArg (sym kern "PINCTRL")} = y
        test ${lib.escapeShellArg (sym kern "RESET_CONTROLLER")} = y
        test ${lib.escapeShellArg (sym kern "DRM")} = n
        test ${lib.escapeShellArg (sym kern "DRM_MESON")} = n
        test ${lib.escapeShellArg (sym kern "BRCMFMAC")} = n
        test ${lib.escapeShellArg (sym kern "RTL8XXXU")} = n
        test ${lib.escapeShellArg (sym kern "RTL8192CU")} = n
      '')
      boards;
  in
    pkgs.runCommand "eval-amlogic-tv" {} ''
      set -eu
      . ${../pkgs/slot-layout.sh}
      test "$(slot_layout_mib 3 256 64 2560 512)" = 6021
      over=$(slot_layout_mib 3 256 64 4096 512)
      test "$over" -gt 7456
      grep -F -q -- 'get_effective_memsize' ${../pkgs/janus-gxl-tv-uboot.patch}
      grep -F -q -- 'boot_targets' ${../pkgs/janus-gxl-tv-uboot.patch}
      grep -F -q -- 'mmc2 mmc1' ${../pkgs/janus-gxl-tv-uboot.patch}
      grep -F -q -- '/delete-property/ mmc-hs200-1_8v' ${../pkgs/janus-gxl-tv-uboot.patch}
      if grep -F -q -- '/delete-property/ mmc-ddr-1_8v' ${../pkgs/janus-gxl-tv-uboot.patch}; then
        echo "p212 U-Boot drops 1.8 V DDR" >&2
        exit 1
      fi
      if grep -F -q -- '3300000' ${../pkgs/janus-gxl-tv-uboot.patch}; then
        echo "p212 U-Boot pins VDDIO_BOOT at 3.3 V" >&2
        exit 1
      fi
      grep -F -q -- '/delete-node/ linux,cma;' ${../pkgs/janus-gxl-tv-uboot.patch}
      grep -F -q -- 'CONFIG_BOOTDELAY=2' ${../pkgs/janus-gxl-tv-uboot.patch}
      grep -F -q -- 'CONFIG_BOOTCOMMAND="run distro_bootcmd"' ${../pkgs/janus-gxl-tv-uboot.patch}
      grep -F -q -- '# CONFIG_AUTOBOOT_KEYED is not set' ${../pkgs/janus-gxl-tv-uboot.patch}
      if grep -E -q -- 'CONFIG_BOOTDELAY=(0|-2)' ${../pkgs/janus-gxl-tv-uboot.patch}; then
        echo "gxl tv U-Boot drops the repair countdown" >&2
        exit 1
      fi
      if grep -F -q -- 'CONFIG_AUTOBOOT_KEYED=y' ${../pkgs/janus-gxl-tv-uboot.patch}; then
        echo "gxl tv U-Boot requires a keyed autoboot stop" >&2
        exit 1
      fi
      if grep -E '^[ +].*get_unaligned_be64' ${../pkgs/janus-gxl-tv-uboot.patch}; then
        echo "gxl tv dram_init still reads the device tree size" >&2
        exit 1
      fi
      if grep -F -q -- 'lepotato' ${../pkgs/uboot-gxl-tv.nix}; then
        echo "gxl tv U-Boot copies the lepotato FIP" >&2
        exit 1
      fi
      grep -F -q -- 'p212/' ${../pkgs/uboot-gxl-tv.nix}
      grep -F -q -- 'slot_layout_mib' ${../pkgs/image.nix}
      grep -F -q -- 'emmcLimitMiB' ${../pkgs/image.nix}
      grep -F -q -- 'emmcLimitMiB' ${../modules/janus/storage/default.nix}
      ${script}
      echo ok > "$out"
    '';
  eval-amlogic-tv-cma = fail "eval-amlogic-tv-cma" [
    {
      janus.hardware.board = "jiesai-s65";
      janus.access.ssh.authorizedKeys = [key];
      boot.kernelParams = ["cma=256M"];
    }
  ];
  eval-amlogic-tv-dtb = fail "eval-amlogic-tv-dtb" [
    {
      janus.hardware.board = "bestv-r3300-l";
      janus.access.ssh.authorizedKeys = [key];
      system.build.janusBoardImage = lib.mkForce {
        emmcLimitMiB = 7456;
        dtbName = "meson-gxl-s905x-libretech-cc.dtb";
        dtbSource = "dtbs/amlogic/meson-gxl-s905x-p212.dtb";
        amlogicSd = true;
        firmwareInstall = "fw=uboot-p212_defconfig/u-boot.gxl.sd.bin";
        bootExtra = ''
          mmc-hs200-1_8v
          mmc-ddr-1_8v
          50000000
          1800000
          /reserved-memory/linux,cma
        '';
      };
    }
  ];
  eval-amlogic-tv-slots = fail "eval-amlogic-tv-slots" [
    {
      janus.hardware.board = "jiesai-s65";
      janus.access.ssh.authorizedKeys = [key];
      janus.storage.slots.enable = true;
      janus.storage.nix.minimumSize = "6G";
    }
  ];
  eval-amlogic-tv-radio = fail "eval-amlogic-tv-radio" [
    {
      janus.hardware.board = "bestv-r3300-l";
      janus.access.ssh.authorizedKeys = [key];
      janus.hardware.peripherals.radio = {
        class = "wifi";
        match.onboard = true;
      };
    }
  ];
  # Toybrick TB-RK3399ProD. One eth0. No bootloader, device tree, RAM
  # size, CMA, or eMMC limit. FR-STB-008, T-0115.
  eval-toybrick = let
    os = mk [
      {
        janus.hardware.board = "toybrick-tb-rk3399prod";
        janus.access.ssh.authorizedKeys = [key];
        janus.network.wans.uplink = {
          uplink = "eth0";
          mode = "dhcp";
          role = "default";
        };
      }
    ];
    kern = mk [
      {
        janus.hardware.board = "toybrick-tb-rk3399prod";
        janus.access.ssh.authorizedKeys = [key];
        janus.system.kernelProfile = "matched";
      }
    ];
    patchOf = os:
      lib.findFirst (p: p.name == "janus-kernel-matched") (throw "missing matched kernel patch") os.config.boot.kernelPatches;
    tri = v:
      if v ? content
      then v.content.tristate or ""
      else v.tristate or "";
    sym = name: tri (patchOf kern).structuredExtraConfig.${name};
    wan = os.config.systemd.network.networks."40-wan-uplink";
    listed = lib.concatStringsSep " " os.config.boot.initrd.availableKernelModules;
    params = lib.concatStringsSep " " os.config.boot.kernelParams;
    image = os.config.system.build.janusBoardImage;
  in
    pkgs.runCommand "eval-toybrick" {} ''
      set -eu
      test ${
        if os.config.janus.network.ports.eth0.device == null
        then "yes"
        else "no"
      } = yes
      test ${lib.escapeShellArg wan.matchConfig.Name} = eth0
      test ${lib.escapeShellArg wan.networkConfig.DHCP} = ipv4
      test ${
        if os.config.services.openssh.enable
        then "yes"
        else "no"
      } = yes
      test ${lib.escapeShellArg (image.dtbName or "")} = ""
      test ${lib.escapeShellArg (image.firmwareInstall or "")} = ""
      test ${toString os.config.janus.storage.firmwareOffsetMiB} = 0
      test ${
        if image ? emmcLimitMiB
        then "yes"
        else "no"
      } = no
      printf '%s\n' ${lib.escapeShellArg params} | grep -qw net.ifnames=0
      if printf '%s\n' ${lib.escapeShellArg params} | grep -Eq '(^|[^A-Za-z])(cma|mem)='; then
        echo "toybrick sets a RAM size or a CMA size" >&2
        exit 1
      fi
      if grep -q 'console=' ${../modules/boards/toybrick-tb-rk3399prod.nix}; then
        echo "toybrick profile sets a console" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg listed} | grep -qw dw_mmc-rockchip
      printf '%s\n' ${lib.escapeShellArg listed} | grep -qw sdhci-of-arasan
      printf '%s\n' ${lib.escapeShellArg listed} | grep -qw phy-rockchip-emmc
      printf '%s\n' ${lib.escapeShellArg listed} | grep -qw mmc_block
      test ${lib.escapeShellArg (sym "ARCH_ROCKCHIP")} = y
      test ${lib.escapeShellArg (sym "DWMAC_ROCKCHIP")} = m
      test ${lib.escapeShellArg (sym "REALTEK_PHY")} = m
      test ${lib.escapeShellArg (sym "MMC_DW_ROCKCHIP")} = m
      test ${lib.escapeShellArg (sym "MMC_SDHCI_OF_ARASAN")} = m
      test ${lib.escapeShellArg (sym "DRM")} = n
      test ${lib.escapeShellArg (sym "DRM_ROCKCHIP")} = n
      echo ok > "$out"
    '';
  eval-toybrick-dtb = fail "eval-toybrick-dtb" [
    {
      janus.hardware.board = "toybrick-tb-rk3399prod";
      janus.access.ssh.authorizedKeys = [key];
      system.build.janusBoardImage = {
        dtbName = "rk3399-rock-pi-4c.dtb";
      };
    }
  ];
  eval-toybrick-cma = fail "eval-toybrick-cma" [
    {
      janus.hardware.board = "toybrick-tb-rk3399prod";
      janus.access.ssh.authorizedKeys = [key];
      boot.kernelParams = ["cma=256M"];
    }
  ];
  eval-toybrick-offset = fail "eval-toybrick-offset" [
    {
      janus.hardware.board = "toybrick-tb-rk3399prod";
      janus.access.ssh.authorizedKeys = [key];
      janus.storage.firmwareOffsetMiB = 15;
    }
  ];
  eval-toybrick-radio = fail "eval-toybrick-radio" [
    {
      janus.hardware.board = "toybrick-tb-rk3399prod";
      janus.access.ssh.authorizedKeys = [key];
      janus.hardware.peripherals.radio = {
        class = "wifi";
        match.onboard = true;
      };
    }
  ];
  # Intel NUC D54250WYK. One eth0. Limine for legacy BIOS and UEFI.
  # FR-HW-013, D-0092, T-0177.
  eval-nuc = let
    os = mk [
      {
        janus.hardware.board = "intel-nuc-d54250wyk";
        janus.access.ssh.authorizedKeys = [key];
        janus.network.wans.uplink = {
          uplink = "eth0";
          mode = "dhcp";
          role = "default";
        };
      }
    ];
    kern = mk [
      {
        janus.hardware.board = "intel-nuc-d54250wyk";
        janus.access.ssh.authorizedKeys = [key];
        janus.system.kernelProfile = "matched";
      }
    ];
    patchOf = os:
      lib.findFirst (p: p.name == "janus-kernel-matched") (throw "missing matched kernel patch") os.config.boot.kernelPatches;
    tri = v:
      if v ? content
      then v.content.tristate or ""
      else v.tristate or "";
    sym = name: tri (patchOf kern).structuredExtraConfig.${name};
    wan = os.config.systemd.network.networks."40-wan-uplink";
    listed = lib.concatStringsSep " " os.config.boot.initrd.availableKernelModules;
    params = lib.concatStringsSep " " os.config.boot.kernelParams;
    image = os.config.system.build.janusBoardImage;
  in
    pkgs.runCommand "eval-nuc" {} ''
      set -eu
      test ${lib.escapeShellArg wan.matchConfig.Name} = eth0
      test ${lib.escapeShellArg wan.networkConfig.DHCP} = ipv4
      test ${lib.escapeShellArg (image.dtbName or "")} = ""
      test ${lib.escapeShellArg (image.firmwareInstall or "")} = ""
      test ${
        if image.limineBios or false
        then "yes"
        else "no"
      } = yes
      test ${
        if image.limineUefi or false
        then "yes"
        else "no"
      } = yes
      test ${toString os.config.janus.storage.firmwareOffsetMiB} = 1
      printf '%s\n' ${lib.escapeShellArg params} | grep -qw net.ifnames=0
      printf '%s\n' ${lib.escapeShellArg params} | grep -qw console=tty0
      if printf '%s\n' ${lib.escapeShellArg params} | grep -Eq '(^|[^A-Za-z])(cma|mem)='; then
        echo "nuc sets a RAM size or a CMA size" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg listed} | grep -qw ahci
      printf '%s\n' ${lib.escapeShellArg listed} | grep -qw e1000e
      printf '%s\n' ${lib.escapeShellArg listed} | grep -qw usb_storage
      test ${lib.escapeShellArg (sym "E1000E")} = m
      test ${lib.escapeShellArg (sym "SATA_AHCI")} = m
      test ${lib.escapeShellArg (sym "USB_STORAGE")} = m
      test ${lib.escapeShellArg (sym "BLK_DEV_NVME")} = n
      test ${lib.escapeShellArg (sym "DRM")} = n
      test -e ${lib.escapeShellArg os.config.environment.etc."janus/BOOTX64.EFI".source}
      echo ok > "$out"
    '';
  eval-nuc-limine = fail "eval-nuc-limine" [
    {
      janus.hardware.board = "intel-nuc-d54250wyk";
      janus.access.ssh.authorizedKeys = [key];
      system.build.janusBoardImage.limineUefi = false;
    }
  ];
  eval-nuc-offset = fail "eval-nuc-offset" [
    {
      janus.hardware.board = "intel-nuc-d54250wyk";
      janus.access.ssh.authorizedKeys = [key];
      janus.storage.firmwareOffsetMiB = 0;
    }
  ];
  eval-nuc-radio = fail "eval-nuc-radio" [
    {
      janus.hardware.board = "intel-nuc-d54250wyk";
      janus.access.ssh.authorizedKeys = [key];
      janus.hardware.peripherals.radio = {
        class = "wifi";
        match.onboard = true;
      };
    }
  ];
  eval-nuc-heartbeat = fail "eval-nuc-heartbeat" [
    {
      janus.hardware.board = "intel-nuc-d54250wyk";
      janus.access.ssh.authorizedKeys = [key];
      janus.hardware.heartbeat.enable = true;
    }
  ];
  # Khadas VIM1. One eth0. khadas-vim FIP, no DRAM clock. FR-HW-014, T-0176.
  eval-vim1 = let
    os = mk [
      {
        janus.hardware.board = "khadas-vim1";
        janus.access.ssh.authorizedKeys = [key];
        janus.network.wans.uplink = {
          uplink = "eth0";
          mode = "dhcp";
          role = "default";
        };
      }
    ];
    kern = mk [
      {
        janus.hardware.board = "khadas-vim1";
        janus.access.ssh.authorizedKeys = [key];
        janus.system.kernelProfile = "matched";
      }
    ];
    patchOf = os:
      lib.findFirst (p: p.name == "janus-kernel-matched") (throw "missing matched kernel patch") os.config.boot.kernelPatches;
    tri = v:
      if v ? content
      then v.content.tristate or ""
      else v.tristate or "";
    sym = name: tri (patchOf kern).structuredExtraConfig.${name};
    wan = os.config.systemd.network.networks."40-wan-uplink";
    listed = lib.concatStringsSep " " os.config.boot.initrd.availableKernelModules;
    params = lib.concatStringsSep " " os.config.boot.kernelParams;
    image = os.config.system.build.janusBoardImage;
  in
    pkgs.runCommand "eval-vim1" {} ''
      set -eu
      test ${lib.escapeShellArg wan.matchConfig.Name} = eth0
      test ${lib.escapeShellArg wan.networkConfig.DHCP} = ipv4
      test ${lib.escapeShellArg (image.dtbName or "")} = meson-gxl-s905x-khadas-vim.dtb
      printf '%s\n' ${lib.escapeShellArg (builtins.unsafeDiscardStringContext (toString image.dtbSource))} | grep -q /dtbs/amlogic/meson-gxl-s905x-khadas-vim.dtb
      test -n ${lib.escapeShellArg (image.firmwareInstall or "")}
      test ${
        if image.amlogicSd or false
        then "yes"
        else "no"
      } = yes
      test ${toString os.config.janus.storage.firmwareOffsetMiB} = 3
      test ${
        if image ? emmcLimitMiB
        then "yes"
        else "no"
      } = no
      printf '%s\n' ${lib.escapeShellArg params} | grep -qw net.ifnames=0
      printf '%s\n' ${lib.escapeShellArg params} | grep -qw console=ttyAML0,115200n8
      printf '%s\n' ${lib.escapeShellArg params} | grep -qw gpt
      if printf '%s\n' ${lib.escapeShellArg params} | grep -Eq '(^|[^A-Za-z])(cma|mem)='; then
        echo "vim1 sets a RAM size or a CMA size" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg (image.firmwareInstall or "")} | grep -q u-boot.gxl.sd.bin
      printf '%s\n' ${lib.escapeShellArg (image.bootExtra or "")} | grep -q /reserved-memory/linux,cma
      printf '%s\n' ${lib.escapeShellArg (image.bootExtra or "")} | grep -q serial@84c0/bluetooth
      printf '%s\n' ${lib.escapeShellArg (image.bootExtra or "")} | grep -q mmc-hs200-1_8v
      if printf '%s\n' ${lib.escapeShellArg (image.bootExtra or "")} | grep -q 50000000; then
        echo "vim1 caps eMMC at the p212 50 MHz edit" >&2
        exit 1
      fi
      if printf '%s\n' ${lib.escapeShellArg (image.firmwareInstall or "")} | grep -Eq 'lepotato|p212|libretech'; then
        echo "vim1 firmware install names another board" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg listed} | grep -qw mmc_block
      if printf '%s\n' ${lib.escapeShellArg listed} | grep -qw meson-gx-mmc; then
        echo "vim1 initrd lists meson-gx-mmc" >&2
        exit 1
      fi
      test ${lib.escapeShellArg (sym "ARCH_MESON")} = y
      test ${lib.escapeShellArg (sym "DWMAC_MESON")} = m
      test ${lib.escapeShellArg (sym "MESON_GXL_PHY")} = m
      test ${lib.escapeShellArg (sym "MMC_MESON_GX")} = y
      test ${lib.escapeShellArg (sym "DRM")} = n
      echo ok > "$out"
    '';
  eval-vim1-dtb = fail "eval-vim1-dtb" [
    {
      janus.hardware.board = "khadas-vim1";
      janus.access.ssh.authorizedKeys = [key];
      system.build.janusBoardImage = {
        dtbName = "meson-gxl-s905x-libretech-cc.dtb";
      };
    }
  ];
  eval-vim1-offset = fail "eval-vim1-offset" [
    {
      janus.hardware.board = "khadas-vim1";
      janus.access.ssh.authorizedKeys = [key];
      janus.storage.firmwareOffsetMiB = 0;
    }
  ];
  eval-vim1-radio = fail "eval-vim1-radio" [
    {
      janus.hardware.board = "khadas-vim1";
      janus.access.ssh.authorizedKeys = [key];
      janus.hardware.peripherals.radio = {
        class = "wifi";
        match.onboard = true;
      };
    }
  ];
  eval-vim1-heartbeat = fail "eval-vim1-heartbeat" [
    {
      janus.hardware.board = "khadas-vim1";
      janus.access.ssh.authorizedKeys = [key];
      janus.hardware.heartbeat.enable = true;
    }
  ];
  eval-vim1-heartbeat-pin11 = fail "eval-vim1-heartbeat-pin11" [
    {
      janus.hardware.board = "khadas-vim1";
      janus.access.ssh.authorizedKeys = [key];
      janus.hardware.heartbeat.enable = true;
      janus.hardware.heartbeat.pin = 11;
    }
  ];
  eval-vim1-heartbeat-pin12 = fail "eval-vim1-heartbeat-pin12" [
    {
      janus.hardware.board = "khadas-vim1";
      janus.access.ssh.authorizedKeys = [key];
      janus.hardware.heartbeat.enable = true;
      janus.hardware.heartbeat.pin = 12;
    }
  ];
  # FR-HW-013 and FR-HW-014. Recognition stays off both boards.
  # NUC synthesis stays off. VIM1 synthesis is allowed.
  eval-speech-asr-rpi1 = fail "eval-speech-asr-rpi1" [
    {
      janus.hardware.board = "rpi1";
      janus.access.ssh.authorizedKeys = [key];
      janus.edge.api.enable = true;
      janus.edge.api.tokenSecret = "edge-api-router";
      janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
      janus.edge.speech.asr.enable = true;
    }
  ];
  eval-speech-tts-rpi1 = fail "eval-speech-tts-rpi1" [
    {
      janus.hardware.board = "rpi1";
      janus.access.ssh.authorizedKeys = [key];
      janus.edge.api.enable = true;
      janus.edge.api.tokenSecret = "edge-api-router";
      janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
      janus.edge.speech.tts.enable = true;
      janus.edge.speech.tts.voice = "en_US-lessac-medium";
    }
  ];
  eval-speech-asr-nuc = fail "eval-speech-asr-nuc" [
    {
      janus.hardware.board = "intel-nuc-d54250wyk";
      janus.access.ssh.authorizedKeys = [key];
      janus.edge.api.enable = true;
      janus.edge.api.tokenSecret = "edge-api-router";
      janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
      janus.edge.speech.asr.enable = true;
    }
  ];
  eval-speech-tts-nuc = fail "eval-speech-tts-nuc" [
    {
      janus.hardware.board = "intel-nuc-d54250wyk";
      janus.access.ssh.authorizedKeys = [key];
      janus.edge.api.enable = true;
      janus.edge.api.tokenSecret = "edge-api-router";
      janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
      janus.edge.speech.tts.enable = true;
      janus.edge.speech.tts.voice = "en_US-lessac-medium";
    }
  ];
  eval-speech-asr-vim1 = fail "eval-speech-asr-vim1" [
    {
      janus.hardware.board = "khadas-vim1";
      janus.access.ssh.authorizedKeys = [key];
      janus.edge.api.enable = true;
      janus.edge.api.tokenSecret = "edge-api-router";
      janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
      janus.edge.speech.asr.enable = true;
    }
  ];
  eval-speech-tts-vim1 = let
    os = mk [
      {
        janus.hardware.board = "khadas-vim1";
        janus.access.ssh.authorizedKeys = [key];
        janus.edge.api.enable = true;
        janus.edge.api.tokenSecret = "edge-api-router";
        janus.edge.api.sopsFile = ./fixtures/sops-placeholder;
        janus.edge.speech.tts.enable = true;
        janus.edge.speech.tts.voice = "en_US-lessac-medium";
      }
    ];
  in
    pkgs.runCommand "eval-speech-tts-vim1" {} ''
      test ${
        if os.config.environment.etc ? "janus/speech.json"
        then "yes"
        else "no"
      } = yes
      echo ${lib.escapeShellArg os.config.system.build.toplevel.name}
      echo ok > "$out"
    '';
  eval-video-nuc = pass "eval-video-nuc" [
    {
      janus.hardware.board = "intel-nuc-d54250wyk";
      janus.access.ssh.authorizedKeys = [key];
      janus.video.enable = true;
      janus.video.output = "hdmi";
    }
  ];
  eval-video-nuc-dp = pass "eval-video-nuc-dp" [
    {
      janus.hardware.board = "intel-nuc-d54250wyk";
      janus.access.ssh.authorizedKeys = [key];
      janus.video.enable = true;
      janus.video.output = "dp";
    }
  ];
  eval-video-nuc-vga = fail "eval-video-nuc-vga" [
    {
      janus.hardware.board = "intel-nuc-d54250wyk";
      janus.access.ssh.authorizedKeys = [key];
      janus.video.enable = true;
      janus.video.output = "vga";
    }
  ];
  eval-video-vim1 = pass "eval-video-vim1" [
    {
      janus.hardware.board = "khadas-vim1";
      janus.access.ssh.authorizedKeys = [key];
      janus.video.enable = true;
      janus.video.output = "hdmi";
    }
  ];
  eval-player-nuc = pass "eval-player-nuc" [
    {
      janus.hardware.board = "intel-nuc-d54250wyk";
      janus.access.ssh.authorizedKeys = [key];
      janus.video.enable = true;
      janus.video.output = "hdmi";
      janus.setTop.player.enable = true;
    }
  ];
  eval-player-vim1 = pass "eval-player-vim1" [
    {
      janus.hardware.board = "khadas-vim1";
      janus.access.ssh.authorizedKeys = [key];
      janus.video.enable = true;
      janus.video.output = "hdmi";
      janus.setTop.player.enable = true;
    }
  ];
  # janus.video lights the named connector without Kodi. D-0085.
  eval-video = let
    one = board: extra:
      mk [
        {
          janus.hardware.board = board;
          janus.access.ssh.authorizedKeys = [key];
          janus.system.kernelProfile = "matched";
        }
        extra
      ];
    patchOf = os:
      lib.findFirst (p: p.name == "janus-kernel-matched") (throw "missing matched kernel patch") os.config.boot.kernelPatches;
    tri = v:
      if v ? content
      then v.content.tristate or ""
      else v.tristate or "";
    sym = os: name: tri (patchOf os).structuredExtraConfig.${name};
    params = os: lib.concatStringsSep " " os.config.boot.kernelParams;
    dark = board: let
      os = one board {};
    in ''
      echo ${lib.escapeShellArg "dark ${board}"}
      test ${lib.escapeShellArg (sym os "DRM")} = n
      if printf '%s\n' ${lib.escapeShellArg (params os)} | grep -q '^video='; then
        echo ${lib.escapeShellArg "${board} sets a video mode while the picture is off"} >&2
        exit 1
      fi
    '';
    lit = board: output: mode: connector: checks: let
      os = one board {
        janus.video.enable = true;
        janus.video.output = output;
        janus.video.mode = mode;
      };
    in ''
      echo ${lib.escapeShellArg "lit ${board} ${output}"}
      echo ${lib.escapeShellArg os.config.system.build.toplevel.name}
      test ${lib.escapeShellArg (sym os "DRM")} = y
      test ${lib.escapeShellArg (sym os "DRM_FBDEV_EMULATION")} = y
      printf '%s\n' ${lib.escapeShellArg (params os)} | tr ' ' '\n' | grep -qx ${lib.escapeShellArg "video=${connector}:${mode}e"}
      test ${
        if os.config.services.pipewire.enable
        then "yes"
        else "no"
      } = no
      test ${
        if os.config.janus.audio.enable
        then "yes"
        else "no"
      } = no
      ${checks os}
    '';
    unset = one "jiesai-s65" {janus.video.enable = true;};
    standard = mk [
      {
        janus.hardware.board = "le-potato";
        janus.access.ssh.authorizedKeys = [key];
        janus.video.enable = true;
        janus.video.output = "hdmi";
        janus.video.mode = "1280x720@60";
      }
    ];
  in
    pkgs.runCommand "eval-video" {} ''
      set -eu
      ${dark "bestv-r3300-l"}
      ${dark "jiesai-s65"}
      ${dark "toybrick-tb-rk3399prod"}
      ${dark "le-potato"}
      ${dark "rpi4"}
      ${dark "yanyu-stx-r19f"}
      ${dark "intel-nuc-d54250wyk"}
      ${dark "khadas-vim1"}
      echo unset
      test ${lib.escapeShellArg (sym unset "DRM")} = n
      if printf '%s\n' ${lib.escapeShellArg (params unset)} | grep -q '^video='; then
        echo "unset output sets a video mode" >&2
        exit 1
      fi
      ${lit "jiesai-s65" "hdmi" "1920x1080@60" "HDMI-A-1" (os: ''
        test ${lib.escapeShellArg (sym os "DRM_MESON")} = m
        test ${lib.escapeShellArg (sym os "DRM_MESON_DW_HDMI")} = m
        test ${lib.escapeShellArg (sym os "DRM_DW_HDMI_I2S_AUDIO")} = n
        test ${lib.escapeShellArg (sym os "SOUND")} = n
      '')}
      ${lit "bestv-r3300-l" "hdmi" "1920x1080@50" "HDMI-A-1" (os: ''
        test ${lib.escapeShellArg (sym os "DRM_MESON")} = m
        test ${lib.escapeShellArg (sym os "SOUND")} = n
      '')}
      ${lit "le-potato" "hdmi" "1920x1080@60" "HDMI-A-1" (os: ''
        test ${lib.escapeShellArg (sym os "DRM_MESON")} = m
        test ${lib.escapeShellArg (sym os "SOUND")} = n
        test ${lib.escapeShellArg (sym os "DRM_DW_HDMI_I2S_AUDIO")} = n
      '')}
      ${lit "rockpi-4c" "hdmi" "1920x1080@60" "HDMI-A-1" (os: ''
        test ${lib.escapeShellArg (sym os "DRM_ROCKCHIP")} = m
        test ${lib.escapeShellArg (sym os "ROCKCHIP_DW_HDMI")} = y
        test ${lib.escapeShellArg (sym os "ROCKCHIP_VOP")} = y
        test ${lib.escapeShellArg (sym os "ROCKCHIP_IOMMU")} = y
        test ${lib.escapeShellArg (sym os "DRM_DW_HDMI_I2S_AUDIO")} = n
        test ${lib.escapeShellArg (sym os "SOUND")} = n
      '')}
      ${lit "toybrick-tb-rk3399prod" "hdmi" "1920x1080@60" "HDMI-A-1" (os: ''
        test ${lib.escapeShellArg (sym os "DRM_ROCKCHIP")} = m
        test ${lib.escapeShellArg (sym os "ROCKCHIP_DW_HDMI")} = y
        test ${lib.escapeShellArg (sym os "ROCKCHIP_VOP")} = y
        test ${lib.escapeShellArg (sym os "ROCKCHIP_IOMMU")} = y
        test ${lib.escapeShellArg (sym os "DRM_DW_HDMI_I2S_AUDIO")} = n
        test ${lib.escapeShellArg (sym os "SOUND")} = n
      '')}
      ${lit "rpi4" "hdmi0" "1920x1080@60" "HDMI-A-1" (os: ''
        test ${lib.escapeShellArg (sym os "DRM_VC4")} = m
        test ${lib.escapeShellArg (sym os "SOUND")} = m
        test ${lib.escapeShellArg (sym os "SND_SOC_HDMI_CODEC")} = m
        test ${lib.escapeShellArg (sym os "SND_BCM2835")} = n
        test ${lib.escapeShellArg (sym os "DRM_VC4_HDMI_CEC")} = n
      '')}
      ${lit "rpi4" "hdmi1" "3840x2160@30" "HDMI-A-2" (os: ''
        test ${lib.escapeShellArg (sym os "DRM_VC4")} = m
      '')}
      ${lit "rpi3" "hdmi" "1920x1080@60" "HDMI-A-1" (os: ''
        test ${lib.escapeShellArg (sym os "DRM_VC4")} = m
      '')}
      ${lit "rpi2" "hdmi" "1920x1080@60" "HDMI-A-1" (os: ''
        test ${lib.escapeShellArg (sym os "DRM_VC4")} = m
      '')}
      ${lit "yanyu-stx-r19f" "vga" "1920x1080@60" "VGA-1" (os: ''
        test ${lib.escapeShellArg (sym os "DRM_I915")} = m
        test ${lib.escapeShellArg (sym os "SOUND")} = n
      '')}
      ${lit "intel-nuc-d54250wyk" "hdmi" "1920x1080@60" "HDMI-A-1" (os: ''
        test ${lib.escapeShellArg (sym os "DRM_I915")} = m
        test ${lib.escapeShellArg (sym os "SOUND")} = n
      '')}
      ${lit "intel-nuc-d54250wyk" "dp" "1920x1080@60" "DP-1" (os: ''
        test ${lib.escapeShellArg (sym os "DRM_I915")} = m
        test ${lib.escapeShellArg (sym os "SOUND")} = n
      '')}
      ${lit "khadas-vim1" "hdmi" "1920x1080@60" "HDMI-A-1" (os: ''
        test ${lib.escapeShellArg (sym os "DRM_MESON")} = m
        test ${lib.escapeShellArg (sym os "DRM_MESON_DW_HDMI")} = m
        test ${lib.escapeShellArg (sym os "DRM_DW_HDMI_I2S_AUDIO")} = n
        test ${lib.escapeShellArg (sym os "SOUND")} = n
      '')}
      echo standard
      printf '%s\n' ${lib.escapeShellArg (params standard)} | tr ' ' '\n' | grep -qx video=HDMI-A-1:1280x720@60e
      test ${
        if lib.any (p: p.name == "janus-kernel-matched" || p.name == "janus-kernel-compact") standard.config.boot.kernelPatches
        then "yes"
        else "no"
      } = no
      echo ok > "$out"
    '';
  eval-video-output-while-off = fail "eval-video-output-while-off" [
    {
      janus.hardware.board = "jiesai-s65";
      janus.access.ssh.authorizedKeys = [key];
      janus.video.output = "hdmi";
    }
  ];
  eval-video-mode-without-output = fail "eval-video-mode-without-output" [
    {
      janus.hardware.board = "le-potato";
      janus.access.ssh.authorizedKeys = [key];
      janus.video.enable = true;
      janus.video.mode = "1920x1080@60";
    }
  ];
  eval-video-mode-while-off = fail "eval-video-mode-while-off" [
    {
      janus.hardware.board = "le-potato";
      janus.access.ssh.authorizedKeys = [key];
      janus.video.mode = "1920x1080@60";
    }
  ];
  eval-video-bad-name = fail "eval-video-bad-name" [
    {
      janus.hardware.board = "jiesai-s65";
      janus.access.ssh.authorizedKeys = [key];
      janus.video.enable = true;
      janus.video.output = "cvbs";
    }
  ];
  eval-video-edp = fail "eval-video-edp" [
    {
      janus.hardware.board = "rpi4";
      janus.access.ssh.authorizedKeys = [key];
      janus.video.enable = true;
      janus.video.output = "edp";
    }
  ];
  eval-video-rpi4-hdmi = fail "eval-video-rpi4-hdmi" [
    {
      janus.hardware.board = "rpi4";
      janus.access.ssh.authorizedKeys = [key];
      janus.video.enable = true;
      janus.video.output = "hdmi";
    }
  ];
  eval-video-zero = fail "eval-video-zero" [
    {
      janus.hardware.board = "rpi-zero-2w";
      janus.access.ssh.authorizedKeys = [key];
      janus.video.enable = true;
      janus.video.output = "hdmi";
    }
  ];
  eval-video-nanopi = fail "eval-video-nanopi" [
    {
      janus.hardware.board = "nanopi-r4s";
      janus.access.ssh.authorizedKeys = [key];
      janus.video.enable = true;
      janus.video.output = "hdmi";
    }
  ];
  eval-video-bad-mode = fail "eval-video-bad-mode" [
    {
      janus.hardware.board = "le-potato";
      janus.access.ssh.authorizedKeys = [key];
      janus.video.enable = true;
      janus.video.output = "hdmi";
      janus.video.mode = "1920x1080";
    }
  ];
  eval-video-compact = fail "eval-video-compact" [
    {
      janus.hardware.board = "le-potato";
      janus.access.ssh.authorizedKeys = [key];
      janus.system.kernelProfile = "compact";
      janus.video.enable = true;
    }
  ];
  eval-wan-vlan = let
    os = mk [
      base
      {
        janus.network.vlans.inet = {
          port = "lan";
          id = 35;
        };
        janus.network.vlans.carrier = {
          port = "lan";
          id = 85;
        };
        janus.network.vlans.house = {
          port = "lan";
          id = 10;
        };
        janus.network.lans.guest = {
          members = ["lan"];
          address = "192.168.20.1";
          prefixLength = 24;
        };
        janus.network.lans.home = {
          members = ["house"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.network.wans.main = {
          uplink = "inet";
          mode = "dhcp";
          role = "default";
          metric = 100;
        };
        janus.network.wans.tv = {
          uplink = "carrier";
          mode = "dhcp";
          role = "iptv";
          dhcp = {
            vendorClass = "IPTV";
            hostname = "stb";
            clientId = "janus";
            vendorSpecificHex = "00000001";
            requestOptions = [43];
          };
        };
      }
    ];
    nets = os.config.systemd.network.networks;
    guest = nets."30-member-guest-lan";
    main = nets."40-wan-main";
    tv = nets."40-wan-tv";
    send = lib.concatStringsSep "\n" tv.dhcpV4Config.SendOption;
    yes = b:
      if b
      then "yes"
      else "no";
  in
    pkgs.runCommand "eval-wan-vlan" {} ''
      test ${lib.escapeShellArg guest.matchConfig.Name} = eth1
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep "\n" guest.networkConfig.VLAN)} > vlans
      grep -qx lan.35 vlans
      grep -qx lan.85 vlans
      grep -qx lan.10 vlans
      test ${yes (nets ? "20-port-lan")} = no
      test ${lib.escapeShellArg main.matchConfig.Name} = lan.35
      test ${lib.escapeShellArg tv.matchConfig.Name} = lan.85
      test ${yes main.dhcpV4Config.UseRoutes} = yes
      test ${yes main.dhcpV4Config.UseGateway} = yes
      test ${yes tv.dhcpV4Config.UseRoutes} = no
      test ${yes tv.dhcpV4Config.UseGateway} = no
      test ${yes tv.dhcpV4Config.SendHostname} = yes
      test ${lib.escapeShellArg tv.dhcpV4Config.VendorClassIdentifier} = IPTV
      test ${lib.escapeShellArg tv.dhcpV4Config.Hostname} = stb
      test ${lib.escapeShellArg tv.dhcpV4Config.RequestOptions} = 43
      printf '%s\n' ${lib.escapeShellArg send} > send
      grep -qx '61:string:janus' send
      grep -F -x '125:string:\x00\x00\x00\x01' send
      test ${yes (os.config.systemd.services ? janus-igmpproxy)} = no
      echo ok > "$out"
    '';
  eval-pppoe-vlan = let
    os = mk [
      base
      {
        janus.security.allowInlineSecrets = true;
        janus.network.vlans.carrier = {
          port = "wan";
          id = 85;
        };
        janus.network.wans.main = {
          uplink = "wan";
          mode = "pppoe";
          pppoe = {
            username = "user@carrier";
            password = "secret";
          };
        };
        janus.network.wans.tv = {
          uplink = "carrier";
          mode = "dhcp";
          role = "iptv";
        };
        janus.network.lans.home = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
      }
    ];
    nets = os.config.systemd.network.networks;
    parent = nets."40-wan-parent-main";
    yes = b:
      if b
      then "yes"
      else "no";
  in
    pkgs.runCommand "eval-pppoe-vlan" {} ''
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep "\n" parent.networkConfig.VLAN)} > vlans
      grep -qx wan.85 vlans
      test ${yes (nets ? "20-port-wan")} = no
      test ${lib.escapeShellArg nets."40-wan-tv".matchConfig.Name} = wan.85
      test ${yes nets."40-wan-tv".dhcpV4Config.UseGateway} = no
      test ${yes nets."40-wan-tv".dhcpV4Config.SendHostname} = no
      echo ok > "$out"
    '';
  eval-iptv-gateway = fail "eval-iptv-gateway" [
    base
    {
      janus.network.wans.tv = {
        uplink = "wan";
        mode = "static";
        role = "iptv";
        static = {
          address = "10.0.0.2";
          prefixLength = 24;
          gateway = "10.0.0.1";
        };
      };
    }
  ];
  eval-vlan-dup = fail "eval-vlan-dup" [
    base
    {
      janus.network.vlans.a = {
        port = "wan";
        id = 85;
      };
      janus.network.vlans.b = {
        port = "wan";
        id = 85;
      };
    }
  ];
  eval-dhcp-exclusive = fail "eval-dhcp-exclusive" [
    base
    {
      janus.network.wans.main = {
        uplink = "wan";
        mode = "dhcp";
        dhcp = {
          vendorClass = "IPTV";
          vendorClassHex = "49505456";
        };
      };
    }
  ];
  eval-igmp = let
    os = mk [
      base
      {
        janus.network.vlans.carrier = {
          port = "wan";
          id = 85;
        };
        janus.network.wans.main = {
          uplink = "wan";
          mode = "dhcp";
          role = "default";
          metric = 100;
        };
        janus.network.wans.tv = {
          uplink = "carrier";
          mode = "dhcp";
          role = "iptv";
        };
        janus.network.lans.home = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.network.igmpProxy = {
          enable = true;
          upstream = "tv";
          downstream = ["home"];
        };
      }
    ];
    conf = os.config.environment.etc."janus/igmpproxy.conf".text;
    nft = os.config.networking.nftables.tables.janus.content;
  in
    pkgs.runCommand "eval-igmp" {} ''
      test ${
        if os.config.systemd.services ? janus-igmpproxy
        then "yes"
        else "no"
      } = yes
      printf '%s\n' ${lib.escapeShellArg conf} > conf
      grep -qx 'phyint wan.85 upstream ratelimit 0 threshold 1' conf
      grep -qx 'phyint br-home downstream ratelimit 0 threshold 1' conf
      grep -q 'altnet 0.0.0.0/0' conf
      printf '%s\n' ${lib.escapeShellArg nft} > nft
      grep -q 'ip protocol igmp accept' nft
      grep -q '224.0.0.0/4 accept' nft
      echo ok > "$out"
    '';
  eval-igmp-missing = fail "eval-igmp-missing" [
    base
    {janus.network.igmpProxy.enable = true;}
  ];
  eval-multicast = let
    os = mk [
      base
      {
        janus.network.wans.home = {
          uplink = "wan";
          mode = "dhcp";
        };
        janus.setTop.multicast = {
          enable = true;
          version = "v2";
          upstream = "home";
        };
      }
    ];
    unit = os.config.systemd.services.janus-multicast;
    nft = os.config.networking.nftables.tables.janus.content;
    wan = os.config.systemd.network.networks."40-wan-home";
    mroute = lib.findFirst (r: (r.Destination or "") == "224.0.0.0/4") null wan.routes;
    yes = b:
      if b
      then "yes"
      else "no";
  in
    pkgs.runCommand "eval-multicast" {} ''
      test ${lib.escapeShellArg unit.environment.JANUS_MCAST_IFACE} = eth0
      test ${lib.escapeShellArg unit.environment.JANUS_MCAST_VERSION} = 2
      test ${lib.escapeShellArg unit.environment.JANUS_MCAST_SOURCE} = ""
      test ${lib.escapeShellArg unit.environment.JANUS_MCAST_TABLE} = 100
      test ${yes (unit.environment.JANUS_MCAST_JOIN == "")} = yes
      test ${yes (unit.environment.JANUS_MCAST_PPP == "")} = yes
      test ${lib.escapeShellArg unit.serviceConfig.Type} = simple
      test ${lib.escapeShellArg unit.serviceConfig.Restart} = on-failure
      test ${
        if unit.serviceConfig.RemainAfterExit or false
        then "yes"
        else "no"
      } = no
      test ${
        if os.config.janus.video.enable
        then "yes"
        else "no"
      } = no
      test ${
        if os.config.systemd.network.networks ? "46-multicast-mcast"
        then "yes"
        else "no"
      } = no
      test ${lib.escapeShellArg wan.matchConfig.Name} = eth0
      test ${lib.escapeShellArg mroute.Destination} = 224.0.0.0/4
      test ${toString mroute.Table} = 100
      test ${lib.escapeShellArg mroute.Scope} = link
      printf '%s\n' ${lib.escapeShellArg nft} > nft
      grep -q 'iifname { "eth0" } ip protocol igmp accept' nft
      grep -q 'iifname { "eth0" } meta l4proto udp ip daddr 224.0.0.0/4 ip daddr != 224.0.0.0/24 ip daddr != 239.255.255.250 accept' nft
      grep -q 'chain mcast_post' nft
      grep -q 'type filter hook postrouting priority srcnat + 50; policy accept;' nft
      awk '
        /chain mcast_post \{/ { inchain = 1; next }
        inchain && /^\}/ { exit }
        inchain { print }
      ' nft > mcast_post
      grep -q 'oifname "eth0" ip daddr 224.0.0.0/4 ip saddr 0.0.0.0 drop' mcast_post
      if grep -q 'ip saddr set' mcast_post; then
        echo "an untagged join must not set a source" >&2
        exit 1
      fi
      if grep -q 'snat ip to ip saddr map' nft; then
        echo "multicast source must not be source NAT" >&2
        exit 1
      fi
      if grep -q janus_mcast_src nft; then
        echo "an untagged join has no address to translate" >&2
        exit 1
      fi
      if grep -F 'route replace 224.0.0.0/4 dev "$iface" table "$table"' ${unit.serviceConfig.ExecStart}; then
        echo "join device must not be installed in the WAN table" >&2
        exit 1
      fi
      if grep -F 'addr replace' ${unit.serviceConfig.ExecStart}; then
        echo "the WAN address must not be copied onto the join" >&2
        exit 1
      fi
      grep -F 'addr flush' ${unit.serviceConfig.ExecStart}
      echo ok > "$out"
    '';
  eval-multicast-vlan = let
    os = mk [
      base
      {
        janus.network.vlans.carrier = {
          port = "wan";
          id = 85;
        };
        janus.network.vlans.mcast = {
          port = "wan";
          id = 40;
        };
        janus.network.wans.main = {
          uplink = "wan";
          mode = "dhcp";
          role = "default";
          metric = 100;
        };
        janus.network.wans.tv = {
          uplink = "carrier";
          mode = "dhcp";
          role = "iptv";
        };
        janus.network.lans.home = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.network.igmpProxy = {
          enable = true;
          upstream = "tv";
          downstream = ["home"];
        };
        janus.setTop.multicast = {
          enable = true;
          version = "v3";
          upstream = "tv";
          vlan = "mcast";
        };
      }
    ];
    link = os.config.systemd.network.networks."46-multicast-mcast";
    tv = os.config.systemd.network.networks."40-wan-tv";
    unit = os.config.systemd.services.janus-multicast;
    nft = os.config.networking.nftables.tables.janus.content;
    wanRoute = lib.findFirst (r: (r.Destination or "") == "224.0.0.0/4") null tv.routes;
    rule = lib.head link.routingPolicyRules;
    yes = b:
      if b
      then "yes"
      else "no";
    igmp = os.config.environment.etc."janus/igmpproxy.conf".text;
  in
    pkgs.runCommand "eval-multicast-vlan" {} ''
      test ${lib.escapeShellArg link.matchConfig.Name} = wan.40
      test ${lib.escapeShellArg link.networkConfig.DHCP} = no
      test ${lib.escapeShellArg link.networkConfig.LinkLocalAddressing} = no
      test ${yes (link.networkConfig ? KeepConfiguration)} = no
      test ${yes (lib.hasInfix "ManageForeignRoutes=no" link.extraConfig)} = yes
      test ${yes ((link.routes or []) != [])} = no
      test ${lib.escapeShellArg rule.To} = 224.0.0.0/4
      test ${lib.escapeShellArg rule.OutgoingInterface} = wan.40
      test ${toString rule.Table} = 3001
      test ${toString rule.Priority} = 8001
      test ${lib.escapeShellArg rule.Family} = ipv4
      test ${lib.escapeShellArg tv.matchConfig.Name} = wan.85
      test ${lib.escapeShellArg wanRoute.Destination} = 224.0.0.0/4
      test ${toString wanRoute.Table} = 101
      test ${lib.escapeShellArg wanRoute.Scope} = link
      test ${toString (os.config.systemd.network.config.routeTables."janus-mcast-mcast")} = 3001
      test ${lib.escapeShellArg unit.environment.JANUS_MCAST_IFACE} = wan.40
      test ${lib.escapeShellArg unit.environment.JANUS_MCAST_VERSION} = 3
      test ${lib.escapeShellArg unit.environment.JANUS_MCAST_SOURCE} = wan.85
      test ${lib.escapeShellArg unit.environment.JANUS_MCAST_TABLE} = 101
      test ${lib.escapeShellArg unit.environment.JANUS_MCAST_JOIN} = 3001
      test ${yes (unit.environment.JANUS_MCAST_PPP == "")} = yes
      test ${lib.escapeShellArg unit.serviceConfig.Restart} = on-failure
      test ${yes (os.config.systemd.services ? janus-igmpproxy)} = yes
      printf '%s\n' ${lib.escapeShellArg igmp} > igmp
      grep -qx 'phyint wan.85 upstream ratelimit 0 threshold 1' igmp
      printf '%s\n' ${lib.escapeShellArg nft} > nft
      grep -q 'chain mcast_post' nft
      grep -q 'type filter hook postrouting priority srcnat + 50; policy accept;' nft
      grep -q 'map janus_mcast_src' nft
      awk '
        /chain mcast_post \{/ { inchain = 1; next }
        inchain && /^\}/ { exit }
        inchain { print }
      ' nft > mcast_post
      grep -q 'oifname "wan.40" ip daddr 224.0.0.0/4 ip saddr 0.0.0.0 ip saddr set ip saddr map @janus_mcast_src' mcast_post
      grep -q 'oifname "wan.40" ip daddr 224.0.0.0/4 ip saddr 0.0.0.0 drop' mcast_post
      set_at=$(grep -n 'ip saddr set ip saddr map @janus_mcast_src' mcast_post | cut -d: -f1)
      drop_at=$(grep -n 'saddr 0.0.0.0 drop' mcast_post | cut -d: -f1)
      test "$set_at" -lt "$drop_at"
      if grep -q 'snat ip to ip saddr map' nft; then
        echo "multicast source must not be source NAT" >&2
        exit 1
      fi
      grep -q 'iifname { "wan.40" } ip protocol igmp accept' nft
      grep -q 'iifname { "wan.40" } meta l4proto udp ip daddr 224.0.0.0/4 ip daddr != 224.0.0.0/24 ip daddr != 239.255.255.250 accept' nft
      if grep -F 'route replace 224.0.0.0/4 dev "$iface" table "$table"' ${unit.serviceConfig.ExecStart}; then
        echo "stream tag must not be installed in the WAN table" >&2
        exit 1
      fi
      if grep -F 'addr replace' ${unit.serviceConfig.ExecStart}; then
        echo "the WAN address must not be copied onto the tag" >&2
        exit 1
      fi
      grep -F 'route replace 224.0.0.0/4 dev "$iface" table "$join"' ${unit.serviceConfig.ExecStart}
      grep -F 'route del 224.0.0.0/4 dev "$iface" table "$join"' ${unit.serviceConfig.ExecStart}
      grep -F 'add element inet janus janus_mcast_src' ${unit.serviceConfig.ExecStart}
      grep -F 'flush map inet janus janus_mcast_src' ${unit.serviceConfig.ExecStart}
      echo ok > "$out"
    '';
  eval-multicast-pppoe = let
    os = mk [
      base
      {
        janus.security.allowInlineSecrets = true;
        janus.network.vlans.carrier = {
          port = "wan";
          id = 85;
        };
        janus.network.vlans.mcast = {
          port = "wan";
          id = 40;
        };
        janus.network.wans.main = {
          uplink = "wan";
          mode = "pppoe";
          pppoe = {
            username = "user@carrier";
            password = "secret";
          };
        };
        janus.network.wans.tv = {
          uplink = "carrier";
          mode = "pppoe";
          role = "iptv";
          pppoe = {
            username = "iptv@carrier";
            password = "secret";
          };
        };
        janus.setTop.multicast = {
          enable = true;
          version = "v3";
          upstream = "tv";
          vlan = "mcast";
        };
      }
    ];
    parent = os.config.systemd.network.networks."40-wan-parent-tv";
    link = os.config.systemd.network.networks."46-multicast-mcast";
    unit = os.config.systemd.services.janus-multicast;
    nft = os.config.networking.nftables.tables.janus.content;
    yes = b:
      if b
      then "yes"
      else "no";
  in
    pkgs.runCommand "eval-multicast-pppoe" {} ''
      test ${lib.escapeShellArg parent.matchConfig.Name} = wan.85
      test ${yes (lib.any (r: (r.Destination or "") == "224.0.0.0/4") (parent.routes or []))} = no
      test ${lib.escapeShellArg link.matchConfig.Name} = wan.40
      test ${yes (lib.hasInfix "ManageForeignRoutes=no" link.extraConfig)} = yes
      test ${lib.escapeShellArg unit.environment.JANUS_MCAST_JOIN} = 3001
      test ${lib.escapeShellArg unit.environment.JANUS_MCAST_IFACE} = wan.40
      test ${lib.escapeShellArg unit.environment.JANUS_MCAST_SOURCE} = ppp-tv
      test ${lib.escapeShellArg unit.environment.JANUS_MCAST_PPP} = ppp-tv
      test ${lib.escapeShellArg unit.environment.JANUS_MCAST_TABLE} = 101
      grep -F 'route replace 224.0.0.0/4 dev "$ppp" table "$table"' ${unit.serviceConfig.ExecStart}
      grep -F 'route replace 224.0.0.0/4 dev "$iface" table "$join"' ${unit.serviceConfig.ExecStart}
      grep -F 'add element inet janus janus_mcast_src' ${unit.serviceConfig.ExecStart}
      printf '%s\n' ${lib.escapeShellArg nft} > nft
      awk '
        /chain mcast_post \{/ { inchain = 1; next }
        inchain && /^\}/ { exit }
        inchain { print }
      ' nft > mcast_post
      grep -q 'ip saddr set ip saddr map @janus_mcast_src' mcast_post
      grep -q 'saddr 0.0.0.0 drop' mcast_post
      set_at=$(grep -n 'ip saddr set ip saddr map @janus_mcast_src' mcast_post | cut -d: -f1)
      drop_at=$(grep -n 'saddr 0.0.0.0 drop' mcast_post | cut -d: -f1)
      test "$set_at" -lt "$drop_at"
      if grep -F 'route replace 224.0.0.0/4 dev "$iface" table "$table"' ${unit.serviceConfig.ExecStart}; then
        echo "stream tag must not be installed in the WAN table" >&2
        exit 1
      fi
      if grep -F 'addr replace' ${unit.serviceConfig.ExecStart}; then
        echo "the WAN address must not be copied onto the tag" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-multicast-other-wan = fail "eval-multicast-other-wan" [
    base
    {
      janus.network.vlans.carrier = {
        port = "wan";
        id = 85;
      };
      janus.network.vlans.other = {
        port = "lan";
        id = 50;
      };
      janus.network.wans.tv = {
        uplink = "carrier";
        mode = "dhcp";
        role = "iptv";
      };
      janus.network.wans.side = {
        uplink = "other";
        mode = "dhcp";
        role = "iptv";
      };
      janus.setTop.multicast = {
        enable = true;
        version = "v2";
        upstream = "tv";
        vlan = "other";
      };
    }
  ];
  eval-multicast-while-off = fail "eval-multicast-while-off" [
    base
    {janus.setTop.multicast.version = "v2";}
  ];
  eval-eds = fail "eval-eds" [
    base
    {
      janus.network.wans.home = {
        uplink = "wan";
        mode = "dhcp";
      };
      janus.setTop.registration = {
        protocol = "eds";
        url = "http://203.0.113.10/login";
        account = "subscriber";
        passwordSecret = "stb-password";
        wan = "home";
      };
    }
  ];
  eval-player = let
    one = board: extra:
      mk [
        {
          janus.hardware.board = board;
          janus.access.ssh.authorizedKeys = [key];
          janus.system.kernelProfile = "matched";
        }
        extra
      ];
    play = board: output: mode:
      one board {
        janus.video.enable = true;
        janus.video.output = output;
        janus.video.mode = mode;
        janus.setTop.player.enable = true;
      };
    potato = play "le-potato" "hdmi" "1920x1080@60";
    pi = play "rpi4" "hdmi0" "1920x1080@60";
    pi1 = play "rpi4" "hdmi1" "1920x1080@60";
    yanyu = play "yanyu-stx-r19f" "vga" "1920x1080@60";
    rock = play "rockpi-4c" "hdmi" "1920x1080@60";
    guest = play "x86_64-test" "virtio" null;
    nuc = play "intel-nuc-d54250wyk" "hdmi" "1920x1080@60";
    nucDp = play "intel-nuc-d54250wyk" "dp" "1920x1080@60";
    vim1 = play "khadas-vim1" "hdmi" "1920x1080@60";
    off = one "le-potato" {};
    patchOf = os:
      lib.findFirst (p: p.name == "janus-kernel-matched") (throw "missing matched kernel patch") os.config.boot.kernelPatches;
    tri = v:
      if v ? content
      then v.content.tristate or ""
      else v.tristate or "";
    sym = os: name: tri (patchOf os).structuredExtraConfig.${name};
    pkgOf = os: name:
      lib.findFirst (p: (p.pname or "") == name) (throw "missing ${name}") os.config.environment.systemPackages;
    unit = os: os.config.systemd.services.janus-player;
    on = os:
      os.config.systemd.services ? janus-player
      && (os.config.systemd.services.janus-player.enable or false);
  in
    pkgs.runCommand "eval-player" {
      nativeBuildInputs = [pkgs.gawk];
      clip = potato.config.systemd.services.janus-player.environment.JANUS_PLAYER_CLIP;
      fw = let
        value = potato.config.hardware.firmware;
      in
        if builtins.isList value
        then builtins.head value
        else value;
      script = potato.config.systemd.services.janus-player.serviceConfig.ExecStart;
    } ''
      set -eu
      test -s "$clip"
      test -e "$fw/lib/firmware/meson/vdec/gxl_h264.bin.zst"
      test -e "$fw/lib/firmware/meson/vdec/gxl_mpeg12.bin.zst"
      test -e "$fw/lib/firmware/meson/vdec/gxl_vp9.bin.zst"
      grep -q -- '--connector' "$script"
      grep -q 'JANUS_PLAYER_CLIP' "$script"
      test ${lib.escapeShellArg (unit potato).environment.JANUS_PLAYER_CONNECTOR} = hdmi
      test ${lib.escapeShellArg (unit potato).environment.JANUS_PLAYER_HDMI} = 0
      test ${lib.escapeShellArg (unit potato).environment.JANUS_PLAYER_MODE} = 1920x1080@60
      test ${lib.escapeShellArg (unit potato).serviceConfig.User} = janus-player
      test ${lib.escapeShellArg (pkgOf potato "kodi-gbm-amlogic").version} = 22.0rc2
      test ${lib.escapeShellArg (sym potato "VIDEO_MESON_VDEC")} = m
      test ${lib.escapeShellArg (sym potato "MEDIA_SUPPORT")} = y
      test ${lib.escapeShellArg (sym potato "DRM_DW_HDMI_I2S_AUDIO")} = m
      test ${lib.escapeShellArg (sym potato "SOUND")} = m
      test ${
        if potato.config.janus.audio.enable || potato.config.services.pipewire.enable
        then "yes"
        else "no"
      } = no
      test ${lib.escapeShellArg (unit pi).environment.JANUS_PLAYER_CONNECTOR} = hdmi0
      test ${lib.escapeShellArg (unit pi).environment.JANUS_PLAYER_HDMI} = 0
      test ${lib.escapeShellArg (unit pi1).environment.JANUS_PLAYER_CONNECTOR} = hdmi1
      test ${lib.escapeShellArg (unit pi1).environment.JANUS_PLAYER_HDMI} = 1
      test ${lib.escapeShellArg (pkgOf pi "kodi-gbm-request").pname} = kodi-gbm-request
      test ${lib.escapeShellArg (sym pi "DRM_VC4")} = m
      test ${lib.escapeShellArg (sym pi "SOUND")} = m
      test ${lib.escapeShellArg (unit yanyu).environment.JANUS_PLAYER_CONNECTOR} = vga
      test -z ${lib.escapeShellArg (unit yanyu).environment.JANUS_PLAYER_HDMI}
      test ${lib.escapeShellArg (pkgOf yanyu "kodi-gbm-vaapi").pname} = kodi-gbm-vaapi
      test ${lib.escapeShellArg (sym yanyu "SOUND")} = n
      test ${lib.escapeShellArg (unit rock).environment.JANUS_PLAYER_CONNECTOR} = hdmi
      test ${lib.escapeShellArg (pkgOf rock "kodi-gbm-request").pname} = kodi-gbm-request
      test ${lib.escapeShellArg (sym rock "DRM_DW_HDMI_I2S_AUDIO")} = m
      test ${lib.escapeShellArg (sym rock "SOUND")} = m
      test ${lib.escapeShellArg (unit guest).environment.JANUS_PLAYER_CONNECTOR} = Virtual-1
      test -z ${lib.escapeShellArg (unit guest).environment.JANUS_PLAYER_HDMI}
      test ${lib.escapeShellArg (pkgOf guest "kodi-gbm-vaapi").pname} = kodi-gbm-vaapi
      test ${lib.escapeShellArg (unit nuc).environment.JANUS_PLAYER_CONNECTOR} = hdmi
      test ${lib.escapeShellArg (unit nuc).environment.JANUS_PLAYER_HDMI} = 0
      test ${lib.escapeShellArg (pkgOf nuc "kodi-gbm-vaapi").pname} = kodi-gbm-vaapi
      test ${lib.escapeShellArg (sym nuc "DRM_I915")} = m
      test ${lib.escapeShellArg (sym nuc "SND_HDA_CODEC_HDMI")} = m
      test ${lib.escapeShellArg (unit nucDp).environment.JANUS_PLAYER_CONNECTOR} = dp
      test ${lib.escapeShellArg (unit nucDp).environment.JANUS_PLAYER_HDMI} = 0
      test ${lib.escapeShellArg (pkgOf nucDp "kodi-gbm-vaapi").pname} = kodi-gbm-vaapi
      test ${lib.escapeShellArg (sym nucDp "DRM_I915")} = m
      test ${lib.escapeShellArg (sym nucDp "SND_HDA_CODEC_HDMI")} = m
      test ${lib.escapeShellArg (unit vim1).environment.JANUS_PLAYER_CONNECTOR} = hdmi
      test ${lib.escapeShellArg (pkgOf vim1 "kodi-gbm-amlogic").pname} = kodi-gbm-amlogic
      test ${lib.escapeShellArg (sym vim1 "VIDEO_MESON_VDEC")} = m
      test ${lib.escapeShellArg (sym vim1 "DRM_DW_HDMI_I2S_AUDIO")} = m
      if printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " guest.config.boot.kernelParams)} | grep -q '^video='; then
        echo "virtio sets a kernel video mode" >&2
        exit 1
      fi
      if grep -q 'grep -q HDMI' "$script"; then
        echo "the player matches the uppercase HDMI string" >&2
        exit 1
      fi
      sed -n '/# BEGIN hdmi-pcm/,/# END hdmi-pcm/p' "$script" | sed '1d;$d' > pick.awk
      cat > cards-pi << 'EOF'
       0 [vc4hdmi0       ]: vc4-hdmi - vc4-hdmi-0
                            vc4-hdmi-0
       1 [vc4hdmi1       ]: vc4-hdmi - vc4-hdmi-1
                            vc4-hdmi-1
      EOF
      cat > pcm-pi << 'EOF'
      00-00: MAI PCM i2s-hifi-0 : MAI PCM i2s-hifi-0 : playback 1
      01-00: MAI PCM i2s-hifi-0 : MAI PCM i2s-hifi-0 : playback 1
      EOF
      cat > cards-meson << 'EOF'
       0 [MESONGXAUDIO   ]: meson-gx-audio - meson-gx-audio
                            meson-gx-audio
      EOF
      cat > pcm-meson << 'EOF'
      00-00: MM-OUT-A : MM-OUT-A : playback 1
      00-02: HDMI-OUT : HDMI-OUT : playback 1
      EOF
      cat > cards-rock << 'EOF'
       0 [HDMI          ]: simple-card - HDMI
                            rockchip,hdmi
      EOF
      cat > pcm-rock << 'EOF'
      00-00: rockchip-i2s-hifi-0 : rockchip-i2s-hifi-0 : playback 1
      EOF
      cat > cards-cap << 'EOF'
       0 [PCH           ]: HDA-Intel - HDA Intel PCH
                            HDA Intel PCH
      EOF
      cat > pcm-cap << 'EOF'
      00-03: HDMI 0 : HDMI 0 : capture 1
      00-07: HDMI 1 : HDMI 1 : playback 1
      EOF
      got=$(awk -v want=1 -f pick.awk cards-pi pcm-pi)
      test "$got" = "1 0"
      got=$(awk -v want=0 -f pick.awk cards-meson pcm-meson)
      test "$got" = "0 2"
      got=$(awk -v want=0 -f pick.awk cards-rock pcm-rock)
      test "$got" = "0 0"
      got=$(awk -v want=0 -f pick.awk cards-cap pcm-cap)
      test "$got" = "0 7"
      got=$(awk -v want=1 -f pick.awk cards-meson pcm-meson)
      test -z "$got"
      test ${
        if on off
        then "yes"
        else "no"
      } = no
      echo ok > "$out"
    '';
  eval-player-rpi1 = fail "eval-player-rpi1" [
    {
      janus.hardware.board = "rpi1";
      janus.access.ssh.authorizedKeys = [key];
      janus.video.enable = true;
      janus.video.output = "hdmi";
      janus.setTop.player.enable = true;
    }
  ];
  eval-player-zero = fail "eval-player-zero" [
    {
      janus.hardware.board = "rpi-zero-2w";
      janus.access.ssh.authorizedKeys = [key];
      janus.video.enable = true;
      janus.video.output = "hdmi";
      janus.setTop.player.enable = true;
    }
  ];
  # T-0197. The broken libmad condition is the 32-bit ARM branch only.
  # aarch64, x86_64, and riscv64 stay on the unpatched nixpkgs package.
  eval-libmad-arm = let
    drv = pkg: builtins.unsafeDiscardOutputDependency pkg.drvPath;
    host = name: extra:
      mk (
        [
          {
            janus.hardware.board = name;
            janus.access.ssh.authorizedKeys = [key];
          }
        ]
        ++ extra
      );
    elaborate = lib.systems.elaborate;
    processor = system: (elaborate system).uname.processor;
    hitsArm = p: builtins.match ".*(arm|ARM).*" p != null;
    pi1Platform = elaborate lib.systems.examples.raspberryPi;
    wantPatch = name: path: ''
      if ! grep -q libmad-cmake-and.patch ${path}; then
        echo "${name} libmad is missing the ARM CMake patch (T-0197)" >&2
        exit 1
      fi
    '';
    wantPlain = name: path: ''
      if grep -q libmad-cmake-and.patch ${path}; then
        echo "${name} libmad carries the ARM CMake patch (T-0197)" >&2
        exit 1
      fi
    '';
    rpi2 = host "rpi2" [];
    rpi2Emu = host "rpi2" [{janus.build.strategy = "emulated";}];
    rpi1 = host "rpi1" [];
    rpi1Emu = host "rpi1" [{janus.build.strategy = "emulated";}];
    rpi4 = host "rpi4" [];
    rpi4Cross = host "rpi4" [{janus.build.strategy = "cross";}];
    vf2 = host "visionfive2" [];
    x86 = mk [base];
  in
    assert (elaborate "armv7l-linux").is32bit && processor "armv7l-linux" == "armv7l" && hitsArm (processor "armv7l-linux");
    assert (elaborate "armv6l-linux").is32bit && processor "armv6l-linux" == "armv6l" && hitsArm (processor "armv6l-linux");
    assert pi1Platform.is32bit && pi1Platform.uname.processor == "armv6l" && hitsArm pi1Platform.uname.processor;
    assert !(elaborate "aarch64-linux").is32bit && processor "aarch64-linux" == "aarch64" && !(hitsArm (processor "aarch64-linux"));
    assert !(elaborate "x86_64-linux").is32bit && processor "x86_64-linux" == "x86_64" && !(hitsArm (processor "x86_64-linux"));
    assert !(elaborate "riscv64-linux").is32bit && processor "riscv64-linux" == "riscv64" && !(hitsArm (processor "riscv64-linux"));
      pkgs.runCommand "eval-libmad-arm" {
        nativeBuildInputs = [pkgs.patch];
      } ''
        if grep -q 9dd96b40 ${self.inputs.nixpkgs}/pkgs/by-name/li/libmad/package.nix; then
          echo "nixpkgs libmad already fetches 9dd96b40; remove the Janus overlay (T-0197)" >&2
          exit 1
        fi
        ${wantPatch "rpi2" (drv rpi2.pkgs.libmad)}
        ${wantPatch "rpi2 emulated" (drv rpi2Emu.pkgs.libmad)}
        ${wantPatch "rpi1" (drv rpi1.pkgs.libmad)}
        ${wantPatch "rpi1 emulated" (drv rpi1Emu.pkgs.libmad)}
        ${wantPlain "rpi4" (drv rpi4.pkgs.libmad)}
        ${wantPlain "rpi4 cross" (drv rpi4Cross.pkgs.libmad)}
        ${wantPlain "visionfive2" (drv vf2.pkgs.libmad)}
        ${wantPlain "x86_64" (drv x86.pkgs.libmad)}
        cp ${pkgs.libmad.src}/CMakeLists.txt CMakeLists.txt
        chmod u+w CMakeLists.txt
        bit64=$(grep -n 'CMAKE_SIZEOF_VOID_P EQUAL 8' CMakeLists.txt | head -1 | cut -d: -f1)
        arm=$(grep -nF 'MATCHES ".*(arm|ARM).*"' CMakeLists.txt | head -1 | cut -d: -f1)
        bad=$(grep -nF 'if(ASO and FALSE)' CMakeLists.txt | head -1 | cut -d: -f1)
        test -n "$bit64" -a -n "$arm" -a -n "$bad"
        test "$bit64" -lt "$arm"
        test "$arm" -lt "$bad"
        next=$(awk -v start="$arm" 'NR > start && /elseif/ { print NR; exit }' CMakeLists.txt)
        test -n "$next"
        test "$bad" -lt "$next"
        patch -p1 < ${../pkgs/libmad-cmake-and.patch}
        if grep -q 'if(ASO and FALSE)' CMakeLists.txt; then
          echo "patch left the lowercase and in place (T-0197)" >&2
          exit 1
        fi
        grep -q 'if(ASO AND FALSE)' CMakeLists.txt
        echo ok > "$out"
      '';
  # T-0204. The wrapper PATH is the package bin plus gs, dc, and the
  # shell tools. It is not the build sandbox. The same rewrite applies
  # on a native x86_64 image and on a cross rpi1 image. An emulated Pi 1
  # builds on the board, so the store name omits the vendor triple.
  # The path strings are discarded so this check stays evaluation.
  eval-foo2zjs-path = let
    host = name: extra:
      mk (
        [
          {
            janus.hardware.board = name;
            janus.access.ssh.authorizedKeys = [key];
          }
        ]
        ++ extra
      );
    pathOf = x: builtins.unsafeDiscardStringContext (toString (lib.getBin x));
    patchOf = os: builtins.unsafeDiscardStringContext os.pkgs.foo2zjs.drvAttrs.postPatch;
    forbidden = os:
      pkgs.writeText "foo2zjs-forbidden" (
        lib.concatStringsSep "\n" os.config.system.forbiddenDependenciesRegexes
      );
    check = label: os: ''
      text=${lib.escapeShellArg (patchOf os)}
      line=$(printf '%s\n' "$text" | grep 'iPATH=$out/bin:' | head -1)
      if [ -z "$line" ]; then
        echo "${label} foo2zjs postPatch has no wrapper PATH (T-0204)" >&2
        exit 1
      fi
      case "$line" in
        'sed -e "/BASENAME=/iPATH=$out/bin:/nix/store/'*) ;;
        *)
          echo "${label} foo2zjs wrapper PATH does not start at the package bin (T-0204)" >&2
          exit 1
          ;;
      esac
      case "$line" in
        *'$PATH'*)
          echo "${label} foo2zjs wrapper still copies the build PATH (T-0204)" >&2
          exit 1
          ;;
      esac
      while read -r dir; do
        store=$(basename "$(dirname "$dir")")
        if grep -E -q -f ${forbidden os} <<< "$store"; then
          echo "${label} foo2zjs wrapper PATH names $store (T-0204)" >&2
          exit 1
        fi
      done < <(printf '%s\n' "$line" | tr ':' '\n')
      for need in ${lib.concatMapStringsSep " " (p: lib.escapeShellArg "${pathOf p}/bin") [
        os.pkgs.bc
        os.pkgs.ghostscript
        os.pkgs.coreutils
        os.pkgs.gnused
      ]}; do
        case "$line" in
          *"$need"*) ;;
          *)
            echo "${label} foo2zjs wrapper PATH misses $need (T-0204)" >&2
            exit 1
            ;;
        esac
      done
    '';
    x86 = mk [base];
    rpi1 = host "rpi1" [];
    rpi1Emu = host "rpi1" [{janus.build.strategy = "emulated";}];
    rpi2 = host "rpi2" [];
    rpi4 = host "rpi4" [];
    rpi4Cross = host "rpi4" [{janus.build.strategy = "cross";}];
    vf2 = host "visionfive2" [];
    nixpkgsFoo = "${self.inputs.nixpkgs}/pkgs/by-name/fo/foo2zjs/package.nix";
  in
    assert x86.pkgs.foo2zjs.stdenv.hostPlatform.system == "x86_64-linux";
    assert rpi1.pkgs.foo2zjs.stdenv.hostPlatform.system == "armv6l-linux";
    assert rpi1Emu.pkgs.foo2zjs.stdenv.hostPlatform.system == "armv6l-linux";
    assert rpi1Emu.pkgs.stdenv.buildPlatform.system == "armv6l-linux";
    assert rpi2.pkgs.foo2zjs.stdenv.hostPlatform.system == "armv7l-linux";
    assert rpi4.pkgs.foo2zjs.stdenv.hostPlatform.system == "aarch64-linux";
    assert rpi4Cross.pkgs.foo2zjs.stdenv.hostPlatform.system == "aarch64-linux";
    assert vf2.pkgs.foo2zjs.stdenv.hostPlatform.system == "riscv64-linux";
      pkgs.runCommand "eval-foo2zjs-path" {} ''
        if grep -q 'iPATH=$out/bin:$PATH' ${nixpkgsFoo}; then
          :
        elif grep -E -q 'iPATH=.*\$PATH' ${nixpkgsFoo}; then
          echo "nixpkgs foo2zjs still copies the build PATH with a different line; update the Janus overlay (T-0204)" >&2
          exit 1
        else
          echo "nixpkgs foo2zjs no longer copies the build PATH; remove the Janus overlay (T-0204)" >&2
          exit 1
        fi
        ${check "x86_64" x86}
        ${check "rpi4" rpi4}
        ${check "rpi1" rpi1}
        ${check "rpi1 emulated" rpi1Emu}
        ${check "rpi2" rpi2}
        ${check "rpi4 cross" rpi4Cross}
        ${check "visionfive2" vf2}
        echo ok > "$out"
      '';
  # T-0204. The installed wrappers keep the rewritten PATH, and the
  # foo2zjs closure stays off system.forbiddenDependenciesRegexes.
  # x86_64 is the native package. rpi1 is the cross package whose
  # unfixed closure ends in armv6l-unknown-linux-gnueabihf-gcc.
  eval-foo2zjs-wrapper = let
    host = name: extra:
      mk (
        [
          {
            janus.hardware.board = name;
            janus.access.ssh.authorizedKeys = [key];
          }
        ]
        ++ extra
      );
    pathOf = x: builtins.unsafeDiscardStringContext (toString (lib.getBin x));
    forbidden = os:
      pkgs.writeText "foo2zjs-forbidden" (
        lib.concatStringsSep "\n" os.config.system.forbiddenDependenciesRegexes
      );
    inspect = label: os: let
      pkg = os.pkgs.foo2zjs;
      closure = pkgs.closureInfo {rootPaths = [pkg];};
    in ''
      pkg=${pkg}
      for wrap in "$pkg"/bin/*wrapper; do
        line=$(grep '^PATH=' "$wrap" | head -1)
        if [ -z "$line" ]; then
          echo "${label} $wrap has no PATH (T-0204)" >&2
          exit 1
        fi
        case "$line" in
          PATH=$pkg/bin:*) ;;
          *)
            echo "${label} $wrap PATH does not start at the package bin (T-0204)" >&2
            exit 1
            ;;
        esac
        case "$line" in
          *'$PATH'*)
            echo "${label} $wrap still copies the build PATH (T-0204)" >&2
            exit 1
            ;;
        esac
        while read -r dir; do
          store=$(basename "$(dirname "$dir")")
          if grep -E -q -f ${forbidden os} <<< "$store"; then
            echo "${label} $wrap PATH names $store (T-0204)" >&2
            exit 1
          fi
        done < <(printf '%s\n' "$line" | tr ':' '\n')
        for need in ${lib.concatMapStringsSep " " (p: lib.escapeShellArg "${pathOf p}/bin") [
        os.pkgs.bc
        os.pkgs.ghostscript
        os.pkgs.coreutils
        os.pkgs.gnused
      ]}; do
          case "$line" in
            *"$need"*) ;;
            *)
              echo "${label} $wrap PATH misses $need (T-0204)" >&2
              exit 1
              ;;
          esac
        done
      done
      while read -r store; do
        if grep -E -q -f ${forbidden os} <<< "$(basename "$store")"; then
          echo "${label} foo2zjs closure keeps $store (T-0204)" >&2
          exit 1
        fi
      done < ${closure}/store-paths
    '';
    x86 = mk [base];
    rpi1 = host "rpi1" [];
  in
    pkgs.runCommand "eval-foo2zjs-wrapper" {
      nativeBuildInputs = [pkgs.bash pkgs.coreutils pkgs.gnugrep];
    } ''
      ${inspect "x86_64" x86}
      ${inspect "rpi1" rpi1}
      ${x86.pkgs.foo2zjs}/bin/foo2xqx-wrapper -V >/dev/null
      printf '%%!PS\n/Times-Roman findfont 12 scalefont setfont\n72 720 moveto (janus) show\nshowpage\n' \
        | ${x86.pkgs.foo2zjs}/bin/foo2xqx-wrapper -p a4 -n 1 > job
      test -s job
      echo ok > "$out"
    '';
  # T-0198. The cross build script runs buildPackages. The image links
  # stay the board bash and coreutils. The firmware check does too.
  # riscv64 defaults to cross. aarch64 does so only when strategy is cross.
  eval-cross-build-tools = let
    drv = pkg: builtins.unsafeDiscardOutputDependency pkg.drvPath;
    rpi2 = mk [
      {
        janus.hardware.board = "rpi2";
        janus.access.ssh.authorizedKeys = [key];
      }
    ];
    rpi2Slots = mk [
      {
        janus.hardware.board = "rpi2";
        janus.access.ssh.authorizedKeys = [key];
        janus.storage.slots.enable = true;
      }
    ];
    rpi1 = mk [
      {
        janus.hardware.board = "rpi1";
        janus.access.ssh.authorizedKeys = [key];
        janus.hardware.peripherals.desk = {
          class = "printer";
          model = "hp-laserjet-p1007";
          firmware.file = ./fixtures/sihpP1005.dl;
        };
      }
    ];
    rpi4Cross = mk [
      {
        janus.hardware.board = "rpi4";
        janus.access.ssh.authorizedKeys = [key];
        janus.build.strategy = "cross";
      }
    ];
    vf2 = mk [
      {
        janus.hardware.board = "visionfive2";
        janus.access.ssh.authorizedKeys = [key];
      }
    ];
    x86 = mk [base];
    fw = builtins.head rpi1.config.system.build.janusPrinterFirmware;
  in
    pkgs.runCommand "eval-cross-build-tools" {
      nativeBuildInputs = [pkgs.python3];
    } ''
      python3 - <<'PY'
      import pathlib, sys
      def body(path):
          return pathlib.Path(path).read_text().replace("\\n", "\n").replace('\\"', '"')
      def line_with(text, needle):
          hits = [line for line in text.splitlines() if needle in line]
          if not hits:
              sys.exit("missing " + needle)
          return hits[0]
      def check_image(label, path, triple):
          text = body(path)
          path_line = line_with(text, "export PATH=")
          if triple in path_line:
              sys.exit(label + " PATH runs a target binary (T-0198)")
          for needle in ("rootfs/bin/sh", "rootfs/usr/bin/env"):
              link = line_with(text, needle)
              if triple not in link:
                  sys.exit(label + " image link is not the board binary: " + needle)
      def check_native(label, path):
          text = body(path)
          path_line = line_with(text, "export PATH=")
          link = line_with(text, "rootfs/usr/bin/env")
          foreign = ("armv6l", "armv7l", "aarch64-unknown", "riscv64-unknown")
          for name in foreign:
              if name in path_line or name in link:
                  sys.exit(label + " image names a foreign binary (T-0198)")
      check_image("rpi2", "${drv rpi2.config.system.build.janusImage}", "armv7l-unknown-linux-gnueabihf")
      check_image("rpi2 slots", "${drv rpi2Slots.config.system.build.janusSlotImages}", "armv7l-unknown-linux-gnueabihf")
      check_image("rpi1", "${drv rpi1.config.system.build.janusImage}", "armv6l-unknown-linux-gnueabihf")
      check_image("rpi4 cross", "${drv rpi4Cross.config.system.build.janusImage}", "aarch64-unknown-linux-gnu")
      check_image("visionfive2", "${drv vf2.config.system.build.janusImage}", "riscv64-unknown-linux-gnu")
      check_native("x86_64", "${drv x86.config.system.build.janusImage}")
      firmware = body("${drv fw}")
      if "bash-interactive-arm" in firmware or "coreutils-arm" in firmware:
          sys.exit("firmware check runs a target binary (T-0198)")
      if "export PATH=" not in firmware:
          sys.exit("firmware check has no PATH")
      PY
      echo ok > "$out"
    '';
  # T-0200. The cross wrapper exports $CC and $PKG_CONFIG. Bare cc and
  # pkg-config are absent. armv6l, armv7l, and riscv64 default to cross.
  # aarch64 does so when strategy is cross. The native build uses the
  # same two variables. A Bluetooth dongle builds janus-bt-agent there.
  eval-cross-cc = let
    drv = pkg: builtins.unsafeDiscardOutputDependency pkg.drvPath;
    printer = {
      janus.hardware.peripherals.study = {
        class = "printer";
        model = "brother-hl-l2320d";
      };
      janus.hardware.peripherals.speaker = {
        class = "bluetooth";
        match.usbVendorProduct = "0a12:0001";
      };
      janus.print = {
        enable = true;
        share.zones = ["wan"];
        printers.study.peripheral = "study";
      };
      janus.audio.enable = true;
      janus.audio.playback.output = "bluetooth";
    };
    host = board: extra:
      mk [
        {janus.hardware.board = board;}
        {janus.access.ssh.authorizedKeys = [key];}
        printer
        extra
      ];
    rpi1 = host "rpi1" {};
    rpi2 = host "rpi2" {};
    rpi4 = host "rpi4" {janus.build.strategy = "cross";};
    vf2 = host "visionfive2" {};
    x86 = host "x86_64-test" {};
    check = label: pkg: triple: ''
      drv="${drv pkg}"
      case "$drv" in
        *${triple}*) ;;
        *) echo "${label} drv is not ${triple}: $drv" >&2; exit 1 ;;
      esac
      phase=$(sed -n 's/.*("buildPhase","\([^"]*\)").*/\1/p' "$drv")
      test -n "$phase"
      case "$phase" in
        *'$CC '*) ;;
        *) echo "${label} buildPhase does not call \$CC (T-0200)" >&2; exit 1 ;;
      esac
      case "$phase" in
        *'$PKG_CONFIG '*) ;;
        *) echo "${label} buildPhase does not call \$PKG_CONFIG (T-0200)" >&2; exit 1 ;;
      esac
      bare=$(printf '%s\n' "$phase" | sed 's/\$CC//g; s/\$PKG_CONFIG//g')
      case "$bare" in
        *'cc '*|*'pkg-config'*)
          echo "${label} buildPhase calls a bare compiler tool (T-0200)" >&2
          exit 1
          ;;
      esac
    '';
  in
    pkgs.runCommand "eval-cross-cc" {} ''
      set -eu
      ${check "rpi1 usb" rpi1.config.system.build.janusUsbOne "janus-usb-one-armv6l-unknown-linux-gnueabihf"}
      ${check "rpi1 bt" rpi1.config.system.build.janusBtAgent "janus-bt-agent-armv6l-unknown-linux-gnueabihf"}
      ${check "rpi2 usb" rpi2.config.system.build.janusUsbOne "janus-usb-one-armv7l-unknown-linux-gnueabihf"}
      ${check "rpi2 bt" rpi2.config.system.build.janusBtAgent "janus-bt-agent-armv7l-unknown-linux-gnueabihf"}
      ${check "rpi4 usb" rpi4.config.system.build.janusUsbOne "janus-usb-one-aarch64-unknown-linux-gnu"}
      ${check "rpi4 bt" rpi4.config.system.build.janusBtAgent "janus-bt-agent-aarch64-unknown-linux-gnu"}
      ${check "vf2 usb" vf2.config.system.build.janusUsbOne "janus-usb-one-riscv64-unknown-linux-gnu"}
      ${check "vf2 bt" vf2.config.system.build.janusBtAgent "janus-bt-agent-riscv64-unknown-linux-gnu"}
      ${check "x86 usb" x86.config.system.build.janusUsbOne "janus-usb-one-0.drv"}
      ${check "x86 bt" x86.config.system.build.janusBtAgent "janus-bt-agent-0.drv"}
      echo ok > "$out"
    '';
  # T-0131. The cross drv must not name cronet-go. The emulated drv must.
  # Discard the output dependency so the check reads the .drv and does not
  # build sing-box (T-0025).
  eval-cross-sing-box = let
    drv = pkg: builtins.unsafeDiscardOutputDependency pkg.drvPath;
    crossed = mk [
      {
        janus.hardware.board = "rpi4";
        janus.access.ssh.authorizedKeys = [key];
        janus.build.strategy = "cross";
      }
    ];
    emulated = mk [
      {
        janus.hardware.board = "rpi4";
        janus.access.ssh.authorizedKeys = [key];
      }
    ];
  in
    pkgs.runCommand "eval-cross-sing-box" {} ''
      if grep -q cronet-go ${drv crossed.pkgs.sing-box}; then
        echo "cross sing-box still builds cronet-go (T-0131)" >&2
        exit 1
      fi
      if ! grep -q cronet-go ${drv emulated.pkgs.sing-box}; then
        echo "emulated sing-box dropped cronet-go (T-0131)" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-player-without-video = fail "eval-player-without-video" [
    {
      janus.hardware.board = "le-potato";
      janus.access.ssh.authorizedKeys = [key];
      janus.setTop.player.enable = true;
    }
  ];
  eval-print-off = let
    os = mk [
      base
      {
        janus.print.printers.bad.peripheral = "missing";
        janus.print.printers."9bad".peripheral = "missing";
        janus.hardware.peripherals.study = {
          class = "printer";
          model = "brother-hl-l2400dw";
        };
      }
    ];
  in
    pkgs.runCommand "eval-print-off" {} ''
      test ${pkgOn os "cups"} = no
      test ${pkgOn os "ipp-usb"} = no
      test ${gsOn os} = no
      test ${pkgOn os "brlaser"} = no
      test ${pkgOn os "foo2zjs"} = no
      test ${pkgOn os "cups-filters"} = no
      test ${pkgOn os "cups-browsed"} = no
      test ${pkgOn os "hplip"} = no
      test ${yesno (lib.elem "usblp" os.config.boot.blacklistedKernelModules)} = no
      test ${yesno os.config.services.avahi.enable} = no
      test ${yesno os.config.janus.print.enable} = no
      echo ok > "$out"
    '';
  eval-print-empty = fail "eval-print-empty" [
    base
    {janus.print.enable = true;}
  ];
  eval-print-no-zone = fail "eval-print-no-zone" [
    base
    {
      janus.hardware.peripherals.study = {
        class = "printer";
        model = "brother-hl-l2400dw";
      };
      janus.print = {
        enable = true;
        printers.study.peripheral = "study";
      };
    }
  ];
  eval-print-empty-list = fail "eval-print-empty-list" [
    base
    {
      janus.hardware.peripherals.study = {
        class = "printer";
        model = "brother-hl-l2400dw";
      };
      janus.print = {
        enable = true;
        share.zones = [];
        printers.study.peripheral = "study";
      };
    }
  ];
  eval-print-home-zone = failMsg "eval-print-home-zone" "names a zone this firewall does not define" [
    base
    {
      janus.network.lans.home = {
        members = ["lan"];
        address = "192.168.10.1";
        prefixLength = 24;
        zone = "lan";
      };
      janus.hardware.peripherals.study = {
        class = "printer";
        model = "brother-hl-l2400dw";
      };
      janus.print = {
        enable = true;
        share.zones = ["home"];
        printers.study.peripheral = "study";
      };
    }
  ];
  eval-print-bad-zone = fail "eval-print-bad-zone" [
    base
    {
      janus.hardware.peripherals.study = {
        class = "printer";
        model = "brother-hl-l2400dw";
      };
      janus.print = {
        enable = true;
        share.zones = ["nope"];
        printers.study.peripheral = "study";
      };
    }
  ];
  eval-print-bad-name = fail "eval-print-bad-name" [
    base
    {
      janus.hardware.peripherals.study = {
        class = "printer";
        model = "brother-hl-l2400dw";
      };
      janus.print = {
        enable = true;
        share.zones = ["wan"];
        printers."9bad".peripheral = "study";
      };
    }
  ];
  eval-print-long-name = fail "eval-print-long-name" [
    base
    {
      janus.hardware.peripherals.study = {
        class = "printer";
        model = "brother-hl-l2400dw";
      };
      janus.print = {
        enable = true;
        share.zones = ["wan"];
        printers."abcdefghijklmnopqrstuvwxyzabcdefg".peripheral = "study";
      };
    }
  ];
  eval-print-dup-peripheral = fail "eval-print-dup-peripheral" [
    base
    {
      janus.hardware.peripherals.study = {
        class = "printer";
        model = "brother-hl-l2400dw";
      };
      janus.print = {
        enable = true;
        share.zones = ["wan"];
        printers.study.peripheral = "study";
        printers.study-2.peripheral = "study";
      };
    }
  ];
  eval-print-not-printer = fail "eval-print-not-printer" [
    base
    {
      janus.hardware.peripherals.stick = {
        class = "wifi";
        match.usbVendorProduct = "0bda:818b";
      };
      janus.print = {
        enable = true;
        share.zones = ["wan"];
        printers.stick.peripheral = "stick";
      };
    }
  ];
  eval-print-bad-model = fail "eval-print-bad-model" [
    base
    {
      janus.hardware.peripherals.study = {
        class = "printer";
        model = "nope";
      };
    }
  ];
  eval-print-model-on-wifi = fail "eval-print-model-on-wifi" [
    base
    {
      janus.hardware.peripherals.stick = {
        class = "wifi";
        match.usbVendorProduct = "0bda:818b";
        model = "brother-hl-l2400dw";
      };
    }
  ];
  eval-print-mac = fail "eval-print-mac" [
    base
    {
      janus.hardware.peripherals.study = {
        class = "printer";
        model = "brother-hl-l2400dw";
        match.mac = "aa:bb:cc:dd:ee:ff";
      };
    }
  ];
  eval-print-parallel = fail "eval-print-parallel" [
    base
    {
      janus.hardware.peripherals.study = {
        class = "printer";
        model = "brother-hl-l2400dw";
        match.usbPath = "lp0";
      };
    }
  ];
  eval-print-two-same = fail "eval-print-two-same" [
    base
    {
      janus.hardware.peripherals.a = {
        class = "printer";
        model = "brother-hl-l2320d";
      };
      janus.hardware.peripherals.b = {
        class = "printer";
        model = "brother-hl-l2320d";
      };
    }
  ];
  eval-print-shared-token = fail "eval-print-shared-token" [
    base
    {
      janus.hardware.peripherals.brother = {
        class = "printer";
        model = "brother-dcp-7080";
      };
      janus.hardware.peripherals.lenovo = {
        class = "printer";
        model = "lenovo-m7605d";
      };
    }
  ];
  eval-print-two-mixed = fail "eval-print-two-mixed" [
    base
    {
      janus.hardware.peripherals.a = {
        class = "printer";
        model = "brother-hl-l2320d";
        match.usbPath = "1-1.2";
      };
      janus.hardware.peripherals.b = {
        class = "printer";
        model = "brother-hl-l2320d";
        match.serial = "ABC";
      };
    }
  ];
  eval-print-p1007-magic = fail "eval-print-p1007-magic" [
    base
    {
      janus.hardware.peripherals.desk = {
        class = "printer";
        model = "hp-laserjet-p1007";
        firmware.file = ./fixtures/sihpP1005.img;
      };
    }
  ];
  eval-print-p1007-installer = fail "eval-print-p1007-installer" [
    base
    {
      janus.hardware.peripherals.desk = {
        class = "printer";
        model = "hp-laserjet-p1007";
        firmware.file = ./fixtures/setup.exe;
      };
    }
  ];
  eval-print-p1007-name = fail "eval-print-p1007-name" [
    base
    {
      janus.hardware.peripherals.desk = {
        class = "printer";
        model = "hp-laserjet-p1007";
        firmware.file = ./fixtures/pjl-acl.dl;
      };
    }
  ];
  eval-print-p1006-name = fail "eval-print-p1006-name" [
    base
    {
      janus.hardware.peripherals.desk = {
        class = "printer";
        model = "hp-laserjet-p1006";
        firmware.file = ./fixtures/sihpP1005.dl;
      };
    }
  ];
  eval-print-m1005-file = fail "eval-print-m1005-file" [
    base
    {
      janus.hardware.peripherals.desk = {
        class = "printer";
        model = "hp-laserjet-m1005";
        firmware.file = ./fixtures/sihpP1005.dl;
      };
    }
  ];
  eval-print-p1007-missing = fail "eval-print-p1007-missing" [
    base
    {
      janus.hardware.peripherals.desk = {
        class = "printer";
        model = "hp-laserjet-p1007";
      };
    }
  ];
  eval-print-firmware-other = fail "eval-print-firmware-other" [
    base
    {
      janus.hardware.peripherals.study = {
        class = "printer";
        model = "brother-hl-l2320d";
        firmware.file = ./fixtures/sihpP1005.dl;
      };
    }
  ];
  # toplevel.type also evaluates the Soloist archive assertion. That fetch is
  # not this check. Read only the UDP 5353 assertion (T-0186).
  eval-print-soloist = let
    os = mk [
      base
      {
        janus.hardware.peripherals.study = {
          class = "printer";
          model = "brother-hl-l2400dw";
        };
        janus.print = {
          enable = true;
          share.zones = ["wan"];
          printers.study.peripheral = "study";
        };
        janus.soloist.enable = true;
      }
    ];
    hit = lib.findFirst (a: lib.hasInfix "T-0186" a.message) null os.config.assertions;
  in
    pkgs.runCommand "eval-print-soloist" {} ''
      test ${yesno (hit != null && !hit.assertion)} = yes
      echo ok > "$out"
    '';
  eval-print-wan = let
    os = mk [
      base
      {
        janus.hardware.peripherals.study = {
          class = "printer";
          model = "brother-hl-l2400dw";
        };
        janus.network.wans.uplink = {
          uplink = "wan";
          mode = "dhcp";
        };
        janus.print = {
          enable = true;
          share.zones = ["wan"];
          printers.study = {
            peripheral = "study";
            description = "书房";
            media = "Letter";
          };
        };
      }
    ];
  in
    pkgs.runCommand "eval-print-wan" {} ''
      test ${lib.concatStringsSep "," os.config.janus.firewall.services.print-ipp.zones} = wan
      test ${toString os.config.janus.firewall.services.print-ipp.port} = 631
      test ${os.config.janus.firewall.services.print-ipp.protocol} = tcp
      test ${yesno os.config.janus.firewall.services.print-ipp.confine} = yes
      test ${toString os.config.janus.firewall.services.print-mdns.port} = 5353
      test ${os.config.janus.firewall.services.print-mdns.protocol} = udp
      test ${yesno (os.config.janus.firewall.portForwards == {})} = yes
      test ${pkgOn os "cups"} = yes
      test ${pkgOn os "ipp-usb"} = yes
      test ${gsOn os} = no
      test ${pkgOn os "brlaser"} = no
      test ${pkgOn os "foo2zjs"} = no
      test ${pkgOn os "cups-filters"} = no
      test ${pkgOn os "cups-browsed"} = no
      test ${pkgOn os "hplip"} = no
      test ${udevOn os "ipp-usb"} = yes
      test ${udevOn os "foo2zjs"} = no
      test ${yesno os.config.services.printing.enable} = no
      test ${yesno os.config.services.printing.browsed.enable} = no
      test ${yesno os.config.services.ipp-usb.enable} = no
      test ${yesno os.config.hardware.sane.enable} = no
      test ${yesno (os.config.hardware.sane.extraBackends == [])} = yes
      test ${yesno os.config.services.avahi.enable} = yes
      test ${yesno os.config.services.avahi.nssmdns4} = yes
      test ${yesno (mdnsOn os)} = no
      test ${yesno (lib.elem "usblp" os.config.boot.blacklistedKernelModules)} = yes
      test ${yesno (os.config.systemd.services ? cups)} = yes
      test ${yesno (os.config.systemd.services ? ipp-usb)} = yes
      test ${yesno (os.config.systemd.services ? cups-browsed)} = no
      printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} | grep -q '0701'
      if printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} | grep -q 4817; then
        echo "driverless image matches the P1007 id" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q FWVER
      if printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q ghostscript; then
        echo "driverless queue script names ghostscript" >&2
        exit 1
      fi
      work=$(mktemp -d)
      cd "$work"
      printf '%s\n' ${lib.escapeShellArg (printScript os)} > queue.sh
      bash -n queue.sh
      grep -q HL-L2400DW queue.sh
      grep -q 'Bus %03d Device %03d' queue.sh
      grep -q 'A set port does not take another loopback service' queue.sh
      grep -q 'bin/ipp-usb' queue.sh
      if printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'modprobe usblp'; then
        echo "queue script loads usblp" >&2
        exit 1
      fi
      test ${lib.concatStringsSep "," os.config.services.avahi.settings.server.allow-interfaces} = lo,eth0
      test ${yesno ((os.config.systemd.services.avahi-daemon.serviceConfig.ConfigurationDirectory or null) == null)} = yes
      printf '%s\n' ${lib.escapeShellArg os.config.systemd.units."avahi-daemon.service".text} | grep -qx 'ConfigurationDirectory='
      if printf '%s\n' ${lib.escapeShellArg os.config.systemd.units."avahi-daemon.service".text} | grep -q 'ConfigurationDirectory=avahi'; then
        echo "Avahi still creates /etc/avahi/services" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg os.config.systemd.services.cups.preStart} > pre.start
      conf=$(sed -n 's/.*ln -sfn \(\/nix\/store[^ ]*cupsd\.conf\).*/\1/p' pre.start)
      test -n "$conf"
      test -f "$conf"
      grep -q 'MaxRequestSize 256m' "$conf"
      grep -q 'T-0187' "$conf"
      grep -q 'CUPS-Add-Modify-Printer' "$conf"
      grep -q 'CUPS-Add-Modify-Class' "$conf"
      grep -q 'CUPS-Get-Document' "$conf"
      grep -q 'Set-Printer-Attributes' "$conf"
      grep -q 'Order allow,deny' "$conf"
      if grep -q '^MaxJobSize' "$conf"; then
        echo "MaxJobSize is not a CUPS 2.4 directive" >&2
        exit 1
      fi
      if grep -q 'CUPS-Add-Printer' "$conf"; then
        echo "policy names an operation CUPS does not implement" >&2
        exit 1
      fi
      if grep -q 'CUPS-Add-Class' "$conf"; then
        echo "policy names an operation CUPS does not implement" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg (printSpool os)} | grep -q readlink
      printf '%s\n' ${lib.escapeShellArg (printSpool os)} | grep -q '/proc/'
      echo ok > "$out"
    '';
  eval-print-zones = let
    os = mk [
      base
      {
        janus.network.vlans.guest-vlan = {
          port = "lan";
          id = 20;
        };
        janus.network.vlans.iot-vlan = {
          port = "lan";
          id = 30;
        };
        janus.network.lans.home = {
          members = ["lan"];
          address = "192.168.10.1";
          prefixLength = 24;
        };
        janus.network.lans.guest = {
          members = ["lan.20"];
          address = "192.168.20.1";
          prefixLength = 24;
        };
        janus.network.lans.iot = {
          members = ["lan.30"];
          address = "192.168.30.1";
          prefixLength = 24;
        };
        janus.hardware.peripherals.study = {
          class = "printer";
          model = "brother-hl-l2400dw";
        };
        janus.print = {
          enable = true;
          printers.study.peripheral = "study";
        };
      }
    ];
  in
    pkgs.runCommand "eval-print-zones" {} ''
      test ${lib.concatStringsSep "," os.config.janus.firewall.services.print-ipp.zones} = home
      test ${lib.concatStringsSep "," os.config.janus.firewall.services.print-mdns.zones} = home
      test ${os.config.janus.firewall.zones.home.input} = drop
      test ${yesno (os.config.janus.firewall.zones.home.interfaces == [])} = yes
      test ${lib.escapeShellArg (lib.concatStringsSep "," (lib.attrNames os.config.janus.firewall.zones))} = guest,home,iot,lan,mgmt,wan
      test ${lib.concatStringsSep "," os.config.services.avahi.settings.server.allow-interfaces} = lo,br-home
      test ${yesno (os.config.services.resolved.settings.Resolve.MulticastDNS == false)} = yes
      echo ok > "$out"
    '';
  eval-print-brlaser = let
    os = mk [
      base
      {
        janus.hardware.peripherals.study = {
          class = "printer";
          model = "brother-hl-l2320d";
        };
        janus.hardware.peripherals.lenovo = {
          class = "printer";
          model = "lenovo-m7605d";
          match.usbPath = "1-1.4";
        };
        janus.print = {
          enable = true;
          share.zones = ["wan"];
          printers.study.peripheral = "study";
        };
      }
    ];
  in
    pkgs.runCommand "eval-print-brlaser" {} ''
      test ${pkgOn os "brlaser"} = yes
      test ${gsOn os} = yes
      test ${pkgOn os "cups-filters"} = yes
      test ${pkgOn os "cups"} = yes
      test ${pkgOn os "ipp-usb"} = no
      test ${pkgOn os "foo2zjs"} = no
      test ${udevOn os "ipp-usb"} = no
      test ${udevOn os "foo2zjs"} = no
      test ${yesno (os.config.systemd.services ? ipp-usb)} = no
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'drv:///brlaser.drv/brl2320d.ppd'
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'HL-L2320D series'
      if printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'pick_usb "\$serial" "\$path" ""'; then
        echo "brlaser queue counts every USB printer" >&2
        exit 1
      fi
      if printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q br7080.ppd; then
        echo "unreferenced Lenovo queue was installed" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-print-pcl = let
    os = mk [
      base
      {
        janus.hardware.peripherals.desk = {
          class = "printer";
          model = "hp-laserjet-p2035";
        };
        janus.print = {
          enable = true;
          share.zones = ["wan"];
          printers.desk.peripheral = "desk";
        };
      }
    ];
  in
    pkgs.runCommand "eval-print-pcl" {} ''
      test ${gsOn os} = yes
      test ${pkgOn os "cups"} = yes
      test ${pkgOn os "brlaser"} = no
      test ${pkgOn os "ipp-usb"} = no
      test ${pkgOn os "foo2zjs"} = no
      test ${pkgOn os "cups-filters"} = no
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q janus-pcl-desk-ljet4
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q P2035
      echo ok > "$out"
    '';
  eval-print-p1007 = let
    os = mk [
      base
      {
        janus.hardware.peripherals.desk = {
          class = "printer";
          model = "hp-laserjet-p1007";
          firmware.file = ./fixtures/sihpP1005.dl;
          match.usbPath = "1-1.3";
        };
        janus.print = {
          enable = true;
          share.zones = ["wan"];
          printers.desk.peripheral = "desk";
        };
      }
    ];
    fw = builtins.head os.config.system.build.janusPrinterFirmware;
  in
    pkgs.runCommand "eval-print-p1007" {} ''
      test ${pkgOn os "foo2zjs"} = yes
      test ${gsOn os} = yes
      test ${pkgOn os "cups-filters"} = yes
      test ${pkgOn os "cups"} = yes
      test ${pkgOn os "ipp-usb"} = no
      test ${pkgOn os "brlaser"} = no
      test ${pkgOn os "hplip"} = no
      test ${udevOn os "foo2zjs"} = no
      test ${udevOn os "ipp-usb"} = no
      printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} | grep -q '03f0'
      printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} | grep -q 4817
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q FWVER
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q janus-foo
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'janus-usb://'
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'P1007 loaded$'
      if printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'P1007 all'; then
        echo "P1007 queue binds without FWVER" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q idVendor
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'waiting for the printer to return'
      if printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'firmware download failed'; then
        echo "firmware failure returns before the printer comes back" >&2
        exit 1
      fi
      work=$(mktemp -d)
      cd "$work"
      printf '%s\n' ${lib.escapeShellArg (printScript os)} > queue.sh
      bash -n queue.sh
      awk '
        /printer reset during firmware load/ { reset = NR }
        /waiting for the printer to return/ { if (reset && NR > reset) wait = 1 }
        END { exit !(reset && wait) }
      ' queue.sh
      if printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q '\[ -n "$path" \] && \[ -z "$serial" \]'; then
        echo "usbPath with an empty sysfs serial returns before discovery" >&2
        exit 1
      fi
      if printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'modprobe usblp'; then
        echo "P1007 loader uses usblp" >&2
        exit 1
      fi
      test -f ${fw}
      cmp ${./fixtures/sihpP1005.dl} ${fw}
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -F -q -- ${fw}
      ${pkgs.bash}/bin/bash ${../modules/janus/print/arm2hpdl.sh} ${./fixtures/pjl-acl.dl}
      if ${pkgs.bash}/bin/bash ${../modules/janus/print/arm2hpdl.sh} ${./fixtures/not-xqx.dl} 2>err; then
        echo "plain text passed the firmware check" >&2
        exit 1
      fi
      if grep -q sihpP1005 err; then
        echo "header check names sihpP1005.dl" >&2
        exit 1
      fi
      grep -q 'arm2hpdl PJL ACL download' err
      if ${pkgs.bash}/bin/bash ${../modules/janus/print/arm2hpdl.sh} ${./fixtures/sihpP1005.img}; then
        echo "raw img passed the firmware check" >&2
        exit 1
      fi
      grep -Ev '^(ensure |load_fw )' queue.sh > fun.sh
      sed "s|/sys/bus/usb/devices/|$PWD/sys/bus/usb/devices/|g" fun.sh > fun2.sh
      mkdir -p sys/bus/usb/devices/1-1.3
      printf '03f0\n' > sys/bus/usb/devices/1-1.3/idVendor
      cat > fake-id << 'EOF'
      #!/bin/sh
      if [ "$1" = --id ] && [ "$2" = 1-1.3 ]; then
        if [ -f "$PWD/fwver" ]; then
          printf '%s\n' 'direct usb://HP/LaserJet%20P1007?serial=AAA "HP LaserJet P1007" "HP LaserJet P1007" "MFG:Hewlett-Packard;MDL:HP LaserJet P1007;FWVER:2020;" ""'
        elif [ -f "$PWD/loc-fwver" ]; then
          printf '%s\n' 'direct usb://HP/LaserJet%20P1007?serial=AAA "HP LaserJet P1007" "HP LaserJet P1007" "MFG:Hewlett-Packard;MDL:HP LaserJet P1007;CMD:ACL;" "FWVER"'
        else
          printf '%s\n' 'direct usb://HP/LaserJet%20P1007?serial=AAA "HP LaserJet P1007" "HP LaserJet P1007" "MFG:Hewlett-Packard;MDL:HP LaserJet P1007;CMD:ACL;" ""'
        fi
      fi
      EOF
      chmod +x fake-id
      (
        . ./fun2.sh
        JANUS_USB=$PWD/fake-id
        loaded=$(pick_usb "" "1-1.3" P1007 loaded || true)
        if [ -n "$loaded" ]; then
          echo "usbPath bound the unloaded P1007: $loaded" >&2
          exit 1
        fi
        unloaded=$(pick_usb "" "1-1.3" P1007 unloaded || true)
        case "$unloaded" in
          janus-usb://1-1.3) ;;
          *) echo "empty location hid the usbPath device-id: $unloaded" >&2; exit 1 ;;
        esac
        touch loc-fwver
        loc=$(pick_usb "" "1-1.3" P1007 loaded || true)
        if [ -n "$loc" ]; then
          echo "FWVER in the location bound usbPath: $loc" >&2
          exit 1
        fi
        rm -f loc-fwver
        touch fwver
        ready=$(pick_usb "" "1-1.3" P1007 loaded || true)
        case "$ready" in
          janus-usb://1-1.3) ;;
          *) echo "usbPath missed FWVER in the fourth quoted field: $ready" >&2; exit 1 ;;
        esac
        gone=$(pick_usb "" "9-9.9" P1007 loaded || true)
        if [ -n "$gone" ]; then
          echo "a missing port bound usbPath: $gone" >&2
          exit 1
        fi
      )
      echo ok > "$out"
    '';
  eval-print-unused = let
    os = mk [
      base
      {
        janus.hardware.peripherals.study = {
          class = "printer";
          model = "brother-hl-l2320d";
        };
        janus.hardware.peripherals.air = {
          class = "printer";
          model = "brother-hl-l2400dw";
        };
        janus.hardware.peripherals.desk = {
          class = "printer";
          model = "hp-laserjet-p1007";
          firmware.file = ./fixtures/sihpP1005.dl;
          match.serial = "P1007-A";
        };
        janus.print = {
          enable = true;
          share.zones = ["wan"];
          printers.study.peripheral = "study";
        };
      }
    ];
    fw = builtins.head os.config.system.build.janusPrinterFirmware;
    passed = builtins.unsafeDiscardStringContext os.config.system.systemBuilderArgs.passedChecks;
  in
    pkgs.runCommand "eval-print-unused" {} ''
      test ${pkgOn os "brlaser"} = yes
      test ${gsOn os} = yes
      test ${pkgOn os "cups-filters"} = yes
      test ${pkgOn os "ipp-usb"} = no
      test ${pkgOn os "foo2zjs"} = no
      if printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q pjl-acl; then
        echo "unreferenced P1007 firmware was loaded" >&2
        exit 1
      fi
      if printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -F -q -- ${fw}; then
        echo "unreferenced P1007 firmware was loaded" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg passed} | grep -F -q -- ${fw}
      cmp ${./fixtures/sihpP1005.dl} ${fw}
      echo ok > "$out"
    '';
  # Print stays off. The header check is still a system build dependency (T-0195).
  eval-print-p1007-off = let
    os = mk [
      base
      {
        janus.hardware.peripherals.desk = {
          class = "printer";
          model = "hp-laserjet-p1007";
          firmware.file = ./fixtures/sihpP1005.dl;
        };
      }
    ];
    fw = builtins.head os.config.system.build.janusPrinterFirmware;
    passed = builtins.unsafeDiscardStringContext os.config.system.systemBuilderArgs.passedChecks;
  in
    pkgs.runCommand "eval-print-p1007-off" {} ''
      test ${pkgOn os "foo2zjs"} = no
      test ${pkgOn os "cups"} = no
      printf '%s\n' ${lib.escapeShellArg passed} | grep -F -q -- ${fw}
      cmp ${./fixtures/sihpP1005.dl} ${fw}
      echo ok > "$out"
    '';
  eval-print-p1005 = let
    os = mk [
      base
      {
        janus.hardware.peripherals.desk = {
          class = "printer";
          model = "hp-laserjet-p1005";
          firmware.file = ./fixtures/sihpP1005.dl;
        };
        janus.print = {
          enable = true;
          share.zones = ["wan"];
          printers.desk.peripheral = "desk";
        };
      }
    ];
  in
    pkgs.runCommand "eval-print-p1005" {} ''
      printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} | grep -q 3d17
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'P1005 loaded$'
      echo ok > "$out"
    '';
  eval-print-p1006 = let
    os = mk [
      base
      {
        janus.hardware.peripherals.desk = {
          class = "printer";
          model = "hp-laserjet-p1006";
          firmware.file = ./fixtures/sihpP1006.dl;
        };
        janus.print = {
          enable = true;
          share.zones = ["wan"];
          printers.desk.peripheral = "desk";
        };
      }
    ];
  in
    pkgs.runCommand "eval-print-p1006" {} ''
      test ${pkgOn os "foo2zjs"} = yes
      printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} | grep -q 3e17
      if printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} | grep -q 4817; then
        echo "P1006 queue matches the P1007 id" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'P1006 loaded$'
      echo ok > "$out"
    '';
  eval-print-p1505 = let
    os = mk [
      base
      {
        janus.hardware.peripherals.desk = {
          class = "printer";
          model = "hp-laserjet-p1505";
          firmware.file = ./fixtures/sihpP1505.dl;
        };
        janus.print = {
          enable = true;
          share.zones = ["wan"];
          printers.desk.peripheral = "desk";
        };
      }
    ];
  in
    pkgs.runCommand "eval-print-p1505" {} ''
      printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} | grep -q 3f17
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'P1505 loaded$'
      echo ok > "$out"
    '';
  eval-print-m1005 = let
    os = mk [
      base
      {
        janus.hardware.peripherals.desk = {
          class = "printer";
          model = "hp-laserjet-m1005";
        };
        janus.print = {
          enable = true;
          share.zones = ["wan"];
          printers.desk.peripheral = "desk";
        };
      }
    ];
  in
    pkgs.runCommand "eval-print-m1005" {} ''
      test ${pkgOn os "foo2zjs"} = yes
      test ${yesno (os.config.system.build.janusPrinterFirmware == [])} = yes
      if printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} | grep -q 4817; then
        echo "M1005 queue matches a firmware USB id" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'M1005 all$'
      if printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'load_fw /'; then
        echo "M1005 loads firmware" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-print-p1008 = let
    os = mk [
      base
      {
        janus.hardware.peripherals.desk = {
          class = "printer";
          model = "hp-laserjet-p1008";
          firmware.file = ./fixtures/sihpP1006.dl;
        };
        janus.print = {
          enable = true;
          share.zones = ["wan"];
          printers.desk.peripheral = "desk";
        };
      }
    ];
  in
    pkgs.runCommand "eval-print-p1008" {} ''
      printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} | grep -q 4917
      if printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} | grep -q 3e17; then
        echo "P1008 queue matches the P1006 id" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'P1008 loaded$'
      if printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'P1006 loaded'; then
        echo "P1008 queue uses the P1006 token" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-print-foo2xqx-plain = let
    os = mk [
      base
      {
        janus.hardware.peripherals.m1120 = {
          class = "printer";
          model = "hp-laserjet-m1120";
        };
        janus.hardware.peripherals.p2014 = {
          class = "printer";
          model = "hp-laserjet-p2014";
        };
        janus.hardware.peripherals.m1132 = {
          class = "printer";
          model = "hp-laserjet-pro-m1132s";
        };
        janus.hardware.peripherals.m1212 = {
          class = "printer";
          model = "hp-laserjet-pro-m1212nf";
        };
        janus.print = {
          enable = true;
          share.zones = ["wan"];
          printers.m1120.peripheral = "m1120";
          printers.p2014.peripheral = "p2014";
          printers.m1132.peripheral = "m1132";
          printers.m1212.peripheral = "m1212";
        };
      }
    ];
  in
    pkgs.runCommand "eval-print-foo2xqx-plain" {} ''
      test ${pkgOn os "foo2zjs"} = yes
      test ${yesno (os.config.system.build.janusPrinterFirmware == [])} = yes
      if printf '%s\n' ${lib.escapeShellArg os.config.services.udev.extraRules} | grep -q 03f0; then
        echo "plain foo2xqx queue matches a firmware USB id" >&2
        exit 1
      fi
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'M1120 all$'
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'P2014 all$'
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'M1132 all$'
      printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'M1212nf all$'
      if printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q M1132s; then
        echo "M1132s is not the device-id text" >&2
        exit 1
      fi
      if printf '%s\n' ${lib.escapeShellArg (printScript os)} | grep -q 'load_fw /'; then
        echo "plain foo2xqx queue loads firmware" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  # A .dl with the right basename and the wrong header is accepted by evaluation and rejected by the image check.
  eval-print-p1007-header = let
    os = mk [
      base
      {
        janus.hardware.peripherals.desk = {
          class = "printer";
          model = "hp-laserjet-p1007";
          firmware.file = ./fixtures/bad/sihpP1005.dl;
        };
      }
    ];
    fw = builtins.head os.config.system.build.janusPrinterFirmware;
    passed = builtins.unsafeDiscardStringContext os.config.system.systemBuilderArgs.passedChecks;
    fwPath = builtins.unsafeDiscardStringContext "${fw}";
  in
    pkgs.runCommand "eval-print-p1007-header" {} ''
      printf '%s\n' ${lib.escapeShellArg passed} | grep -F -q -- ${lib.escapeShellArg fwPath}
      if ${pkgs.bash}/bin/bash ${../modules/janus/print/arm2hpdl.sh} ${./fixtures/not-xqx.dl}; then
        echo "plain text passed the firmware check" >&2
        exit 1
      fi
      echo ok > "$out"
    '';
  eval-print-two-paths = pass "eval-print-two-paths" [
    base
    {
      janus.hardware.peripherals.a = {
        class = "printer";
        model = "brother-hl-l2320d";
        match.usbPath = "1-1.2";
      };
      janus.hardware.peripherals.b = {
        class = "printer";
        model = "brother-hl-l2320d";
        match.usbPath = "1-1.3";
      };
      janus.print = {
        enable = true;
        share.zones = ["wan"];
        printers.a.peripheral = "a";
        printers.b.peripheral = "b";
      };
    }
  ];
  eval-print-two-serials = pass "eval-print-two-serials" [
    base
    {
      janus.hardware.peripherals.a = {
        class = "printer";
        model = "hp-laserjet-p1007";
        firmware.file = ./fixtures/sihpP1005.dl;
        match.serial = "ONE";
      };
      janus.hardware.peripherals.b = {
        class = "printer";
        model = "hp-laserjet-p1007";
        firmware.file = ./fixtures/sihpP1005.dl;
        match.serial = "TWO";
      };
      janus.print = {
        enable = true;
        share.zones = ["wan"];
        printers.a.peripheral = "a";
        printers.b.peripheral = "b";
      };
    }
  ];
  # Two models omit match. Each queue follows its own device-id text.
  # The P1007 queue stays unbound until the id contains FWVER (T-0190).
  eval-print-two-models = let
    os = mk [
      base
      {
        janus.hardware.peripherals.study = {
          class = "printer";
          model = "brother-hl-l2320d";
        };
        janus.hardware.peripherals.desk = {
          class = "printer";
          model = "hp-laserjet-p1007";
          firmware.file = ./fixtures/sihpP1005.dl;
        };
        janus.print = {
          enable = true;
          share.zones = ["wan"];
          printers.study.peripheral = "study";
          printers.desk.peripheral = "desk";
        };
      }
    ];
  in
    pkgs.runCommand "eval-print-two-models" {} ''
      work=$(mktemp -d)
      cd "$work"
      printf '%s\n' ${lib.escapeShellArg (printScript os)} > queue.sh
      grep -q 'HL-L2320D series' queue.sh
      grep -q 'P1007 loaded$' queue.sh
      if grep -q 'P1007 all' queue.sh; then
        echo "P1007 queue binds without FWVER" >&2
        exit 1
      fi
      grep -Ev '^(ensure |load_fw )' queue.sh > fun.sh
      sed -E "s|/nix/store/[^/]*/bin/avahi-browse|$PWD/fake-browse|" fun.sh > fun2.sh
      grep -q fake-browse fun2.sh
      cat > fake-usb << 'EOF'
      #!/bin/sh
      if [ -f "$PWD/fwver" ]; then
        p1007='direct usb://HP/LaserJet%20P1007?serial=AAA "HP LaserJet P1007" "HP LaserJet P1007" "MFG:Hewlett-Packard;MDL:HP LaserJet P1007;FWVER:2020;" ""'
      else
        p1007='direct usb://HP/LaserJet%20P1007?serial=AAA "HP LaserJet P1007" "HP LaserJet P1007" "MFG:Hewlett-Packard;MDL:HP LaserJet P1007;CMD:ACL;CLS:PRINTER;DES:HP LaserJet P1007;" ""'
      fi
      printf '%s\n' "$p1007" \
        'direct usb://Brother/HL-L2320D?serial=BBB "Brother HL-L2320D" "Brother HL-L2320D" "MFG:Brother;MDL:HL-L2320D series;" ""' \
        'direct usb://Brother/HL-L2300D?serial=CCC "Brother HL-L2300D" "Brother HL-L2300D" "MFG:Brother;MDL:HL-L2300D series;" ""' \
        'direct usb://Trap?serial=P2035 "Trap" "Trap" "MFG:Other;MDL:Unrelated;" ""' \
        'direct usb://Loc?serial=LOC "Loc" "Loc" "MFG:Other;MDL:Unrelated;" "P1007"' \
        'direct usb://Other?serial=ABC "plain" "plain" "MFG:Other;MDL:Unrelated;" ""' \
        'direct usb://Other?serial=ABCDEF "plain" "plain" "MFG:Other;MDL:Unrelated;" ""' \
        'direct usb://Other?serial=A|B "plain" "plain" "MFG:Other;MDL:Unrelated;" ""' \
        'direct usb://Other?serial=A "plain" "plain" "MFG:Other;MDL:Unrelated;" ""' \
        'direct usb://Other?serial=A*B "plain" "plain" "MFG:Other;MDL:Unrelated;" ""' \
        'direct usb://Other?serial=AxB "plain" "plain" "MFG:Other;MDL:Unrelated;" ""'
      if [ -f "$PWD/dup" ]; then
        printf '%s\n' 'direct usb://Brother/HL-L2320D?serial=DDD "Brother HL-L2320D" "Brother HL-L2320D" "MFG:Brother;MDL:HL-L2320D series;" ""'
      fi
      EOF
      cat > fake-browse << 'EOF'
      #!/bin/sh
      if [ -f "$PWD/uuid-trap" ]; then
        printf '%s\n' \
          '=;lo;IPv4;ET-2850;_ipp._tcp;local;b.local;127.0.0.1;60001;"UUID=11111111-3201-4000-8000-000000000000" "usb_MDL=ET-2850"' \
          '=;lo;IPv4;HP Color LaserJet Pro 3201;_ipp._tcp;local;c.local;127.0.0.1;60002;"usb_MDL=HP Color LaserJet Pro 3201dw" "UUID=aaaaaaaa-3301-4000-8000-000000000000"' \
          '=;lo;IPv4;Desk;_ipp._tcp;local;d.local;127.0.0.1;60003;"usb_MDL=HP LaserJet Pro M404dn"'
      elif [ -f "$PWD/one-ipp" ]; then
        printf '%s\n' '=;lo;IPv4;ET-2850;_ipp._tcp;local;b.local;127.0.0.1;60001;"usb_MDL=ET-2850"'
      else
        printf '%s\n' \
          '=;lo;IPv4;HL-L2400DW;_ipp._tcp;local;a.local;127.0.0.1;60000;"usb_MDL=HL-L2400DW"' \
          '=;lo;IPv4;ET-2850;_ipp._tcp;local;b.local;127.0.0.1;60001;"usb_MDL=ET-2850"'
      fi
      EOF
      cat > fake-lp << 'EOF'
      #!/bin/sh
      printf '%s\n' "$*" >> "$PWD/lp.log"
      EOF
      chmod +x fake-usb fake-browse fake-lp
      bash -n fun2.sh
      (
        . ./fun2.sh
        USB_BACKEND=$PWD/fake-usb
        LPADMIN=$PWD/fake-lp
        b=$(pick_usb "" "" "HL-L2320D series" all)
        case "$b" in
          *HL-L2320D*) ;;
          *) echo "brother unbound beside another model: $b" >&2; exit 1 ;;
        esac
        case "$b" in
          *2300D*) echo "brother token matched HL-L2300D: $b" >&2; exit 1 ;;
        esac
        c=$(pick_usb "" "" "HL-L2300D series" all)
        case "$c" in
          *HL-L2300D*) ;;
          *) echo "second model unbound: $c" >&2; exit 1 ;;
        esac
        p=$(pick_usb "" "" P1007 loaded || true)
        if [ -n "$p" ]; then
          echo "P1007 loaded without FWVER: $p" >&2
          exit 1
        fi
        u=$(pick_usb "" "" P1007 unloaded || true)
        case "$u" in
          *LaserJet%20P1007*) ;;
          *) echo "empty location hid the P1007 device-id: $u" >&2; exit 1 ;;
        esac
        allp=$(pick_usb "" "" P1007 all || true)
        case "$allp" in
          *LaserJet%20P1007*) ;;
          *) echo "location counted as a second P1007, or the device-id missed: $allp" >&2; exit 1 ;;
        esac
        case "$allp" in
          *serial=LOC*) echo "token matched a location: $allp" >&2; exit 1 ;;
        esac
        s=$(pick_usb ABC "" "" all)
        case "$s" in
          *serial=ABC) ;;
          *) echo "serial ABC matched a longer serial: $s" >&2; exit 1 ;;
        esac
        pipe=$(pick_usb 'A|B' "" "" all)
        case "$pipe" in
          *'serial=A|B') ;;
          *) echo "serial A|B was a shell pattern: $pipe" >&2; exit 1 ;;
        esac
        star=$(pick_usb 'A*B' "" "" all)
        case "$star" in
          *'serial=A*B') ;;
          *) echo "serial A*B matched a glob: $star" >&2; exit 1 ;;
        esac
        idtrap=$(pick_usb "" "" P2035 all || true)
        if [ -n "$idtrap" ]; then
          echo "token matched a URI serial: $idtrap" >&2
          exit 1
        fi
        rm -f lp.log
        ensure desk usb desk A4 P /tmp/desk.ppd "" "" P1007 loaded
        if [ -f lp.log ]; then
          echo "ensure bound the unloaded P1007" >&2
          exit 1
        fi
        ensure study brlaser study A4 m /tmp/study.ppd "" "" "HL-L2320D series" all
        grep -q HL-L2320D lp.log
        touch fwver
        ensure desk usb desk A4 P /tmp/desk.ppd "" "" P1007 loaded
        grep -q 'usb://HP/LaserJet%20P1007' lp.log
        touch dup
        d=$(pick_usb "" "" "HL-L2320D series" all || true)
        if [ -n "$d" ]; then
          echo "two of one model bound without a match: $d" >&2
          exit 1
        fi
        one=$(pick_ipp "" "" HL-L2400DW)
        case "$one" in
          ipp://127.0.0.1:60000/ipp/print) ;;
          *) echo "driverless token missed its service: $one" >&2; exit 1 ;;
        esac
        two=$(pick_ipp "" "" ET-2850)
        case "$two" in
          ipp://127.0.0.1:60001/ipp/print) ;;
          *) echo "second driverless model unbound: $two" >&2; exit 1 ;;
        esac
        pinned=$(pick_ipp "" "1-1.9" HL-L2400DW || true)
        if [ -n "$pinned" ]; then
          echo "a missing port took a loopback service: $pinned" >&2
          exit 1
        fi
        touch one-ipp
        wrong=$(pick_ipp "" "" HL-L2400DW || true)
        if [ -n "$wrong" ]; then
          echo "driverless queue took the other model: $wrong" >&2
          exit 1
        fi
        only=$(pick_ipp "" "" ET-2850)
        case "$only" in
          ipp://127.0.0.1:60001/ipp/print) ;;
          *) echo "the only matching service stayed unbound: $only" >&2; exit 1 ;;
        esac
        rm -f one-ipp
        touch uuid-trap
        color=$(pick_ipp "" "" 3201)
        case "$color" in
          ipp://127.0.0.1:60002/ipp/print) ;;
          *) echo "3201 bound through a UUID: $color" >&2; exit 1 ;;
        esac
        desk=$(pick_ipp "" "" M404)
        case "$desk" in
          ipp://127.0.0.1:60003/ipp/print) ;;
          *) echo "M404 missed usb_MDL: $desk" >&2; exit 1 ;;
        esac
        epson=$(pick_ipp "" "" ET-2850)
        case "$epson" in
          ipp://127.0.0.1:60001/ipp/print) ;;
          *) echo "ET-2850 unbound beside a UUID that contains 3201: $epson" >&2; exit 1 ;;
        esac
        other=$(pick_ipp "" "" 3301 || true)
        if [ -n "$other" ]; then
          echo "3301 bound through a UUID: $other" >&2
          exit 1
        fi
      )
      echo ok > "$out"
    '';
}
