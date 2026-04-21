# Clash Reality Auto Deploy Design

**Background**

The project delivers a single-command deployment flow for an Ubuntu 22 VPS that installs an Xray `VLESS + TCP + REALITY` node and produces assets that Clash Verge can use directly.

**Goals**

- Install and configure a working Xray Reality server on Ubuntu 22.
- Generate both a local Clash Verge YAML file and an online subscription YAML endpoint.
- Make the deployment repeatable after a VPS reinstall.
- Keep the default path minimal and stable while exposing a few optional switches.

**Non-Goals**

- Multi-user panel management.
- Domain-based TLS termination in the first version.
- Multi-protocol deployment in the first version.

**Recommended Approach**

Use a native shell deployment script with `systemd` units and a lightweight HTTP file server for subscription delivery. This keeps the install chain short and works well for bare Ubuntu 22 systems.

**Architecture**

- `install.sh` is the single entrypoint.
- The installer downloads and installs `xray-core`.
- The installer generates server credentials and runtime metadata:
  - UUID
  - Reality private/public key pair
  - short ID
  - subscription token/path
- The installer writes:
  - Xray server config
  - local Clash Verge config
  - hosted subscription YAML
  - state env file for future re-runs
- A `systemd` service runs Xray.
- A second `systemd` service runs `python3 -m http.server` to expose the generated subscription directory over HTTP.

**Filesystem Layout**

- `/etc/clash-reality/metadata.env`
- `/usr/local/etc/xray/config.json`
- `/opt/clash-reality/output/clash-verge.yaml`
- `/opt/clash-reality/output/subscription.yaml`
- `/etc/systemd/system/clash-reality-subscription.service`

**Data Flow**

1. User runs `install.sh`.
2. Script installs dependencies and Xray.
3. Script detects public IP or uses an override.
4. Script generates metadata and writes server config.
5. Script starts or restarts Xray.
6. Script generates client YAML artifacts.
7. Script starts the subscription HTTP service.
8. Script prints the local file path and subscription URL.

**Operational Modes**

- Default install or repair.
- Optional BBR enablement.
- Optional force regeneration of credentials.
- Optional Xray update.
- Uninstall mode.

**Error Handling**

- Abort on missing root privileges.
- Abort on unsupported OS version.
- Abort when public IP cannot be resolved and no override is provided.
- Validate generated files before enabling services.

**Security Notes**

- Subscription path is randomized to reduce trivial scraping.
- State file permissions should be restricted.
- Only the necessary service and subscription ports should be opened.
- No management panel or web UI is exposed.

**Testing Strategy**

- Add shell tests for metadata generation and template rendering helpers.
- Run syntax checks with `bash -n`.
- Run helper tests locally in this repository.
- Manual deployment verification remains necessary for live VPS behavior.

**Implementation Notes**

- The repository currently has no git metadata, so this design doc cannot be committed from this workspace.
- The first version will prioritize idempotent reruns over advanced migration logic.
