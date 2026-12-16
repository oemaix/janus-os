# SPDX-License-Identifier: Apache-2.0
# Toybrick TB-RK3399ProD. docs/10 §3.11, FR-STB-008, D-0087, T-0115.
# One RTL8211E. The profile does not choose a WAN and does not add a
# second port. This file does not set a RAM size, a CMA size, a
# bootloader, a device tree, or a flash procedure. The ROCK Pi 4C
# U-Boot and rk3399-rock-pi-4c.dtb are not this recipe. The lab unit
# marked T331040232D is 6 GiB RAM, 4 GiB usable and 2 GiB reserved for
# the NPU, and 32 GiB eMMC. Other variants exist, so this file sets no
# RAM size and no emmcLimitMiB.
{
  config,
  lib,
  ...
}: let
  board = config.janus.hardware.board;
  on = board == "toybrick-tb-rk3399prod";
  image = config.system.build.janusBoardImage;
in {
  config = lib.mkIf on {
    janus.network.ports = lib.mkDefault {
      eth0 = {};
    };
    boot.kernelParams = ["net.ifnames=0"];
    # RK3399 SD is dw_mmc-rockchip. RK3399 eMMC is sdhci-of-arasan.
    # Both stay modules, and the initrd lists them. T-0005.
    boot.initrd.availableKernelModules = [
      "dw_mmc-rockchip"
      "sdhci-of-arasan"
      "phy-rockchip-emmc"
      "mmc_block"
    ];
    boot.loader.grub.enable = false;
    boot.loader.systemd-boot.enable = false;
    boot.loader.generic-extlinux-compatible.enable = false;
    networking.useNetworkd = lib.mkDefault true;
    networking.useDHCP = lib.mkDefault false;

    assertions = [
      {
        assertion = (image.dtbName or null) == null && (image.dtbSource or null) == null;
        message = ''
          ${board} does not name a device tree (FR-STB-008).
          rk3399-rock-pi-4c.dtb is not this recipe (T-0115).
        '';
      }
      {
        assertion =
          (image.firmwareInstall or "")
          == ""
          && !(image.amlogicSd or false)
          && !(image.limineBios or false)
          && !(image.hybridFatMbr or false);
        message = ''
          ${board} does not install a bootloader and does not choose a flash procedure (FR-STB-008).
          The ROCK Pi 4C U-Boot is not this image (T-0115).
        '';
      }
      {
        assertion = config.janus.storage.firmwareOffsetMiB == 0;
        message = ''
          ${board} does not reserve a firmware gap (FR-STB-008).
        '';
      }
      {
        assertion = !(image ? emmcLimitMiB);
        message = ''
          ${board} does not set an eMMC size (FR-STB-008).
          The lab unit is 32 GiB. Other variants exist, so this profile sets none.
        '';
      }
      {
        # iomem= contains the letters mem=. Require a non-letter before mem= or cma=. T-0182.
        assertion = lib.all (
          p: builtins.match "(^|.*[^A-Za-z])(cma|mem)=.*" p == null
        ) config.boot.kernelParams;
        message = ''
          ${board} does not set a RAM size or a CMA size (FR-STB-008).
        '';
      }
    ];
  };
}
