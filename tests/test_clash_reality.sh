#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "${ROOT_DIR}/lib/clash_reality.sh"

if [[ ! -f "${ROOT_DIR}/bootstrap.sh" ]]; then
  fail "bootstrap.sh missing"
fi

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

assert_eq() {
  local actual="$1"
  local expected="$2"
  local label="$3"
  if [[ "${actual}" != "${expected}" ]]; then
    fail "${label}: expected '${expected}', got '${actual}'"
  fi
}

assert_contains() {
  local haystack="$1"
  local needle="$2"
  local label="$3"
  if [[ "${haystack}" != *"${needle}"* ]]; then
    fail "${label}: missing '${needle}'"
  fi
}

keypair_line="$(parse_reality_keypair_output $'PrivateKey: PRIVATE123\nPassword (PublicKey): PUBLIC456\nHash32: HASH789')"
assert_eq "${keypair_line}" "PRIVATE123;PUBLIC456" "parse x25519 output"

token="$(generate_token 16)"
assert_eq "${#token}" "16" "token length"

short_id="$(generate_short_id)"
if [[ ! "${short_id}" =~ ^[0-9a-f]{16}$ ]]; then
  fail "short id format invalid: ${short_id}"
fi

yaml="$(render_clash_yaml "demo" "1.2.3.4" "443" "11111111-1111-1111-1111-111111111111" "www.cloudflare.com" "PUBKEY" "deadbeef" "chrome")"
assert_contains "${yaml}" "type: vless" "yaml proxy type"
assert_contains "${yaml}" "server: 1.2.3.4" "yaml server"
assert_contains "${yaml}" "flow: xtls-rprx-vision" "yaml vision flow"
assert_contains "${yaml}" "client-fingerprint: chrome" "yaml client fingerprint"
assert_contains "${yaml}" "public-key: PUBKEY" "yaml public key"
assert_contains "${yaml}" "short-id: deadbeef" "yaml short id"
assert_contains "${yaml}" "  - DOMAIN-SUFFIX,cn,DIRECT" "yaml cn direct rule"
assert_contains "${yaml}" "  - GEOIP,CN,DIRECT" "yaml geoip cn direct rule"
assert_contains "${yaml}" "  - MATCH,Proxy" "yaml final proxy rule"
if [[ "${yaml}" == *"packet-encoding:"* ]]; then
  fail "yaml should stay minimal: packet-encoding present"
fi
if [[ "${yaml}" == *"alpn:"* ]]; then
  fail "yaml should stay minimal: alpn present"
fi
if [[ "${yaml}" == *"fingerprint:"* && "${yaml}" != *"client-fingerprint:"* ]]; then
  fail "yaml should not contain extra fingerprint key"
fi
if [[ "${yaml}" == *"DIRECT"* && "${yaml}" != *"      - DIRECT"* && "${yaml}" != *"  - DOMAIN-SUFFIX,cn,DIRECT"* && "${yaml}" != *"  - GEOIP,CN,DIRECT"* ]]; then
  fail "yaml should only include direct in proxy group and direct rules"
fi

combined_yaml="$(render_combined_clash_yaml "demo" "hy2-demo" "1.2.3.4" "443" "11111111-1111-1111-1111-111111111111" "www.cloudflare.com" "PUBKEY" "deadbeef" "chrome" "5443" "hy2-password")"
assert_contains "${combined_yaml}" "type: vless" "combined yaml reality proxy"
assert_contains "${combined_yaml}" "type: hysteria2" "combined yaml hy2 proxy"
assert_contains "${combined_yaml}" "password: hy2-password" "combined yaml hy2 password"
assert_contains "${combined_yaml}" "skip-cert-verify: true" "combined yaml hy2 insecure tls"
assert_contains "${combined_yaml}" "port: 5443" "combined yaml hy2 port"

hy2_config="$(render_hysteria2_server_config "5443" "/etc/hysteria/server.crt" "/etc/hysteria/server.key" "hy2-password" "https://www.cloudflare.com/")"
assert_contains "${hy2_config}" "listen: :5443" "hy2 listen port"
assert_contains "${hy2_config}" "password: hy2-password" "hy2 auth password"
assert_contains "${hy2_config}" "cert: /etc/hysteria/server.crt" "hy2 cert path"
assert_contains "${hy2_config}" "key: /etc/hysteria/server.key" "hy2 key path"
assert_contains "${hy2_config}" "url: https://www.cloudflare.com/" "hy2 masquerade url"

metadata="$(render_metadata_env "1.2.3.4" "443" "9090" "demo-token" "sub/demo.yaml" "11111111-1111-1111-1111-111111111111" "PUBKEY" "PRIVKEY" "deadbeef" "www.cloudflare.com" "chrome")"
assert_contains "${metadata}" "SERVER_IP=1.2.3.4" "metadata ip"
assert_contains "${metadata}" "SUBSCRIPTION_PATH=sub/demo.yaml" "metadata subscription path"
assert_contains "${metadata}" "REALITY_PRIVATE_KEY=PRIVKEY" "metadata private key"

config="$(render_xray_config "443" "11111111-1111-1111-1111-111111111111" "PRIVKEY" "deadbeef" "www.cloudflare.com")"
assert_contains "${config}" "\"protocol\": \"vless\"" "xray protocol"
assert_contains "${config}" "\"flow\": \"xtls-rprx-vision\"" "xray vision flow"
assert_contains "${config}" "\"privateKey\": \"PRIVKEY\"" "xray private key"
assert_contains "${config}" "\"shortIds\": [" "xray short ids"
assert_contains "${config}" "\"serverNames\": [" "xray server names"

echo "PASS"
