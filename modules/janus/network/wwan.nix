# SPDX-License-Identifier: Apache-2.0
# WWAN bring-up. docs/10 §4.2, ADR-0015, ADR-0038. No ModemManager.
# usb_modeswitch runs only when the peripheral's modeSwitch set is non-empty.
# The allowlist has no MessageContent, so none is invented.
# 413c:818d dials AT+CGDCONT and AT*ENAP, then holds the ACM port (T-0121).
# stty runs on that open fd. A close in between restores 9600 (T-0122).
# That tty keeps HUPCL, so the last close drops DTR (T-0125).
# Health leaves a dial= line written by connect (T-0123).
# QMI verifies PIN1 only. PIN2 uses the same state words (T-0124).
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.janus.network;
  hw = config.janus.hardware.peripherals;
  allow = import ../hardware/allowlist.nix;
  wwanNames = lib.filter (n: cfg.wans.${n}.mode == "wwan") (lib.attrNames cfg.wans);

  peripheral = name: hw.${cfg.wans.${name}.wwan.peripheral};
  usbId = name: (peripheral name).match.usbVendorProduct;
  vendor = id: builtins.substring 0 4 id;
  product = id: builtins.substring 5 4 id;

  rowOf = name: allow.usb.${usbId name} or {};
  dialOf = name: (rowOf name).dial or null;
  serialOf = name: (rowOf name).serial or null;

  effective = name: let
    periph = peripheral name;
    modes = (rowOf name).modes or [];
  in
    if periph.wwan.mode == "auto"
    then builtins.head modes
    else periph.wwan.mode;

  connects = name: lib.elem (effective name) ["qmi" "mbim"] || (dialOf name) == "mbm";

  iface = name: "wwan-${cfg.wans.${name}.wwan.peripheral}";

  moduleOf = mode:
    {
      ecm = "cdc_ether";
      ncm = "cdc_ncm";
      rndis = "rndis_host";
      qmi = "qmi_wwan";
      mbim = "cdc_mbim";
    }
    .${
      mode
    };

  # Huawei 12d1:1506 in ncm binds huawei_cdc_ncm, which selects cdc_ncm.
  # EC20 R1.0 AT ports bind qcserial. The Dell and EigenComm AT ports are cdc_acm.
  modulesOf = name: let
    mode = effective name;
    id = usbId name;
    data =
      if mode == "ncm" && lib.hasPrefix "12d1:" id
      then [(moduleOf mode) "huawei_cdc_ncm"]
      else [(moduleOf mode)];
    serial =
      if (serialOf name) == "qcserial"
      then ["qcserial"]
      else if (serialOf name) == "acm" || (dialOf name) == "mbm"
      then ["cdc_acm"]
      else [];
  in
    data ++ serial;

  apnOf = name: let
    apn = cfg.wans.${name}.wwan.apn;
  in
    if apn == null
    then ""
    else apn;

  pinOf = name: let
    pin = cfg.wans.${name}.wwan.pin;
  in
    if pin == null
    then ""
    else pin;

  switchOf = name: (peripheral name).wwan.modeSwitch or {};

  switchConf = name:
    pkgs.writeText "modeswitch-${name}.conf" (
      lib.concatStringsSep "\n" (
        lib.mapAttrsToList (key: value: "${key}=${toString value}") (switchOf name)
      )
      + "\n"
    );

  connect = name: let
    mode = effective name;
    periph = cfg.wans.${name}.wwan.peripheral;
    apn = lib.escapeShellArg (apnOf name);
    pin = lib.escapeShellArg (pinOf name);
    id = usbId name;
    atPort = (peripheral name).wwan.atPort;
    stty = "${pkgs.util-linux}/bin/stty";
    readlink = "${pkgs.coreutils}/bin/readlink";
    cat = "${pkgs.coreutils}/bin/cat";
    sleep = "${pkgs.coreutils}/bin/sleep";
    notify = "${pkgs.systemd}/bin/systemd-notify";
  in
    pkgs.writeShellScript "wwan-connect-${name}" ''
      set -eu
      install -d -m 0755 /run/janus/wwan
      status=/run/janus/wwan/${periph}
      {
        echo "mode=${mode}"
        echo "peripheral=${periph}"
        echo "iface=${iface name}"
      } > "$status"
      apn=${apn}
      pin=${pin}
      say() {
        printf '%s\n' "$1"
        printf '%s\n' "$1" >> "$status"
      }
      if [ -n "$pin" ]; then
        case "$pin" in
          *[!0-9]*)
            say "pin=rejected"
            exit 1
            ;;
        esac
        if [ "''${#pin}" -lt 4 ] || [ "''${#pin}" -gt 8 ]; then
          say "pin=rejected"
          exit 1
        fi
      fi
      ${lib.optionalString (mode == "qmi") ''
        dev=/dev/janus-qmi-${periph}
        if [ ! -e "$dev" ]; then
          echo "qmi=missing" >> "$status"
          exit 1
        fi
        if [ -n "$pin" ]; then
          # Do not copy this text. It includes the ICCID. T-0124.
          card=$(${pkgs.libqmi}/bin/qmicli -d "$dev" --device-open-proxy --uim-get-card-status 2>&1) || {
            say "pin=query-failed"
            exit 1
          }
          case "$card" in
            *"PIN1 state: 'enabled-not-verified'"*)
              ${pkgs.libqmi}/bin/qmicli -d "$dev" --device-open-proxy \
                --uim-verify-pin="PIN1,$pin" >> "$status" 2>&1 || {
                say "pin=rejected"
                exit 1
              }
              ;;
          esac
        fi
        if [ -e /sys/class/net/${iface name}/qmi/raw_ip ]; then
          printf 'Y\n' > /sys/class/net/${iface name}/qmi/raw_ip
        fi
        ${pkgs.libqmi}/bin/qmicli -d "$dev" --device-open-proxy \
          --wds-start-network="apn=$apn,ip-type=4" --client-no-release-cid \
          >> "$status" 2>&1
      ''}
      ${lib.optionalString (mode == "mbim") ''
        dev=/dev/janus-mbim-${periph}
        if [ ! -e "$dev" ]; then
          echo "mbim=missing" >> "$status"
          exit 1
        fi
        if [ -n "$pin" ]; then
          say "pin=unsupported"
          exit 1
        fi
        ${pkgs.libmbim}/bin/mbimcli -d "$dev" --attach-packet-service >> "$status" 2>&1
        ${pkgs.libmbim}/bin/mbimcli -d "$dev" --connect="apn=$apn" >> "$status" 2>&1
      ''}
      ${lib.optionalString ((dialOf name) == "mbm") ''
        case "$apn" in
          *[!A-Za-z0-9._-]*)
            say "apn=rejected"
            exit 1
            ;;
        esac
        ${
          if atPort == null
          then ''
            ports=""
            vendor=${lib.escapeShellArg (vendor id)}
            product=${lib.escapeShellArg (product id)}
            for node in /sys/class/tty/ttyACM*; do
              [ -e "$node" ] || continue
              dir=$(${readlink} -f "$node/device") || continue
              while [ "$dir" != / ]; do
                if [ -f "$dir/idVendor" ] && [ -f "$dir/idProduct" ]; then
                  if [ "$(${cat} "$dir/idVendor")" = "$vendor" ] && [ "$(${cat} "$dir/idProduct")" = "$product" ]; then
                    ports="$ports /dev/''${node##*/}"
                  fi
                  break
                fi
                dir=''${dir%/*}
              done
            done
          ''
          else ''
            ports=${lib.escapeShellArg atPort}
          ''
        }
        if [ -z "$ports" ]; then
          say "at=missing"
          exit 1
        fi
        at_exchange() {
          say ">> $1"
          printf '%s\r' "$2" >&3
          reply=""
          while IFS= read -r -t 3 line <&3; do
            line=''${line//$'\r'/}
            [ -n "$line" ] || continue
            shown=$line
            if [ -n "$pin" ]; then
              shown=''${line//"$pin"/}
            fi
            say "<< $shown"
            reply="$reply"$'\n'"$line"
            case $line in
              *OK*) return 0 ;;
              *ERROR*) return 1 ;;
            esac
          done
          say "<< timeout"
          return 1
        }
        at_cmd() { at_exchange "$1" "$1"; }
        unlock_pin() {
          [ -n "$pin" ] || return 0
          at_exchange "AT+CPIN?" "AT+CPIN?" || return 1
          case "$reply" in
            *"SIM PIN2"*|*"SIM PUK"*)
              say "pin=rejected"
              return 1
              ;;
            *"SIM PIN"*)
              at_exchange "AT+CPIN" "AT+CPIN=\"$pin\"" || {
                say "pin=rejected"
                return 1
              }
              ;;
            *READY*) ;;
            *)
              say "pin=rejected"
              return 1
              ;;
          esac
        }
        dial_port() {
          # Open first. Configuring a closed tty does not survive the next open. T-0122.
          # Leave HUPCL set. The last close drops DTR only while it is set. T-0125.
          exec 3<>"$1" || return 1
          if ! ${stty} -F "$1" 115200 cs8 -cstopb -parenb clocal hupcl -crtscts -echo -echoe -echok -ixon icrnl; then
            exec 3<&-
            return 1
          fi
          if unlock_pin && at_cmd AT && at_cmd "AT+CGDCONT=1,\"IP\",\"$apn\"" && at_cmd "AT*ENAP=1,1"; then
            return 0
          fi
          exec 3<&-
          return 1
        }
        held=""
        for port in $ports; do
          if dial_port "$port"; then
            held=$port
            break
          fi
        done
        if [ -z "$held" ]; then
          say "dial=failed"
          exit 1
        fi
        say "port=$held"
        say "dial=up"
        # Closing the ACM port drops DTR and the PDP context. T-0121.
        ${notify} --ready
        exec ${sleep} infinity
      ''}
    '';

  health = name: let
    mode = effective name;
    periph = cfg.wans.${name}.wwan.peripheral;
  in
    if (dialOf name) == "mbm"
    then
      pkgs.writeShellScript "wwan-health-${name}" ''
        set -eu
        install -d -m 0755 /run/janus/wwan
        status=/run/janus/wwan/${periph}
        # connect writes dial=up or dial=failed. Leave that line. T-0123.
        if [ -f "$status" ]; then
          while IFS= read -r line; do
            case $line in
              dial=*) exit 0 ;;
            esac
          done < "$status"
          echo "dial=down" >> "$status"
          exit 0
        fi
        {
          echo "mode=${mode}"
          echo "peripheral=${periph}"
          echo "iface=${iface name}"
          echo "dial=down"
        } > "$status"
      ''
    else
      pkgs.writeShellScript "wwan-health-${name}" ''
        set -eu
        install -d -m 0755 /run/janus/wwan
        status=/run/janus/wwan/${periph}
        {
          echo "mode=${mode}"
          echo "peripheral=${periph}"
          echo "iface=${iface name}"
          ${lib.optionalString (mode == "qmi") ''
          if [ -e /dev/janus-qmi-${periph} ]; then
            ${pkgs.libqmi}/bin/qmicli -d /dev/janus-qmi-${periph} --nas-get-signal-strength || true
          else
            echo "qmi=missing"
          fi
        ''}
          ${lib.optionalString (mode == "mbim") ''
          if [ -e /dev/janus-mbim-${periph} ]; then
            ${pkgs.libmbim}/bin/mbimcli -d /dev/janus-mbim-${periph} --query-signal-state || true
          else
            echo "mbim=missing"
          fi
        ''}
        } > "$status"
      '';
in {
  config = lib.mkIf (wwanNames != []) {
    boot.kernelModules = lib.concatMap modulesOf wwanNames;

    services.udev.extraRules =
      lib.concatMapStrings (name: let
        id = usbId name;
        periph = cfg.wans.${name}.wwan.peripheral;
        mode = effective name;
      in ''
        SUBSYSTEM=="net", ACTION=="add", ATTRS{idVendor}=="${vendor id}", ATTRS{idProduct}=="${product id}", NAME="${iface name}"
        ${lib.optionalString (mode == "qmi") ''
          SUBSYSTEM=="usbmisc", ACTION=="add", KERNEL=="cdc-wdm*", ATTRS{idVendor}=="${vendor id}", ATTRS{idProduct}=="${product id}", SYMLINK+="janus-qmi-${periph}"
        ''}
        ${lib.optionalString (mode == "mbim") ''
          SUBSYSTEM=="usbmisc", ACTION=="add", KERNEL=="cdc-wdm*", ATTRS{idVendor}=="${vendor id}", ATTRS{idProduct}=="${product id}", SYMLINK+="janus-mbim-${periph}"
        ''}
      '')
      wwanNames;

    systemd.services =
      lib.listToAttrs (lib.concatMap (name:
        lib.optional (switchOf name != {}) {
          name = "janus-wwan-switch-${name}";
          value = {
            description = "WWAN mode switch ${name}";
            wantedBy = ["network-pre.target"];
            enable = true;
            before = ["systemd-networkd.service" "janus-wwan-${name}.service"];
            serviceConfig = {
              Type = "oneshot";
              ExecStart = "${pkgs.usb-modeswitch}/bin/usb_modeswitch -c ${switchConf name}";
            };
          };
        })
      wwanNames)
      // lib.listToAttrs (map (name: {
          name = "janus-wwan-${name}";
          value = lib.mkIf (connects name) {
            description = "WWAN connect ${name}";
            wantedBy = ["network-pre.target"];
            enable = true;
            before = ["systemd-networkd.service"];
            after = ["systemd-udev-settle.service"] ++ lib.optional (switchOf name != {}) "janus-wwan-switch-${name}.service";
            serviceConfig =
              if (dialOf name) == "mbm"
              then {
                Type = "notify";
                NotifyAccess = "all";
                ExecStart = connect name;
              }
              else {
                Type = "oneshot";
                ExecStart = connect name;
                RemainAfterExit = true;
              };
          };
        })
        wwanNames)
      // lib.listToAttrs (map (name: {
          name = "janus-wwan-health-${name}";
          value = {
            description = "WWAN health ${name}";
            wantedBy = ["multi-user.target"];
            after = ["systemd-networkd.service"];
            serviceConfig = {
              Type = "oneshot";
              ExecStart = health name;
            };
          };
        })
        wwanNames);
  };
}
