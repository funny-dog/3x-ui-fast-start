#!/usr/bin/env bash
set -euo pipefail

SCRIPT_PATH="${BASH_SOURCE[0]}"
REPO_ROOT="$(cd "$(dirname "${SCRIPT_PATH}")/../.." && pwd)"

usage() {
  cat <<'EOF'
Usage:
  bash scripts/vps/deploy_remote.sh [--help]

Deploy 3x-ui installer to remote server using current .env
EOF
}

die() {
  echo "ERROR: $*" >&2
  exit 1
}

deploy() {
  local env_file="${REPO_ROOT}/.env"
  if [[ ! -f "${env_file}" ]]; then
    die ".env not found! Please do: cp .env.example .env and fill in the values."
  fi

  # Extract SERVER_HOST from .env
  local server_host=""
  server_host="$(grep -E "^SERVER_HOST=" "${env_file}" | cut -d= -f2- | tr -d '"' | tr -d "'" || true)"
  if [[ -z "${server_host}" ]]; then
    die "SERVER_HOST is missing in .env"
  fi

  # Optional SSH user and port
  local ssh_user="${SSH_USER:-root}"
  local ssh_port="${SSH_PORT:-22}"
  local remote="${ssh_user}@${server_host}"
  local target_dir="/opt/3x-ui-bootstrap"

  echo "Deploying to ${remote}:${target_dir} ..."

  ssh -p "${ssh_port}" "${remote}" "mkdir -p ${target_dir}/scripts/vps"
  
  # Copy scripts and configs
  scp -P "${ssh_port}" \
    "${REPO_ROOT}/scripts/vps/bootstrap_3x_ui.sh" \
    "${REPO_ROOT}/scripts/vps/apply_3x_ui_state.py" \
    "${REPO_ROOT}/scripts/vps/docker-compose.yml.template" \
    "${REPO_ROOT}/scripts/vps/nodes.defaults.json" \
    "${REPO_ROOT}/scripts/vps/render_3x_ui_manifest.py" \
    "${REPO_ROOT}/scripts/vps/upstream.version" \
    "${remote}:${target_dir}/scripts/vps/"
  
  scp -P "${ssh_port}" "${env_file}" "${remote}:${target_dir}/bootstrap.env"

  echo "Running bootstrap-local on remote server..."
  ssh -p "${ssh_port}" "${remote}" "bash ${target_dir}/scripts/vps/bootstrap_3x_ui.sh bootstrap-local ${target_dir}/bootstrap.env"
}

main() {
  case "${1:-}" in
    --help|-h)
      usage
      exit 0
      ;;
    *)
      deploy
      ;;
  esac
}

main "$@"
