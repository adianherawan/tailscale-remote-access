#!/system/bin/sh
# Stop only this module's daemons and firewall chains.
MODDIR=${0%/*}
sh "$MODDIR/scripts/ssh-bfu.sh" uninstall >/dev/null 2>&1
sh "$MODDIR/control.sh" disable-adb >/dev/null 2>&1
# Intentionally preserve /data/adb/tailscale_adb (ADB config, SSH keys and host key)
# so an accidental uninstall/reinstall does not destroy user configuration.
