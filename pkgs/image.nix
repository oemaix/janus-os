# SPDX-License-Identifier: Apache-2.0
# Assemble a GPT image: FAT boot, f2fs root, f2fs nix store, f2fs state.
# No loop mounts and no root. docs/09 §6, ADR-0010.
{
  lib,
  stdenvNoCC,
  buildPackages,
  # Board binaries. The image links these. A cross build must not run them.
  bash,
  coreutils,
  limine,
}: {
  hostName,
  toplevel,
  closureInfo,
  buildJson,
  firmwareOffsetMiB,
  bootMiB,
  rootMinMiB,
  stateMiB,
  nixSlackPercent,
  nixMinMiB,
  nixSizeMode,
  nixExactMiB,
  bootLabel,
  rootLabel,
  nixLabel,
  stateLabel,
  bootExtra ? "",
  firmwareInstall ? "",
  dtbName ? null,
  dtbSource ? null,
  # Applied to dtbSource when this board boots that file. docs/10 §3.8.
  dtbOverlay ? null,
  dtc ? null,
  # Legacy BIOS via Limine. Needs the boot partition to start at 2 MiB
  # or later so partition 5 can hold Limine stage 2. docs/10 §3.1.
  limineBios ? false,
  # UEFI via Limine. Writes EFI/BOOT/BOOTX64.EFI. The NUC image sets
  # this together with limineBios. docs/10 §3.12, D-0092.
  limineUefi ? false,
  # Duplicate ROOT and NIX. Partition 5 stays free for the Limine BIOS gap.
  slots ? false,
  # Raspberry Pi 2 boot ROM reads an MBR FAT partition. docs/05 §2, docs/10 §3.
  hybridFatMbr ? false,
  # GXL FIP occupies LBA 1. Le Potato and the television boards keep a
  # DOS table and a backup GPT. docs/10 §3.6, D-0055, D-0088.
  amlogicSd ? false,
  gptFix ? null,
  # Refuse a slot layout larger than this, after the Nix partition is
  # measured. Null skips the check. docs/10 §3.9, FR-STB-007.
  emmcLimitMiB ? null,
}: let
  limineBoot = import ./limine-boot.nix {inherit limine;};
  slotsFlag =
    if slots
    then "1"
    else "0";
  emmcLimit =
    if emmcLimitMiB == null
    then ""
    else toString emmcLimitMiB;
  # T-0198. String context does not splice. These run on the build machine.
  buildTools = [
    buildPackages.nix
    buildPackages.f2fs-tools
    buildPackages.dosfstools
    buildPackages.mtools
    buildPackages.gptfdisk
    buildPackages.fakeroot
    buildPackages.zstd
    buildPackages.jq
    buildPackages.bash
    buildPackages.coreutils
  ];
in
  stdenvNoCC.mkDerivation {
    name = "janus-${hostName}-image";
    __structuredAttrs = false;

    nativeBuildInputs = buildTools;

    inherit
      toplevel
      closureInfo
      buildJson
      firmwareOffsetMiB
      bootMiB
      rootMinMiB
      stateMiB
      nixSlackPercent
      nixMinMiB
      nixSizeMode
      nixExactMiB
      bootLabel
      rootLabel
      nixLabel
      stateLabel
      hostName
      ;

    emmcLimitMiB = emmcLimit;
    slots = slotsFlag;
    passthru =
      {
        inherit slots hybridFatMbr amlogicSd;
        rootBUuid = "4a414e55-5300-4000-8000-000000000006";
        nixBUuid = "4a414e55-5300-4000-8000-000000000007";
      }
      // lib.optionalAttrs limineBios {
        limineConfigScript = limineBoot.configScript;
        limineBiosPartitionScript = limineBoot.biosPartitionScript;
      }
      // lib.optionalAttrs limineUefi {
        limineUefiScript = limineBoot.uefiScript;
      };

    # The Nix database is loaded below with NIX_STATE_DIR inside the image tree.
    requiredSystemFeatures = [];

    buildCommand = ''
      set -euo pipefail
      ${lib.optionalString (amlogicSd && hybridFatMbr) ''
        echo "janus: Le Potato SD layout and a hybrid MBR cannot share one image" >&2
        exit 1
      ''}
      export PATH="${lib.makeBinPath buildTools}:$PATH"

      work=$(mktemp -d)
      cd "$work"

      # The filesystem is mounted at /nix, so its root is store/ and var/.
      # The sandbox cannot write /nix/var. The database lives in this tree;
      # the paths it records stay /nix/store/... on the board.
      mkdir -p nixfs/store nixfs/var/nix nixfs/var/log/nix
      xargs -I % cp -a --reflink=auto % nixfs/store/ < "$closureInfo/store-paths"
      export NIX_STATE_DIR="$work/nixfs/var/nix"
      export NIX_LOG_DIR="$work/nixfs/var/log/nix"
      unset NIX_REMOTE || true
      nix-store --load-db < "$closureInfo/registration"
      mkdir -p nixfs/var/nix/profiles
      ln -s "$toplevel" nixfs/var/nix/profiles/system-1-link
      ln -sfn system-1-link nixfs/var/nix/profiles/system

      mkdir -p rootfs/bin rootfs/boot rootfs/dev rootfs/etc rootfs/home \
        rootfs/nix rootfs/proc rootfs/run rootfs/sys rootfs/tmp rootfs/usr/bin rootfs/var
      ln -s ${bash}/bin/sh rootfs/bin/sh
      ln -s ${bash}/bin/bash rootfs/bin/bash
      ln -s ${coreutils}/bin/env rootfs/usr/bin/env
      ln -s /var/lib/janus/root rootfs/root

      # Populate an f2fs image from a directory. Prints the size in MiB.
      # The sixth argument, when non-empty, is the exact size in MiB.
      . ${./f2fs-mib.sh}
      . ${./slot-layout.sh}
      make_f2fs() {
        local label="$1" src="$2" out="$3" min_mib="$4" slack="$5" exact="$6"
        local mib
        mib=$(f2fs_partition_mib "$src" "$min_mib" "$slack" "$exact")
        truncate -s "''${mib}M" "$out"
        # mkfs creates the root inode. sload.f2fs -P never updates it, and
        # the default owner is the build user's getuid()/getgid().
        mkfs.f2fs -f -l "$label" -R 0:0 "$out" >&2
        fakeroot -- bash -c 'chown -R 0:0 "$1" && sload.f2fs -P -f "$1" -t / "$2"' bash "$src" "$out" >&2
        echo "$mib"
      }

      root_mib=$(make_f2fs "$rootLabel" rootfs root.img "$rootMinMiB" 0 "")
      if [ "$nixSizeMode" = exact ]; then
        nix_mib=$(make_f2fs "$nixLabel" nixfs nix.img 0 0 "$nixExactMiB")
      else
        nix_mib=$(make_f2fs "$nixLabel" nixfs nix.img "$nixMinMiB" "$nixSlackPercent" "")
      fi
      if [ "$slots" = 1 ]; then
        make_f2fs "''${rootLabel}_B" rootfs root-b.img 0 0 "$root_mib" >/dev/null
        make_f2fs "''${nixLabel}_B" nixfs nix-b.img 0 0 "$nix_mib" >/dev/null
      fi
      if [ -n "$emmcLimitMiB" ]; then
        slot_total=$(slot_layout_mib "$firmwareOffsetMiB" "$bootMiB" "$root_mib" "$nix_mib" "$stateMiB")
        if [ "$slot_total" -gt "$emmcLimitMiB" ]; then
          echo "janus: slot layout is ''${slot_total} MiB. The eMMC is ''${emmcLimitMiB} MiB (FR-STB-007)." >&2
          exit 1
        fi
      fi

      truncate -s "''${stateMiB}M" state.img
      # Empty image: the mount root is the mkfs root inode. See make_f2fs.
      mkfs.f2fs -f -l "$stateLabel" -R 0:0 state.img

      mkdir -p bootfiles
      cp -L "$toplevel/kernel" bootfiles/vmlinuz
      cp -L "$toplevel/initrd" bootfiles/initrd
      # One generation. The VM test boots with -kernel; the file is the boot entry.
      params=$(tr '\n' ' ' < "$toplevel/kernel-params")
      params="$params init=$toplevel/init"
      cat > bootfiles/extlinux.conf << EOF
      DEFAULT janus
      LABEL janus
        LINUX /vmlinuz
        INITRD /initrd
        APPEND $params
      EOF
      # extlinux rejects leading spaces on the DEFAULT line; rewrite without indent.
      sed -i 's/^    //' bootfiles/extlinux.conf
      mkdir -p bootfiles/extlinux
      cp bootfiles/extlinux.conf bootfiles/extlinux/extlinux.conf
      printf '%s\n' "$params" > bootfiles/cmdline.txt
      ${lib.optionalString (dtbName != null) ''
        ${
          if dtbOverlay == null
          then "cp ${dtbSource} bootfiles/${dtbName}"
          else "${dtc}/bin/fdtoverlay -i ${dtbSource} -o bootfiles/${dtbName} ${dtbOverlay}"
        }
        printf '  FDT /%s\n' ${lib.escapeShellArg dtbName} >> bootfiles/extlinux.conf
        printf '  FDT /%s\n' ${lib.escapeShellArg dtbName} >> bootfiles/extlinux/extlinux.conf
      ''}
      (
        cd bootfiles
        ${bootExtra}
      )
      ${lib.optionalString limineBios limineBoot.configScript}
      ${lib.optionalString limineUefi limineBoot.uefiScript}
      if [ "$slots" = 1 ]; then
        cp -L bootfiles/vmlinuz bootfiles/vmlinuz-b
        cp -L bootfiles/initrd bootfiles/initrd-b
        params_a="$params janus.slot=a"
        params_b="$params janus.slot=b"
        printf '%s\n' "$params_a" > bootfiles/cmdline.txt
        printf '%s\n' "$params_a" > bootfiles/cmdline-a.txt
        printf '%s\n' "$params_b" > bootfiles/cmdline-b.txt
        printf 'a\n' > bootfiles/slot
        # FDTDIR does not match "FDT ". Dropping it boots U-Boot's own tree (T-0061).
        fdt_line=$(sed -n '/FDT /{p;q;}' bootfiles/extlinux.conf || true)
        fdtdir_line=$(sed -n '/FDTDIR /{p;q;}' bootfiles/extlinux.conf || true)
        {
          printf '%s\n' "DEFAULT slot-a" "LABEL slot-a" "  LINUX /vmlinuz" "  INITRD /initrd"
          printf '  APPEND %s\n' "$params_a"
          if [ -n "$fdt_line" ]; then printf '%s\n' "$fdt_line"; fi
          if [ -n "$fdtdir_line" ]; then printf '%s\n' "$fdtdir_line"; fi
          printf '%s\n' "LABEL slot-b" "  LINUX /vmlinuz-b" "  INITRD /initrd-b"
          printf '  APPEND %s\n' "$params_b"
          if [ -n "$fdt_line" ]; then printf '%s\n' "$fdt_line"; fi
          if [ -n "$fdtdir_line" ]; then printf '%s\n' "$fdtdir_line"; fi
        } > bootfiles/extlinux.conf
        cp bootfiles/extlinux.conf bootfiles/extlinux/extlinux.conf
        if [ -f bootfiles/limine.conf ]; then
          {
            printf '%s\n' "timeout: 0" "serial: yes" "editor_enabled: no" "/slot-a"
            printf '%s\n' "    protocol: linux" "    kernel_path: boot():/vmlinuz"
            printf '    cmdline: %s\n' "$params_a"
            printf '%s\n' "    module_path: boot():/initrd" "/slot-b"
            printf '%s\n' "    protocol: linux" "    kernel_path: boot():/vmlinuz-b"
            printf '    cmdline: %s\n' "$params_b"
            printf '%s\n' "    module_path: boot():/initrd-b"
          } > bootfiles/limine.conf
        fi
      fi

      truncate -s "''${bootMiB}M" boot.img
      mkfs.vfat -F 32 -n "$bootLabel" boot.img
      mcopy -s -i boot.img bootfiles/* ::/

      start_mib=$(( 1 + firmwareOffsetMiB ))
      boot_start=$start_mib
      amlogic_sd=${
        if amlogicSd
        then "1"
        else "0"
      }
      if [ "$amlogic_sd" = 1 ]; then
        # Partition table and filesystem copies. The FIP write and the DOS
        # table run after this, once firmwareInstall has finished.
        export boot_start bootMiB root_mib nix_mib stateMiB slots
        export bootLabel rootLabel nixLabel stateLabel
        bash ${./amlogic-disk.sh} layout
      else
        root_start=$(( boot_start + bootMiB ))
        nix_start=$(( root_start + root_mib ))
        if [ "$slots" = 1 ]; then
          root_b_start=$(( nix_start + nix_mib ))
          nix_b_start=$(( root_b_start + root_mib ))
          state_start=$(( nix_b_start + nix_mib ))
          nix_end=$root_b_start
        else
          state_start=$(( nix_start + nix_mib ))
          nix_end=$state_start
        fi
        state_end=$(( state_start + stateMiB ))
        # One MiB past the last partition holds the backup GPT header.
        total_mib=$(( state_end + 1 ))
        truncate -s "''${total_mib}M" disk.img

        sec() { echo $(( $1 * 2048 )); }
        slot_args=()
        if [ "$slots" = 1 ]; then
          slot_args=(
            -n "6:$(sec "$root_b_start"):$(( $(sec "$nix_b_start") - 1 ))"
            -c 6:JANUS_ROOT_B -t 6:8300
            -u 6:4a414e55-5300-4000-8000-000000000006
            -n "7:$(sec "$nix_b_start"):$(( $(sec "$state_start") - 1 ))"
            -c 7:JANUS_NIX_B -t 7:8300
            -u 7:4a414e55-5300-4000-8000-000000000007
          )
        fi
        sgdisk -o \
          -n "1:$(sec "$boot_start"):$(( $(sec "$root_start") - 1 ))" \
          -c "1:$bootLabel" -t 1:EF00 \
          -u 1:4a414e55-5300-4000-8000-000000000001 \
          -n "2:$(sec "$root_start"):$(( $(sec "$nix_start") - 1 ))" \
          -c "2:$rootLabel" -t 2:8300 \
          -u 2:4a414e55-5300-4000-8000-000000000002 \
          -n "3:$(sec "$nix_start"):$(( $(sec "$nix_end") - 1 ))" \
          -c "3:$nixLabel" -t 3:8300 \
          -u 3:4a414e55-5300-4000-8000-000000000003 \
          "''${slot_args[@]}" \
          -n "4:$(sec "$state_start"):$(( $(sec "$state_end") - 1 ))" \
          -c "4:$stateLabel" -t 4:8300 \
          -u 4:4a414e55-5300-4000-8000-000000000004 \
          disk.img

        dd if=boot.img of=disk.img bs=1M seek="$boot_start" conv=notrunc status=none
        dd if=root.img of=disk.img bs=1M seek="$root_start" conv=notrunc status=none
        dd if=nix.img of=disk.img bs=1M seek="$nix_start" conv=notrunc status=none
        if [ "$slots" = 1 ]; then
          dd if=root-b.img of=disk.img bs=1M seek="$root_b_start" conv=notrunc status=none
          dd if=nix-b.img of=disk.img bs=1M seek="$nix_b_start" conv=notrunc status=none
        fi
        dd if=state.img of=disk.img bs=1M seek="$state_start" conv=notrunc status=none
      fi

      ${firmwareInstall}
      ${
        if amlogicSd
        then ''
          export JANUS_GPT_FIX=${gptFix}/bin/janus-gpt-fix
          bash ${./amlogic-disk.sh} prepare
          . ./amlogic-layout.env
        ''
        else ""
      }
      ${lib.optionalString limineBios limineBoot.biosPartitionScript}
      ${lib.optionalString hybridFatMbr ''
        export boot_start
        bash ${./hybrid-mbr.sh}
      ''}

      if [ "$amlogic_sd" = 1 ]; then
        # state_lba is not a whole MiB: each logical filesystem has an EBR
        # sector in front of it. A truncated state_start_mib would aim a
        # later dd at the wrong place.
        printf 'boot_start_mib=%s\nboot_mib=%s\nstate_start_lba=%s\nstate_sectors=%s\nstate_mib=%s\n' \
          "$boot_start" "$bootMiB" "$state_lba" "$state_sectors" "$stateMiB" > layout.env
      else
        printf 'boot_start_mib=%s\nboot_mib=%s\nstate_start_mib=%s\nstate_mib=%s\n' \
          "$boot_start" "$bootMiB" "$state_start" "$stateMiB" > layout.env
      fi

      mkdir -p "$out"
      install -m 0644 disk.img "$out/janus-$hostName.img"
      zstd -T"''${NIX_BUILD_CORES:-1}" -q --no-progress disk.img -o "$out/janus-$hostName.img.zst"
      install -m 0644 "$buildJson" "$out/build.json"
      install -m 0644 layout.env "$out/layout.env"
      (
        cd "$out"
        sha256sum "janus-$hostName.img" "janus-$hostName.img.zst" > SHA256SUMS
      )
    '';
  }
