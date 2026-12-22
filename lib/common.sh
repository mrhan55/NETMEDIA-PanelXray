#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/common.sh
#  Helper bersama untuk install.sh, menu.sh, bot.sh, dan scripts/*.
#
#  Aturan desain:
#   * Jangan butuh jq / python / pkill  -> sandbox friendly.
#   * Semua path bisa di-prefix lewat NETMEDIA_ROOT (dipakai self-test).
#   * Baca nilai env lewat get_env (bukan `source`), supaya nilai
#     berisi spasi / kutip / & tidak merusak shell.
# ============================================================

# ---------- Path ----------
NB="${NETMEDIA_ROOT:-}"                                   # prefix opsional (test)
CODE_DIR="${NETMEDIA_CODE_DIR:-$NB/opt/netmedia-panel}"    # kode panel
PANEL_DIR="${NETMEDIA_PANEL_DIR:-$NB/etc/netmedia-panel}"  # data panel
CONF_DIR="$PANEL_DIR/conf"
RUN_DIR="$PANEL_DIR/run"
CERT_DIR="$PANEL_DIR/cert"
BACKUP_DIR="$PANEL_DIR/backups"
USER_DB="$PANEL_DIR/users.db"      # username|uuid|ssh_password|expiry_epoch|protocols
ENV_FILE="$PANEL_DIR/env"
SUB_DIR="$PANEL_DIR/sub"            # halaman subscription HTML per akun
LOG_DIR="${NETMEDIA_LOG_DIR:-$NB/var/log}"
LOG_FILE="$LOG_DIR/netmedia-panel.log"

# ---------- Warna ----------
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
    CYAN='\033[0;36m'; WHITE='\033[1;37m'; NC='\033[0m'
else
    RED=''; GREEN=''; YELLOW=''; CYAN=''; WHITE=''; NC=''
fi

msg_ok()   { echo -e "${GREEN}[OK]${NC} $*"; }
msg_err()  { echo -e "${RED}[ERR]${NC} $*" >&2; }
msg_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
msg_info() { echo -e "${CYAN}[INFO]${NC} $*"; }
die()      { msg_err "$*"; exit 1; }

_logdir_init() { mkdir -p "$LOG_DIR" 2>/dev/null || true; }
log() { _logdir_init; echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG_FILE" 2>/dev/null || true; }

# ---------- Env panel ----------
get_env() {  # get_env KEY [default]
    local key="$1" def="${2:-}" val=""
    if [[ -f "$ENV_FILE" ]]; then
        val=$(grep -m1 -E "^${key}=" "$ENV_FILE" 2>/dev/null | cut -d'=' -f2-)
        # buang kutip pembungkus (set_env mengutip nilai berspasi)
        if [[ "$val" == \"*\" || "$val" == \'*\' ]]; then
            val="${val:1:${#val}-2}"
        fi
    fi
    echo "${val:-$def}"
}

set_env() {  # set_env KEY VALUE  (aman untuk spasi, /, &, |, kutip)
    local key="$1"; shift
    local val="$*"
    # nilai berspasi dikutip supaya aman saat env di-source (mis. "1194 2200")
    if [[ "$val" == *" "* && "$val" != '"'*'"' && "$val" != \'*\' ]]; then
        val="\"${val//\\/\\\\}\""
    fi
    mkdir -p "$PANEL_DIR"
    touch "$ENV_FILE"; chmod 600 "$ENV_FILE" 2>/dev/null || true
    local tmp; tmp="$(mktemp "${TMPDIR:-/tmp}/.env.XXXXXX")"
    awk -v k="$key" -v v="$val" '
        BEGIN { done = 0 }
        index($0, k "=") == 1 { if (!done) { print k "=" v; done = 1 } ; next }
        { print }
        END { if (!done) print k "=" v }
    ' "$ENV_FILE" > "$tmp" && cat "$tmp" > "$ENV_FILE"
    rm -f "$tmp"
}

del_env() {
    [[ -f "$ENV_FILE" ]] || return 0
    local tmp; tmp="$(mktemp "${TMPDIR:-/tmp}/.env.XXXXXX")"
    grep -vE "^${1}=" "$ENV_FILE" > "$tmp" || true
    cat "$tmp" > "$ENV_FILE"; rm -f "$tmp"
}

# ---------- Utilitas umum ----------
have_cmd() { command -v "$1" >/dev/null 2>&1; }

have_systemd() {
    [[ -d /run/systemd/system ]] && have_cmd systemctl
}

uuid_gen() {
    if [[ -r /proc/sys/kernel/random/uuid ]]; then
        cat /proc/sys/kernel/random/uuid
    elif have_cmd uuidgen; then
        uuidgen | tr 'A-Z' 'a-z'
    else
        # 32 hex -> format UUID v4 sederhana
        local h; h=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
        printf '%s-%s-4%s-a%s-%s\n' "${h:0:8}" "${h:8:4}" "${h:13:3}" "${h:17:3}" "${h:20:12}"
    fi
}

pass_gen() {  # pass_gen [panjang]
    local len="${1:-12}" out=""
    while [[ ${#out} -lt $len ]]; do
        out="$out$(od -An -N32 -tx1 /dev/urandom | tr -dc 'a-zA-Z0-9')"
    done
    echo "${out:0:$len}"
}

is_epoch() { [[ "${1:-}" =~ ^[0-9]+$ ]]; }

is_expired() {  # is_expired EPOCH
    local e="${1:-0}"
    is_epoch "$e" || return 1        # 0 / kosong = tanpa expiry
    [[ "$e" -gt 0 && "$e" -le "$(date +%s)" ]]
}

fmt_exp() {  # fmt_exp EPOCH -> YYYY-MM-DD (atau "unlimited")
    local e="${1:-0}"
    if is_epoch "$e" && [[ "$e" -gt 0 ]]; then
        date -d "@$e" '+%Y-%m-%d' 2>/dev/null || echo "$e"
    else
        echo "unlimited"
    fi
}

as_int() {  # as_int VALUE [default] -> bilangan bulat aman (tanpa set -e crash)
    local v="${1:-}" def="${2:-0}"
    [[ "$v" =~ ^[0-9]+$ ]] || v="$def"
    echo "$((10#$v))"
}

expiry_from_days() {  # expiry_from_days HARI -> epoch (0 = tanpa expiry)
    local d; d="$(as_int "${1:-0}")"
    if (( d > 0 )); then echo $(( $(date +%s) + d*86400 )); else echo 0; fi
}

valid_user_name() { [[ "${1:-}" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]; }

valid_password() {  # tanpa '|' (pemisah DB), tanpa karakter kontrol, tidak kosong
    local p="${1:-}"
    [[ -n "$p" ]] || return 1
    [[ "$p" == *"|"* ]] && return 1
    [[ "$p" =~ [[:cntrl:]] ]] && return 1
    return 0
}

valid_route_path() { [[ "${1:-}" =~ ^/[A-Za-z0-9._~/-]*$ ]]; }

valid_port() { [[ "${1:-}" =~ ^[0-9]+$ ]] && (( 10#$1 >= 1 && 10#$1 <= 65535 )); }

fmt_bytes() {  # fmt_bytes BYTE -> "1.20 MB"
    local b; b="$(as_int "${1:-0}")"
    if   (( b >= 1073741824 )); then awk -v b="$b" 'BEGIN{printf "%.2f GB", b/1073741824}'
    elif (( b >= 1048576 ));    then awk -v b="$b" 'BEGIN{printf "%.2f MB", b/1048576}'
    elif (( b >= 1024 ));       then awk -v b="$b" 'BEGIN{printf "%.1f KB", b/1024}'
    else echo "${b} B"; fi
}

urlenc() {  # urlenc STRING  -> percent-encode (path, komentar)
    local s="$1" out="" c i
    LC_ALL=C
    for (( i=0; i<${#s}; i++ )); do
        c="${s:$i:1}"
        case "$c" in
            [a-zA-Z0-9.~_-]) out+="$c" ;;
            *) out+=$(printf '%%%02X' "'$c") ;;
        esac
    done
    printf '%s' "$out"
}

b64() {  # b64 STRING  (tanpa newline)
    base64 -w0 2>/dev/null || base64 | tr -d '\n'
}

json_esc() {  # json_esc STRING
    local s="$1"
    s="${s//\\/\\\\}"; s="${s//\"/\\\"}"
    s="${s//$'\n'/\\n}"; s="${s//$'\r'/\\r}"; s="${s//$'\t'/\\t}"
    printf '%s' "$s"
}

public_ip() {
    local ip=""
    ip=$(curl -4 -fsS --max-time 6 https://api.ipify.org 2>/dev/null) || true
    [[ -z "$ip" ]] && ip=$(curl -4 -fsS --max-time 6 https://ifconfig.me 2>/dev/null) || true
    [[ -z "$ip" ]] && ip=$(curl -4 -fsS --max-time 6 https://icanhazip.com 2>/dev/null | tr -d '\n') || true
    echo "${ip:-unknown}"
}

# ---------- Binary lokasi ----------
xray_bin()    { if [[ -x "$NB/usr/local/bin/xray" ]]; then echo "$NB/usr/local/bin/xray"; else command -v xray 2>/dev/null || echo /usr/local/bin/xray; fi; }
nginx_bin()   { command -v nginx 2>/dev/null || echo /usr/sbin/nginx; }
dropbear_bin(){ command -v dropbear 2>/dev/null || echo /usr/sbin/dropbear; }

# ---------- User DB ----------
db_init() {
    mkdir -p "$PANEL_DIR" "$CONF_DIR" "$RUN_DIR" "$BACKUP_DIR"
    [[ -f "$USER_DB" ]] || : > "$USER_DB"
    [[ -f "$ENV_FILE" ]] || : > "$ENV_FILE"
    chmod 600 "$USER_DB" "$ENV_FILE" 2>/dev/null || true
}

user_exists() {  # exact match field 1 (bukan regex: "a.b" != "aXb")
    [[ -f "$USER_DB" ]] || return 1
    awk -F'|' -v u="$1" '$1==u{f=1; exit} END{exit !f}' "$USER_DB" 2>/dev/null
}

user_get() {  # user_get USER -> baris db
    [[ -f "$USER_DB" ]] || return 0
    awk -F'|' -v u="$1" '$1==u{print; exit}' "$USER_DB" 2>/dev/null || true
}

# Label protokol yang ringkas untuk daftar/info:
# semua layanan -> "multi akun"; sebagian -> "vless+ssh" dsb.
# Field proto di users.db = protokol Xray; SSH/OVPN/ZVPN mengikuti akun SSH
# (OVPN & ZVPN memakai username+password yang sama), jadi "all" mencakup semuanya.
proto_label() {  # proto_label PROTO_FIELD
    local p="${1:-}" out="" x all=1
    [[ "$p" == "all" ]] && { echo "multi akun"; return 0; }
    [[ -z "$p" || "$p" == "-" ]] && { echo "-"; return 0; }
    # "multi akun" hanya jika akun memuat SEMUA protokol: vless, vmess, trojan, ssh.
    for x in vless vmess trojan ssh; do
        [[ ",${p}," == *",${x},"* || "$p" == *"$x"* ]] || all=0
    done
    (( all == 1 )) && { echo "multi akun"; return 0; }
    out="${p//,/+}"
    echo "$out"
}

# Daftar layanan yang benar-benar bisa dipakai akun ini (untuk info detail).
proto_services() {  # proto_services PROTO_FIELD -> "SSH OVPN ZVPN VLESS ..."
    local p="${1:-}" s="" has_ssh=0
    [[ "$p" == "all" || "$p" == *"ssh"* ]] && has_ssh=1
    (( has_ssh )) && s="SSH OVPN ZVPN"
    [[ "$p" == "all" || "$p" == *"vless"* ]]  && s+=" VLESS"
    [[ "$p" == "all" || "$p" == *"vmess"* ]]  && s+=" VMESS"
    [[ "$p" == "all" || "$p" == *"trojan"* ]] && s+=" TROJAN"
    echo "${s# }"
}

user_add() {  # user_add USER UUID PASS EXPIRY PROTO
    local u="$1" uuid="$2" pass="$3" exp="$4" proto="${5:-vless,vmess,trojan}"
    db_init
    echo "${u}|${uuid}|${pass}|${exp}|${proto}" >> "$USER_DB"
}

user_del() {  # user_del USER
    [[ -f "$USER_DB" ]] || return 0
    local tmp; tmp="$(mktemp "${TMPDIR:-/tmp}/.db.XXXXXX")"
    awk -F'|' -v u="$1" '$1!=u' "$USER_DB" > "$tmp" || true
    cat "$tmp" > "$USER_DB"; rm -f "$tmp"
}

user_expiry_set() {  # user_expiry_set USER EPOCH
    local u="$1" e="$2" tmp
    [[ -f "$USER_DB" ]] || return 1
    tmp="$(mktemp "${TMPDIR:-/tmp}/.db.XXXXXX")"
    awk -F'|' -v OFS='|' -v u="$u" -v e="$e" '$1==u{$4=e} {print}' "$USER_DB" > "$tmp" \
        && cat "$tmp" > "$USER_DB"
    rm -f "$tmp"
}

users_active() {  # cetak baris user yang belum expired dan tidak disuspend
    local u uuid pass exp proto
    [[ -f "$USER_DB" ]] || return 0
    while IFS='|' read -r u uuid pass exp proto; do
        [[ -z "$u" ]] && continue
        is_expired "$exp" && continue
        [[ -f "$PANEL_DIR/suspended/$u" ]] && continue
        echo "$u|$uuid|$pass|$exp|$proto"
    done < "$USER_DB"
}

user_suspend() {  # user_suspend USER [ALASAN] -> tandai user agar dilewati gen-xray
    local u="$1" reason="${2:-manual}"
    [[ -z "$u" ]] && return 1
    mkdir -p "$PANEL_DIR/suspended"
    printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$reason" > "$PANEL_DIR/suspended/$u"
}

user_unsuspend() {  # user_unsuspend USER -> hapus tanda suspend
    rm -f "$PANEL_DIR/suspended/${1:-}"
}

user_is_suspended() { [[ -n "${1:-}" && -f "$PANEL_DIR/suspended/$1" ]]; }

users_count_active() { users_active | grep -c . || true; }

# ---------- Tabel route (SATU sumber kebenaran) ----------
# proto|transport|path-atau-serviceName|port-internal|label
route_table() {
    local pv pm pt
    pv="$(get_env PATH_VLESS /vless)"
    pm="$(get_env PATH_VMESS /vmess)"
    pt="$(get_env PATH_TROJAN /trojan)"
    cat <<EOF
vless|ws|${pv:-/vless}|10001|VLESS-WS
vmess|ws|${pm:-/vmess}|10002|VMESS-WS
trojan|ws|${pt:-/trojan}|10003|TROJAN-WS
vless|httpupgrade|/vless-hu|10004|VLESS-HTTPUpgrade
vless|grpc|vless-grpc|10005|VLESS-gRPC
vmess|grpc|vmess-grpc|10006|VMESS-gRPC
trojan|grpc|trojan-grpc|10007|TROJAN-gRPC
vless|xhttp|/vless-xh|10008|VLESS-XHTTP
vmess|xhttp|/vmess-xh|10009|VMESS-XHTTP
trojan|xhttp|/trojan-xh|10010|TROJAN-XHTTP
vmess|httpupgrade|/vmess-hu|10011|VMESS-HTTPUpgrade
trojan|httpupgrade|/trojan-hu|10012|TROJAN-HTTPUpgrade
EOF
}

# ---------- Kontrol service (pidfile + kill, TANPA pkill) ----------
pidfile() { echo "$RUN_DIR/${1}.pid"; }

pid_alive() { [[ -n "${1:-}" ]] && kill -0 "$1" 2>/dev/null; }

pid_from_file() {
    local f; f="$(pidfile "$1")"
    [[ -f "$f" ]] && cat "$f" 2>/dev/null || true
}

pid_write() { local f; f="$(pidfile "$1")"; mkdir -p "$RUN_DIR"; echo "$2" > "$f"; }
pid_clear() { rm -f "$(pidfile "$1")" 2>/dev/null || true; }

stop_pidfile() {  # stop_pidfile NAME  (kill lunak -> kill -9)
    local name="$1" pid; pid="$(pid_from_file "$name")"
    if [[ -z "$pid" ]]; then pid_clear "$name"; echo "stopped"; return 0; fi
    if pid_alive "$pid"; then
        kill "$pid" 2>/dev/null || true
        local i
        for i in $(seq 1 40); do
            pid_alive "$pid" || break
            sleep 0.25
        done
        if pid_alive "$pid"; then kill -9 "$pid" 2>/dev/null || true; sleep 0.3; fi
    fi
    pid_clear "$name"
    echo "stopped"
}

_launch() {  # _launch NAME CMD...  -> start background, simpan pid
    local name="$1"; shift
    _logdir_init
    nohup "$@" >>"$LOG_FILE" 2>&1 &
    local pid=$!
    sleep 0.5
    if pid_alive "$pid"; then
        pid_write "$name" "$pid"
        echo "started (pid $pid)"
        return 0
    fi
    msg_err "$name gagal start, cek $LOG_FILE"
    return 1
}

_start_xray() {
    if have_systemd; then systemctl start netmedia-xray 2>/dev/null || return 1; echo "started (systemd)"; return 0; fi
    local pid; pid="$(pid_from_file xray)"
    pid_alive "$pid" && { echo "already running (pid $pid)"; return 0; }
    _launch xray "$(xray_bin)" run -c "$CONF_DIR/config.json"
}
_stop_xray() {
    if have_systemd; then systemctl stop netmedia-xray 2>/dev/null || true; echo "stopped"; return 0; fi
    stop_pidfile xray
}
_status_xray() {
    if have_systemd; then systemctl is-active netmedia-xray 2>/dev/null || echo "inactive"; return 0; fi
    local pid; pid="$(pid_from_file xray)"
    if pid_alive "$pid"; then echo "running (pid $pid)"; else echo "stopped"; fi
}

_start_nginx() {
    if have_systemd; then systemctl start nginx 2>/dev/null || return 1; echo "started (systemd)"; return 0; fi
    if nginx_running; then echo "already running"; return 0; fi
    _logdir_init
    "$(nginx_bin)" -c "$NB/etc/nginx/nginx.conf" >>"$LOG_FILE" 2>&1 || {
        msg_err "nginx gagal start, cek $LOG_FILE"; return 1; }
    echo "started"
}
_stop_nginx() {
    if have_systemd; then systemctl stop nginx 2>/dev/null || true; echo "stopped"; return 0; fi
    "$(nginx_bin)" -s stop 2>/dev/null || true
    stop_pidfile nginx
}
_status_nginx() {
    if have_systemd; then systemctl is-active nginx 2>/dev/null || echo "inactive"; return 0; fi
    nginx_running && echo "running" || echo "stopped"
}
nginx_running() {
    local pid; pid="$(pid_from_file nginx)"
    if pid_alive "$pid"; then return 0; fi
    local f="$NB/run/nginx.pid"
    [[ -f "$f" ]] && pid_alive "$(cat "$f" 2>/dev/null)" && return 0
    return 1
}

# ---------- Cloudflare Tunnel (dipasang installer, panel hanya memantau) ----------
cf_token_file() { echo "$NB/etc/cloudflared.token"; }
cf_tunnel_status() {  # ringkas untuk menu service
    if grep -qs '^cloudflared$' /proc/[0-9]*/comm 2>/dev/null; then echo "running"; return 0; fi
    if have_systemd && systemctl is-active --quiet cloudflared 2>/dev/null; then echo "running (systemd)"; return 0; fi
    if [[ -s "$(cf_token_file)" ]]; then echo "stopped (token terpasang)"; else echo "-"; fi
}

_start_dropbear() {
    if have_systemd; then systemctl start netmedia-dropbear 2>/dev/null || return 1; echo "started (systemd)"; return 0; fi
    local pid; pid="$(pid_from_file dropbear)"
    pid_alive "$pid" && { echo "already running (pid $pid)"; return 0; }
    have_cmd dropbear || { msg_err "dropbear belum terpasang"; return 1; }
    local key="$NB/etc/dropbear/dropbear_ecdsa_host_key"
    [[ -f "$key" ]] || key="$NB/etc/dropbear/dropbear_rsa_host_key"
    _launch dropbear dropbear -F -E -r "$key" -p "127.0.0.1:$(get_env PORT_DB 143)" -j -k
}
_stop_dropbear() {
    if have_systemd; then systemctl stop netmedia-dropbear 2>/dev/null || true; echo "stopped"; return 0; fi
    stop_pidfile dropbear
}
_status_dropbear() {
    if have_systemd; then systemctl is-active netmedia-dropbear 2>/dev/null || echo "inactive"; return 0; fi
    local pid; pid="$(pid_from_file dropbear)"
    if pid_alive "$pid"; then echo "running (pid $pid)"; else echo "stopped"; fi
}

_start_bot() {
    if have_systemd; then systemctl start netmedia-bot 2>/dev/null || return 1; echo "started (systemd)"; return 0; fi
    local pid; pid="$(pid_from_file bot)"
    pid_alive "$pid" && { echo "already running (pid $pid)"; return 0; }
    _launch bot bash "$CODE_DIR/scripts/bot.sh"
}
_stop_bot() {
    if have_systemd; then systemctl stop netmedia-bot 2>/dev/null || true; echo "stopped"; return 0; fi
    stop_pidfile bot
}
_status_bot() {
    if have_systemd; then systemctl is-active netmedia-bot 2>/dev/null || echo "inactive"; return 0; fi
    local pid; pid="$(pid_from_file bot)"
    if pid_alive "$pid"; then echo "running (pid $pid)"; else echo "stopped"; fi
}

svc() {  # svc start|stop|restart|status xray|nginx|dropbear|bot
    local action="$1" name="$2"
    case "$name" in
        xray|nginx|dropbear|bot) : ;;
        netmedia-xray) name="xray" ;;
        netmedia-dropbear) name="dropbear" ;;
        netmedia-bot) name="bot" ;;
        *) msg_err "service tidak dikenal: $name"; return 1 ;;
    esac
    if [[ "${NETMEDIA_DRY_RUN:-0}" == "1" && "$action" != "status" ]]; then
        echo "dry-run: $action $name"; return 0
    fi
    case "$action" in
        start)   "_start_$name" ;;
        stop)    "_stop_$name" ;;
        restart) "_stop_$name" >/dev/null 2>&1; sleep 0.3; "_start_$name" ;;
        status)  "_status_$name" ;;
        *) msg_err "aksi tidak dikenal: $action"; return 1 ;;
    esac
}

# Port yang sedang listen oleh sebuah service (butuh ss).
svc_ports() {  # svc_ports NAME
    local pid; pid="$(pid_from_file "${1:-}")"
    [[ -n "$pid" ]] || return 0
    have_cmd ss || return 0
    ss -ltnp 2>/dev/null | awk -v p="pid=${pid}," 'index($0,p){n=split($4,a,":"); print a[n]}' \
        | sort -un | paste -sd, - 2>/dev/null || true
}

# Laporan status layanan (plain text, dipakai menu 5 dan bot).
service_report() {
    local pair name label st pid ports
    for pair in xray:Xray nginx:Nginx dropbear:Dropbear bot:Bot; do
        name="${pair%%:*}"; label="${pair#*:}"
        st="$(svc status "$name" 2>/dev/null || echo '-')"
        pid="$(pid_from_file "$name")"
        ports="$(svc_ports "$name")"
        printf "%-10s : %s" "$label" "$st"
        [[ -n "$pid" ]] && printf "  pid %s" "$pid"
        [[ -n "$ports" ]] && printf "  port %s" "$ports"
        printf "\n"
    done
}

# Ringkasan vnstat: daemon + trafik hari ini.
vnstat_report() {
    if ! have_cmd vnstat; then
        echo "vnstat    : tidak terpasang (apt-get install -y vnstat vnstati)"
        return 0
    fi
    if have_cmd pgrep && pgrep -x vnstatd >/dev/null 2>&1; then
        echo "vnstatd   : running (pid $(pgrep -x vnstatd | head -1))"
    else
        echo "vnstatd   : stopped (trafik harian tidak bertambah)"
    fi
    vnstat --oneline 2>/dev/null || true
}

# ---------- Telegram ----------
tg_enabled() {
    [[ -n "$(get_env BOT_TOKEN '')" && -n "$(get_env CHAT_ID '')" ]]
}

tg_send() {  # tg_send "teks (HTML)"
    local bot chat
    bot="$(get_env BOT_TOKEN '')"; chat="$(get_env CHAT_ID '')"
    [[ -z "$bot" || -z "$chat" ]] && return 1
    curl -fsS --max-time 12 "https://api.telegram.org/bot${bot}/sendMessage" \
        --data-urlencode "chat_id=${chat}" \
        --data-urlencode "text=$1" \
        --data-urlencode "parse_mode=HTML" \
        --data-urlencode "disable_web_page_preview=true" >/dev/null 2>&1
}

tg_doc() {  # tg_doc FILE [caption]
    local bot chat
    bot="$(get_env BOT_TOKEN '')"; chat="$(get_env CHAT_ID '')"
    [[ -z "$bot" || -z "$chat" || ! -f "$1" ]] && return 1
    curl -fsS --max-time 60 "https://api.telegram.org/bot${bot}/sendDocument" \
        -F "chat_id=${chat}" -F "document=@$1" \
        -F "caption=${2:-}" >/dev/null 2>&1
}

# ---------- Backup ----------
do_backup() {  # do_backup [outdir] [--encrypt] -> cetak path file
    local outdir="${1:-$BACKUP_DIR}" mode="${2:-}" ts f pass=""
    mkdir -p "$PANEL_DIR" "$outdir"
    ts="$(date +%Y%m%d-%H%M%S)"
    f="$outdir/netmedia-backup-$ts.tar.gz"
    tar -czf "$f" -C "$(dirname "$PANEL_DIR")" "$(basename "$PANEL_DIR")" 2>/dev/null || return 1
    if [[ "$mode" == "--encrypt" ]]; then
        pass="${BACKUP_PASS:-}"
        [[ -z "$pass" ]] && { rm -f "$f"; msg_err "BACKUP_PASS kosong, backup dibatalkan" >&2; return 1; }
        if ! openssl enc -aes-256-cbc -salt -pbkdf2 -pass "pass:$pass" -in "$f" -out "$f.enc" 2>/dev/null; then
            rm -f "$f"; msg_err "enkripsi backup gagal" >&2; return 1
        fi
        rm -f "$f"; f="$f.enc"
    fi
    log "backup ok: $f"
    echo "$f"
}

backup_prune() {  # backup_prune [hari]
    local days="${1:-7}"
    find "$BACKUP_DIR" -maxdepth 1 -name 'netmedia-backup-*' -mtime +"$days" -delete 2>/dev/null || true
}

# ---------- Reload konfigurasi ----------
reload_xray() {  # regenerate config + restart, dengan validasi
    local out; out="$(mktemp "${TMPDIR:-/tmp}/xray.XXXXXX.json")"
    if ! bash "$CODE_DIR/lib/gen-xray.sh" > "$out" 2>/dev/null; then
        msg_err "generate config gagal"; rm -f "$out"; return 1
    fi
    if ! xray_config_ok "$out"; then
        msg_err "config Xray tidak valid, perubahan dibatalkan"
        rm -f "$out"; return 1
    fi
    local prev=""
    [[ -f "$CONF_DIR/config.json" ]] && prev="$(mktemp "${TMPDIR:-/tmp}/xray.prev.XXXXXX")" && cp -p "$CONF_DIR/config.json" "$prev"
    install -m 600 "$out" "$CONF_DIR/config.json"
    rm -f "$out"
    if ! svc restart xray >/dev/null 2>&1; then
        if [[ -n "$prev" ]]; then cp -p "$prev" "$CONF_DIR/config.json"; svc restart xray >/dev/null 2>&1 || true; fi
        rm -f "$prev"
        msg_err "Xray gagal restart, config lama dikembalikan"
        return 1
    fi
    rm -f "$prev"
    log "config xray di-reload ($(users_count_active) user aktif)"
    return 0
}

xray_config_ok() {  # xray_config_ok FILE
    local f="$1" xb
    xb="$(xray_bin)"
    if [[ -x "$xb" ]]; then
        "$xb" -test -c "$f" >/dev/null 2>&1
        return $?
    fi
    # tanpa binary xray: minimal cek brace & key wajib
    local in out
    in=$(tr -cd '{' < "$f" | wc -c); out=$(tr -cd '}' < "$f" | wc -c)
    [[ "$in" == "$out" ]] && grep -q '"inbounds"' "$f" && grep -q '"outbounds"' "$f"
}

# ---------- Statistik Xray (API 10085) ----------
stats_raw() {  # stats_raw [pattern] -> baris "name|value"
    local xb pattern="${1:-}" out
    xb="$(xray_bin)"
    [[ -x "$xb" ]] || return 1
    if [[ -n "$pattern" ]]; then
        out="$("$xb" api statsquery --server=127.0.0.1:10085 -pattern "$pattern" 2>/dev/null)" || return 1
    else
        out="$("$xb" api statsquery --server=127.0.0.1:10085 2>/dev/null)" || return 1
    fi
    # Xray 25+ mengeluarkan JSON ({"stat":[{"name":...,"value":...}]});
    # versi lama mengeluarkan teks protobuf (name: / value:).
    if printf '%s' "$out" | grep -q '"stat"'; then
        if command -v python3 >/dev/null 2>&1; then
            printf '%s' "$out" | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
for s in d.get("stat", []):
    n, v = s.get("name"), s.get("value")
    if n and isinstance(v, int):
        print("%s|%d" % (n, v))
'
            return 0
        fi
        # fallback tanpa python3: ambil pasangan "name"/"value" berurutan
        printf '%s' "$out" | tr -d '\n' | grep -oE '"name"[[:space:]]*:[[:space:]]*"[^"]*"[[:space:]]*,[[:space:]]*"value"[[:space:]]*:[[:space:]]*[0-9]+' \
            | sed -E 's/"name"[[:space:]]*:[[:space:]]*"([^"]*)".*"value"[[:space:]]*:[[:space:]]*([0-9]+)/\1|\2/'
        return 0
    fi
    printf '%s\n' "$out" | awk '
        /name: / { n=$0; sub(/.*name: "/,"",n); sub(/".*/,"",n) }
        /value: / { v=$0; sub(/.*value: /,"",v); sub(/[^0-9].*/,"",v); if (n!="") print n "|" v; n="" }'
}

# Stats Xray versi baru mengeluarkan JSON ({"stat":[{"name":...,"value":...}]}),
# versi lama mengeluarkan teks protobuf. Normalisasi ke baris "name|value".
stats_lines() {  # stats_lines [pattern] -> "name|value" per baris
    local out
    out="$(stats_raw "$@")" || return 1
    printf '%s\n' "$out"
}

user_traffic() {  # user_traffic USER -> "uplink|downlink" (byte)
    local u="$1" up=0 down=0 name val
    while IFS='|' read -r name val; do
        [[ "$val" =~ ^[0-9]+$ ]] || continue
        case "$name" in
            "user>>>${u}>>>traffic>>>uplink")   up="$val" ;;
            "user>>>${u}>>>traffic>>>downlink") down="$val" ;;
        esac
    done < <(stats_raw "user>>>${u}>>>traffic>>>" 2>/dev/null || true)
    echo "${up}|${down}"
}

stats_reset() {  # stats_reset [pattern]
    local xb; xb="$(xray_bin)"; [[ -x "$xb" ]] || return 1
    "$xb" api statsquery --server=127.0.0.1:10085 -pattern "${1:-}" -reset >/dev/null 2>&1
}

# File konfigurasi nginx yang BENAR-BENAR dibaca: sites-enabled bila ada,
# selain itu sites-available. Menulis ke file yang tidak dimuat = perubahan hilang.
nginx_site_conf() {
    local en="$NB/etc/nginx/sites-enabled/netmedia.conf"
    local av="$NB/etc/nginx/sites-available/netmedia.conf"
    if [[ -e "$en" || -L "$en" ]]; then echo "$en"; else echo "$av"; fi
}

reload_nginx() {
    local conf; conf="$(nginx_site_conf)"
    # temp di luar sites-enabled: file *.conf di sana ikut dimuat nginx
    local tmp; tmp="$(mktemp "${TMPDIR:-/tmp}/netmedia-nginx.XXXXXX")"
    bash "$CODE_DIR/lib/gen-nginx.sh" > "$tmp" 2>/dev/null || { rm -f "$tmp"; msg_err "generate nginx gagal"; return 1; }
    if "$(nginx_bin)" -t -c "$NB/etc/nginx/nginx.conf" >/dev/null 2>&1; then
        mv "$tmp" "$conf"
        if have_systemd; then systemctl reload nginx 2>/dev/null || systemctl restart nginx 2>/dev/null || true
        else "$(nginx_bin)" -s reload 2>/dev/null || true; fi
        log "nginx di-reload"
        return 0
    fi
    mv "$tmp" "$conf"
    msg_err "nginx -t gagal, cek $conf"
    return 1
}

# ---------- Bug registry (v2.2+) ----------
# Dimuat terakhir karena bugs.sh memakai fungsi dari common.sh.
if [[ -f "$CODE_DIR/lib/bugs.sh" ]]; then
    . "$CODE_DIR/lib/bugs.sh"
fi
