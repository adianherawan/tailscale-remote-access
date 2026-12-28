#!/system/bin/sh
# Public controller retained at the original module path for WebUI compatibility.
MODDIR=${0%/*}
case "$1" in
  apply|restart-adbd|disable-adb|save|status|summary)
    exec sh "$MODDIR/scripts/adb-guard.sh" "$@"
    ;;
  ssh-start)
    exec sh "$MODDIR/scripts/ssh-bfu.sh" start
    ;;
  ssh-stop)
    exec sh "$MODDIR/scripts/ssh-bfu.sh" stop
    ;;
  ssh-restart)
    exec sh "$MODDIR/scripts/ssh-bfu.sh" restart
    ;;
  ssh-save)
    exec sh "$MODDIR/scripts/ssh-bfu.sh" save "$2"
    ;;
  ssh-status)
    exec sh "$MODDIR/scripts/ssh-bfu.sh" status
    ;;
  *)
    echo "Usage: $0 {apply|restart-adbd|disable-adb|save|status|summary|ssh-start|ssh-stop|ssh-restart|ssh-save PORT|ssh-status}" >&2
    exit 2
    ;;
esac
