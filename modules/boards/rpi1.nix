# SPDX-License-Identifier: Apache-2.0
# Raspberry Pi 1 Model B. docs/10 §3.14. After 1.0. BCM2835, armv6l.
# Rev 1 and rev 2 share this image. Model A, A+, B+, Zero, and CM1 do not.
# The boot ROM reads an MBR FAT partition. The image stays GPT and writes
# a hybrid MBR whose first entry is that FAT filesystem (docs/05 §2).
# The loader picks bcm2835-rpi-b.dtb or bcm2835-rpi-b-rev2.dtb. Do not
# pin device_tree= to one of them (D-0095, T-0194).
{
  config,
  lib,
  pkgs,
  ...
}: let
  board = "rpi1";
  fw = "${pkgs.raspberrypifw}/share/raspberrypi/boot";
  # arch/arm installs DTBs with the vendor directory stripped (T-0199).
  dtbDir = "${config.boot.kernelPackages.kernel}/dtbs";
in {
  config = lib.mkIf (config.janus.hardware.board == board) {
    janus.storage.firmwareOffsetMiB = lib.mkDefault 0;
    janus.network.ports = lib.mkDefault {
      eth0 = {};
    };
    boot.kernelParams = [
      "console=ttyAMA0,115200"
      "net.ifnames=0"
    ];
    # bcm2835_defconfig builds the boot path in, and preferBuiltin on
    # ARM keeps a defconfig y. The closure accepts a built-in name, so
    # leave those names off the initrd. mmc_block is the one module.
    # The Arasan host is not the card. docs/10 §3.14, T-0194.
    boot.kernelPatches = [
      {
        name = "janus-rpi1-sdhci";
        patch = null;
        structuredExtraConfig = {
          MMC_BCM2835 = lib.mkForce lib.kernel.yes;
          MMC_BLOCK = lib.mkForce lib.kernel.module;
          MMC_SDHCI_IPROC = lib.mkForce lib.kernel.no;
          USB_DWC2 = lib.mkForce lib.kernel.yes;
          USB_USBNET = lib.mkForce lib.kernel.yes;
          USB_NET_SMSC95XX = lib.mkForce lib.kernel.yes;
          # bcm2835_defconfig leaves this menu off, so EROFS_FS is never
          # asked and the initrd cannot copy erofs.ko (T-0201). The /etc
          # metadata image is erofs. The partitions stay f2fs and vfat.
          MISC_FILESYSTEMS = lib.mkForce lib.kernel.yes;
          EROFS_FS = lib.mkForce lib.kernel.module;
        };
      }
    ];
    boot.initrd.availableKernelModules = [
      "mmc_block"
    ];
    boot.loader.grub.enable = false;
    boot.loader.systemd-boot.enable = false;
    boot.loader.generic-extlinux-compatible.enable = false;
    hardware.enableRedistributableFirmware = lib.mkDefault true;
    networking.useNetworkd = lib.mkDefault true;
    networking.useDHCP = lib.mkDefault false;
    system.build.janusBoardImage = {
      hybridFatMbr = true;
      bootExtra = ''
        cp ${fw}/bootcode.bin ${fw}/fixup*.dat ${fw}/start*.elf .
        cp ${dtbDir}/bcm2835-rpi-b.dtb ${dtbDir}/bcm2835-rpi-b-rev2.dtb .
        ${config.janus.board.bootScript}
        cat > config.txt << EOF
        enable_uart=1
        kernel=vmlinuz
        initramfs initrd followkernel
        ${config.janus.board.configTxt}
        EOF
      '';
    };
    assertions = [
      {
        # iomem= contains the letters mem=. Require a non-letter before mem= or cma=. T-0182.
        assertion = lib.all (
          p: builtins.match "(^|.*[^A-Za-z])(cma|mem)=.*" p == null
        ) config.boot.kernelParams;
        message = ''
          ${board} does not set a RAM size (FR-HW-016, D-0095).
          Both device trees say 256 MiB. The loader rewrites that node.
        '';
      }
    ];
  };
}
