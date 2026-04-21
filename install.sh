#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
source "${ROOT_DIR}/lib/clash_reality.sh"

ACTION="${1:-install}"
SERVER_PORT="${SERVER_PORT:-443}"
SUBSCRIPTION_PORT="${SUBSCRIPTION_PORT:-9090}"
NODE_NAME="${NODE_NAME:-Reality-VPS}"
MASK_HOST="${MASK_HOST:-www.cloudflare.com}"
CLIENT_FINGERPRINT="${CLIENT_FINGERPRINT:-chrome}"
PUBLIC_IP="${PUBLIC_IP:-}"
UUID_OVERRIDE="${UUID_OVERRIDE:-}"
FORCE_REGENERATE="${FORCE_REGENERATE:-0}"
ENABLE_BBR="${ENABLE_BBR:-0}"
ENABLE_UFW="${ENABLE_UFW:-1}"
XRAY_VERSION="${XRAY_VERSION:-latest}"

usage() {
  cat <<'EOF'
Usage:
  sudo bash install.sh [install|reset|uninstall]

Environment overrides:
  SERVER_PORT=443
  SUBSCRIPTION_PORT=9090
  NODE_NAME=Reality-VPS
  MASK_HOST=www.cloudflare.com
  CLIENT_FINGERPRINT=chrome
  PUBLIC_IP=1.2.3.4
  UUID_OVERRIDE=<uuid>
  FORCE_REGENERATE=1
  ENABLE_BBR=1
  ENABLE_UFW=1
  XRAY_VERSION=latest
EOF
}

ensure_runtime_user() {
  if ! id -u "${XRAY_RUNTIME_USER}" >/dev/null 2>&1; then
    fail "runtime user ${XRAY_RUNTIME_USER} does not exist"
  fi
}

build_assets() {
  local server_ip="$1"
  local server_port="$2"
  local subscription_port="$3"
  local node_name="$4"
  local uuid="$5"
  local public_key="$6"
  local private_key="$7"
  local short_id="$8"
  local mask_host="$9"
  local fingerprint="${10}"
  local subscription_token="${11}"
  local subscription_path="${12}"

  local clash_yaml subscription_yaml metadata_env xray_json

  clash_yaml="$(render_clash_yaml "${node_name}" "${server_ip}" "${server_port}" "${uuid}" "${mask_host}" "${public_key}" "${short_id}" "${fingerprint}")"
  subscription_yaml="${clash_yaml}"
  metadata_env="$(render_metadata_env "${server_ip}" "${server_port}" "${subscription_port}" "${subscription_token}" "${subscription_path}" "${uuid}" "${public_key}" "${private_key}" "${short_id}" "${mask_host}" "${fingerprint}")"
  xray_json="$(render_xray_config "${server_port}" "${uuid}" "${private_key}" "${short_id}" "${mask_host}")"

  install -d -m 755 "${OUTPUT_DIR}/$(dirname "${subscription_path}")"
  chown -R "${XRAY_RUNTIME_USER}:${XRAY_RUNTIME_GROUP}" "${OUTPUT_DIR}"
  write_file "${OUTPUT_DIR}/clash-verge.yaml" "${clash_yaml}" 644
  write_file "${OUTPUT_DIR}/${subscription_path}" "${subscription_yaml}" 644
  chown -R "${XRAY_RUNTIME_USER}:${XRAY_RUNTIME_GROUP}" "${OUTPUT_DIR}"
  write_file_as_user "${XRAY_CONFIG_FILE}" "${xray_json}" "${XRAY_RUNTIME_USER}" "${XRAY_RUNTIME_GROUP}" 640
  verify_xray_config
  persist_metadata "${metadata_env}"
}

install_or_reset() {
  local server_ip uuid short_id private_key public_key keypair subscription_token subscription_path

  require_root
  require_ubuntu_22
  install_packages
  install_xray_core "${XRAY_VERSION}"
  ensure_runtime_user

  load_metadata

  if [[ -n "${PUBLIC_IP}" ]]; then
    server_ip="${PUBLIC_IP}"
  elif [[ -n "${SERVER_IP:-}" && "${FORCE_REGENERATE}" != "1" ]]; then
    server_ip="${SERVER_IP}"
  else
    server_ip="$(detect_public_ip)" || fail "unable to detect public IPv4, set PUBLIC_IP manually"
  fi

  if [[ "${FORCE_REGENERATE}" == "1" || -z "${UUID:-}" ]]; then
    uuid="${UUID_OVERRIDE:-$(generate_uuid)}"
  else
    uuid="${UUID}"
  fi

  if [[ "${FORCE_REGENERATE}" == "1" || -z "${SHORT_ID:-}" || -z "${REALITY_PRIVATE_KEY:-}" || -z "${REALITY_PUBLIC_KEY:-}" ]]; then
    short_id="$(generate_short_id)"
    keypair="$(generate_reality_keypair)"
    private_key="${keypair%;*}"
    public_key="${keypair#*;}"
  else
    short_id="${SHORT_ID}"
    private_key="${REALITY_PRIVATE_KEY}"
    public_key="${REALITY_PUBLIC_KEY}"
  fi

  if [[ "${FORCE_REGENERATE}" == "1" || -z "${SUBSCRIPTION_TOKEN:-}" || -z "${SUBSCRIPTION_PATH:-}" ]]; then
    subscription_token="$(generate_token 20)"
    subscription_path="${subscription_token}/subscription.yaml"
  else
    subscription_token="${SUBSCRIPTION_TOKEN}"
    subscription_path="${SUBSCRIPTION_PATH}"
  fi

  build_assets \
    "${server_ip}" \
    "${SERVER_PORT}" \
    "${SUBSCRIPTION_PORT}" \
    "${NODE_NAME}" \
    "${uuid}" \
    "${public_key}" \
    "${private_key}" \
    "${short_id}" \
    "${MASK_HOST}" \
    "${CLIENT_FINGERPRINT}" \
    "${subscription_token}" \
    "${subscription_path}"

  systemctl restart xray
  systemctl enable xray
  setup_subscription_service "${SUBSCRIPTION_PORT}"

  if [[ "${ENABLE_UFW}" == "1" ]]; then
    configure_firewall "${SERVER_PORT}" "${SUBSCRIPTION_PORT}"
  fi

  if [[ "${ENABLE_BBR}" == "1" ]]; then
    enable_bbr
  fi

  cat <<EOF
Install finished.

Local Clash Verge file:
  ${OUTPUT_DIR}/clash-verge.yaml

Online subscription URL:
  http://${server_ip}:${SUBSCRIPTION_PORT}/${subscription_path}

State file:
  ${STATE_FILE}
EOF
}

uninstall_all() {
  require_root
  remove_subscription_service
  systemctl disable --now xray || true
  rm -rf "${STATE_DIR}" "${OUTPUT_DIR}"
  rm -f "${XRAY_CONFIG_FILE}"
  log "removed clash reality artifacts"
  log "xray binary/package was left in place for safety"
}

case "${ACTION}" in
  install|reset)
    install_or_reset
    ;;
  uninstall)
    uninstall_all
    ;;
  -h|--help|help)
    usage
    ;;
  *)
    usage
    exit 1
    ;;
esac
