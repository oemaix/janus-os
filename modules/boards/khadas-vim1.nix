# SPDX-License-Identifier: Apache-2.0
# Khadas VIM1. docs/10 §3.13, FR-HW-014, D-0091.
# One 100 MbE jack. The profile does not choose a WAN and does not add a
# second port. Original VIM1 is PCB V1.2. VIM1 V14 is a different PCB and
# is rated for DDR3 at 912 MHz. Vendor U-Boot reads the revision from
# SARADC channel 1. The published khadas-vim ACS trains DDR3 at 768 MHz,
# the clock both boards can run. This file does not set a DRAM frequency,
# a RAM size, or an eMMC size. The Le Potato FIP and the p212 FIP are
# other boards (T-0176).
{
  config,
  lib,
  pkgs,
  ...
}: let
  board = config.janus.hardware.board;
  on = board == "khadas-vim1";
  image = config.system.build.janusBoardImage;
  # aml_encrypt_gxl is an x86_64 binary. The FIP itself is aarch64.
  uboot =
    (import pkgs.path {
      system = "x86_64-linux";
      config.allowUnfreePredicate = pkg: let
        licenses = lib.toList (pkg.meta.license or []);
      in
        builtins.any (
          license: (license.redistributable or false) && !(license.free or true)
        )
        licenses;
    })
    .pkgsCross
    .aarch64-multiplatform
    .callPackage ../../pkgs/uboot-khadas-vim.nix {};
  dtb = "${config.boot.kernelPackages.kernel}/dtbs/amlogic/meson-gxl-s905x-khadas-vim.dtb";
in {
  config = lib.mkIf on {
    # FIP is written at sector 1. The boot partition starts at 4 MiB.
    janus.storage.firmwareOffsetMiB = lib.mkDefault 3;
    janus.network.ports = lib.mkDefault {
      eth0 = {};
    };
    # gpt: the primary header is the FIP, so the kernel must accept the
    # backup GPT. docs/10 §3.6, D-0055.
    boot.kernelParams = [
      "console=ttyAML0,115200n8"
      "net.ifnames=0"
      "gpt"
    ];
    # SD and eMMC share the builtin meson-gx-mmc host. T-0005.
    boot.initrd.availableKernelModules = [
      "mmc_block"
    ];
    boot.loader.grub.enable = false;
    boot.loader.systemd-boot.enable = false;
    boot.loader.generic-extlinux-compatible.enable = false;
    networking.useNetworkd = lib.mkDefault true;
    networking.useDHCP = lib.mkDefault false;
    system.build.janusBoardImage = {
      dtbName = "meson-gxl-s905x-khadas-vim.dtb";
      dtbSource = dtb;
      amlogicSd = true;
      # The kernel file carries a 256 MiB linux,cma node and an enabled
      # brcm,bcm43438-bt child of uart_A. Edit the FAT copy. Leave HS200.
      # T-0181, T-0179. The p212 50 MHz cap is a different board (T-0134).
      bootExtra = ''
        fdtput=${pkgs.buildPackages.dtc}/bin/fdtput
        fdtget=${pkgs.buildPackages.dtc}/bin/fdtget
        dtb=meson-gxl-s905x-khadas-vim.dtb
        chmod u+w "$dtb"
        "$fdtput" -r "$dtb" /reserved-memory/linux,cma
        "$fdtput" -t s "$dtb" /soc/bus@c1100000/serial@84c0/bluetooth status disabled
        if "$fdtget" "$dtb" /reserved-memory/linux,cma compatible >/dev/null 2>&1; then
          echo "janus: khadas-vim linux,cma node is still present" >&2
          exit 1
        fi
        test "$("$fdtget" "$dtb" /soc/bus@c1100000/serial@84c0/bluetooth status)" = disabled
        if ! "$fdtget" "$dtb" /soc/apb@d0000000/mmc@74000 mmc-hs200-1_8v >/dev/null 2>&1; then
          echo "janus: khadas-vim eMMC dropped HS200" >&2
          exit 1
        fi
      '';
      # Same two writes as Le Potato. The file is the khadas-vim FIP.
      # count=444 leaves the MBR partition slots and 55 AA.
      firmwareInstall = ''
        fw=${uboot}/u-boot.gxl.sd.bin
        size=$(stat -c %s "$fw")
        hint=$(( boot_start * 1024 * 1024 - 512 ))
        if [ "$size" -ge "$hint" ]; then
          echo "janus: U-Boot FIP ($size bytes) reaches the GPT hint at ''${hint}" >&2
          exit 1
        fi
        dd if="$fw" of=disk.img bs=512 skip=1 seek=1 conv=fsync,notrunc status=none
        dd if="$fw" of=disk.img bs=1 count=444 conv=fsync,notrunc status=none
      '';
    };

    assertions = [
      {
        assertion = (image.dtbName or null) == "meson-gxl-s905x-khadas-vim.dtb";
        message = ''
          ${board} boots meson-gxl-s905x-khadas-vim.dtb (FR-HW-014).
          meson-gxl-s905x-libretech-cc.dtb and meson-gxl-s905x-p212.dtb are not this recipe (T-0176).
        '';
      }
      {
        assertion =
          (image.firmwareInstall or "")
          != ""
          && (image.amlogicSd or false)
          && !(image.limineBios or false)
          && !(image.limineUefi or false)
          && !(image.hybridFatMbr or false);
        message = ''
          ${board} installs the khadas-vim FIP (FR-HW-014).
          The Le Potato FIP and the p212 FIP are not this image (T-0176).
        '';
      }
      {
        assertion = config.janus.storage.firmwareOffsetMiB == 3;
        message = ''
          ${board} reserves the GXL firmware gap (FR-HW-014).
        '';
      }
      {
        assertion = !(image ? emmcLimitMiB);
        message = ''
          ${board} does not set an eMMC size (FR-HW-014).
          Basic and Pro builds differ, so this profile sets none.
        '';
      }
      {
        # iomem= contains the letters mem=. Require a non-letter before mem= or cma=. T-0182.
        assertion = lib.all (
          p: builtins.match "(^|.*[^A-Za-z])(cma|mem)=.*" p == null
        ) config.boot.kernelParams;
        message = ''
          ${board} does not set a RAM size or a CMA size (FR-HW-014).
        '';
      }
      {
        assertion =
          lib.hasInfix "/reserved-memory/linux,cma" (image.bootExtra or "")
          && lib.hasInfix "serial@84c0/bluetooth" (image.bootExtra or "")
          && lib.hasInfix "mmc-hs200-1_8v" (image.bootExtra or "")
          && !(lib.hasInfix "50000000" (image.bootExtra or ""));
        message = ''
          ${board} drops the 256 MiB CMA node and disables the mainline Bluetooth node.
          The eMMC HS200 advertisement stays (FR-HW-014, T-0181).
        '';
      }
    ];
  };
}
