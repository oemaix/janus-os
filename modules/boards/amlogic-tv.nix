# SPDX-License-Identifier: Apache-2.0
# Bestv R3300-L (S905L) and Jiesai S65 (S905L-B). docs/10 §3.9, FR-STB-007.
# One 100 MbE port. The profile does not choose a WAN and does not add a
# second port. DHCP, SSH, and an untagged WAN are the options already in
# the tree. This file does not set a RAM size, a CMA size, a bootloader,
# a device tree, or a flash procedure. le-potato is not the boot recipe.
# The image build measures the Nix partition and refuses a slot layout
# over 8192 MiB.
{
  config,
  lib,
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
  # backup GPT. Slots duplicate ROOT and NIX. 8 GiB is 8192 MiB.
  slotMiB =
    2
    + storage.firmwareOffsetMiB
    + (sizeMiB parts.JANUS_BOOT.size)
    + (2 * sizeMiB parts.JANUS_ROOT.size)
    + (2 * nixMiB)
    + stateMiB;
in {
  config = lib.mkIf tv {
    janus.network.ports = lib.mkDefault {
      eth0 = {};
    };
    boot.kernelParams = ["net.ifnames=0"];
    # The eMMC host is the built-in meson-gx-mmc. The initrd lists the
    # block driver only. T-0005. This is not the Le Potato FIP.
    boot.initrd.availableKernelModules = ["mmc_block"];
    boot.loader.grub.enable = false;
    boot.loader.systemd-boot.enable = false;
    boot.loader.generic-extlinux-compatible.enable = false;
    networking.useNetworkd = lib.mkDefault true;
    networking.useDHCP = lib.mkDefault false;
    system.build.janusBoardImage = {
      emmcLimitMiB = 8192;
    };

    assertions = [
      {
        assertion = (image.dtbName or null) == null && (image.dtbSource or null) == null;
        message = ''
          ${board} does not name a device tree (FR-STB-007).
          A Meson GXL tree that boots another board is not this recipe.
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
          ${board} does not install a bootloader and does not choose a flash procedure (FR-STB-007).
          The Le Potato FIP is not this image.
        '';
      }
      {
        assertion = storage.firmwareOffsetMiB == 0;
        message = ''
          ${board} does not reserve a firmware gap (FR-STB-007).
        '';
      }
      {
        assertion = lib.all (p: builtins.match ".*(cma|mem)=.*" p == null) config.boot.kernelParams;
        message = ''
          ${board} does not set a RAM size or a CMA size (FR-STB-007).
        '';
      }
      {
        assertion = slotMiB <= 8192;
        message = ''
          ${board} slot layout is ${toString slotMiB} MiB at the configured sizes. The eMMC is 8 GiB, 8192 MiB (FR-STB-007).
          The image build measures the Nix partition and refuses a layout over that eMMC.
        '';
      }
    ];
  };
}
