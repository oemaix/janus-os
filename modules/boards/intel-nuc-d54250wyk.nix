# SPDX-License-Identifier: Apache-2.0
# Intel NUC Kit D54250WYK. docs/10 §3.12, FR-HW-013, D-0090, D-0092.
# One Intel I218-V. The profile does not choose a WAN and does not add a
# second port. RAM is the firmware memory map, the same way NixOS reads
# it. This file does not set mem=. Visual BIOS can present legacy BIOS or
# UEFI, so the image installs both Limine stages (T-0177). Secure Boot
# must be off: BOOTX64.EFI is unsigned. systemd-boot alone does not boot
# a unit set to legacy BIOS.
{
  config,
  lib,
  pkgs,
  ...
}: let
  board = config.janus.hardware.board;
  on = board == "intel-nuc-d54250wyk";
  image = config.system.build.janusBoardImage;
in {
  config = lib.mkIf on {
    # Boot partition starts at 2 MiB. The MiB before it is JANUS_BIOS.
    janus.storage.firmwareOffsetMiB = lib.mkDefault 1;
    janus.network.ports = lib.mkDefault {
      eth0 = {};
    };
    boot.kernelParams = [
      "console=tty0"
      "net.ifnames=0"
    ];
    # Published storage is mSATA and SATA, plus USB. The lab disk is unread.
    # NVMe is not on this kit.
    boot.initrd.availableKernelModules = [
      "ahci"
      "sd_mod"
      "usb_storage"
      "uas"
      "xhci_pci"
      "ehci_pci"
      "e1000e"
    ];
    boot.loader.grub.enable = false;
    boot.loader.systemd-boot.enable = false;
    boot.loader.generic-extlinux-compatible.enable = false;
    networking.useNetworkd = lib.mkDefault true;
    networking.useDHCP = lib.mkDefault false;
    system.build.janusBoardImage = {
      limineBios = true;
      limineUefi = true;
    };
    # janus-boot-install copies this file onto the ESP when the closure
    # is installed. A closure without it leaves the flashed EFI file. T-0183.
    environment.etc."janus/BOOTX64.EFI".source = "${pkgs.limine}/share/limine/BOOTX64.EFI";

    assertions = [
      {
        assertion = (image.dtbName or null) == null && (image.dtbSource or null) == null;
        message = ''
          ${board} does not name a device tree (FR-HW-013).
        '';
      }
      {
        assertion =
          (image.firmwareInstall or "")
          == ""
          && !(image.amlogicSd or false)
          && (image.limineBios or false)
          && (image.limineUefi or false)
          && !(image.hybridFatMbr or false);
        message = ''
          ${board} installs Limine for legacy BIOS and for UEFI (FR-HW-013, D-0092).
          A BIOS-only image does not boot a unit set to UEFI, and a UEFI-only image does not boot a unit set to legacy BIOS (T-0177).
        '';
      }
      {
        assertion = config.janus.storage.firmwareOffsetMiB == 1;
        message = ''
          ${board} reserves the Limine BIOS gap (FR-HW-013).
        '';
      }
      {
        # iomem= contains the letters mem=. Require a non-letter before mem= or cma=. T-0182.
        assertion = lib.all (
          p: builtins.match "(^|.*[^A-Za-z])(cma|mem)=.*" p == null
        ) config.boot.kernelParams;
        message = ''
          ${board} does not set a RAM size or a CMA size (FR-HW-013).
          The kernel uses the firmware memory map.
        '';
      }
      {
        assertion = config.environment.etc ? "janus/BOOTX64.EFI";
        message = ''
          ${board} ships EFI/BOOT/BOOTX64.EFI in the system closure (D-0092, T-0183).
        '';
      }
    ];
  };
}
