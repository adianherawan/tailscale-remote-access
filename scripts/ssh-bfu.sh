#!/system/bin/sh
# Dropbear SSH BFU supervisor. All persistent auth material is under /data/adb.
PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/ap/bin:/data/adb/magisk:$PATH
export PATH
umask 077

MODDIR=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
BASE=/data/adb/tailscale_adb
SSH_BASE="$BASE/ssh"
CFG="$SSH_BASE/config.conf"
AUTH="$SSH_BASE/authorized_keys"
HOSTKEY="$SSH_BASE/host_ed25519"
HOSTPUB="$SSH_BASE/host_ed25519.pub"
DROPBEAR="$MODDIR/bin/arm64-v8a/dropbear"
KEYGEN="$MODDIR/bin/arm64-v8a/dropbearkey"
LOG="$SSH_BASE/dropbear.log"
SUP_PID="$SSH_BASE/supervisor.pid"
DB_PID_FILE="$SSH_BASE/dropbear.pid"
APPLIED_PORT="$SSH_BASE/applied.port"
DEFAULT_PORT=8022
BFU_ONLY=1

ipt4() { iptables -w 5 "$@" 2>/dev/null && return 0; iptables "$@"; }
ipt6() { ip6tables -w 5 "$@" 2>/dev/null && return 0; ip6tables "$@"; }

init_storage() {
  mkdir -p "$SSH_BASE" || return 1
  chown 0:0 "$BASE" "$SSH_BASE" 2>/dev/null
  chmod 700 "$BASE" "$SSH_BASE" 2>/dev/null
  if [ ! -f "$CFG" ]; then
    printf 'ENABLED=1\nPORT=8022\nBFU_ONLY=1\n' > "$CFG"
  fi
  if [ ! -f "$AUTH" ]; then : > "$AUTH"; fi
  chown 0:0 "$CFG" "$AUTH" 2>/dev/null
  chmod 600 "$CFG" "$AUTH" 2>/dev/null
}

load_cfg() {
  ENABLED=1
  PORT=$DEFAULT_PORT
  [ -f "$CFG" ] || return 0
  v=$(sed -n 's/^ENABLED=//p' "$CFG" | head -n 1)
  case "$v" in 0|1) ENABLED=$v ;; esac
  v=$(sed -n 's/^PORT=//p' "$CFG" | head -n 1)
  case "$v" in ''|*[!0-9]*) ;; *) [ "$v" -ge 1024 ] && [ "$v" -le 65535 ] && PORT=$v ;; esac
  v=$(sed -n 's/^BFU_ONLY=//p' "$CFG" | head -n 1)
  case "$v" in 0|1) BFU_ONLY=$v ;; esac
}

save_cfg() {
  en=$1; port=$2
  case "$en" in 0|1) ;; *) echo "Invalid ENABLED value" >&2; return 1 ;; esac
  case "$port" in ''|*[!0-9]*) echo "Port must be numeric" >&2; return 1 ;; esac
  [ "$port" -ge 1024 ] && [ "$port" -le 65535 ] || { echo "Port must be 1024-65535" >&2; return 1; }
  adb_port=$(sed -n 's/^PORT=//p' "$BASE/config.conf" 2>/dev/null | head -n 1)
  case "$adb_port" in ''|*[!0-9]*) adb_port=5555 ;; esac
  [ "$port" != "$adb_port" ] || { echo "SSH port conflicts with configured ADB port $adb_port" >&2; return 1; }
  printf 'ENABLED=%s\nPORT=%s\nBFU_ONLY=%s\n' "$en" "$port" "${BFU_ONLY:-1}" > "$CFG.tmp" || return 1
  chmod 600 "$CFG.tmp"
  chown 0:0 "$CFG.tmp" 2>/dev/null
  mv -f "$CFG.tmp" "$CFG"
}

get_ts_ipv4() {
  ip -4 -o addr show 2>/dev/null | awk '$2 ~ /^(tun|tailscale)/ && $4 ~ /^100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\./ { sub(/\/.*/, "", $4); print $4; exit }'
}
get_ts_ipv6() {
  ip -6 -o addr show 2>/dev/null | awk '$2 ~ /^(tun|tailscale)/ && tolower($4) ~ /^fd7a:115c:a1e0:/ { sub(/\/.*/, "", $4); print $4; exit }'
}
get_bind_set() {
  a4=$(get_ts_ipv4)
  a6=$(get_ts_ipv6)
  [ -n "$a4" ] || [ -n "$a6" ] || return 1
  printf '%s|%s\n' "$a4" "$a6"
}

valid_authorized_keys() {
  [ -s "$AUTH" ] || return 1
  grep -Eq '(^|[[:space:]])ssh-ed25519[[:space:]]+[A-Za-z0-9+/=]+' "$AUTH"
}

ensure_hostkey() {
  [ -x "$DROPBEAR" ] && [ -x "$KEYGEN" ] || { echo "Dropbear ARM64 binaries missing" >&2; return 1; }
  if [ ! -s "$HOSTKEY" ]; then
    echo "Generating persistent Ed25519 SSH host key" >> "$LOG"
    "$KEYGEN" -t ed25519 -f "$HOSTKEY" >> "$LOG" 2>&1 || return 1
    chown 0:0 "$HOSTKEY" 2>/dev/null
    chmod 600 "$HOSTKEY"
    "$KEYGEN" -y -f "$HOSTKEY" 2>/dev/null | awk '/^ssh-ed25519[[:space:]]/ {print $1, $2}' > "$HOSTPUB"
    chown 0:0 "$HOSTPUB" 2>/dev/null
    chmod 644 "$HOSTPUB"
  fi
  [ -s "$HOSTKEY" ]
}

pid_matches() {
  p=$1
  needle=$2
  case "$p" in ''|*[!0-9]*) return 1 ;; esac
  [ -r "/proc/$p/cmdline" ] || return 1
  tr '\000' ' ' < "/proc/$p/cmdline" 2>/dev/null | grep -Fq "$needle"
}

remove_jumps() {
  p=$1
  case "$p" in ''|*[!0-9]*) return 0 ;; esac
  while ipt4 -D INPUT -p tcp --dport "$p" -j TS_SSH 2>/dev/null; do :; done
  while ipt6 -D INPUT -p tcp --dport "$p" -j TS_SSH6 2>/dev/null; do :; done
}

apply_firewall() {
  p=$1
  # Default DROP is inserted first so an interrupted chain rebuild fails closed.
  ipt4 -N TS_SSH 2>/dev/null || ipt4 -F TS_SSH || return 1
  ipt4 -A TS_SSH -j DROP || return 1
  ipt4 -I TS_SSH 1 -i tun+ -s 100.64.0.0/10 -j ACCEPT || return 1
  ipt4 -I TS_SSH 1 -i tailscale+ -s 100.64.0.0/10 -j ACCEPT || return 1

  ipt6 -N TS_SSH6 2>/dev/null || ipt6 -F TS_SSH6 || return 1
  ipt6 -A TS_SSH6 -j DROP || return 1
  ipt6 -I TS_SSH6 1 -i tun+ -s fd7a:115c:a1e0::/48 -j ACCEPT || return 1
  ipt6 -I TS_SSH6 1 -i tailscale+ -s fd7a:115c:a1e0::/48 -j ACCEPT || return 1

  if [ -f "$APPLIED_PORT" ]; then
    old=$(cat "$APPLIED_PORT" 2>/dev/null)
    [ "$old" = "$p" ] || remove_jumps "$old"
  fi
  remove_jumps "$p"
  ipt4 -I INPUT 1 -p tcp --dport "$p" -j TS_SSH || return 1
  ipt6 -I INPUT 1 -p tcp --dport "$p" -j TS_SSH6 || return 1
  printf '%s\n' "$p" > "$APPLIED_PORT.tmp"
  chmod 600 "$APPLIED_PORT.tmp"
  mv -f "$APPLIED_PORT.tmp" "$APPLIED_PORT"
  return 0
}

teardown_firewall() {
  old=$(cat "$APPLIED_PORT" 2>/dev/null)
  remove_jumps "$old"
  load_cfg
  remove_jumps "$PORT"
  ipt4 -F TS_SSH 2>/dev/null && ipt4 -X TS_SSH 2>/dev/null
  ipt6 -F TS_SSH6 2>/dev/null && ipt6 -X TS_SSH6 2>/dev/null
  rm -f "$APPLIED_PORT"
}

stop_child() {
  p=$(cat "$DB_PID_FILE" 2>/dev/null)
  case "$p" in ''|*[!0-9]*) p= ;; esac
  if [ -n "$p" ] && kill -0 "$p" 2>/dev/null && pid_matches "$p" "$DROPBEAR"; then
    kill "$p" 2>/dev/null
    i=0
    while [ "$i" -lt 10 ] && kill -0 "$p" 2>/dev/null; do sleep 1; i=$((i + 1)); done
    kill -9 "$p" 2>/dev/null
  fi
  rm -f "$DB_PID_FILE"
}

is_enabled_for_run() {
  [ "$ENABLED" = "1" ] && [ ! -e "${MODDIR}/disable" ] && [ ! -e "${MODDIR}/remove" ]
}

run_dropbear_bound() {
  bound=$1
  a4=${bound%%|*}
  a6=${bound#*|}
  set -- -F -E -s -j -k -m -T 3 -r "$HOSTKEY" -D "$SSH_BASE"
  [ -n "$a4" ] && set -- "$@" -p "$a4:$PORT"
  [ -n "$a6" ] && set -- "$@" -p "[$a6]:$PORT"
  echo "Starting Dropbear on Tailscale address(es), port=$PORT" >> "$LOG"
  "$DROPBEAR" "$@" >> "$LOG" 2>&1 &
  child=$!
  printf '%s\n' "$child" > "$DB_PID_FILE"
  chmod 600 "$DB_PID_FILE"
  while kill -0 "$child" 2>/dev/null; do
    # Check every second: BFU-only SSH must release 8022 promptly after CE unlock
    # so the user's existing Termux/OpenSSH daemon can take over that port.
    sleep 1
    load_cfg
    if [ "$BFU_ONLY" = "1" ] && ce_storage_available; then
      echo "CE storage unlocked; stopping BFU Dropbear immediately" >> "$LOG"
      kill "$child" 2>/dev/null
      break
    fi
    is_enabled_for_run || { kill "$child" 2>/dev/null; break; }
    current=$(get_bind_set 2>/dev/null)
    [ "$current" = "$bound" ] || { kill "$child" 2>/dev/null; break; }
  done
  wait "$child"
  rc=$?
  rm -f "$DB_PID_FILE"
  echo "Dropbear exited rc=$rc" >> "$LOG"
}

ce_storage_available() {
  [ "$(getprop sys.user.0.ce_available 2>/dev/null)" = "true" ]
}

supervise() {
  init_storage || exit 1
  if [ -f "$SUP_PID" ]; then
    old=$(cat "$SUP_PID" 2>/dev/null)
    case "$old" in ''|*[!0-9]*) old= ;; esac
    if [ -n "$old" ] && [ "$old" != "$$" ] && kill -0 "$old" 2>/dev/null && pid_matches "$old" 'scripts/ssh-bfu.sh'; then exit 0; fi
  fi
  echo "$$" > "$SUP_PID"
  chmod 600 "$SUP_PID"
  trap 'stop_child; teardown_firewall; rm -f "$SUP_PID"' EXIT INT TERM
  echo "SSH BFU supervisor started pid=$$" >> "$LOG"
  while :; do
    load_cfg
    # Hand TCP 8022 back to the existing Termux/OpenSSH daemon after first unlock.
    if [ "$BFU_ONLY" = "1" ] && ce_storage_available; then
      echo "CE storage unlocked; stopping BFU Dropbear and releasing port $PORT" >> "$LOG"
      stop_child
      teardown_firewall
      break
    fi
    if ! is_enabled_for_run; then
      stop_child
      teardown_firewall
      sleep 5
      [ -e "${MODDIR}/remove" ] && break
      [ -e "${MODDIR}/disable" ] && break
      continue
    fi
    adb_port=$(sed -n 's/^PORT=//p' "$BASE/config.conf" 2>/dev/null | head -n 1)
    case "$adb_port" in ''|*[!0-9]*) adb_port=5555 ;; esac
    if [ "$PORT" = "$adb_port" ]; then
      stop_child
      teardown_firewall
      echo "SSH port $PORT conflicts with configured ADB port; listener remains stopped" >> "$LOG"
      sleep 10
      continue
    fi
    # Keep the service closed unless an authorized Ed25519 key and host key exist.
    chown 0:0 "$AUTH" 2>/dev/null
    chmod 600 "$AUTH" 2>/dev/null
    if ! valid_authorized_keys; then
      stop_child
      teardown_firewall
      echo "Waiting for at least one ssh-ed25519 key in $AUTH" >> "$LOG"
      sleep 5
      continue
    fi
    if ! ensure_hostkey; then
      stop_child
      teardown_firewall
      echo "Host-key generation/check failed" >> "$LOG"
      sleep 10
      continue
    fi
    bound=$(get_bind_set 2>/dev/null)
    if [ -z "$bound" ]; then
      stop_child
      teardown_firewall
      sleep 5
      continue
    fi
    if ! apply_firewall "$PORT"; then
      stop_child
      teardown_firewall
      echo "Failed to apply SSH firewall; service remains stopped" >> "$LOG"
      sleep 10
      continue
    fi
    run_dropbear_bound "$bound"
    sleep 2
  done
}

status() {
  init_storage
  load_cfg
  ts4=$(get_ts_ipv4); ts6=$(get_ts_ipv6)
  running=0
  if [ -f "$DB_PID_FILE" ]; then
    p=$(cat "$DB_PID_FILE" 2>/dev/null)
    case "$p" in ''|*[!0-9]*) p= ;; esac
    [ -n "$p" ] && kill -0 "$p" 2>/dev/null && pid_matches "$p" "$DROPBEAR" && running=1
  fi
  fw=0
  ipt4 -S INPUT 2>/dev/null | grep -Fq -- "--dport $PORT -j TS_SSH" && fw=1
  keys=0; valid_authorized_keys && keys=1
  host=0; [ -s "$HOSTKEY" ] && host=1
  ce=0; ce_storage_available && ce=1
  printf 'ssh_enabled=%s\nssh_port=%s\nssh_running=%s\nssh_firewall_active=%s\nssh_ts_ipv4=%s\nssh_ts_ipv6=%s\nssh_authorized_keys=%s\nssh_hostkey=%s\nssh_ce_unlocked=%s\n' \
    "$ENABLED" "$PORT" "$running" "$fw" "$ts4" "$ts6" "$keys" "$host" "$ce"
}

init_storage
case "$1" in
  supervise) supervise ;;
  start)
    load_cfg; save_cfg 1 "$PORT" || exit 1
    echo "SSH enabled; supervisor will start when Tailscale and keys are ready."
    ;;
  stop)
    load_cfg; save_cfg 0 "$PORT" || exit 1
    stop_child; teardown_firewall
    echo "SSH stopped and disabled."
    ;;
  restart)
    load_cfg; stop_child
    echo "SSH restart requested."
    ;;
  save)
    load_cfg; new_port=${2:-$PORT}; save_cfg 1 "$new_port" || exit 1
    stop_child
    echo "SSH configuration saved."
    ;;
  status) status ;;
  summary)
    load_cfg
    echo "SSH Enabled    : $ENABLED"
    echo "SSH TCP Port   : $PORT"
    echo "Tailscale IPv4 : $(get_ts_ipv4)"
    echo "Tailscale IPv6 : $(get_ts_ipv6)"
    if valid_authorized_keys; then echo "SSH Public Key : configured"; else echo "SSH Public Key : NOT CONFIGURED"; fi
    ;;
  remove-firewall) teardown_firewall ;;
  uninstall)
    load_cfg
    save_cfg 0 "$PORT" >/dev/null 2>&1
    stop_child
    p=$(cat "$SUP_PID" 2>/dev/null)
    case "$p" in ''|*[!0-9]*) p= ;; esac
    if [ -n "$p" ] && [ "$p" != "$$" ] && kill -0 "$p" 2>/dev/null && pid_matches "$p" 'scripts/ssh-bfu.sh'; then kill "$p" 2>/dev/null; fi
    teardown_firewall
    rm -f "$SUP_PID" "$DB_PID_FILE"
    ;;
  *) echo "Usage: $0 {supervise|start|stop|restart|save [port]|status|summary|uninstall}" >&2; exit 2 ;;
esac
