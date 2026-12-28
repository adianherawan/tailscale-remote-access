# Tailscale Remote Access

Unified KernelSU-compatible module combining the ADB Guard code from [`maventra-dev/tailscale-adb`](https://github.com/maventra-dev/tailscale-adb) v1.3.0 with a separate Dropbear SSH service intended to be reachable before the first Android user unlock (BFU).

> **Development status:** this is a source scaffold (`v2.0.0-dev.3`), not a tested installation ZIP. The ARM64 Dropbear binaries are built by the pinned GitHub Actions workflow. Do not flash until CI has completed and the module has been tested on the target MidoriSU device.

## Design

- Module ID remains `tailscale_adb` so this project replaces the old module in place.
- TailDroid remains the only Tailscale daemon and is not bundled here.
- ADB stays on TCP `5555` with the original config file at `/data/adb/tailscale_adb/config.conf`.
- SSH defaults to TCP `8022`, bound only to detected Tailscale IPv4/IPv6 addresses. In BFU-only mode it stops after Android reports CE storage unlocked, releasing port 8022 for the existing Termux/OpenSSH service.
- Firewall chains are independent: `TS_ADB` / `TS_ADB6` and `TS_SSH` / `TS_SSH6`.
- SSH accepts Ed25519 public keys only (`dropbear -s`); password authentication and local/remote TCP forwarding are disabled (`-j -k`).
- The pinned Dropbear source receives a narrowly scoped Android permission-check patch: it verifies ownership and non-writability of `/data/adb` and all descendants, then stops before `/data`, which is commonly group-writable on Android and would otherwise make public-key authentication fail.
- SSH state and credentials live in `/data/adb/tailscale_adb/ssh/`, intended to be available during Direct Boot. This location contains sensitive root-access material and is readable by root; protect the device physically.

## SSH credentials

The module deliberately starts no SSH listener until `authorized_keys` contains at least one `ssh-ed25519` key. The first successful startup creates a persistent Dropbear Ed25519 host key.

After the module is installed and its binaries are available, copy your client public key to the phone as root. Example from Ubuntu:

```bash
DEVICE="100.93.60.2:5555"
adb -s "$DEVICE" push ~/.ssh/id_ed25519.pub /data/local/tmp/tsra-client.pub
adb -s "$DEVICE" shell "su -c 'cat /data/local/tmp/tsra-client.pub >> /data/adb/tailscale_adb/ssh/authorized_keys && chown 0:0 /data/adb/tailscale_adb/ssh/authorized_keys && chmod 600 /data/adb/tailscale_adb/ssh/authorized_keys && rm -f /data/local/tmp/tsra-client.pub'"
```

For additional key-level hardening, prefix the authorized key with `no-port-forwarding,no-agent-forwarding,no-X11-forwarding` (keep a space before `ssh-ed25519`). Dropbear also disables TCP forwarding globally.

Connect from a tailnet client:

```bash
ssh -i ~/.ssh/id_ed25519 -p 8022 root@100.93.60.2
```

Inspect the server host-key fingerprint before accepting it on the client. The host public key is stored at `/data/adb/tailscale_adb/ssh/host_ed25519.pub`.

## Commands

```sh
/data/adb/modules/tailscale_adb/control.sh status
/data/adb/modules/tailscale_adb/control.sh ssh-status
/data/adb/modules/tailscale_adb/control.sh ssh-start
/data/adb/modules/tailscale_adb/control.sh ssh-stop
/data/adb/modules/tailscale_adb/control.sh ssh-restart
/data/adb/modules/tailscale_adb/control.sh ssh-save 8022
```

## Build

The build workflow applies `patches/dropbear-android-data-adb-authorized-keys.patch` and compiles Dropbear `2026.95` (released 9 December 2026) from upstream pinned commit `c83774d6d8271172def0d430af521b4605133e0d` with the Android NDK for `arm64-v8a`, then packages the module ZIP. The source and license notices are retained in this repository. Upstream release details: https://matt.ucc.asn.au/dropbear/dropbear.html

Local build requirements: Git, Make, zip, and Android NDK r27c or compatible. Set `ANDROID_NDK_HOME` and run:

```bash
./build/compile-dropbear-android.sh
./build/build-module.sh
```

## Attribution and licenses

- ADB Guard portions are derived from Tailscale ADB Guard by `maventra-dev`, MIT License. Original copyright and permission notice are retained in `LICENSE`.
- Dropbear is by Matt Johnston and contributors, distributed under a MIT-style license with additional notices for incorporated components. See `LICENSE.dropbear`.

## Important validation still required

1. Build and inspect the ARM64 binary (`file`, `readelf -d`, `dropbear -V`).
2. Install only after backing up the current module and its persistent state.
3. Verify MidoriSU actually runs the `service.sh` supervisor before first unlock on this device.
4. Verify SSH binds exclusively to `tailscale0` addresses and is absent on Wi-Fi/mobile addresses.
5. Reboot and verify ADB `5555` and SSH `8022` while the device remains `RUNNING_LOCKED`.
6. Test TailDroid delayed startup, Tailscale address changes, stop/start, and uninstall cleanup.

This project does not bundle or launch `tailscaled`; TailDroid remains a separate dependency.
