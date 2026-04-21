#!/usr/bin/env bash

set -euo pipefail

STATE_DIR="/etc/clash-reality"
STATE_FILE="${STATE_DIR}/metadata.env"
OUTPUT_DIR="/opt/clash-reality/output"
XRAY_CONFIG_DIR="/usr/local/etc/xray"
XRAY_CONFIG_FILE="${XRAY_CONFIG_DIR}/config.json"
SUBSCRIPTION_SERVICE="/etc/systemd/system/clash-reality-subscription.service"
XRAY_RUNTIME_USER="${XRAY_RUNTIME_USER:-nobody}"
XRAY_RUNTIME_GROUP="${XRAY_RUNTIME_GROUP:-nogroup}"

log() {
  printf '[clash-reality] %s\n' "$*"
}

fail() {
  printf '[clash-reality] ERROR: %s\n' "$*" >&2
  exit 1
}

require_root() {
  if [[ "${EUID}" -ne 0 ]]; then
    fail "please run as root"
  fi
}

require_ubuntu_22() {
  if [[ ! -r /etc/os-release ]]; then
    fail "/etc/os-release not found"
  fi

  # shellcheck disable=SC1091
  source /etc/os-release

  if [[ "${ID:-}" != "ubuntu" || "${VERSION_ID:-}" != "22.04" ]]; then
    fail "this script currently supports Ubuntu 22.04 only"
  fi
}

generate_token() {
  local length="${1:-16}"
  openssl rand -hex "${length}" | tr -d '\n' | cut -c1-"${length}"
}

generate_short_id() {
  openssl rand -hex 8
}

generate_uuid() {
  if [[ -r /proc/sys/kernel/random/uuid ]]; then
    cat /proc/sys/kernel/random/uuid
    return
  fi

  uuidgen
}

detect_public_ip() {
  local ip=""

  for endpoint in \
    "https://api.ipify.org" \
    "https://ipv4.icanhazip.com" \
    "https://ip.sb"
  do
    ip="$(curl -4fsSL --max-time 10 "${endpoint}" 2>/dev/null | tr -d '[:space:]')" || true
    if [[ "${ip}" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
      printf '%s\n' "${ip}"
      return
    fi
  done

  return 1
}

install_packages() {
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -y
  apt-get install -y curl unzip openssl python3 ca-certificates
}

install_xray_core() {
  local version="${1:-latest}"

  if command -v xray >/dev/null 2>&1 && [[ "${version}" == "latest" ]]; then
    log "xray already installed, keeping current binary"
    return
  fi

  log "installing xray-core (${version})"
  bash -c "$(curl -fsSL https://raw.githubusercontent.com/XTLS/Xray-install/main/install-release.sh)" \
    @ install ${version/latest/}
}

generate_reality_keypair() {
  local output

  output="$(xray x25519)"
  parse_reality_keypair_output "${output}"
}

parse_reality_keypair_output() {
  local output="$1"
  local private_key public_key

  private_key="$(printf '%s\n' "${output}" | awk -F': ' '/^PrivateKey:/ {print $2}')"
  public_key="$(printf '%s\n' "${output}" | awk -F': ' '/^Password \(PublicKey\):/ {print $2}')"

  if [[ -z "${private_key}" || -z "${public_key}" ]]; then
    fail "failed to generate reality keypair"
  fi

  printf '%s;%s\n' "${private_key}" "${public_key}"
}

render_metadata_env() {
  local server_ip="$1"
  local server_port="$2"
  local subscription_port="$3"
  local subscription_token="$4"
  local subscription_path="$5"
  local uuid="$6"
  local public_key="$7"
  local private_key="$8"
  local short_id="$9"
  local mask_host="${10}"
  local fingerprint="${11}"

  cat <<EOF
SERVER_IP=${server_ip}
SERVER_PORT=${server_port}
SUBSCRIPTION_PORT=${subscription_port}
SUBSCRIPTION_TOKEN=${subscription_token}
SUBSCRIPTION_PATH=${subscription_path}
UUID=${uuid}
REALITY_PUBLIC_KEY=${public_key}
REALITY_PRIVATE_KEY=${private_key}
SHORT_ID=${short_id}
MASK_HOST=${mask_host}
CLIENT_FINGERPRINT=${fingerprint}
OUTPUT_DIR=${OUTPUT_DIR}
XRAY_CONFIG_FILE=${XRAY_CONFIG_FILE}
EOF
}

render_xray_config() {
  local server_port="$1"
  local uuid="$2"
  local private_key="$3"
  local short_id="$4"
  local mask_host="$5"

  cat <<EOF
{
  "log": {
    "loglevel": "warning"
  },
  "inbounds": [
    {
      "listen": "0.0.0.0",
      "port": ${server_port},
      "protocol": "vless",
      "settings": {
        "clients": [
          {
            "id": "${uuid}",
            "flow": "xtls-rprx-vision"
          }
        ],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "show": false,
          "dest": "${mask_host}:443",
          "xver": 0,
          "serverNames": [
            "${mask_host}"
          ],
          "privateKey": "${private_key}",
          "shortIds": [
            "${short_id}"
          ]
        }
      },
      "sniffing": {
        "enabled": true,
        "destOverride": [
          "http",
          "tls",
          "quic"
        ]
      }
    }
  ],
  "outbounds": [
    {
      "protocol": "freedom",
      "tag": "direct"
    }
  ]
}
EOF
}

render_clash_yaml() {
  local node_name="$1"
  local server_ip="$2"
  local server_port="$3"
  local uuid="$4"
  local mask_host="$5"
  local public_key="$6"
  local short_id="$7"
  local fingerprint="$8"

  cat <<EOF
mode: rule
log-level: warning
ipv6: false
proxies:
  - name: ${node_name}
    type: vless
    server: ${server_ip}
    port: ${server_port}
    uuid: ${uuid}
    flow: xtls-rprx-vision
    network: tcp
    tls: true
    udp: true
    servername: ${mask_host}
    client-fingerprint: ${fingerprint}
    reality-opts:
      public-key: ${public_key}
      short-id: ${short_id}
proxy-groups:
  - name: Proxy
    type: select
    proxies:
      - ${node_name}
      - DIRECT
rules:
  - DOMAIN-SUFFIX,cn,DIRECT
  - GEOIP,CN,DIRECT
  - MATCH,Proxy
EOF
}

write_file() {
  local target="$1"
  local content="$2"
  local mode="${3:-600}"

  install -d "$(dirname "${target}")"
  printf '%s\n' "${content}" > "${target}"
  chmod "${mode}" "${target}"
}

write_file_as_user() {
  local target="$1"
  local content="$2"
  local owner="$3"
  local group="$4"
  local mode="${5:-640}"

  install -d "$(dirname "${target}")"
  printf '%s\n' "${content}" > "${target}"
  chown "${owner}:${group}" "${target}"
  chmod "${mode}" "${target}"
}

enable_bbr() {
  if sysctl net.ipv4.tcp_congestion_control 2>/dev/null | grep -q 'bbr'; then
    log "bbr already enabled"
    return
  fi

  cat >/etc/sysctl.d/99-clash-reality-bbr.conf <<'EOF'
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
EOF
  sysctl --system >/dev/null
}

configure_firewall() {
  local server_port="$1"
  local subscription_port="$2"

  if ! command -v ufw >/dev/null 2>&1; then
    apt-get install -y ufw
  fi

  ufw allow "${server_port}/tcp"
  ufw allow "${subscription_port}/tcp"
}

setup_subscription_service() {
  local port="$1"
  cat >"${SUBSCRIPTION_SERVICE}" <<EOF
[Unit]
Description=Clash Reality Subscription Server
After=network.target

[Service]
Type=simple
User=${XRAY_RUNTIME_USER}
Group=${XRAY_RUNTIME_GROUP}
WorkingDirectory=${OUTPUT_DIR}
ExecStart=/usr/bin/env python3 -m http.server ${port} --bind 0.0.0.0 --directory ${OUTPUT_DIR}
Restart=always
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=${OUTPUT_DIR}

[Install]
WantedBy=multi-user.target
EOF

  systemctl daemon-reload
  systemctl enable --now clash-reality-subscription.service
}

remove_subscription_service() {
  if systemctl list-unit-files | grep -q '^clash-reality-subscription.service'; then
    systemctl disable --now clash-reality-subscription.service || true
  fi
  rm -f "${SUBSCRIPTION_SERVICE}"
  systemctl daemon-reload
}

persist_metadata() {
  local content="$1"
  install -d -m 700 "${STATE_DIR}"
  printf '%s\n' "${content}" > "${STATE_FILE}"
  chmod 600 "${STATE_FILE}"
}

load_metadata() {
  if [[ -f "${STATE_FILE}" ]]; then
    # shellcheck disable=SC1090
    source "${STATE_FILE}"
  fi
}

verify_xray_config() {
  xray run -test -config "${XRAY_CONFIG_FILE}"
}
