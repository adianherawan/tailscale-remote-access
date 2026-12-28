#!/system/bin/sh
MODDIR=${0%/*}
echo "=== Tailscale Remote Access ==="
echo "--- ADB ---"
sh "$MODDIR/control.sh" apply
echo "--- SSH BFU ---"
sh "$MODDIR/control.sh" ssh-status
echo
echo "--- Summary ---"
sh "$MODDIR/scripts/adb-guard.sh" summary
