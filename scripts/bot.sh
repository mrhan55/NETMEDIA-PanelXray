#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — scripts/bot.sh
#  Bot Telegram long-poll (tanpa jq; parser: python3/grep fallback).
#  Hanya melayani CHAT_ID admin.
#
#  Perintah:
#    /start /help
#    /add USER PASS DAY | /del USER | /list | /info USER
#    /renew USER DAY | /passwd USER PASS
#    /bughost HOST | /status | /restart | /backup | /traffic
# ============================================================
set -uo pipefail
BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$BASE/lib/common.sh"

BOT="$(get_env BOT_TOKEN '')"
ADMIN_CHAT="$(get_env CHAT_ID '')"
[[ -n "$BOT" ]] || { msg_err "BOT_TOKEN belum diset di $ENV_FILE."; exit 1; }

API="https://api.telegram.org/bot${BOT}"
OFFSET=0

send() {  # send CHAT_ID TEXT
    local chat="$1" text="$2"
    curl -fsS --max-time 12 "$API/sendMessage" \
        --data-urlencode "chat_id=$chat" \
        --data-urlencode "text=$text" \
        --data-urlencode "parse_mode=HTML" \
        --data-urlencode "disable_web_page_preview=true" >/dev/null 2>&1
}

send_file() {  # send_file CHAT_ID FILE [caption]
    local chat="$1" file="$2" cap="${3:-}"
    curl -fsS --max-time 90 "$API/sendDocument" \
        -F "chat_id=$chat" -F "document=@$file" -F "caption=$cap" >/dev/null 2>&1
}

# Parser update telegram: cetak "update_id|chat_id|text" per baris.
parse_updates() {
    local raw="$1"
    if have_cmd python3; then
        printf '%s' "$raw" | python3 -c '
import sys, json
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
for u in data.get("result", []) or []:
    m = u.get("message") or u.get("channel_post") or {}
    text = m.get("text") or ""
    chat = (m.get("chat") or {}).get("id", "")
    print(str(u.get("update_id",0)) + "|" + str(chat) + "|" + text)'
    else
        # fallback grep: asumsi 1 update per respons, format sederhana
        printf '%s' "$raw" | grep -o '"update_id":[0-9]*' | head -1 | cut -d: -f2 \
            | while read -r uid; do
                local chat text
                chat=$(printf '%s' "$raw" | grep -o '"chat":{"id":[0-9-]*' | head -1 | sed 's/.*://')
                text=$(printf '%s' "$raw" | grep -o '"text":"[^"]*"' | head -1 | sed 's/"text":"//; s/"$//')
                echo "${uid}|${chat}|${text}"
              done
    fi
}

handle_cmd() {  # handle_cmd "user_line"  -> RESP terisi
    local line="$1" chat="" text="" resp=""
    IFS='|' read -r uid chat text <<< "$line"
    [[ -n "$ADMIN_CHAT" && "$chat" != "$ADMIN_CHAT" ]] && return 0  # bukan admin
    local cmd args
    cmd="$(echo "$text" | awk '{print $1}')"
    args="${text#* }"; [[ "$args" == "$text" ]] && args=""

    case "$cmd" in
        /start) resp="NETMEDIA-PanelXray siap. Ketik /help" ;;
        /help)
            resp="/add USER PASS DAY | /del USER | /list | /info USER
/renew USER DAY | /passwd USER PASS | /bughost HOST
/status | /restart | /backup | /traffic"
            ;;
        /list)
            resp="User aktif ($(users_count_active)):
"
            while IFS='|' read -r u uuid pw ex pt; do
                [[ -z "$u" ]] && continue
                is_expired "$ex" && continue
                resp+="• $u — $(fmt_exp "$ex") — $pt
"
            done < "$USER_DB"
            ;;
        /add)
            set -- $args
            if [[ $# -lt 3 ]]; then resp="Format: /add USER PASS DAY"; else
                if user_exists "$1"; then
                    resp="User $1 sudah ada."
                else
                    local exp; exp="$(expiry_from_days "$3")"
                    user_add "$1" "$(uuid_gen)" "$2" "$exp" "vless,vmess,trojan"
                    bash "$BASE/scripts/add-ssh-user.sh" "$1" "$2" "$3" >/dev/null 2>&1 || true
                    if reload_xray >/dev/null 2>&1; then
                        resp="✅ User $1 ditambah (exp $(fmt_exp "$exp"))."
                    else
                        resp="User $1 ditambah di DB, reload Xray gagal (cek log)."
                    fi
                fi
            fi
            ;;
        /del)
            if ! user_exists "$args"; then resp="User $args tidak ada."; else
                user_del "$args"
                userdel "$args" 2>/dev/null || true
                reload_xray >/dev/null 2>&1 || true
                resp="User $args dihapus."
            fi
            ;;
        /info)
            if ! user_exists "$args"; then resp="User $args tidak ada."; else
                resp="$(bash "$BASE/lib/gen-links.sh" "$args" --raw 2>/dev/null)"
                [[ -z "$resp" ]] && resp="Gagal generate link."
            fi
            ;;
        /renew)
            set -- $args
            if [[ $# -lt 2 ]]; then resp="Format: /renew USER DAY"; else
                if ! user_exists "$1"; then resp="User $1 tidak ada."; else
                    local exp; exp="$(expiry_from_days "$2")"
                    user_expiry_set "$1" "$exp"
                    chage -E "$(fmt_exp "$exp")" "$1" 2>/dev/null || true
                    resp="User $1 diperpanjang sd $(fmt_exp "$exp")."
                fi
            fi
            ;;
        /passwd)
            set -- $args
            if [[ $# -lt 2 ]]; then resp="Format: /passwd USER PASS"; else
                if ! user_exists "$1"; then resp="User $1 tidak ada."; else
                    local tmp; tmp="$(mktemp)"
                    awk -F'|' -v u="$1" -v p="$2" 'BEGIN{OFS="|"}$1==u{$3=p}{print}' "$USER_DB" > "$tmp" \
                        && mv "$tmp" "$USER_DB"
                    echo "$1:$2" | chpasswd 2>/dev/null || true
                    resp="Password $1 diubah."
                fi
            fi
            ;;
        /bughost)
            set_env BUG_HOST "$args"
            reload_xray >/dev/null 2>&1 || true
            resp="Bug host: ${args:-kosong}"
            ;;
        /status)
            resp="Xray: $(svc status xray 2>/dev/null)
Nginx: $(svc status nginx 2>/dev/null)
Dropbear: $(svc status dropbear 2>/dev/null)
User aktif: $(users_count_active)"
            ;;
        /restart)
            resp="Restart Xray..."
            svc restart xray >/dev/null 2>&1
            resp="Xray di-restart: $(svc status xray 2>/dev/null)"
            ;;
        /traffic)
            resp=""
            while IFS='|' read -r u _ _ _ _; do
                [[ -z "$u" ]] && continue
                is_expired "$(user_get "$u" | cut -d'|' -f4)" && continue
                IFS='|' read -r up down <<< "$(user_traffic "$u")"
                resp+="• $u: ↑$(fmt_bytes "$up") ↓$(fmt_bytes "$down")"$'\n'
            done < "$USER_DB"
            [[ -z "$resp" ]] && resp="Belum ada pemakaian tercatat."
            ;;
        /backup)
            if resp="$(do_backup)"; then
                send_file "$chat" "$resp" "Backup $(date '+%F %T')"
                backup_prune 7
                resp=""
            else
                resp="Backup gagal."
            fi
            ;;
        *) resp="Perintah tidak dikenal: $cmd. Ketik /help" ;;
    esac
    [[ -n "$resp" ]] && send "$chat" "$resp"
}

echo "Bot NETMEDIA-PanelXray jalan. Long-polling..."
while true; do
    RAW="$(curl -fsS --max-time 45 "$API/getUpdates?offset=$((OFFSET+1))&timeout=30" 2>/dev/null || echo '{"result":[]}')"
    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        uid="$(echo "$line" | cut -d'|' -f1)"
        [[ "$uid" =~ ^[0-9]+$ ]] && OFFSET="$uid"
        handle_cmd "$line"
    done < <(parse_updates "$RAW")
    sleep 1
done
