#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/common.sh
#  Helper bersama untuk semua script panel.
# ============================================================

PANEL_DIR="/etc/netmedia-panel"
CONF_DIR="$PANEL_DIR/conf"
USER_DB="$PANEL_DIR/users.db"          # format: username|uuid|password|expiry|protocol
ENV_FILE="$PANEL_DIR/env"              # DOMAIN, CF_TOKEN, BOT_TOKEN, CHAT_ID, TLS_MODE, BUG_HOST, dsb
LOG_FILE="/var/log/netmedia-panel.log"

# Warna
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; WHITE='\033[1;37m'; NC='\033[0m'

msg_ok()   { echo -e "${GREEN}[OK]${NC} $*"; }
msg_err()  { echo -e "${RED}[ERR]${NC} $*"; }
msg_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
msg_info() { echo -e "${CYAN}[INFO]${NC} $*"; }

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG_FILE"; }

# ----------------------------------------------------------
# Baca variabel env panel (DOMAIN, BOT_TOKEN, dst.)
# ----------------------------------------------------------
panel_env() {
    [[ -f "$ENV_FILE" ]] || return 1
    set -a
    . "$ENV_FILE"
    set +a
    return 0
}

get_env() {  # get_env KEY [default]
    local key="$1" def="${2:-}"
    local val=""
    if [[ -f "$ENV_FILE" ]]; then
        val=$(grep -E "^${key}=" "$ENV_FILE" | head -1 | cut -d'=' -f2-)
    fi
    echo "${val:-$def}"
}

set_env() {  # set_env KEY VALUE
    local key="$1" val="$2"
    touch "$ENV_FILE"
    if grep -qE "^${key}=" "$ENV_FILE" 2>/dev/null; then
        sed -i "s|^${key}=.*|${key}=${val}|" "$ENV_FILE"
    else
        echo "${key}=${val}" >> "$ENV_FILE"
    fi
}

# ----------------------------------------------------------
# systemd ATAU fallback non-systemd (sandbox)
# ----------------------------------------------------------
have_systemd() {
    [[ -d /run/systemd/system ]] && command -v systemctl >/dev/null 2>&1
}

svc_run() {  # svc_run start|stop|restart|status NAME
    local action="$1" name="$2"
    if have_systemd; then
        systemctl "$action" "$name"
    else
        case "$action" in
            start)   "$PANEL_DIR/scripts/${name}.ctl" start ;;
            stop)    "$PANEL_DIR/scripts/${name}.ctl" stop ;;
            restart) "$PANEL_DIR/scripts/${name}.ctl" restart ;;
            status)  "$PANEL_DIR/scripts/${name}.ctl" status ;;
        esac
    fi
}

# ----------------------------------------------------------
# Database user
# ----------------------------------------------------------
db_init() {
    mkdir -p "$PANEL_DIR" "$CONF_DIR"
    [[ -f "$USER_DB" ]] || touch "$USER_DB"
    chmod 600 "$USER_DB" "$ENV_FILE" 2>/dev/null
}

user_add() {  # user_add USER UUID PASS EXPIRY PROTO
    echo "$1|$2|$3|$4|$5" >> "$USER_DB"
}

user_del() {  # user_del USER
    sed -i "/^$1|/d" "$USER_DB"
}

user_exists() {
    grep -qE "^$1\|" "$USER_DB" 2>/dev/null
}

user_list() {
    cat "$USER_DB" 2>/dev/null
}

uuid_gen() {
    if command -v uuidgen >/dev/null 2>&1; then
        uuidgen
    else
        python3 -c 'import uuid; print(uuid.uuid4())'
    fi
}

pass_gen() {
    head -c 12 /dev/urandom | base64 | tr -dc 'a-zA-Z0-9' | head -c 10
}

# ----------------------------------------------------------
# Port & jaringan
# ----------------------------------------------------------
port_free() {  # port_free TCP_PORT
    ! (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null
}

public_ip() {
    curl -4 -s --max-time 8 ifconfig.me || curl -4 -s --max-time 8 api.ipify.org
}

# ----------------------------------------------------------
# Telegram helper
# ----------------------------------------------------------
tg_send() {  # tg_send "pesan"
    local bot="" chat=""
    bot=$(get_env BOT_TOKEN); chat=$(get_env CHAT_ID)
    [[ -z "$bot" || -z "$chat" ]] && return 1
    curl -s --max-time 10 "https://api.telegram.org/bot${bot}/sendMessage" \
        -d chat_id="$chat" -d text="$1" -d parse_mode=HTML >/dev/null 2>&1
}

# ----------------------------------------------------------
# Backup
# ----------------------------------------------------------
do_backup() {
    local outdir="${1:-/root/backups}"
    mkdir -p "$outdir"
    local ts; ts=$(date +%Y%m%d-%H%M%S)
    local f="$outdir/netmedia-backup-$ts.tar.gz"
    tar -czf "$f" -C / "etc/netmedia-panel" 2>/dev/null && \
        { log "backup ok: $f"; echo "$f"; return 0; }
    return 1
}
