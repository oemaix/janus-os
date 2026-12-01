# Install or restore the FAT boot entry for one system closure. docs/09 §8.2.
# The bootloader loads /boot/vmlinuz and /boot/initrd, and the kernel command
# line carries init=<closure>/init. The profile symlink alone does not boot.
# A Raspberry Pi config.txt names both files. Slot B uses vmlinuz-b and initrd-b.
# install-slot updates the inactive A/B entry and then the boot-side toggle.
# docs/09 §8.4. The closure's kernel and initrd are absolute /nix/store
# symlinks. Their targets are read from the inactive Nix mount, not from
# the store that is running. The command line keeps init=<closure>/init.
set -eu
boot=${JANUS_BOOT_DIR:-/boot}
state=${JANUS_STATE_DIR:-/var/lib/janus}
prev="${state}/boot-previous"

remount_boot() {
  if [ "$boot" = /boot ]; then
    mount -o remount,rw /boot || true
  fi
}

# Write temp beside destination, fsync file, rename, fsync dir (*05 §5).
# Avoid chmod: /boot is FAT32 mounted with umask=0077.
boot_install() {
  src=$1
  dest=$2
  dir=$(dirname "$dest")
  mkdir -p "$dir"
  tmp=$(mktemp "$dir/.janus.XXXXXX")
  if ! cp -L -- "$src" "$tmp"; then
    rm -f -- "$tmp"
    return 1
  fi
  sync -- "$tmp"
  mv -- "$tmp" "$dest"
  sync -- "$dir"
}

boot_write() {
  dest=$1
  text=$2
  dir=$(dirname "$dest")
  mkdir -p "$dir"
  tmp=$(mktemp "$dir/.janus.XXXXXX")
  if ! printf '%s\n' "$text" > "$tmp"; then
    rm -f -- "$tmp"
    return 1
  fi
  sync -- "$tmp"
  mv -- "$tmp" "$dest"
  sync -- "$dir"
}

save_previous() {
  rm -rf "$prev"
  mkdir -p "$prev"
  for name in vmlinuz initrd cmdline.txt extlinux.conf limine.conf; do
    if [ -f "${boot}/${name}" ]; then
      boot_install "${boot}/${name}" "${prev}/${name}"
    fi
  done
  if [ -f "${boot}/extlinux/extlinux.conf" ]; then
    mkdir -p "${prev}/extlinux"
    boot_install "${boot}/extlinux/extlinux.conf" "${prev}/extlinux/extlinux.conf"
  fi
}

write_pi_boot() {
  kern=$1
  initrd_name=$2
  if [ -f "${boot}/config.txt" ]; then
    dir=$(dirname "${boot}/config.txt")
    tmp=$(mktemp "$dir/.janus.XXXXXX")
    if ! sed \
      -e "s/^kernel=.*/kernel=${kern}/" \
      -e "s/^initramfs .*/initramfs ${initrd_name} followkernel/" \
      "${boot}/config.txt" > "$tmp"; then
      rm -f -- "$tmp"
      return 1
    fi
    sync -- "$tmp"
    mv -- "$tmp" "${boot}/config.txt"
    sync -- "$dir"
  fi
}

write_extlinux() {
  dest=$1
  dir=$(dirname "$dest")
  mkdir -p "$dir"
  tmp=$(mktemp "$dir/.janus.XXXXXX")
  if ! {
    printf '%s\n' "DEFAULT janus" "LABEL janus" "  LINUX /vmlinuz" "  INITRD /initrd"
    printf '  APPEND %s\n' "$params"
    if [ -n "$fdt" ]; then
      printf '  FDT %s\n' "$fdt"
    fi
    if [ -n "$fdtdir" ]; then
      printf '  FDTDIR %s\n' "$fdtdir"
    fi
  } > "$tmp"; then
    rm -f -- "$tmp"
    return 1
  fi
  sync -- "$tmp"
  mv -- "$tmp" "$dest"
  sync -- "$dir"
}

install_closure() {
  closure=$1
  if [ ! -e "${closure}/kernel" ] || [ ! -e "${closure}/initrd" ] || [ ! -f "${closure}/kernel-params" ]; then
    echo "janus-boot-install: ${closure} is not a system closure" >&2
    exit 1
  fi
  remount_boot
  save_previous
  boot_install "${closure}/kernel" "${boot}/vmlinuz"
  boot_install "${closure}/initrd" "${boot}/initrd"
  params=$(tr '\n' ' ' < "${closure}/kernel-params")
  params=${params%" "}
  params="${params} init=${closure}/init"
  boot_write "${boot}/cmdline.txt" "$params"
  fdt=""
  fdtdir=""
  src_ext=""
  if [ -f "${prev}/extlinux.conf" ]; then
    src_ext=${prev}/extlinux.conf
  fi
  if [ -n "$src_ext" ]; then
    # Require whitespace after FDT. FDTDIR must not become "FDT DIR" (T-0061).
    fdt=$(sed -n 's/^[[:space:]]*FDT[[:space:]][[:space:]]*//p' "$src_ext" | head -n 1)
    fdtdir=$(sed -n 's/^[[:space:]]*FDTDIR[[:space:]][[:space:]]*//p' "$src_ext" | head -n 1)
    write_extlinux "${boot}/extlinux.conf"
    if [ -f "${prev}/extlinux/extlinux.conf" ] || [ -d "${boot}/extlinux" ]; then
      mkdir -p "${boot}/extlinux"
      boot_install "${boot}/extlinux.conf" "${boot}/extlinux/extlinux.conf"
    fi
  fi
  if [ -f "${prev}/limine.conf" ]; then
    tmp=$(mktemp "${boot}/.janus.XXXXXX")
    if ! while IFS= read -r line || [ -n "$line" ]; do
      case "$line" in
        *cmdline:*) printf '    cmdline: %s\n' "$params" ;;
        *) printf '%s\n' "$line" ;;
      esac
    done < "${prev}/limine.conf" > "$tmp"; then
      rm -f -- "$tmp"
      return 1
    fi
    sync -- "$tmp"
    mv -- "$tmp" "${boot}/limine.conf"
    sync -- "$boot"
  fi
  sync || true
}

restore_boot() {
  if [ ! -d "$prev" ]; then
    return 0
  fi
  remount_boot
  for name in vmlinuz initrd cmdline.txt extlinux.conf limine.conf; do
    if [ -f "${prev}/${name}" ]; then
      boot_install "${prev}/${name}" "${boot}/${name}"
    fi
  done
  if [ -f "${prev}/extlinux/extlinux.conf" ]; then
    mkdir -p "${boot}/extlinux"
    boot_install "${prev}/extlinux/extlinux.conf" "${boot}/extlinux/extlinux.conf"
  fi
  sync || true
}

rewrite_extlinux() {
  slot=$1
  params=$2
  src=$3
  dest=$4
  current=""
  : > "$dest"
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      DEFAULT*)
        printf 'DEFAULT slot-%s\n' "$slot" >> "$dest"
        ;;
      "LABEL slot-a")
        current=a
        printf '%s\n' "$line" >> "$dest"
        ;;
      "LABEL slot-b")
        current=b
        printf '%s\n' "$line" >> "$dest"
        ;;
      *APPEND*)
        if [ "$current" = "$slot" ]; then
          printf '  APPEND %s\n' "$params" >> "$dest"
        else
          printf '%s\n' "$line" >> "$dest"
        fi
        ;;
      *)
        printf '%s\n' "$line" >> "$dest"
        ;;
    esac
  done < "$src"
}

limine_prefer() {
  slot=$1
  params=$2
  src=$3
  dest=$4
  header=$(mktemp)
  block_a=$(mktemp)
  block_b=$(mktemp)
  current=""
  : > "$header"
  : > "$block_a"
  : > "$block_b"
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      /slot-a) current=a ;;
      /slot-b) current=b ;;
    esac
    if [ -z "$current" ]; then
      printf '%s\n' "$line" >> "$header"
      continue
    fi
    if [ "$current" = a ]; then
      out=$block_a
    else
      out=$block_b
    fi
    case "$line" in
      *cmdline:*)
        if [ -n "$params" ] && [ "$current" = "$slot" ]; then
          printf '    cmdline: %s\n' "$params" >> "$out"
        else
          printf '%s\n' "$line" >> "$out"
        fi
        ;;
      *)
        printf '%s\n' "$line" >> "$out"
        ;;
    esac
  done < "$src"
  if [ "$slot" = b ]; then
    cat "$header" "$block_b" "$block_a" > "$dest"
  else
    cat "$header" "$block_a" "$block_b" > "$dest"
  fi
  rm -f "$header" "$block_a" "$block_b"
}

# Rewrite one absolute /nix/store symlink onto the inactive Nix mount.
# Repeat for a short chain. A regular file is itself. Anything else,
# including a link that leaves the mount, is missing.
slot_store_file() {
  file=$1
  hops=0
  while [ -h "$file" ]; do
    hops=$((hops + 1))
    if [ "$hops" -gt 8 ]; then
      return 1
    fi
    target=$(readlink "$file")
    case "$target" in
      /nix/store/*/*) ;;
      *) return 1 ;;
    esac
    rest=${target#/nix/store/}
    case "$rest" in
      "" | .. | ../* | */.. | */../* | .* | *//*)
        return 1
        ;;
    esac
    file="${store}/store/${rest}"
  done
  if [ -f "$file" ] && [ ! -h "$file" ]; then
    printf '%s\n' "$file"
    return 0
  fi
  return 1
}

require_slot_entries() {
  if [ -f "${boot}/extlinux.conf" ] && ! grep -q '^LABEL slot-b$' "${boot}/extlinux.conf"; then
    echo "janus-boot-install: extlinux has no slot-b entry. Flash an image built with janus.storage.slots.enable." >&2
    exit 1
  fi
  if [ -f "${boot}/limine.conf" ] && ! grep -q '^/slot-b$' "${boot}/limine.conf"; then
    echo "janus-boot-install: limine has no slot-b entry. Flash an image built with janus.storage.slots.enable." >&2
    exit 1
  fi
}

install_slot() {
  closure=$1
  slot=$2
  case "$slot" in
    a | b) ;;
    *)
      echo "janus-boot-install: slot must be a or b" >&2
      exit 2
      ;;
  esac
  store=${JANUS_SLOT_STORE:-}
  if [ -z "$store" ]; then
    echo "janus-boot-install: JANUS_SLOT_STORE is not set" >&2
    exit 1
  fi
  rel=${closure#/nix}
  src="${store}${rel}"
  missing=0
  kern_file=$(slot_store_file "${src}/kernel") || missing=1
  initrd_file=$(slot_store_file "${src}/initrd") || missing=1
  if [ "$missing" = 1 ] || [ ! -f "${src}/kernel-params" ] || [ -h "${src}/kernel-params" ]; then
    echo "janus-boot-install: ${closure} is not in the slot store" >&2
    exit 1
  fi
  require_slot_entries
  remount_boot
  mkdir -p "$state"
  if [ -f "${boot}/slot" ]; then
    boot_install "${boot}/slot" "${state}/slot-previous"
  else
    boot_write "${state}/slot-previous" "a"
  fi
  params=$(tr '\n' ' ' < "${src}/kernel-params")
  params=${params%" "}
  params="${params} init=${closure}/init janus.slot=${slot}"
  if [ "$slot" = b ]; then
    boot_install "$kern_file" "${boot}/vmlinuz-b"
    boot_install "$initrd_file" "${boot}/initrd-b"
    kern=vmlinuz-b
    initrd_name=initrd-b
  else
    boot_install "$kern_file" "${boot}/vmlinuz"
    boot_install "$initrd_file" "${boot}/initrd"
    kern=vmlinuz
    initrd_name=initrd
  fi
  boot_write "${boot}/cmdline-${slot}.txt" "$params"
  boot_write "${boot}/cmdline.txt" "$params"
  if [ -f "${boot}/extlinux.conf" ]; then
    tmp=$(mktemp "${boot}/.janus.XXXXXX")
    rewrite_extlinux "$slot" "$params" "${boot}/extlinux.conf" "$tmp"
    sync -- "$tmp"
    mv -- "$tmp" "${boot}/extlinux.conf"
    sync -- "$boot"
  fi
  if [ -f "${boot}/extlinux/extlinux.conf" ]; then
    tmp=$(mktemp "${boot}/extlinux/.janus.XXXXXX")
    rewrite_extlinux "$slot" "$params" "${boot}/extlinux/extlinux.conf" "$tmp"
    sync -- "$tmp"
    mv -- "$tmp" "${boot}/extlinux/extlinux.conf"
    sync -- "${boot}/extlinux"
  fi
  if [ -f "${boot}/limine.conf" ]; then
    tmp=$(mktemp "${boot}/.janus.XXXXXX")
    limine_prefer "$slot" "$params" "${boot}/limine.conf" "$tmp"
    sync -- "$tmp"
    mv -- "$tmp" "${boot}/limine.conf"
    sync -- "$boot"
  fi
  write_pi_boot "$kern" "$initrd_name"
  boot_write "${boot}/slot" "$slot"
  sync || true
}

restore_slot() {
  if [ ! -f "${state}/slot-previous" ]; then
    return 0
  fi
  slot=$(tr -d '[:space:]' < "${state}/slot-previous")
  case "$slot" in
    a | b) ;;
    *) return 0 ;;
  esac
  remount_boot
  if [ -f "${boot}/cmdline-${slot}.txt" ]; then
    boot_install "${boot}/cmdline-${slot}.txt" "${boot}/cmdline.txt"
  fi
  if [ "$slot" = b ]; then
    kern=vmlinuz-b
    initrd_name=initrd-b
  else
    kern=vmlinuz
    initrd_name=initrd
  fi
  if [ -f "${boot}/extlinux.conf" ]; then
    tmp=$(mktemp "${boot}/.janus.XXXXXX")
    if ! sed "s/^DEFAULT .*/DEFAULT slot-${slot}/" "${boot}/extlinux.conf" > "$tmp"; then
      rm -f -- "$tmp"
      return 1
    fi
    sync -- "$tmp"
    mv -- "$tmp" "${boot}/extlinux.conf"
    sync -- "$boot"
  fi
  if [ -f "${boot}/extlinux/extlinux.conf" ]; then
    tmp=$(mktemp "${boot}/extlinux/.janus.XXXXXX")
    if ! sed "s/^DEFAULT .*/DEFAULT slot-${slot}/" "${boot}/extlinux/extlinux.conf" > "$tmp"; then
      rm -f -- "$tmp"
      return 1
    fi
    sync -- "$tmp"
    mv -- "$tmp" "${boot}/extlinux/extlinux.conf"
    sync -- "${boot}/extlinux"
  fi
  if [ -f "${boot}/limine.conf" ]; then
    tmp=$(mktemp "${boot}/.janus.XXXXXX")
    limine_prefer "$slot" "" "${boot}/limine.conf" "$tmp"
    sync -- "$tmp"
    mv -- "$tmp" "${boot}/limine.conf"
    sync -- "$boot"
  fi
  write_pi_boot "$kern" "$initrd_name"
  boot_write "${boot}/slot" "$slot"
  sync || true
}

cmd=${1:-}
case "$cmd" in
  install)
    if [ -z "${2:-}" ]; then
      echo "janus-boot-install install <closure>" >&2
      exit 2
    fi
    install_closure "$2"
    ;;
  restore) restore_boot ;;
  install-slot)
    if [ -z "${2:-}" ] || [ -z "${3:-}" ]; then
      echo "janus-boot-install install-slot <closure> <a|b>" >&2
      exit 2
    fi
    install_slot "$2" "$3"
    ;;
  restore-slot) restore_slot ;;
  *)
    echo "janus-boot-install install <closure> | restore | install-slot <closure> <a|b> | restore-slot" >&2
    exit 2
    ;;
esac
