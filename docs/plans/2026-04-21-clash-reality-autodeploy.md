# Clash Reality Auto Deploy Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Build a one-command Ubuntu 22 deployment script that installs an Xray `VLESS + TCP + REALITY` node and emits Clash Verge-compatible local and hosted YAML configs.

**Architecture:** The repository will contain a single installer entrypoint plus a small shell library for deterministic metadata generation and config rendering. Tests will target pure shell helpers so we can do red-green cycles locally without needing a live VPS.

**Tech Stack:** Bash, systemd, curl, openssl, Python 3 HTTP server, Xray core

---

### Task 1: Scaffold repository files

**Files:**
- Create: `/Users/long/clash-build/README.md`
- Create: `/Users/long/clash-build/install.sh`
- Create: `/Users/long/clash-build/lib/clash_reality.sh`
- Create: `/Users/long/clash-build/tests/test_clash_reality.sh`

**Step 1: Write the failing test**

Create `tests/test_clash_reality.sh` with checks for:
- random token generation length
- short ID generation format
- generated Clash YAML contains required keys

**Step 2: Run test to verify it fails**

Run: `bash /Users/long/clash-build/tests/test_clash_reality.sh`
Expected: FAIL because `lib/clash_reality.sh` functions do not exist yet

**Step 3: Write minimal implementation**

Add helper functions in `lib/clash_reality.sh` and a placeholder `install.sh` that sources them.

**Step 4: Run test to verify it passes**

Run: `bash /Users/long/clash-build/tests/test_clash_reality.sh`
Expected: PASS

**Step 5: Commit**

Git metadata is not available in this workspace, so skip commit.

### Task 2: Implement deployment flow

**Files:**
- Modify: `/Users/long/clash-build/install.sh`
- Modify: `/Users/long/clash-build/lib/clash_reality.sh`

**Step 1: Write the failing test**

Extend the test to assert:
- metadata file rendering contains expected keys
- server config rendering includes UUID, private key, public destination, and short ID

**Step 2: Run test to verify it fails**

Run: `bash /Users/long/clash-build/tests/test_clash_reality.sh`
Expected: FAIL because render functions are missing or incomplete

**Step 3: Write minimal implementation**

Implement:
- OS/root checks
- package install helpers
- Xray install and service setup
- metadata persistence
- config rendering
- subscription HTTP service setup

**Step 4: Run test to verify it passes**

Run: `bash /Users/long/clash-build/tests/test_clash_reality.sh`
Expected: PASS

**Step 5: Commit**

Git metadata is not available in this workspace, so skip commit.

### Task 3: Document operation

**Files:**
- Modify: `/Users/long/clash-build/README.md`

**Step 1: Write the failing test**

There is no practical automated doc test for this repository. Treat `README.md` completeness as the acceptance target.

**Step 2: Run test to verify it fails**

Manual gap: README does not yet explain install, reset, uninstall, and output paths.

**Step 3: Write minimal implementation**

Document:
- one-command install
- optional environment flags
- generated files
- service management
- reset and uninstall usage

**Step 4: Run test to verify it passes**

Run:
- `bash -n /Users/long/clash-build/install.sh`
- `bash /Users/long/clash-build/tests/test_clash_reality.sh`
Expected: both succeed

**Step 5: Commit**

Git metadata is not available in this workspace, so skip commit.

### Task 4: Verify end-to-end repository state

**Files:**
- Verify only

**Step 1: Run final verification**

Run:
- `bash -n /Users/long/clash-build/install.sh`
- `bash -n /Users/long/clash-build/lib/clash_reality.sh`
- `bash /Users/long/clash-build/tests/test_clash_reality.sh`

**Step 2: Inspect generated outputs**

Confirm the renderer produces:
- Clash YAML
- subscription YAML
- Xray config JSON

**Step 3: Report limitations**

Call out that live VPS deployment still needs to be exercised on Ubuntu 22 because this workspace is macOS.
