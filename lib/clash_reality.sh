#!/usr/bin/env bash

set -euo pipefail

STATE_DIR="/etc/clash-reality"
STATE_FILE="${STATE_DIR}/metadata.env"
OUTPUT_DIR="/opt/clash-reality/output"
XRAY_CONFIG_DIR="/usr/local/etc/xray"
XRAY_CONFIG_FILE="${XRAY_CONFIG_DIR}/config.json"
SUBSCRIPTION_SERVICE="/etc/systemd/system/clash-reality-subscription.service"
HYSTERIA_CONFIG_DIR="/etc/hysteria"
HYSTERIA_CONFIG_FILE="${HYSTERIA_CONFIG_DIR}/config.yaml"
HYSTERIA_CERT_DIR="${HYSTERIA_CONFIG_DIR}/certs"
HYSTERIA_CERT_FILE="${HYSTERIA_CERT_DIR}/server.crt"
HYSTERIA_KEY_FILE="${HYSTERIA_CERT_DIR}/server.key"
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

install_hysteria2_server() {
  if command -v hysteria >/dev/null 2>&1; then
    log "hysteria already installed, keeping current binary"
    return
  fi

  log "installing official hysteria2 server"
  HYSTERIA_USER=root bash <(curl -fsSL https://get.hy2.sh/)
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
  local hysteria_port="${12:-}"
  local hysteria_password="${13:-}"
  local hysteria_node_name="${14:-}"
  local hysteria_masquerade_url="${15:-}"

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
HYSTERIA_PORT=${hysteria_port}
HYSTERIA_PASSWORD=${hysteria_password}
HYSTERIA_NODE_NAME=${hysteria_node_name}
HYSTERIA_MASQUERADE_URL=${hysteria_masquerade_url}
OUTPUT_DIR=${OUTPUT_DIR}
XRAY_CONFIG_FILE=${XRAY_CONFIG_FILE}
HYSTERIA_CONFIG_FILE=${HYSTERIA_CONFIG_FILE}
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

render_hysteria2_yaml() {
  local node_name="$1"
  local server_ip="$2"
  local hysteria_port="$3"
  local hysteria_password="$4"

  cat <<EOF
  - name: ${node_name}
    type: hysteria2
    server: ${server_ip}
    port: ${hysteria_port}
    password: ${hysteria_password}
    sni: ${server_ip}
    skip-cert-verify: true
    alpn:
      - h3
EOF
}

render_combined_clash_yaml() {
  local reality_node_name="$1"
  local hysteria_node_name="$2"
  local server_ip="$3"
  local server_port="$4"
  local uuid="$5"
  local mask_host="$6"
  local public_key="$7"
  local short_id="$8"
  local fingerprint="$9"
  local hysteria_port="${10}"
  local hysteria_password="${11}"
  cat <<EOF
mode: rule
log-level: warning
ipv6: false
proxies:
  - name: ${reality_node_name}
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
$(render_hysteria2_yaml "${hysteria_node_name}" "${server_ip}" "${hysteria_port}" "${hysteria_password}")
proxy-groups:
  - name: Proxy
    type: select
    proxies:
      - ${reality_node_name}
      - ${hysteria_node_name}
      - DIRECT
rules:
  - DOMAIN-SUFFIX,cn,DIRECT
  - GEOIP,CN,DIRECT
  - MATCH,Proxy
EOF
}

render_hysteria2_server_config() {
  local hysteria_port="$1"
  local cert_file="$2"
  local key_file="$3"
  local hysteria_password="$4"
  local masquerade_url="$5"

  cat <<EOF
listen: :${hysteria_port}
tls:
  cert: ${cert_file}
  key: ${key_file}
auth:
  type: password
  password: ${hysteria_password}
masquerade:
  type: proxy
  proxy:
    url: ${masquerade_url}
    rewriteHost: true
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
  local hysteria_port="$3"

  if ! command -v ufw >/dev/null 2>&1; then
    apt-get install -y ufw
  fi

  ufw allow "${server_port}/tcp"
  ufw allow "${subscription_port}/tcp"
  ufw allow "${hysteria_port}/udp"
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

generate_hysteria_self_signed_cert() {
  local server_ip="$1"
  install -d -m 700 "${HYSTERIA_CERT_DIR}"
  openssl req -x509 -nodes -newkey rsa:2048 \
    -keyout "${HYSTERIA_KEY_FILE}" \
    -out "${HYSTERIA_CERT_FILE}" \
    -sha256 -days 3650 \
    -subj "/CN=${server_ip}" \
    -addext "subjectAltName = IP:${server_ip}" >/dev/null 2>&1
  chmod 600 "${HYSTERIA_KEY_FILE}"
  chmod 644 "${HYSTERIA_CERT_FILE}"
}

write_hysteria_config() {
  local content="$1"
  write_file "${HYSTERIA_CONFIG_FILE}" "${content}" 600
}
