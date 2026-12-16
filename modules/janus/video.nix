# SPDX-License-Identifier: Apache-2.0
# The picture. Kodi is a later consumer. D-0085, FR-HW-012.
{config, lib, ...}: let
  inherit (lib) mkOption types;
  cfg = config.janus.video;
  board = config.janus.hardware.board;
  profile = config.janus.system.kernelProfile;
  # Names *10* §3.10 lists. A board with no row accepts nothing.
  outputs = {
    "le-potato" = ["hdmi"];
    "rockpi-4c" = ["hdmi"];
    "rpi4" = ["hdmi0" "hdmi1"];
    "rpi3" = ["hdmi"];
    "rpi2" = ["hdmi"];
    "yanyu-stx-r19f" = ["vga"];
    "bestv-r3300-l" = ["hdmi"];
    "jiesai-s65" = ["hdmi"];
    "toybrick-tb-rk3399prod" = ["hdmi"];
    "intel-nuc-d54250wyk" = ["hdmi" "dp"];
    "khadas-vim1" = ["hdmi"];
    # The CI guest. QEMU's virtio display uses the DRM name Virtual-1.
    # There is no modedb video= line for it. D-0082.
    "x86_64-test" = ["virtio"];
  };
  allowed = outputs.${board} or [];
  listed =
    if allowed == []
    then "none"
    else lib.concatStringsSep " or " allowed;
  settingsUnset = cfg.output == null && cfg.mode == null;
  modeOk =
    cfg.mode == null
    || builtins.match "([1-9][0-9]*)x([1-9][0-9]*)@([1-9][0-9]*)" cfg.mode != null;
  # DRM connector names. The trailing e forces that mode on, including a
  # dummy plug that has no EDID (Documentation/fb/modedb.rst, D-0085).
  connector = {
    hdmi = "HDMI-A-1";
    hdmi0 = "HDMI-A-1";
    hdmi1 = "HDMI-A-2";
    vga = "VGA-1";
    dp = "DP-1";
  };
  # virtio has no kernel modedb name. Kodi receives Virtual-1 itself.
  kernelConnector =
    if cfg.output == null
    then null
    else connector.${cfg.output} or null;
in {
  options.janus.video = {
    enable = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Turn on the shared picture (D-0085).
        false adds no scanout driver on matched.
        This does not play sound. Sound is janus.audio.enable.
        There is no input. CEC is not a switch.
      '';
    };

    output = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = ''
        Connector this board lists, when janus.video.enable is true.
        hdmi, vga, or dp. A number starting at 0 is present only when
        that board has more than one connector of that type.
        edp and dsi are not names in this revision. CVBS is not a name.
      '';
    };

    mode = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = ''
        WIDTHxHEIGHT@RATE, with RATE an integer hertz.
        Unset follows EDID. A set value replaces that choice on output.
        A set mode while output is unset fails evaluation.
        There is no color-depth option.
      '';
    };
  };

  config = {
    assertions = [
      {
        assertion = cfg.enable || settingsUnset;
        message = ''
          janus.video.output and janus.video.mode are read only when janus.video.enable is true.
          Leave both unset, or set enable = true.
        '';
      }
      {
        assertion = !cfg.enable || profile != "compact";
        message = ''
          janus.video.enable fails while kernelProfile is compact.
          compact drops the picture (D-0085). Use standard or matched.
        '';
      }
      {
        assertion = !cfg.enable || cfg.output == null || lib.elem cfg.output allowed;
        message = ''
          janus.video.output = ${toString cfg.output} is not a connector ${board} lists.
          This board lists ${listed}. edp, dsi, and CVBS are not names (D-0085).
        '';
      }
      {
        assertion = !cfg.enable || modeOk;
        message = ''
          janus.video.mode must be unset or WIDTHxHEIGHT@RATE, with RATE an integer hertz.
          ${toString cfg.mode} is not that form.
        '';
      }
      {
        assertion = !cfg.enable || cfg.mode == null || cfg.output != null;
        message = ''
          janus.video.mode replaces the mode of janus.video.output.
          Set output to a connector this board lists, or leave mode unset (D-0085).
        '';
      }
    ];

    boot.kernelParams = lib.optional (
      cfg.enable && cfg.output != null && lib.elem cfg.output allowed && cfg.mode != null && modeOk && kernelConnector != null
    ) "video=${kernelConnector}:${cfg.mode}e";
  };
}
