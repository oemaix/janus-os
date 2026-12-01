# Maintenance page control. docs/20, docs/14 §7.
set -eu

json=${JANUS_WEB_JSON:-/etc/janus/web.json}
systemctl_bin=${JANUS_SYSTEMCTL:-systemctl}

need_image() {
  if [ ! -f "$json" ] || [ "$(jq -r '.enable // false' "$json")" != true ]; then
    echo "janus web is not in this image. Set janus.access.web.enable and rebuild." >&2
    exit 2
  fi
}

field() {
  jq -r "$1" "$json"
}

cert_path() {
  field '.cert // "/var/lib/janus/web/cert.pem"'
}

key_path() {
  field '.key // "/var/lib/janus/web/key.pem"'
}

paused_path() {
  field '.paused // "/var/lib/janus/web/paused"'
}

pass_path() {
  field '.passphraseFile // empty'
}

fingerprint_of() {
  cert=$1
  if [ ! -s "$cert" ]; then
    return 1
  fi
  line=$(openssl x509 -in "$cert" -noout -fingerprint -sha256)
  printf '%s\n' "${line#*=}"
}

cert_pair_valid() {
  cert=$1
  key=$2
  [ -s "$cert" ] && [ -s "$key" ] || return 1
  cert_pub=$(openssl x509 -in "$cert" -noout -pubkey 2>/dev/null) || return 1
  key_pub=$(openssl pkey -in "$key" -pubout 2>/dev/null) || return 1
  [ -n "$cert_pub" ] && [ "$cert_pub" = "$key_pub" ]
}

cmd_cert() {
  need_image
  cert=$(cert_path)
  key=$(key_path)
  if cert_pair_valid "$cert" "$key"; then
    exit 0
  fi
  cert_dir=$(dirname "$cert")
  key_dir=$(dirname "$key")
  install -d -m 0755 "$(dirname "$cert_dir")"
  install -d -m 0751 "$cert_dir" "$key_dir"
  host=$(field '.hostname')
  san=$(field '.san | join(",")')
  key_tmp=$(mktemp "$key_dir/.key.XXXXXX")
  cert_tmp=$(mktemp "$cert_dir/.cert.XXXXXX")
  umask 077
  if ! openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
    -keyout "$key_tmp" -out "$cert_tmp" \
    -subj "/CN=${host}" \
    -addext "subjectAltName=${san}"; then
    rm -f -- "$key_tmp" "$cert_tmp"
    exit 1
  fi
  chmod 0640 "$key_tmp"
  chmod 0644 "$cert_tmp"
  chown root:janus-web-tls "$key_tmp" "$cert_tmp" 2>/dev/null || true
  sync -- "$key_tmp" "$cert_tmp"
  mv -- "$key_tmp" "$key"
  mv -- "$cert_tmp" "$cert"
  sync -- "$cert_dir"
  if [ "$key_dir" != "$cert_dir" ]; then
    sync -- "$key_dir"
  fi
}

# A sops passphrase lives under /run, which is empty until this boot's
# sops-install-secrets has written it. Start that install before the file
# test. Otherwise start exits here and never asks systemd to decrypt.
ensure_passphrase() {
  pass=$1
  if "$systemctl_bin" cat janus-web-secret.service >/dev/null 2>&1; then
    if ! "$systemctl_bin" start janus-web-secret.service; then
      echo "janus web could not install the passphrase secret." >&2
      exit 1
    fi
    return 0
  fi
  case "$pass" in
    /run/secrets/*)
      if "$systemctl_bin" cat sops-install-secrets.service >/dev/null 2>&1; then
        if ! "$systemctl_bin" start sops-install-secrets.service; then
          echo "janus web could not install the passphrase secret." >&2
          exit 1
        fi
      fi
      ;;
  esac
}

cmd_start() {
  need_image
  pass=$(pass_path)
  ensure_passphrase "$pass"
  if [ -z "$pass" ] || [ ! -s "$pass" ]; then
    echo "janus web passphrase file is missing or empty." >&2
    exit 1
  fi
  paused=$(paused_path)
  rm -f "$paused"
  if [ -d "$(dirname "$paused")" ]; then
    sync -- "$(dirname "$paused")"
  fi
  "$systemctl_bin" start janus-web-cert.service
  "$systemctl_bin" start janus-web.service
  "$systemctl_bin" start janus-web-tls.service
}

cmd_ready() {
  need_image
  if [ -n "${CREDENTIALS_DIRECTORY:-}" ] && [ -s "${CREDENTIALS_DIRECTORY}/passphrase" ]; then
    exit 0
  fi
  pass=$(pass_path)
  if [ -n "$pass" ] && [ -s "$pass" ]; then
    exit 0
  fi
  echo "janus web passphrase file is missing or empty." >&2
  exit 1
}

cmd_stop() {
  need_image
  paused=$(paused_path)
  install -d -m 0751 "$(dirname "$paused")"
  touch "$paused"
  sync -- "$paused"
  sync -- "$(dirname "$paused")"
  "$systemctl_bin" stop janus-web-tls.service
  "$systemctl_bin" stop janus-web.service
}

cmd_status() {
  need_image
  if "$systemctl_bin" is-active --quiet janus-web-tls.service; then
    echo "listener: on"
  else
    echo "listener: off"
  fi
  echo "port: $(field '.port')"
  echo "zones: $(field '.zones | join(" ")')"
  if fp=$(fingerprint_of "$(cert_path)"); then
    echo "fingerprint: ${fp}"
  else
    echo "fingerprint:"
  fi
}

cmd_fingerprint() {
  need_image
  if ! fp=$(fingerprint_of "$(cert_path)"); then
    echo "janus web certificate is not on this router yet." >&2
    exit 1
  fi
  printf '%s\n' "$fp"
}

cmd_serve() {
  need_image
  if [ -z "${JANUS_WEB_JANET:-}" ]; then
    echo "janus-web: JANUS_WEB_JANET is unset" >&2
    exit 1
  fi
  # Same PID as this shell, so Type=notify can keep NotifyAccess=main.
  # Janet listens, then writes READY=1 itself.
  exec janet "$JANUS_WEB_JANET" serve
}

cmd=${1:-}
case "$cmd" in
  cert) cmd_cert ;;
  ready) cmd_ready ;;
  start) cmd_start ;;
  stop) cmd_stop ;;
  status) cmd_status ;;
  fingerprint) cmd_fingerprint ;;
  serve) cmd_serve ;;
  *)
    echo "janus-web cert|ready|start|stop|status|fingerprint|serve" >&2
    exit 2
    ;;
esac
