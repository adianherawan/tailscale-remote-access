#!/system/bin/sh
# Tailscale Remote Access — non-blocking service entry point.
MODDIR=${0%/*}
PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/ap/bin:/data/adb/magisk:$PATH
export PATH
umask 077

BASE=/data/adb/tailscale_adb
SSH_BASE="$BASE/ssh"
mkdir -p "$SSH_BASE" || exit 1
chmod 700 "$BASE" "$SSH_BASE" 2>/dev/null

# Start the BFU supervisor immediately. It waits for TailDroid's Tailscale IP
# and does not block Android boot or user unlock.
( umask 077; sh "$MODDIR/scripts/ssh-bfu.sh" supervise ) \
  >> "$SSH_BASE/supervisor.log" 2>&1 &

# Preserve the original ADB Guard boot policy: wait for Android boot-complete,
# then apply the existing ADB controller without touching the user's config.
until [ "$(getprop sys.boot_completed)" = "1" ]; do
  [ -e "$MODDIR/disable" ] || [ -e "$MODDIR/remove" ] && exit 0
  sleep 3
done
[ -e "$MODDIR/disable" ] || [ -e "$MODDIR/remove" ] && exit 0
out=$(sh "$MODDIR/control.sh" apply </dev/null 2>&1)
printf '%s\n' "$out" > "$BASE/boot.log"
chmod 600 "$BASE/boot.log" 2>/dev/null
