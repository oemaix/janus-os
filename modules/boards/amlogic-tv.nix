# SPDX-License-Identifier: Apache-2.0
# Bestv R3300-L (S905L) and Jiesai S65 (S905L-B). docs/10 §3.9, FR-STB-007.
# One 100 MbE port. The profile does not choose a WAN and does not add a
# second port. One image, two ids. The boot recipe is D-0088: p212 U-Boot
# at sector 1, meson-gxl-s905x-p212.dtb, and the Le Potato disk layout.
# It does not set a RAM size or a CMA size. le-potato is not this FIP.
# The image build measures the Nix partition and refuses a slot layout
# over 7456 MiB.
{
  config,
  lib,
  pkgs,
  ...
}: let
  board = config.janus.hardware.board;
  tv = board == "bestv-r3300-l" || board == "jiesai-s65";
  image = config.system.build.janusBoardImage;
  storage = config.janus.storage;
  parts = storage.layout.partitions;
  sizeMiB = import ../../lib/size-mib.nix lib;
  nixMiB =
    if parts.JANUS_NIX.size == null
    then sizeMiB storage.nix.minimumSize
    else sizeMiB parts.JANUS_NIX.size;
  stateMiB =
    if parts.JANUS_STATE.size == null
    then sizeMiB storage.state.minimumSize
    else sizeMiB parts.JANUS_STATE.size;
  # pkgs/image.nix: 1 MiB before the boot partition, plus 1 MiB for the
  # backup GPT. firmwareOffsetMiB 3 puts JANUS_BOOT at 4 MiB. The user
  # area is 7456 MiB.
  slotMiB =
    2
    + storage.firmwareOffsetMiB
    + (sizeMiB parts.JANUS_BOOT.size)
    + (2 * sizeMiB parts.JANUS_ROOT.size)
    + (2 * nixMiB)
    + stateMiB;
  # aml_encrypt_gxl is an x86_64 binary. The FIP itself is aarch64.
  crossPkgs =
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
    .aarch64-multiplatform;
  uboot = crossPkgs.callPackage ../../pkgs/uboot-gxl-tv.nix {};
  dtbName = "meson-gxl-s905x-p212.dtb";
  dtb = "${config.boot.kernelPackages.kernel}/dtbs/amlogic/${dtbName}";
in {
  config = lib.mkIf tv {
    # FIP at sector 1. The boot partition starts at 4 MiB. D-0055, D-0088.
    janus.storage.firmwareOffsetMiB = lib.mkDefault 3;
    janus.network.ports = lib.mkDefault {
      eth0 = {};
    };
    # gpt: the primary header is the FIP, so the kernel must accept the
    # backup GPT. Mainline Meson UART registers ttyAML0.
    boot.kernelParams = [
      "console=ttyAML0,115200n8"
      "net.ifnames=0"
      "gpt"
    ];
    # The eMMC host is the built-in meson-gx-mmc. The initrd lists the
    # block driver only. T-0005.
    boot.initrd.availableKernelModules = ["mmc_block"];
    boot.loader.grub.enable = false;
    boot.loader.systemd-boot.enable = false;
    boot.loader.generic-extlinux-compatible.enable = false;
    networking.useNetworkd = lib.mkDefault true;
    networking.useDHCP = lib.mkDefault false;
    system.build.janusBoardImage = {
      emmcLimitMiB = 7456;
      dtbName = dtbName;
      dtbSource = dtb;
      amlogicSd = true;
      # The kernel file is p212. These boxes enumerate the eMMC at DDR
      # 50 MHz with MMC_CAP_1_8V_DDR and caps2 0. The file's linux,cma
      # node is 256 MiB. Edit the copy the FAT carries. T-0134.
      bootExtra = ''
        fdtput=${pkgs.buildPackages.dtc}/bin/fdtput
        fdtget=${pkgs.buildPackages.dtc}/bin/fdtget
        dtb=${dtbName}
        chmod u+w "$dtb"
        "$fdtput" -d "$dtb" /soc/apb@d0000000/mmc@74000 mmc-hs200-1_8v
        "$fdtput" -t i "$dtb" /soc/apb@d0000000/mmc@74000 max-frequency 50000000
        "$fdtput" -r "$dtb" /reserved-memory/linux,cma
        test "$("$fdtget" -t i "$dtb" /soc/apb@d0000000/mmc@74000 max-frequency)" = 50000000
        test "$("$fdtget" -t i "$dtb" /regulator-vddio-boot regulator-min-microvolt)" = 1800000
        test "$("$fdtget" -t i "$dtb" /regulator-vddio-boot regulator-max-microvolt)" = 1800000
        if "$fdtget" "$dtb" /soc/apb@d0000000/mmc@74000 mmc-hs200-1_8v >/dev/null 2>&1; then
          echo "janus: p212 eMMC still advertises HS200" >&2
          exit 1
        fi
        if ! "$fdtget" "$dtb" /soc/apb@d0000000/mmc@74000 mmc-ddr-1_8v >/dev/null 2>&1; then
          echo "janus: p212 eMMC dropped 1.8 V DDR" >&2
          exit 1
        fi
        if "$fdtget" "$dtb" /reserved-memory/linux,cma compatible >/dev/null 2>&1; then
          echo "janus: p212 linux,cma node is still present" >&2
          exit 1
        fi
      '';
      # Same two writes as Le Potato. The signed BL2 is the p212 BL2
      # at an ACS DDR clock of 792 MHz (T-0137, T-0138), not
      # ubootLibreTechCC. The serial probe leaves the BL2 UART
      # programming (T-0139). count=444 leaves the MBR slots
      # and 55 AA.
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
        assertion = (image.dtbName or null) == dtbName;
        message = ''
          ${board} boots meson-gxl-s905x-p212.dtb (FR-STB-007, D-0088).
          The Le Potato tree is not this recipe.
        '';
      }
      {
        assertion = lib.hasSuffix "dtbs/amlogic/${dtbName}" (toString (image.dtbSource or ""));
        message = ''
          ${board} takes the kernel's meson-gxl-s905x-p212.dtb (D-0088).
        '';
      }
      {
        assertion =
          (image.amlogicSd or false)
          && lib.hasInfix "u-boot.gxl.sd.bin" (image.firmwareInstall or "")
          && lib.hasInfix "p212_defconfig" (image.firmwareInstall or "")
          && !(lib.hasInfix "libretech" (image.firmwareInstall or ""))
          && !(lib.hasInfix "lepotato" (image.firmwareInstall or ""))
          && !(image.limineBios or false)
          && !(image.hybridFatMbr or false);
        message = ''
          ${board} installs the p212 FIP at sector 1 (FR-STB-007, D-0088).
          The Le Potato FIP is not this image.
        '';
      }
      {
        assertion = storage.firmwareOffsetMiB == 3;
        message = ''
          ${board} reserves a 3 MiB firmware gap so JANUS_BOOT starts at 4 MiB (D-0088).
        '';
      }
      {
        assertion = (image.emmcLimitMiB or 0) == 7456;
        message = ''
          ${board} checks the slot layout against the measured 7456 MiB user area (FR-STB-007).
        '';
      }
      {
        assertion = lib.all (p: builtins.match ".*(cma|mem)=.*" p == null) config.boot.kernelParams;
        message = ''
          ${board} does not set a RAM size or a CMA size (FR-STB-007).
        '';
      }
      {
        assertion =
          lib.hasInfix "mmc-hs200-1_8v" (image.bootExtra or "")
          && lib.hasInfix "mmc-ddr-1_8v" (image.bootExtra or "")
          && lib.hasInfix "50000000" (image.bootExtra or "")
          && lib.hasInfix "1800000" (image.bootExtra or "")
          && !(lib.hasInfix "3300000" (image.bootExtra or ""))
          && lib.hasInfix "/reserved-memory/linux,cma" (image.bootExtra or "");
        message = ''
          ${board} drops HS200, keeps 1.8 V DDR, and drops the p212 256 MiB CMA node (T-0134).
        '';
      }
      {
        assertion = slotMiB <= 7456;
        message = ''
          ${board} slot layout is ${toString slotMiB} MiB at the configured sizes. The eMMC user area is 7456 MiB (FR-STB-007).
          The image build measures the Nix partition and refuses a layout over that user area.
        '';
      }
    ];
  };
}
