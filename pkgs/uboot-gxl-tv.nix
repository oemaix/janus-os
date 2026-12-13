# SPDX-License-Identifier: Apache-2.0
# U-Boot for bestv-r3300-l and jiesai-s65. docs/10 §3.9, D-0088, T-0132.
# p212_defconfig. BL30, BL301, and BL31 come from the p212 directory of
# LibreELEC/amlogic-boot-fip. The signed BL2 is that directory's bl2.bin
# after the ACS DDR clock is set to 792 MHz (T-0137). p212 BL30 accepts
# chip id 0xc0 (T-0138). aml_encrypt_gxl is an x86_64 binary.
# The Le Potato directory is not this recipe.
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
        starts at 4 MiB. The signed BL2 is the p212 BL2 with the ACS
        DDR clock at 792 MHz (T-0137). p212 BL30 accepts chip id 0xc0
        (T-0138). docs/10 §3.9, D-0088.
      '';
    };
    filesToInstall = ["u-boot.bin"];
    postBuild = ''
      mkdir $out tmp
      cp ${firmwareImagePkg}/p212/{bl2.bin,bl21.bin,acs.bin,acs_tool.py,bl30.bin,bl301.bin,bl31.img} \
         ${firmwareImagePkg}/p212/{aml_encrypt_gxl,blx_fix.sh} \
         u-boot.bin tmp/
      cd tmp
      chmod u+w acs.bin bl21.bin bl30.bin

      # T-0137. acs.bin ddr_clk is 912, the 1 us count is 456, the 100 ns
      # count is 45. This board passes AddrBus at 792, 396, and 39.
      # T-0170, T-0175. Keep the p212 v2 ddr_set control fields (0f0f auto
      # header, acbdlr0/aclcdlr 0, ddr_func 0x80000000, zeroed rank-1 tail).
      # Set t_pub_zq0pr..2pr and rd_adj_per to the 2-layer DDR3 values.
      # The acs_tool pointer sits at 0x64. Leave it.
      # T-0169. The four bl21 rail moves are 1070 mV.
      # The pll_set voltage words are not the rails board id 6 prints.
      python3 - << 'PY'
      import pathlib, struct
      acs = pathlib.Path("acs.bin")
      b = bytearray(acs.read_bytes())
      if struct.unpack_from("<H", b, 0x72) != (912,):
          raise SystemExit("acs ddr_clk is not 912")
      if struct.unpack_from("<H", b, 0x174) != (456,):
          raise SystemExit("acs 1us count is not 456")
      if struct.unpack_from("<H", b, 0x176) != (45,):
          raise SystemExit("acs 100ns count is not 45")
      if b[0x160:0x16c] != bytes.fromhex("5dd905005dd905005dd90500"):
          raise SystemExit("acs zq0pr..zq2pr are not the p212 4-layer words")
      if b[0x1ca:0x1d0] != bytes.fromhex("6464585f5f64"):
          raise SystemExit("acs rd_adj_per is not the p212 4-layer table")
      struct.pack_into("<H", b, 0x72, 792)
      struct.pack_into("<H", b, 0x174, 396)
      struct.pack_into("<H", b, 0x176, 39)
      struct.pack_into("<III", b, 0x160, 0x00007717, 0x0006fc3d, 0x0006fc3d)
      b[0x1ca:0x1d0] = bytes.fromhex("64645f5f5f5f")
      if b[0x64] != 0x72:
          raise SystemExit("acs ddr set pointer moved")
      if b[0x68:0x6a] != bytes.fromhex("0f0f"):
          raise SystemExit("acs ddr set header is not 0f0f")
      if struct.unpack_from("<III", b, 0x1b8) != (0, 0, 0x80000000):
          raise SystemExit("acs acbdlr0, aclcdlr, or ddr_func changed")
      if b[0x1dc:0x1e8] != bytes(12):
          raise SystemExit("acs rank-1 dqs tail is not zero")
      if b[0x1e8:0x1f0] != bytes.fromhex("070607070714061b"):
          raise SystemExit("acs ddrt head moved")
      acs.write_bytes(b)
      PY

      # T-0138. cmp r2, #0x30; bne reset  ->  cmp r2, #0xc0; beq common.
      python3 - << 'PY'
      import pathlib
      bl30 = pathlib.Path("bl30.bin")
      b = bytearray(bl30.read_bytes())
      if b[0x49d6:0x49da] != bytes.fromhex("302a14d1"):
          raise SystemExit("bl30 chip check bytes moved")
      if b[0x6fd9:0x6fe6] != b"Wrong chip %x":
          raise SystemExit("bl30 Wrong chip string moved")
      b[0x49d6:0x49da] = bytes.fromhex("c02a02d0")
      bl30.write_bytes(b)
      PY

      python3 acs_tool.py bl2.bin bl2_acs.bin acs.bin 0
      python3 - << 'PY'
      import pathlib, struct
      b = pathlib.Path("bl2_acs.bin").read_bytes()
      if struct.unpack_from("<H", b, 0x900a) != (792,):
          raise SystemExit("bl2_acs ddr_clk is not 792")
      if struct.unpack_from("<H", b, 0x910c) != (396,):
          raise SystemExit("bl2_acs 1us count is not 396")
      if struct.unpack_from("<H", b, 0x910e) != (39,):
          raise SystemExit("bl2_acs 100ns count is not 39")
      if b[0x9000:0x9002] != bytes.fromhex("0f0f"):
          raise SystemExit("bl2_acs ddr set header is not 0f0f")
      if b[0x90f8:0x9104] != bytes.fromhex("177700003dfc06003dfc0600"):
          raise SystemExit("bl2_acs zq0pr..zq2pr are not the 2-layer words")
      if struct.unpack_from("<III", b, 0x9150) != (0, 0, 0x80000000):
          raise SystemExit("bl2_acs acbdlr0, aclcdlr, or ddr_func changed")
      if b[0x915c:0x9168] != bytes.fromhex("64645f5f5f5f64645f5f5f5f"):
          raise SystemExit("bl2_acs wr_adj_per or rd_adj_per is not the 2-layer table")
      if b[0x9174:0x9180] != bytes(12):
          raise SystemExit("bl2_acs rank-1 dqs tail is not zero")
      if b[0x9180:0x9188] != bytes.fromhex("070607070714061b"):
          raise SystemExit("bl2_acs ddrt head overwritten")
      PY

      # T-0169. These four moves are the rails the log prints.
      # Stock is 1070 mV on both. Leave the other mov w1, #1000.
      python3 - << 'PY'
      import pathlib
      bl21 = pathlib.Path("bl21.bin")
      b = bytearray(bl21.read_bytes())
      old = {
          0x210: bytes.fromhex("008c80d2"),
          0x228: bytes.fromhex("018c8052"),
          0x240: bytes.fromhex("007d80d2"),
          0x25c: bytes.fromhex("017d8052"),
      }
      new = {
          0x210: bytes.fromhex("c08580d2"),
          0x228: bytes.fromhex("c1858052"),
          0x240: bytes.fromhex("c08580d2"),
          0x25c: bytes.fromhex("c1858052"),
      }
      for off, expect in old.items():
          if b[off:off + 4] != expect:
              raise SystemExit(f"bl21 rail immediate at {off:#x} moved")
      for off, word in new.items():
          b[off:off + 4] = word
      bl21.write_bytes(b)
      PY

      bash -e blx_fix.sh bl2_acs.bin zero bl2_zero.bin bl21.bin bl21_zero.bin bl2_new.bin bl2
      [ -f zero ] && rm zero
      ./aml_encrypt_gxl --bl2sig --input bl2_new.bin --output bl2.n.bin.sig

      bash -e blx_fix.sh bl30.bin zero bl30_zero.bin bl301.bin bl301_zero.bin bl30_new.bin bl30
      [ -f zero ] && rm zero

      ./aml_encrypt_gxl --bl3enc --input bl30_new.bin --output bl30_new.bin.enc
      ./aml_encrypt_gxl --bl3enc --input bl31.img --output bl31.img.enc
      ./aml_encrypt_gxl --bl3enc --input u-boot.bin --output bl33.bin.enc
      ./aml_encrypt_gxl --bootmk --output $out/u-boot.gxl \
        --bl2 bl2.n.bin.sig --bl30 bl30_new.bin.enc --bl31 bl31.img.enc --bl33 bl33.bin.enc
      if [ ! -f "$out/u-boot.gxl.sd.bin" ]; then
        echo "janus: aml_encrypt_gxl did not write u-boot.gxl.sd.bin" >&2
        exit 1
      fi
      grep -a -q gc3c9a84 "$out/u-boot.gxl.sd.bin"
      if grep -a -q g64082aa "$out/u-boot.gxl.sd.bin"; then
        echo "janus: packed FIP still contains the Bestv stock BL2" >&2
        exit 1
      fi
      if grep -a -q "2layers board" "$out/u-boot.gxl.sd.bin"; then
        echo "janus: packed FIP still contains the stock 2-layer BL2" >&2
        exit 1
      fi
      python3 - "$out/u-boot.gxl.sd.bin" << 'PY'
      import pathlib, sys
      b = pathlib.Path(sys.argv[1]).read_bytes()
      if b[0xa200:0xa202] != bytes.fromhex("0f0f"):
          raise SystemExit("sd.bin ddr set header is not 0f0f")
      if b[0xa2f8:0xa304] != bytes.fromhex("177700003dfc06003dfc0600"):
          raise SystemExit("sd.bin zq0pr..zq2pr are not the 2-layer words")
      if b[0xa35c:0xa368] != bytes.fromhex("64645f5f5f5f64645f5f5f5f"):
          raise SystemExit("sd.bin wr_adj_per or rd_adj_per is not the 2-layer table")
      if b[0xa374:0xa380] != bytes(12):
          raise SystemExit("sd.bin rank-1 dqs tail is not zero")
      if b.find(bytes.fromhex("5dd905005dd905005dd90500")) >= 0:
          raise SystemExit("sd.bin still has the p212 4-layer ZQ words")
      if b[0xb810:0xb814] != bytes.fromhex("c08580d2"):
          raise SystemExit("sd.bin vcck x0 immediate is not 1070")
      if b[0xb828:0xb82c] != bytes.fromhex("c1858052"):
          raise SystemExit("sd.bin vcck w1 immediate is not 1070")
      if b[0xb840:0xb844] != bytes.fromhex("c08580d2"):
          raise SystemExit("sd.bin vddee x0 immediate is not 1070")
      if b[0xb85c:0xb860] != bytes.fromhex("c1858052"):
          raise SystemExit("sd.bin vddee w1 immediate is not 1070")
      if b.find(bytes.fromhex("008c80d2")) >= 0 or b.find(bytes.fromhex("018c8052")) >= 0:
          raise SystemExit("sd.bin still has a 1120 mV immediate")
      PY
    '';
  }
