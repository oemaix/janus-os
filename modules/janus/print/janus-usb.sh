#!/bin/bash
# CUPS backend. The URI is the kernel port. libusb sees only that device (T-0188).
set -eu
USB=@usb@
PRELOAD=@preload@

port_ok() {
  case "$1" in
    "" | *[!0-9.-]*) return 1 ;;
  esac
  case "$1" in
    [0-9]*-[0-9]*) ;;
    *) return 1 ;;
  esac
  case "$1" in
    *..) return 1 ;;
  esac
}

bus_addr() {
  path="$1"
  busfile="/sys/bus/usb/devices/$path/busnum"
  addrfile="/sys/bus/usb/devices/$path/devnum"
  if [ ! -r "$busfile" ] || [ ! -r "$addrfile" ]; then
    return 1
  fi
  BUS=$(tr -d ' \t\r\n' < "$busfile")
  ADDR=$(tr -d ' \t\r\n' < "$addrfile")
}

direct_line() {
  path="$1"
  bus_addr "$path" || return 1
  JANUS_USB_BUS="$BUS" JANUS_USB_ADDR="$ADDR" LD_PRELOAD="$PRELOAD" "$USB" 2>/dev/null | while IFS= read -r line; do
    case "$line" in
      direct\ usb://*)
        printf '%s\n' "$line"
        break
        ;;
    esac
  done
}

if [ "${1:-}" = "--id" ]; then
  port_ok "${2:-}" || exit 0
  line=$(direct_line "$2" || true)
  printf '%s\n' "$line"
  exit 0
fi

if [ "$#" -eq 0 ]; then
  for dev in /sys/bus/usb/devices/[0-9]*-[0-9]*; do
    [ -e "$dev" ] || continue
    base=${dev##*/}
    case "$base" in
      *:*) continue ;;
    esac
    port_ok "$base" || continue
    [ -r "$dev/idVendor" ] || continue
    line=$(direct_line "$base" || true)
    [ -n "$line" ] || continue
    tail=${line#direct }
    uri=${tail%% *}
    rest=${tail#"$uri"}
    printf 'direct janus-usb://%s%s\n' "$base" "$rest"
  done
  exit 0
fi

uri=${DEVICE_URI:-}
path=${uri#janus-usb://}
path=${path%%\?*}
port_ok "$path" || {
  echo "janus-usb: DEVICE_URI is not a kernel port" >&2
  exit 1
}
line=$(direct_line "$path" || true)
if [ -z "$line" ]; then
  echo "janus-usb: $path has no printer" >&2
  exit 1
fi
inner=${line#direct }
inner=${inner%% *}
bus_addr "$path" || exit 1
export DEVICE_URI="$inner"
export JANUS_USB_BUS="$BUS"
export JANUS_USB_ADDR="$ADDR"
export LD_PRELOAD="$PRELOAD"
exec "$USB" "$@"
