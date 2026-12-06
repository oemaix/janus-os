# SPDX-License-Identifier: Apache-2.0
# Slot image size in MiB. image.nix calls this after the filesystems
# are measured. eval-amlogic-tv runs it without building an image.
# slot_layout_mib FIRMWARE_MIB BOOT_MIB ROOT_MIB NIX_MIB STATE_MIB
# One MiB leads the boot partition and one MiB holds the backup GPT.
# ROOT and NIX are counted twice. docs/05 §2, FR-STB-007.
slot_layout_mib() {
  local firmware="$1" boot="$2" root="$3" nix="$4" state="$5"
  echo $((2 + firmware + boot + 2 * root + 2 * nix + state))
}
