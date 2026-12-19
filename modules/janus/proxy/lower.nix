# SPDX-License-Identifier: Apache-2.0
# Lower janus.proxy and janus.dns into sing-box, nftables, and ip rules.
# docs/07, ADR-0006, ADR-0008, ADR-0011, ADR-0016, ADR-0019, D-0030.
{
  config,
  lib,
  options,
  pkgs,
  janusGeodata,
  ...
}: let
  cfg = config.janus.proxy;
  labelLib = import ./labels.nix {inherit lib;};
  wantsGeoip = lib.any (spec:
    lib.any (rule: (rule.match.kind or null) == "geoip") (spec.rules or []))
  (lib.attrValues cfg.labels);
  geoipDat = "${pkgs.v2ray-geoip}/share/v2ray/geoip.dat";
  labelProbe = labelLib.probeOf cfg net.lans;
  dns = config.janus.dns;
  net = config.janus.network;
  janetRoot = ../../../janet;
  janetScript = "${janetRoot}/janus.janet";
  # 5353 is mDNS. The catcher stays off that port (T-0035).
  dnsCatcherPort = 15353;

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

  onCalendar = (import ./schedule.nix {inherit lib;}).onCalendar;

  wanIndex = lib.listToAttrs (lib.imap0 (i: n: {
    name = n;
    value = i;
  }) (lib.attrNames net.wans));
  wanTable = name: 100 + wanIndex.${name};

  pick = local: parent:
    if local == null
    then parent
    else local;

  normMatch = match: {
    domains = match.domains or [];
    domainSuffix = match.domainSuffix or [];
    geosite = match.geosite or [];
    geoip = match.geoip or [];
    ipCidr = match.ipCidr or [];
    port = match.port or [];
    protocol = match.protocol or null;
    sourceLan = match.sourceLan or [];
    sourceIp = match.sourceIp or [];
  };

  normRule = rule: {
    match = normMatch (rule.match or {});
    target = rule.target or null;
    labels = rule.labels or null;
    failover = rule.failover or null;
  };

  leaseHosts = lanName: lan:
    lib.mapAttrs' (host: lease: {
      name = "${host}.${lan.domain}";
      value = lease.ip;
    })
    lan.dhcp.staticLeases;

  # DNS runs when the proxy is on or a LAN exists (D-0101, T-0227).
  # Traffic intercept stays on cfg.enable. With the proxy off, every
  # LAN DNS view is bypass so fake-IP stays off.
  dnsEngine = cfg.enable || net.lans != {};

  lanView = name: lan: let
    mode =
      if !cfg.enable
      then "bypass"
      else if lan.proxy.mode == null
      then cfg.mode
      else lan.proxy.mode;
    rules =
      if lan.proxy.rules == null
      then cfg.rules
      else map normRule lan.proxy.rules;
    exceptions =
      if lan.proxy.exceptions == null
      then cfg.exceptions
      else lan.proxy.exceptions;
    exceptionRules = lib.optionals (mode == "proxy-all") (map (tag: {
        match = normMatch {geosite = [tag];};
        target = "direct";
      })
      exceptions);
  in {
    inherit name mode;
    cidr = cidr lan.address lan.prefixLength;
    address = lan.address;
    inbound = "dns-lan-${name}";
    defaultTarget =
      if lan.proxy.defaultTarget == null
      then cfg.defaultTarget
      else lan.proxy.defaultTarget;
    rules = map expandRule (exceptionRules ++ rules);
    dns = {
      recursive = pick lan.dns.recursive dns.recursive;
      domestic = {
        resolvers = pick lan.dns.domestic.resolvers dns.domestic.resolvers;
        domains = pick lan.dns.domestic.domains dns.domestic.domains;
      };
      remote = {
        resolvers = pick lan.dns.remote.resolvers dns.remote.resolvers;
        via = pick lan.dns.remote.via dns.remote.via;
      };
      fakeIp = {
        enable = pick lan.dns.fakeIp.enable dns.fakeIp.enable;
        v4Range = pick lan.dns.fakeIp.v4Range dns.fakeIp.v4Range;
        v6Range = pick lan.dns.fakeIp.v6Range dns.fakeIp.v6Range;
        exclude = pick lan.dns.fakeIp.exclude dns.fakeIp.exclude;
      };
      ipv6Answers = pick lan.dns.ipv6Answers dns.ipv6Answers;
      hosts = dns.hosts // (pick lan.dns.hosts {}) // (leaseHosts name lan);
      forwarders = pick lan.dns.forwarders dns.forwarders;
      bootstrap = pick lan.dns.bootstrap dns.bootstrap;
    };
  };

  lanViews = lib.mapAttrsToList lanView net.lans;
  proxiedLans = lib.filter (n: net.lans.${n}.internal.intercept) (lib.attrNames net.lans);
  intercept = cfg.enable && proxiedLans != [];
  bridges = map (n: "br-${n}") proxiedLans;
  dnsBridges = map (n: "br-${n}") (lib.attrNames net.lans);
  dnsTproxy = dns.interceptPlaintext && dnsBridges != [];
  # Bridges whose packets can carry mark 0x4a02. DNS tproxy covers every
  # LAN. Xray tproxy covers the proxied LANs. The route rule names the
  # same set, one iif each (T-0137).
  tproxyIfs = lib.sort (a: b: a < b) (lib.unique (
    lib.optionals dnsTproxy dnsBridges
    ++ lib.optionals (cfg.enable && cfg.engine == "xray") bridges
  ));
  q = s: ''"${s}"'';

  expandRule = rule:
    rule
    // {
      match =
        rule.match
        // {
          sourceIp =
            rule.match.sourceIp
            ++ map (lan: cidr net.lans.${lan}.address net.lans.${lan}.prefixLength) rule.match.sourceLan;
        };
    };

  model = {
    mode =
      if cfg.enable
      then cfg.mode
      else "bypass";
    defaultTarget = cfg.defaultTarget;
    blockQuic = cfg.blockQuic;
    labels = labelLib.modelLabels cfg;
    officialRegions = labelLib.official;
    nodeGeoip =
      if wantsGeoip
      then "/etc/janus/geoip.dat"
      else null;
    rules = map expandRule cfg.rules;
    lans = lanViews;
    subscriptionNames = lib.attrNames enabledSubscriptions;
    engineSettings = cfg.engineSettings;
    probeWorkers = cfg.probe.workers;
    dns = {
      carrierResolvers = dns.carrierResolvers;
      encryption = dns.encryption;
      domestic = dns.domestic;
      remote = dns.remote;
      fakeIp = dns.fakeIp;
      ipv6Answers = dns.ipv6Answers;
      hosts = dns.hosts;
      forwarders = dns.forwarders;
      bogusAnswers = dns.bogusAnswers;
      bootstrap = dns.bootstrap;
      recursive = dns.recursive;
      cache = {
        size = dns.cache.size;
        minTtl = dns.cache.minTtl;
      };
    };
    geodataSources = {
      inherit (sources) geosite geoip tags;
    };
  }
  // lib.optionalAttrs config.janus.debug.engineLog {
    logLevel = "debug";
  };

  # Trojan, anytls, Hysteria2, and TUIC are TLS even when the flag is left false (T-0126).
  tlsOf = n:
    if builtins.elem n.protocol ["trojan" "anytls" "hysteria2" "tuic"]
    then
      n.tls
      // {
        enable = true;
        serverName =
          if n.tls.serverName != null
          then n.tls.serverName
          else n.server;
      }
    else n.tls;

  nodeOf = name: n: {
    name = name;
    protocol = n.protocol;
    server = n.server;
    port = n.port;
    tags = n.tags;
    labels = n.labels;
    tls = tlsOf n;
    transport = n.transport;
    vmess = n.vmess;
    vless = n.vless;
    trojan = {
      password =
        if n.trojan.passwordFile != null
        then "janus-build-check"
        else n.trojan.password;
      passwordFile = n.trojan.passwordFile;
    };
    shadowsocks = {
      method = n.shadowsocks.method;
      password =
        if n.shadowsocks.passwordFile != null
        then "janus-build-check"
        else n.shadowsocks.password;
      passwordFile = n.shadowsocks.passwordFile;
      plugin = n.shadowsocks.plugin;
    };
    hysteria2 = n.hysteria2;
    tuic = n.tuic;
  };

  manualNodes = pkgs.writeText "janus-nodes-manual.json" (builtins.toJSON (map (name: nodeOf name cfg.nodes.${name}) (lib.attrNames cfg.nodes)));

  # An empty pattern is absent. Passing "" to exclude matches every name (T-0073).
  namePatternArg = kind: pattern:
    lib.optionalString (pattern != null && pattern != "") ''
      args+=(--${kind}-kind regex --${kind}-pattern ${lib.escapeShellArg pattern})
    '';

  snapshotRaw = name: sub:
    if sub.urlSecret != null || sub.url == null
    then pkgs.writeText "janus-sub-${name}-empty" ""
    else if sub.snapshot.hash != null
    then
      pkgs.fetchurl {
        url = sub.url;
        sha256 = sub.snapshot.hash;
      }
    else if sub.allowMissingAtBuild
    then pkgs.writeText "janus-sub-${name}-empty" ""
    else builtins.fetchurl {url = sub.url;};

  snapshotNodes = name: sub:
    if sub.urlSecret != null || sub.url == null || (sub.snapshot.hash == null && sub.allowMissingAtBuild)
    then pkgs.writeText "janus-sub-${name}.json" "[]"
    else
      pkgs.runCommand "janus-sub-${name}.json" {
        nativeBuildInputs = [pkgs.janet];
      } ''
        args=(
          normalize
          --format ${lib.escapeShellArg sub.format}
          --prefix ${lib.escapeShellArg name}
          --input ${snapshotRaw name sub}
          --output "$out"
        )
        ${namePatternArg "filter" sub.nameFilter}
        ${namePatternArg "exclude" sub.nameExclude}
        janet ${janetScript} "''${args[@]}"
      '';

  builtNodes =
    pkgs.runCommand "janus-nodes-built.json" {
      nativeBuildInputs = [pkgs.jq];
    } ''
      jq -s 'add' ${manualNodes} ${lib.concatMapStringsSep " " (name: snapshotNodes name enabledSubscriptions.${name}) (lib.attrNames enabledSubscriptions)} > "$out"
    '';

  modelFile = pkgs.writeText "janus-proxy-model.json" (builtins.toJSON model);

  xrayAssets = pkgs.linkFarm "xray-assets" [
    {
      name = "geosite.dat";
      path = "${pkgs.v2ray-domain-list-community}/share/v2ray/geosite.dat";
    }
    {
      name = "geoip.dat";
      path = "${pkgs.v2ray-geoip}/share/v2ray/geoip.dat";
    }
  ];

  engineConfig = pkgs.runCommand "janus-engine.json" ({
      nativeBuildInputs =
        [pkgs.janet]
        ++ (
          if cfg.engine == "xray"
          then [pkgs.xray]
          else [pkgs.sing-box]
        );
    }
    // lib.optionalAttrs (cfg.engine == "xray") {
      XRAY_LOCATION_ASSET = xrayAssets;
    }) ''
    janet ${janetScript} render \
      --model ${modelFile} \
      --nodes ${builtNodes} \
      --rule-set remote \
      --engine ${cfg.engine} \
      ${lib.optionalString wantsGeoip "--geoip ${geoipDat}"} \
      --output "$out"
    ${
      if cfg.engine == "xray"
      then ''xray run -test -c "$out"''
      else ''sing-box check -c "$out"''
    }
  '';

  ruleGeosite = rules: lib.concatMap (rule: rule.match.geosite or []) rules;
  geoNames = names:
    lib.concatMap (name:
      if lib.hasPrefix "geosite:" name
      then [(lib.removePrefix "geosite:" name)]
      else [])
    names;
  viewRules = lib.concatMap (view: view.rules) lanViews;
  geosites = lib.unique (
    ruleGeosite model.rules
    ++ ruleGeosite viewRules
    ++ geoNames dns.domestic.domains
    ++ geoNames dns.fakeIp.exclude
    ++ lib.concatMap (view: geoNames view.dns.domestic.domains ++ geoNames view.dns.fakeIp.exclude) lanViews
  );
  geoips = lib.unique (
    lib.concatMap (rule: rule.match.geoip or []) model.rules
    ++ lib.concatMap (rule: rule.match.geoip or []) viewRules
  );
  geoTags = map (n: "geosite-${n}") geosites ++ map (n: "geoip-${n}") geoips;

  userSources = cfg.geodata.sources;
  # rev is null until flake.lock records the input. The narHash next to
  # that rev is the pin. janus-build update takes the Janus revision,
  # and that revision's lock is these commits. docs/07 §8, docs/16 §1.
  geoRev = name: input:
    if (input.rev or null) == null
    then throw "The ${name} flake input has no rev. flake.lock is the pin."
    else input.rev;
  geositeRev = geoRev "sing-geosite" janusGeodata.geosite;
  geoipRev = geoRev "sing-geoip" janusGeodata.geoip;
  iranRev = geoRev "iran-sing-box-rules" janusGeodata.iran;
  sources =
    {
      geosite = "https://raw.githubusercontent.com/SagerNet/sing-geosite/${geositeRev}";
      geoip = "https://raw.githubusercontent.com/SagerNet/sing-geoip/${geoipRev}";
    }
    // removeAttrs userSources ["tags"]
    // {
      tags =
        {
          geosite-ir = "https://raw.githubusercontent.com/Chocolate4U/Iran-sing-box-rules/${iranRev}/geosite-ir.srs";
        }
        // (userSources.tags or {});
    };

  tagUrl = tag:
    if sources.tags ? ${tag}
    then sources.tags.${tag}
    else "${
      if lib.hasPrefix "geoip-" tag
      then sources.geoip
      else sources.geosite
    }/${tag}.srs";

  # These files live in the locked trees. A hash, or a URL the user
  # replaced, is fetched instead. sing-geoip has no geoip-private.srs,
  # so that tag is compiled below.
  builtinLocked = [
    "geosite-private"
    "geosite-cn"
    "geosite-geolocation-cn"
    "geosite-category-ads-all"
    "geosite-category-ru"
    "geosite-ir"
    "geoip-cn"
    "geoip-ru"
    "geoip-ir"
  ];
  urlOverridden = tag:
    (userSources.tags or {} ? ${tag})
    || (lib.hasPrefix "geoip-" tag && userSources ? geoip)
    || (lib.hasPrefix "geosite-" tag && tag != "geosite-ir" && userSources ? geosite);
  lockPath = tag:
    if tag == "geosite-ir"
    then "${janusGeodata.iran}/geosite-ir.srs"
    else if lib.hasPrefix "geoip-" tag
    then "${janusGeodata.geoip}/${tag}.srs"
    else "${janusGeodata.geosite}/${tag}.srs";
  # A symlink into the flake input would keep the whole checkout in the
  # image. The copy is one store path per tag. docs/07 §8.
  copyLocked = tag: path:
    pkgs.runCommand "${tag}.srs" {} ''
      cp ${path} "$out"
    '';
  locked = lib.mapAttrs (tag: _: copyLocked tag (lockPath tag)) (
    lib.filterAttrs (tag: _:
      builtins.elem tag geoTags
      && !(cfg.geodata.hashes ? ${tag})
      && !urlOverridden tag)
    (lib.genAttrs builtinLocked (_: null))
  );
  hashed = lib.mapAttrs (tag: hash:
    pkgs.fetchurl {
      url = tagUrl tag;
      sha256 = hash;
    })
  (lib.filterAttrs (tag: _: builtins.elem tag geoTags) cfg.geodata.hashes);
  fetched = locked // hashed;
  compiled = lib.optionalAttrs (builtins.elem "geoip-private" geoTags && !(fetched ? "geoip-private")) {
    geoip-private = pkgs.runCommand "geoip-private.srs" {nativeBuildInputs = [pkgs.sing-box];} ''
      cat > source.json <<'EOF'
      {"version":2,"rules":[{"ip_cidr":["0.0.0.0/8","10.0.0.0/8","127.0.0.0/8","169.254.0.0/16","172.16.0.0/12","192.168.0.0/16","224.0.0.0/4","::1/128","fc00::/7","fe80::/10","ff00::/8"]}]}
      EOF
      sing-box rule-set compile source.json -o "$out"
    '';
  };
  geodataFiles = fetched // compiled;
  geodataDir = pkgs.linkFarm "janus-geodata" (lib.mapAttrsToList (tag: file: {
      name = "${tag}.srs";
      path = file;
    })
    geodataFiles);

  pathIsSops = path:
    path
    != null
    && (options ? sops)
    && lib.any (secret: secret.path == path) (lib.attrValues config.sops.secrets);

  passwordFiles = lib.filterAttrs (_: path: path != null) (
    lib.mapAttrs (
      _: n:
        if n.protocol == "trojan"
        then n.trojan.passwordFile
        else if n.protocol == "shadowsocks"
        then n.shadowsocks.passwordFile
        else null
    )
    cfg.nodes
  );

  enabledSubscriptions =
    if cfg.enable
    then lib.filterAttrs (_: sub: sub.enable) cfg.subscriptions
    else {};

  secretSubscriptions = lib.filterAttrs (_: sub: sub.urlSecret != null) enabledSubscriptions;

  passwordFromSops = lib.any pathIsSops (lib.attrValues passwordFiles);

  inlineUrls = lib.filterAttrs (_: sub: sub.url != null && config.janus.security.allowInlineSecrets) enabledSubscriptions;

  # The helper lives in lib/systemd. bin/ does not have it (T-0049).
  waitClock = pkgs.writeShellScript "janus-wait-clock" ''
    helper=${pkgs.systemd}/lib/systemd/systemd-time-wait-sync
    if [ ! -x "$helper" ]; then
      printf '%s\n' "janus-wait-clock: $helper is missing" >&2
      exit 1
    fi
    ${pkgs.coreutils}/bin/timeout 90 "$helper" || true
  '';

  helper = pkgs.writeShellApplication {
    name = "janus-proxy";
    runtimeInputs = with pkgs;
      [janet curl jq iproute2 coreutils nftables systemd gawk bash util-linux]
      ++ (
        if cfg.engine == "xray"
        then [xray bind]
        else [sing-box]
      );
    text =
      ''
        JANUS_SCRIPT=${janetScript}
        JANUS_ENGINE=${cfg.engine}
        # Janet reads this from the environment. An assignment stays in this shell (T-0046).
        # dig is the dnsutils output. The server output has named and mdig, and no dig (T-0047).
        export JANUS_DIG=${pkgs.bind.dnsutils}/bin/dig
        # One DoH exchange for the probe, before any tunnel (T-0192).
        export JANUS_CURL=${pkgs.curl}/bin/curl
        # spit-atomic runs this binary. An assignment stays in this shell (T-0046).
        export JANUS_SYNC=${pkgs.coreutils}/bin/sync
        JANUS_FAIL_MODE=${cfg.failMode}
        ${lib.optionalString (cfg.engine == "xray") "export XRAY_LOCATION_ASSET=${xrayAssets}"}
        ${lib.optionalString (cfg.engine == "xray" && cfg.failMode == "open" && intercept) "JANUS_XRAY_NFT=/etc/janus/xray-open.nft"}
        JANUS_INTERCEPT=${
          if intercept
          then "1"
          else "0"
        }
        JANUS_DNS_TPROXY=${
          if dnsTproxy
          then "1"
          else "0"
        }
        JANUS_TPROXY_IIF=${lib.escapeShellArg (lib.concatStringsSep " " tproxyIfs)}
        JANUS_EGRESS_TABLE=${
          if cfg.egressWan == null
          then ""
          else toString (wanTable cfg.egressWan)
        }
        JANUS_CLOSED_LOG=${
          if config.janus.debug.closedFailLog
          then "1"
          else "0"
        }
        ${lib.optionalString (config.janus.debug.closedFailLog && cfg.engine == "xray" && cfg.failMode == "closed" && intercept) "JANUS_CLOSED_LOG_NFT=/etc/janus/closed-fail-log.nft"}
      ''
      + builtins.readFile ../../../pkgs/janus-engine.sh;
  };

  subMeta =
    lib.mapAttrs (_: sub: {
      format = sub.format;
      via = sub.via;
      userAgent = sub.userAgent;
      headers = sub.headers;
      minimumNodes = sub.minimumNodes;
      nameFilter = sub.nameFilter;
      nameExclude = sub.nameExclude;
      urlSecret = sub.urlSecret;
    })
    enabledSubscriptions;

  doh = [
    "1.1.1.1"
    "1.0.0.1"
    "8.8.8.8"
    "8.8.4.4"
    "9.9.9.9"
    "149.112.112.112"
    "208.67.222.222"
    "208.67.220.220"
  ];

  privateV4 = "0.0.0.0/8, 10.0.0.0/8, 127.0.0.0/8, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16, 224.0.0.0/4";
  privateV6 = "::1/128, fe80::/10, ff00::/8";
  fakeV6 = dns.fakeIp.v6Range;
  bridgeSet = lib.concatMapStringsSep ", " q bridges;
  dnsBridgeSet = lib.concatMapStringsSep ", " q dnsBridges;

  # return in the proxied chain does not stop the xray chain, so this
  # chain repeats the local return (T-0106). 255.255.255.255 is broadcast,
  # not local, and not in privateV4. Return UDP/67 only for that broadcast.
  # Any other UDP/67 stays intercepted (T-0104).
  markRules =
    if bridges == []
    then ""
    else ''
      iifname { ${bridgeSet} } meta l4proto { tcp, udp } th dport 53 return
      iifname { ${bridgeSet} } fib daddr type local return
      iifname { ${bridgeSet} } fib daddr type broadcast meta l4proto udp th dport 67 return
      iifname { ${bridgeSet} } ip daddr { ${privateV4} } return
      iifname { ${bridgeSet} } ip6 daddr { ${privateV6} } return
      iifname { ${bridgeSet} } ip6 daddr fc00::/7 ip6 daddr != ${fakeV6} return
      ${lib.optionalString (cfg.engine != "xray") ''
        iifname { ${bridgeSet} } meta mark set 0x00004a01
      ''}
    '';

  # nftables 1.1 rejects tproxy unless the rule matches one transport protocol.
  # A set is enough; a bare `tproxy to :12345` is not. Xray's inbound is tcp,udp.
  xrayTproxy = "iifname { ${bridgeSet} } meta l4proto { tcp, udp } meta mark set 0x00004a02 tproxy to :12345";

  guardRules = lib.concatStringsSep "\n" (lib.filter (s: s != "") [
    (lib.optionalString (dns.blockDoT && dnsBridgeSet != "") ''
      iifname { ${dnsBridgeSet} } meta l4proto { tcp, udp } th dport 853 reject
    '')
    (lib.optionalString (dns.blockKnownDoH && dnsBridgeSet != "") ''
      iifname { ${dnsBridgeSet} } ip daddr { ${lib.concatStringsSep ", " doh} } tcp dport 443 reject
    '')
  ]);

  xrayNameOnly = rule: let
    m = rule.match or {};
  in
    (
      (m.domains or [])
      != []
      || (m.domainSuffix or []) != []
      || (m.geosite or []) != []
    )
    && (m.geoip or []) == []
    && (m.ipCidr or []) == []
    && (m.port or []) == []
    && (m.protocol or null) == null;

  xrayDnsKey = view: {
    inherit (view) mode defaultTarget;
    dns = lib.removeAttrs view.dns ["hosts"];
    nameRules = map (rule: {
      domains = rule.match.domains or [];
      domainSuffix = rule.match.domainSuffix or [];
      geosite = rule.match.geosite or [];
      inherit (rule) target;
    }) (lib.filter xrayNameOnly view.rules);
  };
in {
  options.janus.proxy.failMode = lib.mkOption {
    type = lib.types.enum ["closed" "open"];
    default = "closed";
    description = "When the engine is down, closed drops proxied LAN traffic and open sends it out the WAN (ADR-0016).";
  };

  config = lib.mkIf dnsEngine {
    assertions =
      lib.optionals (cfg.engine == "xray" && lib.length lanViews > 1) (
        let
          head = builtins.head lanViews;
        in
          map (view: {
            assertion = xrayDnsKey view == xrayDnsKey head;
            message = "janus.network.lans.${view.name} does not share a DNS policy with ${head.name}. xray 26 has one DNS module and matches names, not sources.";
          })
          lanViews
      )
      ++ lib.optionals (cfg.engine == "xray") (
        lib.concatMap (a:
          lib.concatMap (b:
            lib.concatMap (name:
              lib.optional (a.dns.hosts ? ${name} && b.dns.hosts ? ${name} && a.dns.hosts.${name} != b.dns.hosts.${name}) {
                assertion = false;
                message = "xray has one hosts table, and ${name} is ${a.dns.hosts.${name}} on ${a.name} and ${b.dns.hosts.${name}} on ${b.name}.";
              }) (lib.attrNames a.dns.hosts))
          lanViews)
        lanViews
      );
    environment.systemPackages = [pkgs.janet pkgs.sing-box pkgs.curl pkgs.jq pkgs.bind];
    boot.kernel.sysctl = lib.mkIf intercept {
      "net.ipv4.conf.all.rp_filter" = lib.mkDefault 2;
      "net.ipv4.conf.default.rp_filter" = lib.mkDefault 2;
    };

    environment.etc =
      {
        "janus/proxy-model.json".source = modelFile;
        "janus/nodes-manual.json".source = manualNodes;
        "janus/nodes-built.json".source = builtNodes;
        "janus/engine.json".source = engineConfig;
        "janus/subscriptions.json".text = builtins.toJSON subMeta;
        "janus/geodata-tags.json".text = builtins.toJSON geoTags;
        "janus/geodata-sources.json".text = builtins.toJSON sources;
        "janus/dns-policy.json".text = builtins.toJSON {
          interceptPlaintext = dns.interceptPlaintext;
          ipv6Answers = dns.ipv6Answers;
          carrierResolvers = dns.carrierResolvers;
          encryption = dns.encryption;
          bogusAnswers = dns.bogusAnswers;
          domesticProbe = dns.domestic.probe;
          fakeIpV4 = dns.fakeIp.v4Range;
          lans =
            map (view: {
              name = view.name;
              address = view.address;
              mode = view.mode;
              recursive = view.dns.recursive;
              ipv6Answers = view.dns.ipv6Answers;
              fakeIp =
                if view.dns.fakeIp.enable == false
                then false
                else if view.dns.fakeIp.enable == true
                then view.mode != "bypass"
                else view.mode != "bypass";
            })
            lanViews;
        };
        "janus/bin/janus-proxy".source = "${helper}/bin/janus-proxy";
        "janus/password-files.json".text = builtins.toJSON passwordFiles;
      }
      // lib.optionalAttrs wantsGeoip {
        "janus/geoip.dat".source = geoipDat;
      }
      // lib.optionalAttrs (geodataFiles != {}) {
        "janus/geodata".source = geodataDir;
      }
      // lib.optionalAttrs (cfg.engine == "xray" && cfg.failMode == "open" && intercept) {
        "janus/xray-open.nft".text = ''
          table inet janus_xray {
            chain xray {
              type filter hook prerouting priority mangle; policy accept;
              ${markRules}
              ${xrayTproxy}
            }
          }
        '';
      }
      // lib.optionalAttrs (config.janus.debug.closedFailLog && cfg.engine == "xray" && cfg.failMode == "closed" && intercept) {
        "janus/closed-fail-log.nft".text = ''
          table inet janus_closed_log {
            chain log {
              type filter hook prerouting priority -100; policy accept;
              meta l4proto { tcp, udp } meta mark 0x00004a02 th dport != 53 limit rate 4/second log prefix "janus closed-fail "
            }
          }
        '';
      };

    users.users.janus-engine = {
      isSystemUser = true;
      group = "janus-engine";
    };
    users.groups.janus-engine = {};

    systemd.tmpfiles.rules = [
      # 3770 is setgid and sticky. The engine can create cache.db.
      # It cannot unlink the root-owned config.
      "d /var/lib/janus/engine 3770 root janus-engine -"
      "d /var/lib/janus/geodata 0755 root root -"
      "d /var/lib/janus/subscriptions 0700 root root -"
    ];

    systemd.services.janus-intercept = lib.mkIf (intercept || dnsTproxy) {
      description = "Fail-closed route for proxied LAN traffic";
      wantedBy = ["multi-user.target"];
      before = ["network-online.target" "janus-engine.service"];
      after = ["network-pre.target"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${helper}/bin/janus-proxy intercept-up";
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        NoNewPrivileges = true;
      };
    };

    systemd.services.janus-subscription-urls = lib.mkIf (inlineUrls != {}) {
      description = "Install inline subscription URLs";
      wantedBy = ["multi-user.target"];
      before = ["janus-engine.service" "janus-proxy-refresh@.service"];
      serviceConfig = {
        Type = "oneshot";
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        NoNewPrivileges = true;
        ReadWritePaths = "/var/lib/janus";
      };
      script = ''
        umask 077
        mkdir -p /var/lib/janus/subscription-urls
        ${lib.concatMapStrings (name: ''
          printf '%s\n' ${lib.escapeShellArg inlineUrls.${name}.url} > /var/lib/janus/subscription-urls/${lib.escapeShellArg name}
        '') (lib.attrNames inlineUrls)}
      '';
    };

    systemd.services.janus-engine-prepare = {
      description = "Render the proxy engine configuration";
      wantedBy = ["multi-user.target"];
      wants = ["network-online.target"];
      before = ["janus-engine.service"];
      # network-pre is before DNS. Region labels resolve hostnames here.
      after =
        ["network-online.target" "janus-subscription-urls.service"]
        ++ lib.optional passwordFromSops "sops-install-secrets.service";
      requires = lib.optional passwordFromSops "sops-install-secrets.service";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        NoNewPrivileges = true;
        ReadWritePaths = "/var/lib/janus";
        ExecStart = [
          waitClock
          "${helper}/bin/janus-proxy geodata-missing"
          "${helper}/bin/janus-proxy render"
        ];
      };
    };

    systemd.services.janus-label-resolve = lib.mkIf (cfg.enable && wantsGeoip) {
      description = "Resolve node addresses for region labels";
      wantedBy = ["multi-user.target"];
      after = ["network-online.target" "janus-engine.service"];
      wants = ["network-online.target"];
      serviceConfig = {
        Type = "oneshot";
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        NoNewPrivileges = true;
        ReadWritePaths = "/var/lib/janus";
        ExecStart = "${helper}/bin/janus-proxy resolve-labels";
      };
    };

    systemd.services.janus-label-probe = lib.mkIf (cfg.enable && labelProbe.enable) {
      description = "Refresh latency and HTTP labels";
      after = ["janus-engine.service"];
      serviceConfig = {
        Type = "oneshot";
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        NoNewPrivileges = true;
        ReadWritePaths = "/var/lib/janus";
        ExecStart = "${helper}/bin/janus-proxy probe";
      };
    };

    systemd.services.janus-engine = {
      description = "Janus proxy engine";
      wantedBy = ["multi-user.target"];
      wants = ["network-online.target"];
      after = ["network-online.target" "janus-intercept.service" "janus-engine-prepare.service"];
      requires = ["janus-engine-prepare.service"];
      serviceConfig = {
        Type = "simple";
        User = "janus-engine";
        Group = "janus-engine";
        AmbientCapabilities = "CAP_NET_ADMIN CAP_NET_BIND_SERVICE CAP_NET_RAW";
        CapabilityBoundingSet = "CAP_NET_ADMIN CAP_NET_BIND_SERVICE CAP_NET_RAW";
        DeviceAllow = "/dev/net/tun rw";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        ReadWritePaths = "/var/lib/janus/engine";
        RestrictAddressFamilies = "AF_INET AF_INET6 AF_NETLINK AF_UNIX";
        SystemCallFilter = "@system-service @network-io";
        ExecStart =
          if cfg.engine == "xray"
          then "${pkgs.xray}/bin/xray run -c /var/lib/janus/engine/config.json"
          else "${pkgs.sing-box}/bin/sing-box run -c /var/lib/janus/engine/config.json";
        Environment = lib.optional (cfg.engine == "xray") "XRAY_LOCATION_ASSET=${xrayAssets}";
        ExecStartPost = "${helper}/bin/janus-proxy tun-up";
        ExecStopPost = "${helper}/bin/janus-proxy tun-down";
        Restart = "on-failure";
        RestartSec = "5s";
      };
    };

    systemd.services."janus-proxy-refresh@" = lib.mkIf cfg.enable {
      description = "Refresh subscription %i";
      after =
        ["janus-subscription-urls.service"]
        ++ lib.optional (secretSubscriptions != {}) "sops-install-secrets.service";
      # wants, not requires. A failed sops unit must not skip the refresh:
      # the hot override and the saved URL are read only when ExecStart runs.
      wants = lib.optional (secretSubscriptions != {}) "sops-install-secrets.service";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${helper}/bin/janus-proxy refresh %i";
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        NoNewPrivileges = true;
        ReadWritePaths = "/var/lib/janus";
      };
    };

    systemd.timers =
      lib.mapAttrs' (name: sub:
        lib.nameValuePair "janus-proxy-refresh-${name}" {
          wantedBy = ["timers.target"];
          timerConfig = {
            OnCalendar = onCalendar sub.refresh;
            Persistent = true;
            RandomizedDelaySec = "10min";
            Unit = "janus-proxy-refresh@${name}.service";
          };
        })
      enabledSubscriptions
      // {
        janus-geodata-refresh = {
          wantedBy = ["timers.target"];
          timerConfig = {
            OnCalendar = onCalendar cfg.geodata.refresh;
            Persistent = true;
            RandomizedDelaySec = "10min";
            Unit = "janus-geodata-refresh.service";
          };
        };
      }
      // lib.optionalAttrs (cfg.enable && labelProbe.enable) {
        janus-label-probe = {
          wantedBy = ["timers.target"];
          timerConfig = {
            # From the end of the run. OnUnitActiveSec plus a stamp written
            # at the end skips the next tick (T-0080).
            OnBootSec = "2min";
            OnUnitInactiveSec = labelProbe.interval;
          };
        };
      };

    systemd.services.janus-geodata-refresh = {
      description = "Refresh Geo rule sets";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${helper}/bin/janus-proxy geodata-refresh";
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        NoNewPrivileges = true;
        ReadWritePaths = "/var/lib/janus";
      };
    };

    janus.firewall.hooks = {
      # Marked LAN traffic is routed to tun0, which is not a zone.
      # The forward policy is drop. established,related already accepts a
      # reply conntrack associated. A UDP datagram the gVisor stack writes
      # back can still be ct state new. Accept only that, after invalid
      # drop. TCP completes a handshake, so it stays on established.
      # Xray uses TPROXY and has no tun0 (T-0057).
      forwardExtra = lib.optionalString (intercept && cfg.engine != "xray") ''
        iifname { ${bridgeSet} } meta mark 0x00004a01 oifname "tun0" accept
        iifname "tun0" oifname { ${bridgeSet} } meta l4proto udp ct state new accept
      '';
      preroutingRaw = lib.optionalString (dns.interceptPlaintext && dnsBridges != []) ''
        iifname { ${dnsBridgeSet} } meta l4proto tcp th dport 53 redirect to :${toString dnsCatcherPort}
      '';
      inputExtra = lib.optionalString (dns.interceptPlaintext && dnsBridges != []) ''
        iifname { ${dnsBridgeSet} } tcp dport ${toString dnsCatcherPort} accept
        iifname { ${dnsBridgeSet} } udp dport ${toString dnsCatcherPort} accept
      '';
    };

    networking.nftables.tables.janus_closed_log = lib.mkIf (config.janus.debug.closedFailLog && intercept && cfg.engine != "xray") {
      family = "inet";
      content = ''
        chain closed {
          type filter hook prerouting priority -100; policy accept;
          meta mark 0x00004a01 fib daddr . mark type blackhole limit rate 4/second log prefix "janus closed-fail "
        }
      '';
    };

    # DoT and known-DoH rejects stay on while a LAN exists, including
    # when traffic intercept is off (T-0230).
    networking.nftables.tables.janus_intercept = lib.mkIf (intercept || guardRules != "") {
      family = "inet";
      content = ''
        ${lib.optionalString intercept ''
          chain proxied {
            type filter hook prerouting priority mangle; policy accept;
            meta mark 0x0000004a return
            fib daddr type local return
            ${markRules}
          }
        ''}
        ${lib.optionalString (guardRules != "") ''
          chain guard {
            type filter hook prerouting priority -200; policy accept;
            ${guardRules}
          }
        ''}
        ${lib.optionalString (intercept && cfg.engine == "xray" && cfg.failMode == "closed") ''
          chain xray {
            type filter hook prerouting priority mangle; policy accept;
            ${markRules}
            ${xrayTproxy}
          }
        ''}
      '';
    };

    networking.nftables.tables.janus_dns = lib.mkIf dnsTproxy {
      family = "inet";
      content = ''
        chain dns-udp {
          type filter hook prerouting priority mangle; policy accept;
          # A query to the router itself must reach the per-LAN inbound.
          # TProxy of a local-target UDP packet does not return it.
          fib daddr type local return
          iifname { ${dnsBridgeSet} } meta l4proto udp th dport 53 meta mark set 0x00004a02 tproxy to :${toString dnsCatcherPort}
        }
      '';
    };

    system.build.janusEngineConfig = engineConfig;
  };
}
