# Security model and limitations

- SSH grants a root shell on the Android device. Anyone possessing an authorized private key can obtain full root access while the phone is still locked.
- `authorized_keys`, the persistent Dropbear host key, SSH configuration, and service logs live below `/data/adb/tailscale_adb/ssh/`. They are protected with root ownership and mode 0600/0700. Device Encrypted storage must be verified on the target ROM/manager; do not assume BFU availability solely from `ro.crypto.type=file`.
- Password authentication is disabled with Dropbear `-s`; local and remote port forwarding are disabled with `-j -k`.
- The server binds only to Tailscale addresses detected on `tun*` / `tailscale*` interfaces. Netfilter chains additionally require Tailscale interface and source prefix. No wildcard bind is used.
- ADB remains separately firewalled and continues to use Android ADB key authentication.
- By default the Dropbear BFU listener stops when Android sets `sys.user.0.ce_available=true` after the first user unlock. This releases TCP 8022 for the existing Termux/OpenSSH service.
- TailDroid is a separate dependency and sole Tailscale daemon provider.
- Removing the module stops daemons and removes only this module's chains; persistent credentials are intentionally retained. Delete `/data/adb/tailscale_adb/ssh/` manually only when you intend to revoke all server credentials.
- This source has not yet been validated on the target MidoriSU build. Confirm all behaviour with the device still in `RUNNING_LOCKED` before relying on BFU access.

- The Android-specific Dropbear patch treats `/data/adb` as the trusted boundary: Dropbear validates `/data/adb` and all descendants used for SSH keys, then stops walking parent permissions before `/data`. This accommodates Android `/data` mount permissions; it assumes only trusted system components can modify the `/data` directory entry.
- SSH and ADB ports must differ. The supervisor also rejects a conflicting SSH configuration even if it was edited outside the WebUI.
