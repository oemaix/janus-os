# SPDX-License-Identifier: Apache-2.0
# U-Boot for bestv-r3300-l and jiesai-s65. docs/10 §3.9, D-0088, T-0132.
# p212_defconfig. The FIP inputs are the p212 directory of
# LibreELEC/amlogic-boot-fip, the same pin nixpkgs uses for Le Potato.
# aml_encrypt_gxl is an x86_64 binary. The Le Potato directory is not
# this recipe.
{
  lib,
  stdenv,
  buildUBoot,
  fetchFromGitHub,
}: let
  firmwareImagePkg = fetchFromGitHub {
    owner = "LibreELEC";
    repo = "amlogic-boot-fip";
    rev = "4369a138ca24c5ab932b8cbd1af4504570b709df";
    sha256 = "sha256-mGRUwdh3nW4gBwWIYHJGjzkezHxABwcwk/1gVRis7Tc=";
    meta.license = lib.licenses.unfreeRedistributableFirmware;
  };
in
  buildUBoot {
    defconfig = "p212_defconfig";
    extraPatches = [./janus-gxl-tv-uboot.patch];
    extraMeta = {
      broken = stdenv.buildPlatform.system != "x86_64-linux";
      platforms = ["aarch64-linux"];
      longDescription = ''
        Boot loader for the Bestv R3300-L and the Jiesai S65.

        The image writes u-boot.gxl.sd.bin at sector 1. JANUS_BOOT
        starts at 4 MiB. docs/10 §3.9, D-0088.
      '';
    };
    filesToInstall = ["u-boot.bin"];
    postBuild = ''
      mkdir $out tmp
      cp ${firmwareImagePkg}/p212/{acs.bin,bl2.bin,bl21.bin,bl30.bin,bl301.bin,bl31.img} \
         ${firmwareImagePkg}/p212/{acs_tool.py,aml_encrypt_gxl,blx_fix.sh} \
         u-boot.bin tmp/
      cd tmp
      python3 acs_tool.py bl2.bin bl2_acs.bin acs.bin 0

      bash -e blx_fix.sh bl2_acs.bin zero bl2_zero.bin bl21.bin bl21_zero.bin bl2_new.bin bl2
      [ -f zero ] && rm zero

      bash -e blx_fix.sh bl30.bin zero bl30_zero.bin bl301.bin bl301_zero.bin bl30_new.bin bl30
      [ -f zero ] && rm zero

      ./aml_encrypt_gxl --bl2sig --input bl2_new.bin --output bl2.n.bin.sig
      ./aml_encrypt_gxl --bl3enc --input bl30_new.bin --output bl30_new.bin.enc
      ./aml_encrypt_gxl --bl3enc --input bl31.img --output bl31.img.enc
      ./aml_encrypt_gxl --bl3enc --input u-boot.bin --output bl33.bin.enc
      ./aml_encrypt_gxl --bootmk --output $out/u-boot.gxl \
        --bl2 bl2.n.bin.sig --bl30 bl30_new.bin.enc --bl31 bl31.img.enc --bl33 bl33.bin.enc
      if [ ! -f "$out/u-boot.gxl.sd.bin" ]; then
        echo "janus: aml_encrypt_gxl did not write u-boot.gxl.sd.bin" >&2
        exit 1
      fi
    '';
  }
