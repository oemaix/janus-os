# SPDX-License-Identifier: Apache-2.0
# Option types for janus.hardware. docs/08 §2, docs/10.
# Board profiles live in modules/boards. Peripheral bring-up is a later phase.
{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib) mkOption types mkIf;
  cfg = config.janus.hardware;
  allow = import ./allowlist.nix;
  printers = import ./printers.nix;
  # Declared files, not queues. system.build is not the image build (T-0195).
  arm2hpdl = import ../print/arm2hpdl.nix pkgs;
  printerFirmware = lib.concatMap (
    p:
      lib.optional (
        p.class
        == "printer"
        && p.model != null
        && (printers.models.${p.model}.firmware or null) != null
        && p.firmware.file != null
      ) (arm2hpdl p.firmware.file)
  ) (lib.attrValues cfg.peripherals);

  peripheral = types.submodule ({
    name,
    config,
    ...
  }: {
    options = {
      class = mkOption {
        type = types.enum ["wifi" "nic" "wwan" "bluetooth" "hmi" "power" "printer"];
        description = "Peripheral class. docs/10 §4.1. printer is docs/10 §4.15.";
      };
      model = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Printer allowlist key. Required when class is printer. docs/10 §4.15.";
      };
      firmware.file = mkOption {
        type = types.nullOr types.path;
        default = null;
        description = ''
          Fleet path of the arm2hpdl file named for that foo2xqx row in docs/10 §4.15.
          The basename is that name. The file contains NUL, so evaluation does not read it.
          A raw .img or a Windows installer fails evaluation.
          A .dl with a different header fails the image build for every declared file.
          A row without a fleet file rejects this option.
          The repository does not ship this file.
        '';
      };
      match = mkOption {
        type = types.submodule {
          options = {
            usbVendorProduct = mkOption {
              type = types.nullOr types.str;
              default = null;
              example = "0bda:8153";
              description = "USB vendor:product id, lowercase hex.";
            };
            usbPath = mkOption {
              type = types.nullOr types.str;
              default = null;
              example = "1-1.2";
              description = "Kernel name of the USB port, such as 1-1.2. The role follows that socket. docs/10 §4.4.";
            };
            serial = mkOption {
              type = types.nullOr types.str;
              default = null;
              description = "USB serial string. A printer match may use this to tell identical models apart. docs/10 §4.15.";
            };
            pciSlot = mkOption {
              type = types.nullOr types.str;
              default = null;
              example = "01:00.0";
              description = "PCI slot address.";
            };
            mac = mkOption {
              type = types.nullOr types.str;
              default = null;
              example = "e8:4e:06:5e:42:e6";
              description = "Permanent MAC. The role follows this stick across ports. docs/10 §4.4.";
            };
            onboard = mkOption {
              type = types.bool;
              default = false;
              description = "The radio soldered to this board. docs/10 §4.7, §4.10, and §4.12.";
            };
            i2cAddress = mkOption {
              type = types.nullOr types.str;
              default = null;
              example = "0x40";
              description = "I²C address for a power peripheral.";
            };
          };
        };
        default = {};
        description = "How the peripheral is identified on the bus.";
      };
      wwan.mode = mkOption {
        type = types.enum ["auto" "ecm" "ncm" "rndis" "qmi" "mbim"];
        default = "auto";
        description = "Data-plane mode. auto uses the single mode recorded for that USB id.";
      };
      wwan.modeSwitch = mkOption {
        type = types.attrs;
        default = {};
        description = "usb_modeswitch parameters. Empty does not run usb_modeswitch. The allowlist has no switch message.";
      };
      wwan.atPort = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Serial device for AT. Null scans CDC ACM ports on the Ericsson MBM row. QMI and MBIM keep their control device.";
      };
      hmi.profile = mkOption {
        type = types.nullOr (types.enum ["waveshare-1.3-oled-hat"]);
        default = null;
        description = "HMI profile. Behaviour is docs/15. The Waveshare map is docs/10 §4.6.";
      };
      hmi.driver = mkOption {
        type = types.nullOr (types.enum ["sh1106" "ssd1306" "st7789" "waveshare-epd-2in13"]);
        default = null;
        description = "Panel driver. Null uses the profile default.";
      };
      hmi.keys = mkOption {
        type = types.attrsOf (types.enum ["refresh" "reboot-hold" "factory-reset" "unbound"]);
        default = {};
        description = "Replace one key action. The joystick stays navigation.";
      };
      wifi.capabilities = mkOption {
        type = types.listOf (types.enum ["ap" "sta" "concurrent"]);
        default = [];
        description = "Requested Wi-Fi roles. Empty uses the allowlist. concurrent is both roles on one radio.";
      };
      power.shutdown.enable = mkOption {
        type = types.bool;
        default = true;
        description = "Early cutoff while the cell is discharging. docs/10 §4.5.";
      };
      power.shutdown.warnVolts = mkOption {
        type = types.float;
        default = 3.60;
        description = "Warning voltage. Must be at least the shutdown voltage.";
      };
      power.shutdown.volts = mkOption {
        type = types.float;
        default = 3.50;
        description = "Shutdown voltage, sustained 60 s. Must not be set below 3.50.";
      };
      power.shutdown.criticalVolts = mkOption {
        type = types.float;
        default = 3.30;
        description = "Fast shutdown voltage, sustained 10 s. Must not be set below 3.30.";
      };
    };
    config = {
      # Armed only when the profile records a discharge sign (docs/10 §4.5).
      power.shutdown.enable = let
        addr = config.match.i2cAddress;
        row =
          if addr == null
          then null
          else allow.i2c.${addr} or null;
      in
        lib.mkDefault (
          if row == null
          then false
          else row.armShutdown or false
        );
      hmi.driver = lib.mkDefault (
        if config.hmi.profile == "waveshare-1.3-oled-hat"
        then "sh1106"
        else null
      );
    };
  });
in {
  imports = [./heartbeat.nix];

  options.janus.hardware = {
    board = mkOption {
      type = types.enum (builtins.attrNames (import ../../../lib/boards.nix));
      example = "x86_64-test";
      description = "Board profile. Required. docs/10 §3.";
    };
    peripherals = mkOption {
      type = types.attrsOf peripheral;
      default = {};
      description = "Add-on devices, keyed by a name the rest of the configuration uses.";
    };
  };

  config = {
    assertions = let
      rows =
        lib.mapAttrsToList (name: p: {
          inherit name;
          inherit (p) class match wwan wifi power hmi model;
          firmwareFile = p.firmware.file;
        })
        cfg.peripherals;
    in
      lib.concatMap (
        {
          name,
          class,
          match,
          wwan,
          wifi,
          power,
          hmi,
          model,
          firmwareFile,
        }: let
          printer = printers.models.${model} or null;
          fwName =
            if printer == null
            then null
            else printer.firmware or null;
          # The arm2hpdl .dl contains NUL. readFile aborts before this message (T-0195).
          fwBase =
            if firmwareFile == null
            then ""
            else lib.toLower (builtins.baseNameOf firmwareFile);
          fwOk = fwName != null && fwBase == lib.toLower fwName;
          usb =
            if match.usbVendorProduct == null
            then null
            else allow.usb.${match.usbVendorProduct} or null;
          i2c =
            if match.i2cAddress == null
            then null
            else allow.i2c.${match.i2cAddress} or null;
          row =
            if class == "power"
            then i2c
            else usb;
        in
          lib.optionals (class == "wwan") [
            {
              assertion = match.usbVendorProduct != null && usb != null && (usb.class or "") == "wwan";
              message = ''
                janus.hardware.peripherals.${name}: wwan USB id ${toString match.usbVendorProduct} is not on the allowlist.
                See docs/10-hardware-support.md §4.3.
              '';
            }
            {
              assertion =
                wwan.mode
                == "auto"
                -> (usb != null && builtins.length (usb.modes or []) == 1);
              message = ''
                janus.hardware.peripherals.${name}.wwan.mode is auto, and the allowlist records more than one mode for ${toString match.usbVendorProduct}.
                Set ecm, ncm, rndis, qmi, or mbim.
              '';
            }
            {
              assertion = wwan.mode == "auto" || usb == null || lib.elem wwan.mode (usb.modes or []);
              message = ''
                janus.hardware.peripherals.${name}.wwan.mode = ${wwan.mode} is not a mode recorded for ${toString match.usbVendorProduct}.
              '';
            }
          ]
          ++ lib.optionals (class == "power") [
            {
              assertion = match.i2cAddress != null && i2c != null;
              message = ''
                janus.hardware.peripherals.${name}: power peripheral address ${toString match.i2cAddress} is not on the allowlist (docs/10 §4.5).
              '';
            }
            {
              assertion = power.shutdown.volts >= 3.50;
              message = "janus.hardware.peripherals.${name}.power.shutdown.volts must not be below 3.50.";
            }
            {
              assertion = power.shutdown.criticalVolts >= 3.30;
              message = "janus.hardware.peripherals.${name}.power.shutdown.criticalVolts must not be below 3.30.";
            }
            {
              assertion = power.shutdown.warnVolts >= power.shutdown.volts;
              message = "janus.hardware.peripherals.${name}.power.shutdown.warnVolts must be at least the shutdown voltage.";
            }
            {
              assertion = !(power.shutdown.enable && i2c != null && !(i2c.armShutdown or false));
              message = ''
                janus.hardware.peripherals.${name}: address ${match.i2cAddress} has no discharge measurement, so shutdown stays unarmed.
              '';
            }
          ]
          ++ lib.optionals (class == "hmi") [
            {
              assertion = hmi.profile != null;
              message = "janus.hardware.peripherals.${name}: an hmi peripheral needs hmi.profile.";
            }
            {
              assertion = hmi.profile != "waveshare-1.3-oled-hat" || lib.elem cfg.board ["rpi-zero-2w" "rpi3" "rpi4"];
              message = ''
                janus.hardware.peripherals.${name}: waveshare-1.3-oled-hat uses BCM pins and needs board rpi-zero-2w, rpi3, or rpi4.
                See docs/10 §4.6.
              '';
            }
            {
              assertion = lib.all (key: lib.elem key ["KEY1" "KEY2" "KEY3"]) (lib.attrNames hmi.keys);
              message = ''
                janus.hardware.peripherals.${name}.hmi.keys may replace KEY1, KEY2, and KEY3.
                The joystick stays navigation.
              '';
            }
          ]
          ++ lib.optionals (match.usbVendorProduct == "0bda:1a2b") [
            {
              assertion = false;
              message = ''
                janus.hardware.peripherals.${name}: 0bda:1a2b is the RTL8188GU CD-ROM id.
                Match 0bda:b711. The image ejects 1a2b.
                See docs/10 §4.4.
              '';
            }
          ]
          ++ lib.optionals (match.usbPath != null) [
            {
              assertion = builtins.match "[0-9]+-[0-9]+(\\.[0-9]+)*" match.usbPath != null;
              message = ''
                janus.hardware.peripherals.${name}.match.usbPath must be the kernel USB port, such as 1-1.2.
                See docs/10 §4.4.
              '';
            }
          ]
          ++ lib.optionals (match.mac != null) [
            {
              assertion = builtins.match "[0-9a-f]{2}(:[0-9a-f]{2}){5}" (lib.toLower match.mac) != null;
              message = ''
                janus.hardware.peripherals.${name}.match.mac must be six lowercase hex bytes.
                See docs/10 §4.4.
              '';
            }
          ]
          ++ lib.optionals (class == "printer") [
            {
              assertion = model != null && printer != null;
              message = ''
                janus.hardware.peripherals.${name}: model ${toString model} is not a printer in docs/10 §4.15.
              '';
            }
            {
              assertion =
                match.usbVendorProduct
                == null
                && match.mac == null
                && match.pciSlot == null
                && !match.onboard
                && match.i2cAddress == null;
              message = ''
                janus.hardware.peripherals.${name}: a printer match is usbPath, serial, or both.
                See docs/10 §4.15.
              '';
            }
            {
              assertion = (fwName != null) == (firmwareFile != null);
              message = ''
                janus.hardware.peripherals.${name}: firmware.file is the fleet file docs/10 §4.15 names for this model, and only for a foo2xqx row that names one.
              '';
            }
            {
              assertion = fwName == null || firmwareFile == null || fwOk;
              message = ''
                janus.hardware.peripherals.${name}: firmware.file must be the arm2hpdl ${
                  if fwName == null
                  then "fleet file"
                  else fwName
                }.
                A raw .img or a Windows installer is not that file.
              '';
            }
          ]
          ++ lib.optionals (class != "printer" && (model != null || firmwareFile != null)) [
            {
              assertion = false;
              message = ''
                janus.hardware.peripherals.${name}: model and firmware.file belong to class printer.
              '';
            }
          ]
          ++ lib.optionals (class == "wifi" && wifi.capabilities != [] && !match.onboard) [
            {
              assertion =
                usb
                != null
                && !(usb.unsupported or false)
                && lib.all (cap: lib.elem cap (usb.capabilities or [])) wifi.capabilities;
              message = ''
                janus.hardware.peripherals.${name}: Wi-Fi capabilities ${toString wifi.capabilities} are not advertised for ${toString match.usbVendorProduct}.
                See docs/10 §4.3.
              '';
            }
          ]
          ++ lib.optionals match.onboard [
            {
              assertion = class == "wifi";
              message = "janus.hardware.peripherals.${name}: match.onboard is the board's Wi-Fi radio.";
            }
            {
              assertion =
                match.usbVendorProduct
                == null
                && match.usbPath == null
                && match.pciSlot == null
                && match.mac == null
                && match.i2cAddress == null;
              message = "janus.hardware.peripherals.${name}: match.onboard does not take a USB, PCI, MAC, or I²C id.";
            }
            {
              assertion = allow.onboard ? ${cfg.board};
              message = ''
                janus.hardware.peripherals.${name}: board ${cfg.board} has no onboard Wi-Fi access point.
                See docs/10 §4.7, §4.10, and §4.12.
              '';
            }
            {
              assertion = let
                row = allow.onboard.${cfg.board} or null;
              in
                wifi.capabilities
                == []
                || (
                  row
                  != null
                  && lib.all (cap: lib.elem cap (row.capabilities or [])) wifi.capabilities
                );
              message = ''
                janus.hardware.peripherals.${name}: Wi-Fi capabilities ${toString wifi.capabilities} are not advertised for the onboard radio.
                See docs/10 §4.7, §4.10, and §4.12.
              '';
            }
          ]
      )
      rows
      ++ [
        {
          assertion = let
            names = lib.filter (name: cfg.peripherals.${name}.match.onboard) (lib.attrNames cfg.peripherals);
          in
            lib.length names <= 1;
          message = ''
            This board has one onboard Wi-Fi radio. Declare match.onboard once.
            See docs/10 §4.7, §4.10, and §4.12.
          '';
        }
      ]
      ++ (let
        byId = lib.groupBy (p: p.match.usbVendorProduct) (
          lib.filter (p: p.class == "wifi" && p.match.usbVendorProduct != null) (lib.attrValues cfg.peripherals)
        );
        distinct = xs: lib.all (x: x != null) xs && lib.length xs == lib.length (lib.unique xs);
      in
        lib.mapAttrsToList (id: group: {
          assertion = let
            paths = map (p: p.match.usbPath) group;
            macs = map (p: p.match.mac) group;
          in
            lib.length group < 2 || distinct paths || distinct macs;
          message = ''
            USB id ${id} is declared more than once. Set a distinct match.usbPath on each peripheral, or a distinct match.mac.
            See docs/10 §4.4.
          '';
        })
        byId)
      ++ (let
        printerPeriphs = lib.filter (p: p.class == "printer") (lib.attrValues cfg.peripherals);
        distinct = xs: lib.all (x: x != null) xs && lib.length xs == lib.length (lib.unique xs);
        separated = group: let
          paths = map (p: p.match.usbPath) group;
          serials = map (p: p.match.serial) group;
        in
          lib.length group < 2 || distinct paths || distinct serials;
        modelKey = p:
          if p.model == null
          then ""
          else p.model;
        usbKey = p:
          if p.model == null
          then ""
          else (printers.models.${p.model} or {}).usb or "";
        tokenKey = p:
          if p.model == null
          then ""
          else (printers.models.${p.model} or {}).token or "";
        byModel = lib.groupBy modelKey printerPeriphs;
        byUsb = lib.groupBy usbKey (lib.filter (p: usbKey p != "") printerPeriphs);
        byToken = lib.groupBy tokenKey (lib.filter (p: tokenKey p != "") printerPeriphs);
        tokens = lib.filter (t: t != "") (lib.unique (lib.mapAttrsToList (_: m: m.token or "") printers.models));
      in
        [
          {
            assertion =
              lib.all (m: (m.token or "") != "") (lib.attrValues printers.models)
              && lib.all (a: lib.all (b: a == b || !lib.hasInfix a b) tokens) tokens;
            message = ''
              A printer device-id token is missing or is contained in another row's token.
              See docs/10 §4.15 and T-0190.
            '';
          }
        ]
        ++ lib.mapAttrsToList (model: group: {
          assertion = model != null && separated group;
          message = ''
            Printer model ${toString model} is declared more than once. Set a distinct match.usbPath on each, or a distinct match.serial.
            See docs/10 §4.15.
          '';
        })
        byModel
        ++ lib.mapAttrsToList (id: group: {
          assertion = id == "" || separated group;
          message = ''
            USB id ${id} is declared on more than one printer. Set a distinct match.usbPath on each, or a distinct match.serial.
            See docs/10 §4.15.
          '';
        })
        byUsb
        ++ lib.mapAttrsToList (token: group: {
          assertion = token == "" || separated group;
          message = ''
            Printer device-id ${token} is declared on more than one peripheral. Set a distinct match.usbPath on each, or a distinct match.serial.
            See docs/10 §4.15 and T-0190.
          '';
        })
        byToken);

    warnings =
      lib.concatMap (
        {
          name,
          class,
          match,
          ...
        }: let
          usb =
            if match.usbVendorProduct == null
            then null
            else allow.usb.${match.usbVendorProduct} or null;
        in
          lib.optional (usb != null && usb.unsupported or false) ''
            janus.hardware.peripherals.${name} (${match.usbVendorProduct}) is in the matrix as unsupported. docs/10 §4.3.
          ''
          ++ lib.optional (class != "wwan" && class != "power" && class != "printer" && match.usbVendorProduct != null && usb == null) ''
            janus.hardware.peripherals.${name}: USB id ${match.usbVendorProduct} is not in docs/10 §4.3.
          ''
      ) (lib.mapAttrsToList (name: p: {
          inherit name;
          inherit (p) class match;
        })
        cfg.peripherals);

    # passedChecks builds these. An unreferenced peripheral still fails a bad header (T-0195).
    system.checks = printerFirmware;
    system.build.janusPrinterFirmware = printerFirmware;
  };
}
