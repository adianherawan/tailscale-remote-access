SKIPUNZIP=0
ui_print "- Installing Tailscale Remote Access..."

# Keep the existing ADB configuration intact when replacing module id tailscale_adb.
mkdir -p /data/adb/tailscale_adb/ssh
chmod 700 /data/adb/tailscale_adb /data/adb/tailscale_adb/ssh
if [ ! -f /data/adb/tailscale_adb/config.conf ]; then
  umask 077
  printf 'ENABLED=1\nPORT=5555\nALLOW_LOOPBACK=1\n' > /data/adb/tailscale_adb/config.conf
  chmod 600 /data/adb/tailscale_adb/config.conf
fi
if [ ! -f /data/adb/tailscale_adb/ssh/config.conf ]; then
  umask 077
  printf 'ENABLED=1\nPORT=8022\nBFU_ONLY=1\n' > /data/adb/tailscale_adb/ssh/config.conf
  chmod 600 /data/adb/tailscale_adb/ssh/config.conf
fi
if [ ! -f /data/adb/tailscale_adb/ssh/authorized_keys ]; then
  : > /data/adb/tailscale_adb/ssh/authorized_keys
  chmod 600 /data/adb/tailscale_adb/ssh/authorized_keys
fi
chown -R 0:0 /data/adb/tailscale_adb
chmod 700 /data/adb/tailscale_adb /data/adb/tailscale_adb/ssh
chmod 600 /data/adb/tailscale_adb/config.conf /data/adb/tailscale_adb/ssh/config.conf /data/adb/tailscale_adb/ssh/authorized_keys

set_perm_recursive "$MODPATH" 0 0 0755 0644
for f in service.sh control.sh action.sh uninstall.sh customize.sh scripts/adb-guard.sh scripts/ssh-bfu.sh bin/arm64-v8a/dropbear bin/arm64-v8a/dropbearkey; do
  set_perm "$MODPATH/$f" 0 0 0755
done
touch "$MODPATH/skip_mount"
ui_print "- ADB settings preserved. SSH BFU awaits authorized_keys and ARM64 Dropbear binaries."
ui_print "- Configure SSH public key before expecting port 8022 to listen."
ui_print "- BFU SSH stops after first unlock to release port 8022 for Termux."
