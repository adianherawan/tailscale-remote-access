# Development validation report

Date: 2026-12-28

## Completed

- Audited the installed `tailscale_adb` v1.3.0 source and live configuration supplied from the target phone.
- Confirmed the existing ADB listener on TCP 5555 and auxiliary adbd listener on TCP 40133.
- Confirmed IPv4 and IPv6 INPUT rules route TCP 5555 to `TS_ADB` / `TS_ADB6` and DROP TCP 40133.
- Confirmed `TS_ADB` / `TS_ADB6` allow Tailscale source prefixes over `tun+` / `tailscale+`, with configured loopback allowance.
- Created the v2.0.0-dev.3 source layout, separated SSH firewall chains, root-owned DE state layout, Dropbear supervisor, CE-unlock port handoff, WebUI, and pinned Android ARM64 build pipeline.
- `dash -n` passed for all POSIX shell scripts.
- `bash -n` passed for build scripts.
- `python -m json.tool` passed for `update.json`.
- YAML parsing passed for the GitHub Actions workflow.
- `node --check` passed for the embedded WebUI JavaScript.
- Added BFU-only port handoff: Dropbear monitor checks `sys.user.0.ce_available=true` every second while the child is running, then stops and releases port 8022 for the existing Termux OpenSSH daemon.
- Added a narrowly scoped upstream Dropbear patch that validates `/data/adb` and the protected authorized-key descendants, while avoiding Android's group-writable `/data` parent.
- Added an SSH/ADB port-collision guard in the SSH controller and WebUI.

## Not yet completed / not claimed

- Dropbear has not yet been cross-compiled in this environment; no ARM64 executables are included in this source bundle.
- The Android authorized-key permission patch has been authored but still needs to be applied by the build workflow and validated against the pinned upstream source in CI.
- GitHub Actions workflow has not yet run.
- The source bundle has not been installed on the phone.
- MidoriSU service timing, root account lookup, SELinux permissions, actual BFU access, network binding and CE-unlock handoff have not been device-tested.
- The module ZIP is therefore not available and this development source bundle must not be flashed.
