#!/usr/bin/env bash
set -euo pipefail

SCRIPT_PATH="${BASH_SOURCE[0]}"
XUI_ROOT="${XUI_ROOT:-/usr/local/x-ui}"
XUI_DB="${XUI_DB:-/etc/x-ui/x-ui.db}"
BOOTSTRAP_STATE_DIR="${BOOTSTRAP_STATE_DIR:-/root/v2ray-bootstrap}"

usage() {
  cat <<'EOF'
Usage:
  bash scripts/vps/bootstrap_3x_ui.sh render <config.env>
  bash scripts/vps/bootstrap_3x_ui.sh bootstrap <config.env>
EOF
}

die() {
  echo "ERROR: $*" >&2
  exit 1
}

require_root() {
  if [[ "${EUID}" -ne 0 ]]; then
    die "bootstrap mode must run as root"
  fi
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

normalize_bool() {
  case "${1:-}" in
    1|true|TRUE|True|yes|YES|on|ON) echo "true" ;;
    *) echo "false" ;;
  esac
}

normalize_panel_base_path() {
  local raw="${1:-panel}"
  raw="${raw#/}"
  raw="${raw%/}"
  [[ -n "${raw}" ]] || raw="panel"
  printf '%s' "${raw}"
}

generate_uuid() {
  python3 - <<'PY'
import uuid
print(uuid.uuid4())
PY
}

generate_short_id() {
  python3 - <<'PY'
import secrets
print(secrets.token_hex(8))
PY
}

load_env_file() {
  local env_file="$1"
  [[ -f "${env_file}" ]] || die "config file not found: ${env_file}"

  set -a
  # shellcheck disable=SC1090
  . "${env_file}"
  set +a

  : "${SERVER_HOST:?SERVER_HOST is required}"
  : "${SSH_PUBLIC_KEY:?SSH_PUBLIC_KEY is required}"
  : "${PANEL_USERNAME:?PANEL_USERNAME is required}"
  : "${PANEL_PASSWORD:?PANEL_PASSWORD is required}"

  PANEL_PORT="${PANEL_PORT:-22829}"
  PANEL_BASE_PATH="$(normalize_panel_base_path "${PANEL_BASE_PATH:-panel}")"
  PANEL_LISTEN_IP="${PANEL_LISTEN_IP:-127.0.0.1}"
  REALITY_DEST="${REALITY_DEST:-www.microsoft.com:443}"
  REALITY_SERVER_NAME="${REALITY_SERVER_NAME:-www.microsoft.com}"
  CLIENT_FINGERPRINT="${CLIENT_FINGERPRINT:-chrome}"

  MAIN_REMARK="${MAIN_REMARK:-reality-443}"
  MAIN_PORT="${MAIN_PORT:-443}"
  MAIN_EMAIL="${MAIN_EMAIL:-${MAIN_REMARK}}"
  MAIN_UUID="${MAIN_UUID:-$(generate_uuid)}"
  MAIN_FLOW="${MAIN_FLOW:-xtls-rprx-vision}"

  ENABLE_XHTTP="$(normalize_bool "${ENABLE_XHTTP:-true}")"
  XHTTP_REMARK="${XHTTP_REMARK:-xhttp-3443}"
  XHTTP_PORT="${XHTTP_PORT:-3443}"
  XHTTP_EMAIL="${XHTTP_EMAIL:-${XHTTP_REMARK}}"
  XHTTP_UUID="${XHTTP_UUID:-$(generate_uuid)}"
  XHTTP_PATH="${XHTTP_PATH:-/xhttp443}"
  XHTTP_MODE="${XHTTP_MODE:-auto}"

  REALITY_SHORT_ID="${REALITY_SHORT_ID:-$(generate_short_id)}"

  export \
    SERVER_HOST SSH_PUBLIC_KEY \
    PANEL_USERNAME PANEL_PASSWORD PANEL_PORT PANEL_BASE_PATH PANEL_LISTEN_IP \
    REALITY_DEST REALITY_SERVER_NAME CLIENT_FINGERPRINT \
    MAIN_REMARK MAIN_PORT MAIN_EMAIL MAIN_UUID MAIN_FLOW \
    ENABLE_XHTTP XHTTP_REMARK XHTTP_PORT XHTTP_EMAIL XHTTP_UUID XHTTP_PATH XHTTP_MODE \
    REALITY_PRIVATE_KEY REALITY_PUBLIC_KEY REALITY_SHORT_ID
}

find_xray_bin() {
  if [[ -n "${XRAY_BIN:-}" ]]; then
    printf '%s' "${XRAY_BIN}"
    return 0
  fi

  local found
  found="$(find "${XUI_ROOT}/bin" -maxdepth 1 -type f -name 'xray-linux-*' | head -n 1 || true)"
  [[ -n "${found}" ]] || die "unable to locate xray binary under ${XUI_ROOT}/bin"
  printf '%s' "${found}"
}

generate_reality_keys_if_needed() {
  if [[ -n "${REALITY_PRIVATE_KEY:-}" && -n "${REALITY_PUBLIC_KEY:-}" ]]; then
    return 0
  fi

  local xray_bin output
  xray_bin="$(find_xray_bin)"
  output="$("${xray_bin}" x25519)"
  REALITY_PRIVATE_KEY="$(printf '%s\n' "${output}" | awk '/^PrivateKey:/ {print $2}')"
  REALITY_PUBLIC_KEY="$(printf '%s\n' "${output}" | awk '/^Password:/ {print $2}')"

  [[ -n "${REALITY_PRIVATE_KEY}" ]] || die "failed to parse REALITY private key"
  [[ -n "${REALITY_PUBLIC_KEY}" ]] || die "failed to parse REALITY public key"
  export REALITY_PRIVATE_KEY REALITY_PUBLIC_KEY
}

emit_manifest_json() {
  python3 "${SCRIPT_PATH%/*}/render_3x_ui_manifest.py"
}

install_base_packages() {
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y \
    ca-certificates \
    curl \
    fail2ban \
    openssh-server \
    python3 \
    ufw \
    unattended-upgrades \
    docker.io \
    docker-compose-v2
}

ensure_root_authorized_key() {
  mkdir -p /root/.ssh
  chmod 700 /root/.ssh
  touch /root/.ssh/authorized_keys
  chmod 600 /root/.ssh/authorized_keys
  grep -qxF "${SSH_PUBLIC_KEY}" /root/.ssh/authorized_keys || printf '%s\n' "${SSH_PUBLIC_KEY}" >> /root/.ssh/authorized_keys
}

write_sshd_config() {
  local sshd_config="/etc/ssh/sshd_config"
  local backup="/etc/ssh/sshd_config.bak-bootstrap-$(date +%Y%m%d-%H%M%S)"
  cp "${sshd_config}" "${backup}"
  python3 - "${sshd_config}" <<'PY'
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
text = path.read_text()
updates = {
    "PermitRootLogin": "PermitRootLogin prohibit-password",
    "PasswordAuthentication": "PasswordAuthentication no",
    "KbdInteractiveAuthentication": "KbdInteractiveAuthentication no",
    "PubkeyAuthentication": "PubkeyAuthentication yes",
}
for key, line in updates.items():
    pattern = re.compile(rf"^[#\s]*{re.escape(key)}\s+.*$", re.MULTILINE)
    if pattern.search(text):
        text = pattern.sub(line, text)
    else:
        if not text.endswith("\n"):
            text += "\n"
        text += f"{line}\n"
path.write_text(text)
PY
  sshd -t
  systemctl reload ssh
}

write_journald_limits() {
  mkdir -p /etc/systemd/journald.conf.d
  cat > /etc/systemd/journald.conf.d/99-v2ray-bootstrap.conf <<'EOF'
[Journal]
SystemMaxUse=300M
RuntimeMaxUse=100M
SystemKeepFree=500M
MaxRetentionSec=14day
Compress=yes
EOF
  systemctl restart systemd-journald
  journalctl --rotate >/dev/null 2>&1 || true
  journalctl --vacuum-size=300M >/dev/null 2>&1 || true
}

write_fail2ban_jail() {
  mkdir -p /etc/fail2ban/jail.d
  cat > /etc/fail2ban/jail.d/sshd-local.conf <<'EOF'
[sshd]
enabled = true
backend = systemd
maxretry = 5
findtime = 10m
bantime = 1h
EOF
  systemctl enable --now fail2ban
  systemctl restart fail2ban
}

configure_unattended_upgrades() {
  systemctl enable --now unattended-upgrades || true
}

run_docker_compose() {
  local version=""
  if [[ -f "${SCRIPT_PATH%/*}/upstream.version" ]]; then
    version="$(cat "${SCRIPT_PATH%/*}/upstream.version")"
  fi
  : "${version:=latest}"
  
  export UPSTREAM_VERSION="${version}"
  local compose_yml="/tmp/rendered-3xui-compose.yml"
  python3 -c "import os; print(open('${SCRIPT_PATH%/*}/docker-compose.yml.template').read().replace('\${UPSTREAM_VERSION}', '${version}'))" > "${compose_yml}"
  docker compose -f "${compose_yml}" up -d
  
  # wait for db to be initialized
  mkdir -p /etc/x-ui
  echo "Waiting for x-ui SQLite db to be created..."
  for _ in {1..30}; do
    if [[ -f "${XUI_DB}" ]]; then
      break
    fi
    sleep 1
  done
  
  # Ensure we have users table
  for _ in {1..10}; do
    if sqlite3 "${XUI_DB}" "select count(*) from users;" >/dev/null 2>&1; then
      break
    fi
    sleep 1
  done
}

apply_state() {
  local manifest_json
  manifest_json="$(emit_manifest_json)"
  python3 "${SCRIPT_PATH%/*}/apply_3x_ui_state.py" "${XUI_DB}" "${manifest_json}"
}

write_manifest_file() {
  local manifest_json
  manifest_json="$(emit_manifest_json)"
  mkdir -p "${BOOTSTRAP_STATE_DIR}"
  printf '%s\n' "${manifest_json}" > "${BOOTSTRAP_STATE_DIR}/manifest.json"
}

configure_ufw() {
  local manifest_json tcp_ports udp_ports
  manifest_json="$(emit_manifest_json)"
  tcp_ports="$(MANIFEST_JSON="${manifest_json}" python3 - <<'PY'
import json
import os
data = json.loads(os.environ["MANIFEST_JSON"])
print(" ".join(str(port) for port in data["ufw_allow_tcp"]))
PY
)"
  udp_ports="$(MANIFEST_JSON="${manifest_json}" python3 - <<'PY'
import json
import os
data = json.loads(os.environ["MANIFEST_JSON"])
print(" ".join(str(port) for port in data["ufw_allow_udp"]))
PY
)"

  ufw --force reset
  ufw default deny incoming
  ufw default allow outgoing
  for port in ${tcp_ports}; do
    ufw allow "${port}/tcp"
  done
  for port in ${udp_ports}; do
    ufw allow "${port}/udp"
  done
  ufw --force enable
}

write_output_files() {
  local manifest_json
  manifest_json="$(emit_manifest_json)"
  mkdir -p "${BOOTSTRAP_STATE_DIR}"
  printf '%s\n' "${manifest_json}" > "${BOOTSTRAP_STATE_DIR}/manifest.json"
  MANIFEST_JSON="${manifest_json}" python3 - "${BOOTSTRAP_STATE_DIR}" <<'PY'
import json
import os
import pathlib
import sys

state_dir = pathlib.Path(sys.argv[1])
payload = json.loads(os.environ["MANIFEST_JSON"])

links_path = state_dir / "vless-links.txt"
with links_path.open("w", encoding="utf-8") as fh:
    for remark, link in payload["links"].items():
        fh.write(f"# {remark}\n{link}\n\n")

panel_path = state_dir / "panel-info.txt"
with panel_path.open("w", encoding="utf-8") as fh:
    fh.write(f"Panel tunnel command:\n")
    fh.write(
        f"ssh -N -L {payload['panel']['port']}:127.0.0.1:{payload['panel']['port']} root@{payload['server_host']}\n\n"
    )
    fh.write("Panel URL:\n")
    fh.write(f"https://127.0.0.1:{payload['panel']['port']}{payload['panel']['base_path']}\n")
PY
}

show_summary() {
  local manifest_json
  manifest_json="$(emit_manifest_json)"
  echo "Bootstrap completed."
  echo
  echo "Panel:"
  echo "  SSH tunnel: ssh -N -L ${PANEL_PORT}:127.0.0.1:${PANEL_PORT} root@${SERVER_HOST}"
  echo "  URL: https://127.0.0.1:${PANEL_PORT}/${PANEL_BASE_PATH}/"
  echo
  echo "Links:"
  MANIFEST_JSON="${manifest_json}" python3 - <<'PY'
import json
import os
payload = json.loads(os.environ["MANIFEST_JSON"])
for remark, link in payload["links"].items():
    print(f"[{remark}]")
    print(link)
    print()
PY
  echo "Saved files:"
  echo "  ${BOOTSTRAP_STATE_DIR}/manifest.json"
  echo "  ${BOOTSTRAP_STATE_DIR}/vless-links.txt"
  echo "  ${BOOTSTRAP_STATE_DIR}/panel-info.txt"
}

bootstrap_local() {
  require_root
  install_base_packages
  ensure_root_authorized_key
  write_sshd_config
  write_journald_limits
  write_fail2ban_jail
  configure_unattended_upgrades
  generate_reality_keys_if_needed
  run_docker_compose
  apply_state
  docker restart 3x-ui
  configure_ufw
  write_output_files
  show_summary
}

main() {
  local mode="${1:-}"
  local env_file="${2:-}"

  case "${mode}" in
    render|bootstrap-local|render-compose) ;;
    *)
      usage
      exit 1
      ;;
  esac

  [[ -n "${env_file}" ]] || die "missing config.env path"
  load_env_file "${env_file}"

  if [[ "${mode}" == "render" ]]; then
    if [[ -z "${REALITY_PRIVATE_KEY:-}" || -z "${REALITY_PUBLIC_KEY:-}" ]]; then
      die "render mode requires REALITY_PRIVATE_KEY and REALITY_PUBLIC_KEY"
    fi
    emit_manifest_json
    exit 0
  fi

  if [[ "${mode}" == "render-compose" ]]; then
    local version=""
    if [[ -f "${SCRIPT_PATH%/*}/upstream.version" ]]; then
      version="$(cat "${SCRIPT_PATH%/*}/upstream.version")"
    fi
    python3 -c "import os; print(open('${SCRIPT_PATH%/*}/docker-compose.yml.template').read().replace('\${UPSTREAM_VERSION}', '${version}'))"
    exit 0
  fi

  bootstrap_local
}

main "$@"
