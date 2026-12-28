# Before First Unlock validation

`service.sh` is designed to launch the SSH supervisor in KernelSU's non-blocking `late_start` service phase. The supervisor waits for TailDroid to publish an IPv4 or IPv6 address on a `tun*` / `tailscale*` interface, installs the SSH-only firewall chains, and starts Dropbear only when an Ed25519 key is present. By default it watches `sys.user.0.ce_available`; after the first credential unlock it stops Dropbear and removes its firewall chains so the existing Termux/OpenSSH service can bind port 8022 without a conflict.

This is a design target, not a verified property of MidoriSU on the target phone. Validation checklist:

1. Confirm `/data/adb/tailscale_adb/ssh/` and its files are accessible before the first unlock.
2. Reboot and keep the phone locked. Verify `dumpsys user` reports `RUNNING_LOCKED`.
3. Check that `ss -lntp` shows Dropbear on the Tailscale address only, TCP 8022.
4. Verify both `TS_SSH` and `TS_SSH6` rules; verify a LAN/Wi-Fi address cannot connect.
5. Connect from a separate tailnet device using the configured Ed25519 client key.
6. Stop/restart SSH, disable the module, and test TailDroid start delays and Tailscale address changes.
7. After first unlock, confirm `sys.user.0.ce_available=true`, Dropbear has stopped, and Termux's separate OpenSSH service can bind port 8022.
