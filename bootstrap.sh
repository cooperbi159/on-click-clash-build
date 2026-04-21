#!/usr/bin/env bash

set -euo pipefail

REPO_URL="${CLASH_BUILD_REPO_URL:-https://github.com/cooperbi159/on-click-clash-build.git}"
REPO_REF="${CLASH_BUILD_REPO_REF:-main}"
INSTALL_DIR="${CLASH_BUILD_INSTALL_DIR:-/opt/clash-build}"

log() {
  printf '[bootstrap] %s\n' "$*"
}

fail() {
  printf '[bootstrap] ERROR: %s\n' "$*" >&2
  exit 1
}

require_root() {
  if [[ "${EUID}" -ne 0 ]]; then
    fail "please run as root"
  fi
}

install_bootstrap_packages() {
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -y
  apt-get install -y git curl ca-certificates
}

sync_repo() {
  if [[ -d "${INSTALL_DIR}/.git" ]]; then
    log "updating existing repository in ${INSTALL_DIR}"
    git -C "${INSTALL_DIR}" fetch --all --tags
    git -C "${INSTALL_DIR}" checkout "${REPO_REF}"
    git -C "${INSTALL_DIR}" reset --hard "origin/${REPO_REF}"
    return
  fi

  log "cloning ${REPO_URL} into ${INSTALL_DIR}"
  rm -rf "${INSTALL_DIR}"
  git clone --depth 1 --branch "${REPO_REF}" "${REPO_URL}" "${INSTALL_DIR}"
}

run_installer() {
  local action="${1:-install}"
  shift || true

  if [[ ! -f "${INSTALL_DIR}/install.sh" ]]; then
    fail "install.sh not found under ${INSTALL_DIR}"
  fi

  cd "${INSTALL_DIR}"
  bash "${INSTALL_DIR}/install.sh" "${action}" "$@"
}

usage() {
  cat <<'EOF'
Usage:
  sudo CLASH_BUILD_REPO_URL=<git repo> bash bootstrap.sh [install|reset|uninstall]

Optional environment variables:
  CLASH_BUILD_REPO_URL   Git repository URL containing this project
  CLASH_BUILD_REPO_REF   Branch or tag to checkout, default main
  CLASH_BUILD_INSTALL_DIR Directory to clone into, default /opt/clash-build

All environment variables accepted by install.sh can be passed through directly.
EOF
}

main() {
  local action="${1:-install}"
  case "${action}" in
    install|reset|uninstall)
      ;;
    -h|--help|help)
      usage
      exit 0
      ;;
    *)
      fail "unsupported action: ${action}"
      ;;
  esac

  require_root
  install_bootstrap_packages
  sync_repo
  run_installer "$@"
}

main "$@"
