# Clash Reality + Hysteria2 Auto Deploy

One-command deployment for an Ubuntu 22 VPS that keeps `Xray VLESS + TCP + REALITY` and adds the official `Hysteria2` server in parallel, then produces Clash Verge-ready client configs.

## What it does

- Installs required packages on Ubuntu 22.04
- Installs `xray-core`
- Installs the official `hysteria2` server
- Generates:
  - UUID
  - Reality public/private key pair
  - short ID
  - Hysteria2 password
  - subscription token and URL path
- Writes a server config for Xray
- Writes a server config for Hysteria2
- Writes a local Clash Verge YAML file
- Hosts an online subscription YAML file with a `systemd`-managed Python HTTP server
- Uses a simple default rule set: China domains and `GEOIP,CN` go `DIRECT`, everything else goes `Proxy`

## Quick start

Upload this repository to your VPS, then run:

```bash
cd /path/to/clash-build
sudo bash install.sh
```

After install, the script prints:

- local config path: `/opt/clash-reality/output/clash-verge.yaml`
- online subscription URL: `http://<your-vps-ip>:9090/<random-token>/subscription.yaml`
- Hysteria2 UDP endpoint: `udp://<your-vps-ip>:443`

## One-line reinstall flow

The recommended long-term flow is:

1. Push this repository to your own GitHub or Gitee repository
2. Keep `bootstrap.sh` available as a raw file
3. On a fresh Ubuntu 22 VPS, run one command

Example after you host the repository:

```bash
curl -fsSL https://raw.githubusercontent.com/cooperbi159/on-click-clash-build/main/bootstrap.sh -o /tmp/clash-bootstrap.sh && sudo CLASH_BUILD_REPO_URL=https://github.com/cooperbi159/on-click-clash-build.git bash /tmp/clash-bootstrap.sh
```

If you want to reinstall and rotate credentials in one go:

```bash
curl -fsSL https://raw.githubusercontent.com/cooperbi159/on-click-clash-build/main/bootstrap.sh -o /tmp/clash-bootstrap.sh && sudo CLASH_BUILD_REPO_URL=https://github.com/cooperbi159/on-click-clash-build.git FORCE_REGENERATE=1 bash /tmp/clash-bootstrap.sh reset
```

## Common usage

Install with defaults:

```bash
sudo bash install.sh
```

Install with custom ports:

```bash
sudo SERVER_PORT=443 SUBSCRIPTION_PORT=9090 bash install.sh
```

Force-regenerate node credentials:

```bash
sudo FORCE_REGENERATE=1 bash install.sh reset
```

Provide a fixed public IP manually:

```bash
sudo PUBLIC_IP=1.2.3.4 bash install.sh
```

Enable optional BBR:

```bash
sudo ENABLE_BBR=1 bash install.sh
```

Uninstall generated artifacts:

```bash
sudo bash install.sh uninstall
```

Run through bootstrap:

```bash
sudo CLASH_BUILD_REPO_URL=https://github.com/cooperbi159/on-click-clash-build.git bash bootstrap.sh
```

## Environment variables

- `SERVER_PORT`: Xray inbound port, default `443`
- `HYSTERIA_PORT`: Hysteria2 UDP listen port, default `443`
- `SUBSCRIPTION_PORT`: HTTP subscription port, default `9090`
- `NODE_NAME`: proxy name in generated Clash YAML, default `Reality-VPS`
- `HYSTERIA_NODE_NAME`: Hysteria2 proxy name in generated Clash YAML, default `Hysteria2-VPS`
- `MASK_HOST`: Reality camouflage destination, default `www.cloudflare.com`
- `CLIENT_FINGERPRINT`: default `chrome`
- `HYSTERIA_PASSWORD_OVERRIDE`: set a fixed Hysteria2 password
- `HYSTERIA_MASQUERADE_URL`: Hysteria2 masquerade target, default `https://www.cloudflare.com/`
- `PUBLIC_IP`: override auto-detected public IPv4
- `UUID_OVERRIDE`: set a fixed client UUID
- `FORCE_REGENERATE=1`: rotate UUID, keys, short ID, and subscription path
- `ENABLE_BBR=1`: enable BBR kernel tuning
- `ENABLE_UFW=1`: allow Xray and subscription ports through UFW
- `XRAY_VERSION`: pass a specific Xray version instead of `latest`

## Generated files

- State file: `/etc/clash-reality/metadata.env`
- Xray config: `/usr/local/etc/xray/config.json`
- Hysteria2 config: `/etc/hysteria/config.yaml`
- Local Clash config: `/opt/clash-reality/output/clash-verge.yaml`
- Hosted subscription file: `/opt/clash-reality/output/<token>/subscription.yaml`
- Subscription service unit: `/etc/systemd/system/clash-reality-subscription.service`
- Bootstrap entrypoint: `bootstrap.sh`

## Services

Check service status:

```bash
sudo systemctl status xray
sudo systemctl status hysteria-server
sudo systemctl status clash-reality-subscription.service
```

Restart services:

```bash
sudo systemctl restart xray
sudo systemctl restart hysteria-server
sudo systemctl restart clash-reality-subscription.service
```

## Notes

- This repository can validate shell rendering logic locally, but live deployment must be tested on an actual Ubuntu 22 VPS.
- The Hysteria2 profile currently uses a self-signed certificate with `skip-cert-verify: true` because this workflow is IP-based. If you later add a domain, replace it with a proper certificate.
- The online subscription in this first version is plain HTTP on an IP and port. You can later move the same output behind a domain or reverse proxy if needed.
