# Changelog

## v2.0.0-dev.3
- Reject an SSH port that conflicts with the configured ADB TCP port, both in the controller and WebUI.
- Update WebUI version label to v2.0.0-dev.3.


## v2.0.0-dev.2
- Fix BFU-only handoff: monitor CE-unlock state while Dropbear is running and stop the listener promptly so Termux/OpenSSH can reclaim TCP 8022.
- Patch pinned Dropbear public-key path validation for Android's shared `/data` permissions while continuing to verify `/data/adb` and all protected descendants.
- Fetch the pinned upstream Dropbear release tag and verify its commit before applying the Android patch.


## v2.0.0-dev.1 (unreleased)
- Development scaffold combining the installed Tailscale ADB Guard v1.3.0 behaviour with a new Dropbear SSH BFU supervisor.
- Preserves module id `tailscale_adb` and existing `/data/adb/tailscale_adb/config.conf` settings.
- Adds isolated `TS_SSH` / `TS_SSH6` firewall chains and Tailscale-address-only listener binding for SSH TCP 8022.
- Adds Ed25519 public-key-only SSH, with password authentication and TCP forwarding disabled.
- Tightens state-file permissions and limits ADB loopback acceptance to `lo`.
- Not yet device-tested on MidoriSU; do not flash this development build.

## Upstream ADB Guard history

### v1.3.0
- Preserves the upstream adbd `tcp:0,tcp:<port>` strategy to suppress mDNS / AdbMulticastLock.
- Preserves ephemeral adbd socket blocking.

### v1.2.0
- Universal release for KernelSU, KernelSU Next, Magisk, and APatch.
- Added IPv4/IPv6 Tailscale firewall chains and the bilingual WebUI.
