# SPDX-License-Identifier: Apache-2.0
# Build the p212 FIP and check the booted tree. D-0088, T-0134.
# aml_encrypt_gxl is an x86_64 binary. This check stays on x86_64.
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
  uboot = cross.callPackage ../pkgs/uboot-gxl-tv.nix {};
  os = self.lib.mkRouter {
    source = self;
    configRevision = self.rev or "unknown";
    name = "uboot-gxl-tv";
    modules = [
      {
        janus.hardware.board = "bestv-r3300-l";
        janus.access.ssh.authorizedKeys = [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITestKeyForJanusEval janus-eval"
        ];
      }
    ];
  };
  image = os.config.system.build.janusBoardImage;
  kernelDtb = "${os.config.boot.kernelPackages.kernel}/dtbs/amlogic/${image.dtbName}";
  bootScript = pkgs.writeShellScript "gxl-tv-boot-extra" image.bootExtra;
in
  pkgs.runCommand "uboot-gxl-tv" {
    nativeBuildInputs = [pkgs.dtc pkgs.perl];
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
      my $off = index $b, "\xd0\x0d\xfe\xed";
      die "no fdt\n" if $off < 0;
      my $size = unpack("N", substr($b, $off + 4, 4));
      die "bad fdt size\n" if $size < 64 || $off + $size > length($b);
      open my $o, ">:raw", "uboot.dtb" or die $!;
      print $o substr($b, $off, $size);
    '
    dtc -I dtb -O dts -o uboot.dts uboot.dtb
    if grep -q mmc-hs200-1_8v uboot.dts; then
      echo "p212 U-Boot still advertises HS200" >&2
      exit 1
    fi
    if ! grep -q mmc-ddr-1_8v uboot.dts; then
      echo "p212 U-Boot dropped 1.8 V DDR" >&2
      exit 1
    fi
    if grep -q "linux,cma" uboot.dts; then
      echo "p212 U-Boot still has the 256 MiB CMA node" >&2
      exit 1
    fi
    test "$(fdtget -t i uboot.dtb /soc/apb@d0000000/mmc@74000 max-frequency)" = 50000000
    test "$(fdtget -t i uboot.dtb /regulator-vddio-boot regulator-min-microvolt)" = 1800000
    test "$(fdtget -t i uboot.dtb /regulator-vddio-boot regulator-max-microvolt)" = 1800000
    perl -e '
      use strict;
      open my $f, "<:raw", "${uboot}/u-boot.bin" or die $!;
      local $/;
      my $b = <$f>;
      for my $s (
        "bootdelay=2",
        "Hit any key to stop autoboot",
        "bootcmd=run distro_bootcmd",
        "mmc2 mmc1",
      ) {
        die "u-boot.bin missing $s\n" if index($b, $s) < 0;
      }
      die "u-boot.bin has bootdelay=0\n" if index($b, "bootdelay=0") >= 0;
      die "u-boot.bin has bootdelay=-2\n" if index($b, "bootdelay=-2") >= 0;
    '
    perl -e '
      use strict;
      open my $f, "<:raw", "${uboot}/u-boot.gxl.sd.bin" or die $!;
      local $/;
      my $b = <$f>;
      die "sd.bin missing gc3c9a84\n" if index($b, "gc3c9a84") < 0;
      die "sd.bin still has the Bestv stock BL2\n" if index($b, "g64082aa") >= 0;
      die "sd.bin still has the stock 2-layer BL2\n" if index($b, "2layers board") >= 0;
      die "sd.bin missing the 1070 mV rail immediate\n" if index($b, "\xc0\x85\x80\xd2") < 0;
      die "sd.bin still has a 1120 mV x0 immediate\n" if index($b, "\x00\x8c\x80\xd2") >= 0;
      die "sd.bin still has a 1120 mV w1 immediate\n" if index($b, "\x01\x8c\x80\x52") >= 0;
      die "sd.bin missing the 2-layer ZQ words\n" if index($b, "\x17\x77\x00\x00\x3d\xfc\x06\x00\x3d\xfc\x06\x00") < 0;
      die "sd.bin still has the p212 4-layer ZQ words\n" if index($b, "\x5d\xd9\x05\x00\x5d\xd9\x05\x00\x5d\xd9\x05\x00") >= 0;
      die "sd.bin missing the 2-layer DQS scaling bytes\n" if index($b, "\x64\x64\x5f\x5f\x5f\x5f\x64\x64\x5f\x5f\x5f\x5f") < 0;
      die "sd.bin still has the p212 read DQS scaling bytes\n" if index($b, "\x64\x64\x58\x5f\x5f\x64") >= 0;
    '
    mkdir kernel
    cp ${kernelDtb} kernel/${image.dtbName}
    ( cd kernel && ${bootScript} )
    echo ok > "$out"
  ''
