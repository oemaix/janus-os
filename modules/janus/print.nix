# SPDX-License-Identifier: Apache-2.0
# USB print server. docs/08 §1k, docs/10 §4.15, FR-SVC-005, D-0093.
# enable defaults to false. False adds no package and does not read printers.
{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib) mkIf mkOption types;
  cfg = config.janus.print;
  catalog = import ./hardware/printers.nix;
in {
  options.janus.print = {
    enable = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Publish USB printers as IPP queues.
        False adds no CUPS, ipp-usb, Ghostscript, brlaser, or foo2zjs,
        and does not read printers.
        docs/08 §1k, FR-SVC-005, D-0093.
      '';
    };

    share.zones = mkOption {
      type = types.nullOr (types.listOf types.str);
      default = null;
      example = ["wan"];
      description = ''
        Zones that may submit IPP jobs.
        Unset means every LAN zone except guest, iot, and wan.
        A set list replaces that. wan is legal only when this list names it.
        An empty list fails evaluation.
        TCP 631 and UDP 5353 are accepted on these zones and dropped elsewhere.
      '';
    };

    printers = mkOption {
      type = types.attrsOf (types.submodule {
        options = {
          peripheral = mkOption {
            type = types.str;
            description = "Name of a peripherals.<name> whose class is printer.";
          };
          description = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Name in the print dialog. Unset uses the queue name.";
          };
          media = mkOption {
            type = types.enum ["A4" "Letter" "Legal"];
            default = "A4";
            description = "Default paper.";
          };
        };
      });
      default = {};
      description = ''
        Queues. The attribute key is the queue name: a letter, then letters,
        digits, or hyphens, at most 32 characters.
        Read only when enable is true.
      '';
    };
  };

  config = mkIf cfg.enable (let
    hw = config.janus.hardware.peripherals;
    queues = lib.mapAttrsToList (name: q: q // {inherit name;}) cfg.printers;
    peripheralOf = name: hw.${name} or null;
    rowOf = name: let
      p = peripheralOf name;
    in
      if p == null || p.class != "printer" || p.model == null
      then null
      else catalog.models.${p.model} or null;
    groupOf = name: let
      row = rowOf name;
    in
      if row == null
      then null
      else row.group;
    groups = map (q: groupOf q.peripheral) queues;
    need = g: lib.elem g groups;
    needIpp = need "ipp";
    needBrlaser = need "brlaser";
    needPcl = need "pcl";
    needFoo = need "foo2xqx";
    needGs = needBrlaser || needPcl || needFoo;
    needFilters = needBrlaser || needFoo;
    # Group A talks IPP. The USB backend is only for a queue that prints over USB.
    needUsb = needBrlaser || needPcl || needFoo;
    lanZones = lib.unique (map (lan: lan.zone) (lib.attrValues config.janus.network.lans));
    defaultZones = lib.filter (z: z != "guest" && z != "iot" && z != "wan") lanZones;
    shareZones =
      if cfg.share.zones == null
      then defaultZones
      else cfg.share.zones;
    # Same interface names as modules/janus/firewall/lower.nix zoneIfaces (T-0189).
    net = config.janus.network;
    portIface = name: let
      port = net.ports.${name};
    in
      if port.device != null
      then port.device
      else name;
    vlanNetdev = vlan: "${vlan.port}.${toString vlan.id}";
    vlanByRef = ref:
      lib.findFirst (n: n == ref || vlanNetdev net.vlans.${n} == ref) null (lib.attrNames net.vlans);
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
    zoneIfaces = z:
      if z == "wan"
      then map wanIface (lib.attrNames net.wans)
      else map (n: "br-${n}") (lib.filter (n: net.lans.${n}.zone == z) (lib.attrNames net.lans));
    shareIfaces = lib.unique (["lo"] ++ lib.concatLists (map zoneIfaces shareZones));
    # LD_PRELOAD so the stock CUPS backend opens one sysfs port (T-0188).
    # A cross stdenv exports $CC and $PKG_CONFIG and does not put the bare
    # names on PATH (T-0200).
    usbOne = pkgs.stdenv.mkDerivation {
      pname = "janus-usb-one";
      version = "0";
      nativeBuildInputs = [pkgs.pkg-config];
      buildInputs = [pkgs.libusb1];
      dontUnpack = true;
      buildPhase = ''
        $CC -shared -fPIC -O2 -o libjanus-usb-one.so ${./print/usb-one.c} $($PKG_CONFIG --cflags --libs libusb-1.0) -ldl
      '';
      installPhase = ''
        mkdir -p $out/lib
        cp libjanus-usb-one.so $out/lib/libjanus-usb-one.so
      '';
    };
    usbBackend = pkgs.runCommand "janus-usb-backend" {} ''
      mkdir -p $out/lib/cups/backend
      {
        echo "#!${pkgs.bash}/bin/bash"
        tail -n +2 ${./print/janus-usb.sh}
      } > $out/lib/cups/backend/janus-usb
      substituteInPlace $out/lib/cups/backend/janus-usb \
        --replace-fail @usb@ ${pkgs.cups}/lib/cups/backend/usb \
        --replace-fail @preload@ ${usbOne}/lib/libjanus-usb-one.so
      chmod 0755 $out/lib/cups/backend/janus-usb
    '';
    nameOk = name: builtins.match "[A-Za-z][A-Za-z0-9-]{0,31}" name != null;
    descOf = q:
      if q.description == null
      then q.name
      else q.description;
    gsPaper = media:
      if media == "Letter"
      then "letter"
      else if media == "Legal"
      then "legal"
      else "a4";
    ppdHead = name: media: ''
      *PPD-Adobe: "4.3"
      *FormatVersion: "4.3"
      *FileVersion: "1.0"
      *LanguageVersion: English
      *LanguageEncoding: ISOLatin1
      *PCFileName: "JANUS.PPD"
      *Manufacturer: "Janus"
      *Product: "(${name})"
      *ModelName: "${name}"
      *ShortNickName: "${name}"
      *NickName: "${name}"
      *PSVersion: "(3010.000) 0"
      *LanguageLevel: "3"
      *ColorDevice: False
      *DefaultColorSpace: Gray
      *FileSystem: False
      *Throughput: "1"
      *LandscapeOrientation: Plus90
      *TTRasterizer: Type42
      *cupsVersion: 2.4
      *cupsSNMPSupplies: False
      *cupsManualCopies: True
      *OpenUI *PageSize/Media Size: PickOne
      *OrderDependency: 10 AnySetup *PageSize
      *DefaultPageSize: ${media}
      *PageSize A4/A4: "<</PageSize[595 842]>>setpagedevice"
      *PageSize Letter/Letter: "<</PageSize[612 792]>>setpagedevice"
      *PageSize Legal/Legal: "<</PageSize[612 1008]>>setpagedevice"
      *CloseUI: *PageSize
      *DefaultImageableArea: ${media}
      *ImageableArea A4: "18 36 577 806"
      *ImageableArea Letter: "18 36 594 756"
      *ImageableArea Legal: "18 36 594 972"
      *DefaultPaperDimension: ${media}
      *PaperDimension A4: "595 842"
      *PaperDimension Letter: "612 792"
      *PaperDimension Legal: "612 1008"
    '';
    ippPpd = q:
      pkgs.writeText "janus-ipp-${q.name}.ppd" ''
        ${ppdHead q.name q.media}
        *cupsFilter: "application/pdf 0 -"
      '';
    pclPpd = q: gs:
      pkgs.writeText "janus-pcl-${q.name}-${gs}.ppd" ''
        ${ppdHead q.name q.media}
        *JanusGsDevice: "${gs}"
        *JanusPaper: "${gsPaper q.media}"
        *cupsFilter: "application/pdf 100 janus-pcl"
        *cupsFilter: "application/postscript 100 janus-pcl"
        *cupsFilter: "application/vnd.cups-postscript 100 janus-pcl"
      '';
    fooPpd = q:
      pkgs.writeText "janus-foo-${q.name}.ppd" ''
        ${ppdHead q.name q.media}
        *JanusPaper: "${gsPaper q.media}"
        *cupsFilter: "application/pdf 100 janus-foo2xqx"
        *cupsFilter: "application/postscript 100 janus-foo2xqx"
        *cupsFilter: "application/vnd.cups-postscript 100 janus-foo2xqx"
      '';
    pclFilter = pkgs.writeShellScript "janus-pcl" ''
      set -eu
      device=pxlmono
      paper=a4
      if [ -n "''${PPD:-}" ] && [ -f "$PPD" ]; then
        line=$(${pkgs.gnugrep}/bin/grep -m1 '^\*JanusGsDevice:' "$PPD" || true)
        case "$line" in
          *ljet4*) device=ljet4 ;;
        esac
        paperLine=$(${pkgs.gnugrep}/bin/grep -m1 '^\*JanusPaper:' "$PPD" || true)
        case "$paperLine" in
          *letter*) paper=letter ;;
          *legal*) paper=legal ;;
        esac
      fi
      case "''${5:-}" in
        *PageSize=Letter*) paper=letter ;;
        *PageSize=Legal*) paper=legal ;;
        *PageSize=A4*) paper=a4 ;;
      esac
      input=''${6:--}
      exec ${pkgs.ghostscript}/bin/gs -q -dSAFER -dBATCH -dNOPAUSE \
        -sDEVICE="$device" -sPAPERSIZE="$paper" -sOutputFile=- "$input"
    '';
    # foo2xqx-wrapper lives in foo2zjs/bin and expects PostScript plus -p.
    # CUPS passes the job as arguments, so this filter translates them.
    # Ghostscript turns a PDF into PostScript. The wrapper then calls gs again.
    fooFilter = pkgs.writeShellScript "janus-foo2xqx" ''
      set -eu
      paper=a4
      if [ -n "''${PPD:-}" ] && [ -f "$PPD" ]; then
        paperLine=$(${pkgs.gnugrep}/bin/grep -m1 '^\*JanusPaper:' "$PPD" || true)
        case "$paperLine" in
          *letter*) paper=letter ;;
          *legal*) paper=legal ;;
        esac
      fi
      case "''${5:-}" in
        *PageSize=Letter*) paper=letter ;;
        *PageSize=Legal*) paper=legal ;;
        *PageSize=A4*) paper=a4 ;;
      esac
      copies=''${4:-1}
      input=''${6:--}
      if [ "$input" = "-" ]; then
        input=$(${pkgs.coreutils}/bin/mktemp)
        cat > "$input"
      fi
      sig=$(${pkgs.coreutils}/bin/dd if="$input" bs=4 count=1 status=none 2>/dev/null || true)
      if [ "$sig" = "%PDF" ]; then
        ps=$(${pkgs.coreutils}/bin/mktemp)
        ${pkgs.ghostscript}/bin/gs -q -dSAFER -dBATCH -dNOPAUSE \
          -sDEVICE=ps2write -sOutputFile="$ps" "$input"
        input="$ps"
      fi
      exec ${pkgs.foo2zjs}/bin/foo2xqx-wrapper -p "$paper" -n "$copies" "$input"
    '';
    # These filters are built only when a queue needs them, so Ghostscript
    # stays out of a driverless image. lib.optional does not evaluate that branch.
    filterPkg = lib.optional (needPcl || needFoo) (pkgs.runCommand "janus-print-filters" {} ''
      mkdir -p "$out/lib/cups/filter"
      ${lib.optionalString needPcl ''
        cp ${pclFilter} "$out/lib/cups/filter/janus-pcl"
        chmod 0755 "$out/lib/cups/filter/janus-pcl"
      ''}
      ${lib.optionalString needFoo ''
        cp ${fooFilter} "$out/lib/cups/filter/janus-foo2xqx"
        chmod 0755 "$out/lib/cups/filter/janus-foo2xqx"
      ''}
    '');
    bindir = pkgs.buildEnv {
      name = "janus-cups";
      paths =
        [pkgs.cups]
        ++ lib.optional needFilters pkgs.cups-filters
        ++ lib.optional needBrlaser pkgs.brlaser
        ++ lib.optional needFoo pkgs.foo2zjs
        ++ lib.optional needGs pkgs.ghostscript
        ++ filterPkg
        ++ lib.optional needUsb usbBackend;
      pathsToLink = ["/lib" "/share/cups" "/bin"];
      ignoreCollisions = true;
    };
    cupsFiles = pkgs.writeText "cups-files.conf" ''
      SystemGroup root
      ServerBin ${bindir}/lib/cups
      DataDir ${bindir}/share/cups
      DocumentRoot ${pkgs.cups}/share/doc/cups
      AccessLog syslog
      ErrorLog syslog
      PageLog syslog
      TempDir /var/cache/cups
      RequestRoot /var/lib/janus/print
      User cups
      Group lp
      SetEnv PATH ${bindir}/lib/cups/filter:${bindir}/bin:${
        lib.makeBinPath [
          pkgs.coreutils
          pkgs.gnugrep
          pkgs.gnused
          pkgs.gawk
        ]
      }
    '';
    cupsdConf = pkgs.writeText "cupsd.conf" ''
      Listen *:631
      Listen /run/cups/cups.sock
      DefaultShared Yes
      Browsing On
      BrowseLocalProtocols dnssd
      WebInterface Yes
      LogLevel info
      DefaultAuthType Basic
      # ipp:// is the client URI (docs/08 §1k). Required would force TLS.
      DefaultEncryption IfRequested
      # CUPS 2.4 has no MaxJobSize. 256m is 268435456 bytes and fits a signed 32-bit int (T-0187).
      MaxRequestSize 256m
      PreserveJobFiles No
      PreserveJobHistory No

      <Location />
        Order allow,deny
        Allow from 127.0.0.1
        Allow from ::1
      </Location>
      <Location /ipp>
        Order allow,deny
        Allow from all
      </Location>
      <Location /printers>
        Order allow,deny
        Allow from all
      </Location>
      <Location /jobs>
        Order allow,deny
        Allow from all
      </Location>
      <Location /admin>
        Order allow,deny
        Allow from 127.0.0.1
        Allow from ::1
      </Location>
      <Location /admin/conf>
        AuthType Basic
        Require user @SYSTEM
        Order allow,deny
        Allow from 127.0.0.1
        Allow from ::1
      </Location>

      <Policy default>
        JobPrivateAccess default
        JobPrivateValues default
        SubscriptionPrivateAccess default
        SubscriptionPrivateValues default

        # Submitting a job needs no account (FR-SVC-005). Send-Document finishes Create-Job.
        <Limit Create-Job Print-Job Print-URI Validate-Job Send-Document Send-URI Get-Job-Attributes Get-Jobs Get-Printer-Attributes CUPS-Get-Printers CUPS-Get-Default CUPS-Get-Classes>
          Order deny,allow
        </Limit>
        <Limit Hold-Job Release-Job Restart-Job Purge-Jobs Set-Job-Attributes Create-Job-Subscriptions Renew-Subscription Cancel-Subscription Get-Notifications Reprocess-Job Cancel-Current-Job Suspend-Current-Job Resume-Job Cancel-My-Jobs Close-Job CUPS-Move-Job Cancel-Job CUPS-Authenticate-Job CUPS-Get-Document>
          AuthType Basic
          Require user @OWNER @SYSTEM
          Order deny,allow
        </Limit>
        # Stock names are CUPS-Add-Modify-Printer and CUPS-Add-Modify-Class (T-0187).
        <Limit CUPS-Add-Modify-Printer CUPS-Delete-Printer CUPS-Add-Modify-Class CUPS-Delete-Class CUPS-Set-Default CUPS-Get-Devices Pause-Printer Resume-Printer Enable-Printer Disable-Printer Pause-Printer-After-Current-Job Hold-New-Jobs Release-Held-New-Jobs Deactivate-Printer Activate-Printer Restart-Printer Shutdown-Printer Startup-Printer Promote-Job Schedule-Job-After Cancel-Jobs CUPS-Accept-Jobs CUPS-Reject-Jobs Set-Printer-Attributes>
          AuthType Basic
          Require user @SYSTEM
          Order deny,allow
        </Limit>
        # T-0187: Order deny,allow here would allow every operation this file forgot to name.
        <Limit All>
          AuthType Basic
          Require user @SYSTEM
          Order allow,deny
        </Limit>
      </Policy>
    '';
    # Raw text, like the queue script, so an eval check can read it without a build.
    spoolBody = ''
      set -eu
      dir=/var/lib/janus/print
      limit=268435456
      mkdir -p "$dir"
      # A file cupsd still has open is the job in progress. Leave it (T-0187).
      busy() {
        want="$1"
        for fd in /proc/[0-9]*/fd/*; do
          [ -L "$fd" ] || continue
          target=$(readlink "$fd" 2>/dev/null || true)
          if [ "$target" = "$want" ]; then
            return 0
          fi
        done
        return 1
      }
      while :; do
        size=$(du -sb "$dir" | cut -f1)
        if [ "$size" -le "$limit" ]; then
          break
        fi
        removed=0
        while IFS= read -r old; do
          [ -n "$old" ] || continue
          if busy "$old"; then
            continue
          fi
          rm -f -- "$old"
          removed=1
          break
        done < <(find "$dir" -type f -printf '%T@ %p\n' | sort -n | cut -d' ' -f2-)
        if [ "$removed" = 0 ]; then
          break
        fi
      done
    '';
    sh = lib.escapeShellArg;
    # Same derivation as system.checks, so the loader sends the checked bytes (T-0195).
    arm2hpdl = import ./print/arm2hpdl.nix pkgs;
    queueLines = lib.concatMapStrings (q: let
      p = peripheralOf q.peripheral;
      row = rowOf q.peripheral;
      ready = p != null && row != null;
      usbPath =
        if ready && p.match.usbPath != null
        then p.match.usbPath
        else "";
      serial =
        if ready && p.match.serial != null
        then p.match.serial
        else "";
      token =
        if ready
        then row.token or ""
        else "";
      # A fleet file binds only with FWVER. all would attach the unloaded device (T-0190).
      usbMode =
        if ready && (row.firmware or null) != null
        then "loaded"
        else "all";
    in
      if !ready
      then ""
      else if row.group == "brlaser"
      then ''
        ensure ${sh q.name} brlaser ${sh (descOf q)} ${sh q.media} m ${sh "drv:///brlaser.drv/${row.ppd}"} ${sh usbPath} ${sh serial} ${sh token} ${sh usbMode}
      ''
      else if row.group == "ipp"
      then ''
        ensure ${sh q.name} ipp ${sh (descOf q)} ${sh q.media} P ${sh (ippPpd q)} ${sh usbPath} ${sh serial} ${sh token} all
      ''
      else if row.group == "pcl"
      then ''
        ensure ${sh q.name} usb ${sh (descOf q)} ${sh q.media} P ${sh (pclPpd q row.gs)} ${sh usbPath} ${sh serial} ${sh token} ${sh usbMode}
      ''
      else if row.group == "foo2xqx" && (row.firmware or null) != null && p.firmware.file != null
      then let
        firmware = arm2hpdl p.firmware.file;
      in ''
        load_fw ${sh firmware} ${sh usbPath} ${sh serial} ${sh token}
        ensure ${sh q.name} usb ${sh (descOf q)} ${sh q.media} P ${sh (fooPpd q)} ${sh usbPath} ${sh serial} ${sh token} ${sh usbMode}
      ''
      else if row.group == "foo2xqx"
      then ''
        ensure ${sh q.name} usb ${sh (descOf q)} ${sh q.media} P ${sh (fooPpd q)} ${sh usbPath} ${sh serial} ${sh token} ${sh usbMode}
      ''
      else "")
    queues;
    # A raw script, not a derivation, so an eval check can read FWVER
    # without building CUPS. T-0180: no indented heredoc.
    queueScript = ''
      set -eu
      USB_BACKEND=${pkgs.cups}/lib/cups/backend/usb
      LPADMIN=${pkgs.cups}/bin/lpadmin
      ${lib.optionalString needUsb ''
        JANUS_USB=${usbBackend}/lib/cups/backend/janus-usb
      ''}
      ${lib.optionalString needIpp ''
        IPP_USB=${pkgs.ipp-usb}/bin/ipp-usb
      ''}

      sysfs_serial() {
        path="$1"
        file="/sys/bus/usb/devices/$path/serial"
        if [ -n "$path" ] && [ -r "$file" ]; then
          tr -d ' \t\r\n' < "$file"
        fi
      }

      discover() {
        "$USB_BACKEND" 2>/dev/null || true
      }

      # CUPS USB discovery is URI, make-and-model, info, device-id, location.
      # The last quoted field is the location, which is often empty (T-0237).
      usb_devid() {
        rest="$1"
        case "$rest" in
          direct\ *) rest=''${rest#direct } ;;
        esac
        rest=''${rest#* }
        rest=''${rest#*\"}
        rest=''${rest#*\"}
        rest=''${rest#*\"}
        rest=''${rest#*\"}
        rest=''${rest#*\"}
        printf '%s\n' "''${rest%%\"*}"
      }

      # mode is unloaded to skip a device id that already contains FWVER.
      # mode is loaded to require FWVER. A set port uses janus-usb://, not serial= (T-0188).
      pick_usb() {
        serial="$1"
        path="$2"
        token="$3"
        mode="$4"
        if [ -z "$serial" ] && [ -n "$path" ]; then
          serial=$(sysfs_serial "$path" || true)
        fi
        # An absent port must not bind some other unit. An empty sysfs serial still binds this port.
        if [ -n "$path" ]; then
          if [ ! -r "/sys/bus/usb/devices/$path/idVendor" ]; then
            return 0
          fi
          if [ -z "''${JANUS_USB:-}" ]; then
            return 0
          fi
          line=$("$JANUS_USB" --id "$path" 2>/dev/null || true)
          case "$line" in
            "") return 0 ;;
          esac
          devid=$(usb_devid "$line")
          case "$devid" in
            *FWVER*)
              if [ "$mode" = unloaded ]; then
                return 0
              fi
              ;;
            *)
              if [ "$mode" = loaded ]; then
                return 0
              fi
              ;;
          esac
          printf '%s\n' "janus-usb://$path"
          return 0
        fi
        lines=$(discover)
        match=""
        count=0
        while IFS= read -r line; do
          case "$line" in
            direct\ usb://*) ;;
            *) continue ;;
          esac
          devid=$(usb_devid "$line")
          if [ "$mode" = unloaded ]; then
            case "$devid" in
              *FWVER*) continue ;;
            esac
          fi
          if [ "$mode" = loaded ]; then
            case "$devid" in
              *FWVER*) ;;
              *) continue ;;
            esac
          fi
          uri=''${line#direct }
          uri=''${uri%% *}
          if [ -n "$serial" ]; then
            # The serial is literal. | * ? [ stay part of that serial (T-0191).
            tail=''${uri#*"serial="}
            case "$tail" in
              "$serial"|"$serial"\&*)
                match="$uri"
                count=$((count + 1))
                ;;
            esac
            continue
          fi
          # No port and no serial: the device-id field carries this model's token.
          # A serial in the URI and the location do not (T-0190, T-0191, T-0237).
          if [ -n "$token" ]; then
            case "$devid" in
              *"$token"*) match="$uri"; count=$((count + 1)) ;;
            esac
          fi
        done < <(printf '%s\n' "$lines")
        if [ "$count" = 1 ]; then
          printf '%s\n' "$match"
        fi
      }

      # ipp-usb status prints "Bus NNN Device MMM" from busnum and devnum.
      # The browse record has no kernel port (T-0188).
      ipp_http_port() {
        path="$1"
        if [ -z "''${IPP_USB:-}" ] || [ -z "$path" ]; then
          return 0
        fi
        bus=$(cat "/sys/bus/usb/devices/$path/busnum" 2>/dev/null || true)
        dev=$(cat "/sys/bus/usb/devices/$path/devnum" 2>/dev/null || true)
        case "$bus" in
          ""|*[!0-9]*) return 0 ;;
        esac
        case "$dev" in
          ""|*[!0-9]*) return 0 ;;
        esac
        key=$(printf 'Bus %03d Device %03d' "$bus" "$dev")
        status=$("$IPP_USB" status 2>/dev/null || true)
        while IFS= read -r line; do
          case "$line" in
            *"$key"*) ;;
            *) continue ;;
          esac
          rest=''${line#*"$key"}
          rest=$(ltrim "$rest")
          rest=''${rest#* }
          rest=$(ltrim "$rest")
          http=''${rest%% *}
          case "$http" in
            ""|*[!0-9]*) return 0 ;;
          esac
          printf '%s\n' "$http"
          return 0
        done < <(printf '%s\n' "$status")
      }

      ltrim() {
        v="$1"
        while [ -n "$v" ]; do
          case "$v" in
            [[:space:]]*) v=''${v#?} ;;
            *)
              printf '%s\n' "$v"
              return 0
              ;;
          esac
        done
      }

      # Field 4 is the service name. usb_MDL is the device-id model.
      # A UUID on the same browse line is neither (T-0191).
      ipp_token() {
        local line token rest name mdl nfield
        line="$1"
        token="$2"
        rest=$line
        nfield=0
        while [ "$nfield" -lt 3 ]; do
          rest=''${rest#*;}
          nfield=$((nfield + 1))
        done
        name=''${rest%%;*}
        case "$name" in
          *"$token"*) return 0 ;;
        esac
        case "$line" in
          *usb_MDL=*) ;;
          *) return 1 ;;
        esac
        mdl=''${line#*usb_MDL=}
        mdl=''${mdl%%\"*}
        mdl=''${mdl%%;*}
        case "$mdl" in
          *"$token"*) return 0 ;;
        esac
        return 1
      }

      pick_ipp() {
        serial="$1"
        path="$2"
        token="$3"
        if [ -z "$serial" ] && [ -n "$path" ]; then
          serial=$(sysfs_serial "$path" || true)
        fi
        # Absent port: do not take the only other loopback service.
        if [ -n "$path" ] && [ ! -r "/sys/bus/usb/devices/$path/idVendor" ]; then
          return 0
        fi
        n=0
        while [ "$n" -lt 5 ]; do
          if [ -n "$path" ]; then
            http=$(ipp_http_port "$path" || true)
            if [ -n "$http" ]; then
              printf '%s\n' "ipp://127.0.0.1:''${http}/ipp/print"
              return 0
            fi
          fi
          browse=$(${pkgs.avahi}/bin/avahi-browse -rptk _ipp._tcp 2>/dev/null || true)
          match=""
          count=0
          while IFS= read -r line; do
            case "$line" in
              =*) ;;
              *) continue ;;
            esac
            case "$line" in
              *\;127.0.0.1\;*) ;;
              *) continue ;;
            esac
            if [ -n "$serial" ]; then
              case "$line" in
                *"$serial"*) ;;
                *) continue ;;
              esac
            elif [ -z "$token" ] || ! ipp_token "$line" "$token"; then
              continue
            fi
            port=''${line#*\;127.0.0.1\;}
            port=''${port%%;*}
            match="ipp://127.0.0.1:''${port}/ipp/print"
            count=$((count + 1))
          done < <(printf '%s\n' "$browse")
          if [ -n "$serial" ] && [ "$count" = 1 ]; then
            printf '%s\n' "$match"
            return 0
          fi
          # A set port does not take another loopback service (T-0188).
          # No port and no serial: one service whose name or usb_MDL carries this model's token (T-0190, T-0191).
          if [ -z "$path" ] && [ -z "$serial" ] && [ -n "$token" ] && [ "$count" = 1 ]; then
            printf '%s\n' "$match"
            return 0
          fi
          n=$((n + 1))
          sleep 1
        done
      }

      load_fw() {
        file="$1"
        path="$2"
        serial="$3"
        token="$4"
        uri=$(pick_usb "$serial" "$path" "$token" unloaded || true)
        if [ -z "$uri" ]; then
          echo "janus-print: $token has no unloaded device" >&2
          return 0
        fi
        sender="$USB_BACKEND"
        case "$uri" in
          janus-usb://*) sender="''${JANUS_USB:-$USB_BACKEND}" ;;
        esac
        if DEVICE_URI="$uri" "$sender" 1 1 1 1 "" "$file"; then
          echo "janus-print: loaded $file"
        else
          # CUPS_BACKEND_FAILED is the printer accepting the file and resetting (T-0188).
          echo "janus-print: printer reset during firmware load" >&2
        fi
        # The printer resets. A udev start that arrives while this oneshot runs is dropped.
        n=0
        while [ "$n" -lt 20 ]; do
          echo "janus-print: waiting for the printer to return" >&2
          sleep 1
          if [ -n "$(pick_usb "$serial" "$path" "$token" loaded || true)" ]; then
            return 0
          fi
          n=$((n + 1))
        done
        echo "janus-print: printer did not return after firmware load" >&2
      }

      ensure() {
        name="$1"
        kind="$2"
        desc="$3"
        media="$4"
        how="$5"
        model="$6"
        path="$7"
        serial="$8"
        token="$9"
        mode="''${10:-all}"
        if [ "$kind" = ipp ]; then
          uri=$(pick_ipp "$serial" "$path" "$token" || true)
        else
          uri=$(pick_usb "$serial" "$path" "$token" "$mode" || true)
        fi
        if [ -z "$uri" ]; then
          echo "janus-print: $name has no device yet" >&2
          return 0
        fi
        if [ "$how" = m ]; then
          "$LPADMIN" -p "$name" -E -v "$uri" -D "$desc" -m "$model" \
            -o "PageSize=$media" -o printer-is-shared=true -o auth-info-required=none
        else
          "$LPADMIN" -p "$name" -E -v "$uri" -D "$desc" -P "$model" \
            -o "PageSize=$media" -o printer-is-shared=true -o auth-info-required=none
        fi
      }

      ${queueLines}
    '';
  in {
    assertions =
      [
        {
          assertion = !config.janus.soloist.enable;
          message = ''
            janus.print.enable and janus.soloist.enable both bind UDP 5353.
            Avahi publishes the queues. Leave one switch off.
            See docs/22 T-0186.
          '';
        }
        {
          assertion = queues != [];
          message = "janus.print.enable needs at least one queue.";
        }
        {
          assertion = shareZones != [];
          message = ''
            janus.print.share.zones is empty.
            Name a LAN zone, or wan when that jack is the WAN.
          '';
        }
        {
          assertion = lib.all (z: z == "wan" || lib.elem z lanZones || config.janus.firewall.zones ? ${z}) shareZones;
          message = ''
            janus.print.share.zones names a zone this firewall does not define.
            wan is legal when the list names it. guest and iot are legal when a LAN uses that zone and the list names it.
          '';
        }
        {
          assertion = lib.all (q: nameOk q.name) queues;
          message = ''
            A janus.print.printers name is a letter, then letters, digits, or hyphens, at most 32 characters.
          '';
        }
        {
          assertion = let
            names = map (q: q.peripheral) queues;
          in
            lib.length names == lib.length (lib.unique names);
          message = "Two janus.print queues must not name one peripheral.";
        }
      ]
      ++ map (q: {
        assertion = let
          p = peripheralOf q.peripheral;
        in
          p != null && p.class == "printer" && rowOf q.peripheral != null;
        message = ''
          janus.print.printers.${q.name}.peripheral must name a class printer peripheral whose model is in docs/10 §4.15.
        '';
      })
      queues;

    system.build.janusUsbOne = usbOne;

    # cups-browsed follows avahi unless this stays off (T-0186).
    # The NixOS printing module also puts Ghostscript on the filter path.
    services.printing.enable = lib.mkForce false;
    services.printing.browsed.enable = lib.mkForce false;
    services.ipp-usb.enable = lib.mkForce false;

    # usblp claims the USB printer interface and the CUPS backend cannot (T-0185).
    boot.blacklistedKernelModules = ["usblp"];

    environment.systemPackages =
      [pkgs.cups]
      ++ lib.optional needIpp pkgs.ipp-usb
      ++ lib.optional needGs pkgs.ghostscript
      ++ lib.optional needBrlaser pkgs.brlaser
      ++ lib.optional needFoo pkgs.foo2zjs
      ++ lib.optional needFilters pkgs.cups-filters;

    janus.firewall.services.print-ipp = {
      zones = shareZones;
      port = 631;
      protocol = "tcp";
      confine = true;
    };
    janus.firewall.services.print-mdns = {
      zones = shareZones;
      port = 5353;
      protocol = "udp";
      confine = true;
    };

    # CUPS and ipp-usb publish on 5353 through Avahi. resolved stays off that port (T-0035).
    services.avahi = {
      enable = true;
      nssmdns4 = true;
      settings = {
        # lo stays so ipp-usb's loopback records are visible. No point-to-point (T-0189).
        server.allow-interfaces = shareIfaces;
        publish = {
          disable-publishing = false;
          disable-user-service-publishing = false;
          publish-addresses = true;
        };
      };
    };
    # NixOS Avahi sets ConfigurationDirectory=avahi/services. systemd then
    # creates /etc/avahi/services. /etc is the immutable overlay (T-0238).
    systemd.services.avahi-daemon.serviceConfig.ConfigurationDirectory = lib.mkForce null;

    users.users.cups = {
      isSystemUser = true;
      uid = config.ids.uids.cups;
      group = "lp";
      description = "CUPS printing services";
    };
    users.groups.lpadmin = {};

    environment.etc.cups.source = "/var/lib/cups";

    systemd.tmpfiles.rules = [
      "d /var/lib/janus/print 0750 cups lp -"
      "d /var/lib/cups/ssl 0700 cups lp -"
      "d /var/cache/cups 0770 cups lp -"
      "d /var/spool/cups 0755 cups lp -"
    ];

    systemd.services.cups = {
      description = "CUPS printing";
      wantedBy = ["multi-user.target"];
      wants = ["network.target" "avahi-daemon.service"];
      after = ["network.target" "systemd-sysusers.service" "avahi-daemon.service"];
      path = [pkgs.cups pkgs.coreutils pkgs.findutils];
      preStart = ''
        set -eu
        mkdir -p /var/lib/cups/ssl /var/cache/cups /var/spool/cups /run/cups /var/lib/janus/print
        if [ ! -L /etc/cups ]; then
          ln -sfn /var/lib/cups /etc/cups
        fi
        ln -sfn ${cupsFiles} /var/lib/cups/cups-files.conf
        ln -sfn ${cupsdConf} /var/lib/cups/cupsd.conf
        ${spoolBody}
      '';
      serviceConfig = {
        ExecStart = "${pkgs.cups}/bin/cupsd -f";
        Type = "simple";
        Restart = "on-failure";
        PrivateTmp = true;
      };
    };

    systemd.services.janus-print-spool = {
      description = "Keep the print spool within 256 MiB";
      path = [pkgs.coreutils pkgs.findutils];
      serviceConfig.Type = "oneshot";
      script = spoolBody;
    };
    systemd.timers.janus-print-spool = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "1min";
        OnUnitActiveSec = "1min";
      };
    };

    systemd.services.janus-print-queues = {
      description = "Bind declared USB printers to CUPS queues";
      wantedBy = ["multi-user.target"];
      after = ["cups.service" "avahi-daemon.service"] ++ lib.optional needIpp "ipp-usb.service";
      wants = ["cups.service" "avahi-daemon.service"] ++ lib.optional needIpp "ipp-usb.service";
      path = [pkgs.coreutils];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = false;
      };
      script = queueScript;
    };

    services.udev.extraRules = let
      fooIds = lib.unique (lib.concatMap (
          q: let
            row = rowOf q.peripheral;
          in
            lib.optional (row != null && row.group == "foo2xqx" && (row.usb or null) != null) row.usb
        )
        queues);
    in ''
      ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ENV{ID_USB_INTERFACES}=="*:0701*:*", TAG+="systemd", ENV{SYSTEMD_WANTS}+="janus-print-queues.service"
      ${lib.concatMapStrings (id: let
          parts = lib.splitString ":" id;
        in ''
          ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="${builtins.elemAt parts 0}", ATTR{idProduct}=="${builtins.elemAt parts 1}", TAG+="systemd", ENV{SYSTEMD_WANTS}+="janus-print-queues.service"
        '')
        fooIds}
    '';

    systemd.services.ipp-usb = lib.mkIf needIpp {
      description = "IPP-over-USB for driverless printers";
      wantedBy = ["multi-user.target"];
      after = ["cups.service" "avahi-daemon.service"];
      wants = ["avahi-daemon.service"];
      serviceConfig = {
        ExecStart = "${pkgs.ipp-usb}/bin/ipp-usb";
        Type = "simple";
        Restart = "on-failure";
        StateDirectory = "ipp-usb";
        LogsDirectory = "ipp-usb";
        PrivateTmp = true;
        ProtectHome = true;
        NoNewPrivileges = true;
      };
    };

    environment.etc."ipp-usb/ipp-usb.conf" = lib.mkIf needIpp {
      text = ''
        [network]
        interface = loopback
        dns-sd = enable
      '';
    };

    services.udev.packages = lib.mkIf needIpp [pkgs.ipp-usb];
  });
}
