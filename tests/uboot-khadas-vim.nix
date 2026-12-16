# SPDX-License-Identifier: Apache-2.0
# Build the Khadas VIM1 FIP and check the shared 768 MHz ACS.
# aml_encrypt_gxl is an x86_64 binary. This check stays on x86_64.
# D-0091, T-0176.
{
  pkgs,
  nixpkgs,
  self,
}: let
  lib = nixpkgs.lib;
  cross =
    (import nixpkgs {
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
  uboot = cross.callPackage ../pkgs/uboot-khadas-vim.nix {};
  firmware = pkgs.fetchFromGitHub {
    owner = "LibreELEC";
    repo = "amlogic-boot-fip";
    rev = "4369a138ca24c5ab932b8cbd1af4504570b709df";
    sha256 = "sha256-mGRUwdh3nW4gBwWIYHJGjzkezHxABwcwk/1gVRis7Tc=";
  };
  os = self.lib.mkRouter {
    source = self;
    configRevision = self.rev or "unknown";
    name = "uboot-khadas-vim";
    modules = [
      {
        janus.hardware.board = "khadas-vim1";
        janus.access.ssh.authorizedKeys = [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITestKeyForJanusEval janus-eval"
        ];
      }
    ];
  };
  image = os.config.system.build.janusBoardImage;
  kernelDtb = "${os.config.boot.kernelPackages.kernel}/dtbs/amlogic/${image.dtbName}";
in
  pkgs.runCommand "uboot-khadas-vim" {
    nativeBuildInputs = [pkgs.perl];
  } ''
    test -f ${uboot}/u-boot.gxl.sd.bin
    dd if=${uboot}/u-boot.gxl.sd.bin bs=1 skip=$((512 + 16)) count=4 status=none > aml
    printf '@AML' > expect
    cmp aml expect
    perl -e '
      use strict;
      open my $f, "<:raw", "${uboot}/u-boot.bin" or die $!;
      local $/;
      my $b = <$f>;
      for my $s (
        "bootcmd=run distro_bootcmd",
        "bootcmd_mmc0",
        "mmc0 mmc1 mmc2",
      ) {
        die "u-boot.bin missing $s\n" if index($b, $s) < 0;
      }
    '
    perl -e '
      use strict;
      open my $f, "<:raw", "${firmware}/khadas-vim/acs.bin" or die $!;
      local $/;
      my $b = <$f>;
      die "khadas-vim ACS is shorter than the clock field\n" if length($b) < 116;
      my $clk = unpack("v", substr($b, 114, 2));
      die "khadas-vim ACS clock is $clk, want 768\n" if $clk != 768;
    '
    test -f ${kernelDtb}
    test ${lib.escapeShellArg image.dtbName} = meson-gxl-s905x-khadas-vim.dtb
    # The FAT copy drops CMA and the Basic Bluetooth node. HS200 stays. T-0181.
    mkdir -p bootfiles
    cp ${kernelDtb} "bootfiles/${image.dtbName}"
    (
      cd bootfiles
      ${image.bootExtra}
    )
    echo ok > "$out"
  ''
