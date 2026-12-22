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
[[ -f "$BASE/lib/bot-menu.sh" ]] && . "$BASE/lib/bot-menu.sh"

BOT="$(get_env BOT_TOKEN '')"
ADMIN_CHAT="$(get_env CHAT_ID '')"
[[ -n "$BOT" ]] || { msg_err "BOT_TOKEN belum diset di $ENV_FILE."; exit 1; }

API="https://api.telegram.org/bot${BOT}"
OFFSET=0

send() {  # send CHAT_ID TEXT [REPLY_MARKUP_JSON]
    local chat="$1" text="$2" kb="${3:-}" args
    args=(--data-urlencode "chat_id=$chat"
          --data-urlencode "text=$text"
          --data-urlencode "parse_mode=HTML"
          --data-urlencode "disable_web_page_preview=true")
    [[ -n "$kb" ]] && args+=(--data-urlencode "reply_markup=$kb")
    curl -fsS --max-time 12 "$API/sendMessage" "${args[@]}" >/dev/null 2>&1
}

edit_menu() {  # edit_menu CHAT MSG_ID TEXT [REPLY_MARKUP_JSON]
    local chat="$1" mid="$2" text="$3" kb="${4:-}" args
    args=(--data-urlencode "chat_id=$chat"
          --data-urlencode "message_id=$mid"
          --data-urlencode "text=$text"
          --data-urlencode "parse_mode=HTML"
          --data-urlencode "disable_web_page_preview=true")
    [[ -n "$kb" ]] && args+=(--data-urlencode "reply_markup=$kb")
    curl -fsS --max-time 12 "$API/editMessageText" "${args[@]}" >/dev/null 2>&1
}

answer_cb() {  # answer_cb CALLBACK_ID [TEXT]
    local id="$1" text="${2:-}"
    [[ -z "$id" ]] && return 0
    curl -fsS --max-time 10 "$API/answerCallbackQuery" \
        --data-urlencode "callback_query_id=$id" \
        --data-urlencode "text=$text" >/dev/null 2>&1 || true
}

set_commands() {
    type bot_commands_json >/dev/null 2>&1 || return 0
    local json out i
    json="$(bot_commands_json)"
    for i in 1 2 3; do
        out="$(curl -sS --max-time 10 "$API/setMyCommands" \
            -H 'Content-Type: application/json' \
            --data "$json" 2>&1)"
        case "$out" in
            *'"ok":true'*) echo "Command menu terdaftar."; return 0 ;;
        esac
        sleep 2
    done
    echo "PERINGATAN: setMyCommands gagal: ${out:-tanpa balasan}" >&2
}

send_file() {  # send_file CHAT_ID FILE [caption]
    local chat="$1" file="$2" cap="${3:-}"
    curl -fsS --max-time 90 "$API/sendDocument" \
        -F "chat_id=$chat" -F "document=@$file" -F "caption=$cap" >/dev/null 2>&1
}

# Parser update telegram:
#   msg|update_id|chat_id|text
#   cb|update_id|chat_id|message_id|callback_id|data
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
    uid = u.get("update_id", 0)
    cb = u.get("callback_query")
    if cb:
        msg = cb.get("message") or {}
        chat = (msg.get("chat") or {}).get("id", "")
        print("cb|%s|%s|%s|%s|%s" % (uid, chat, msg.get("message_id", ""), cb.get("id", ""), cb.get("data", "")))
        continue
    m = u.get("message") or u.get("channel_post") or {}
    text = (m.get("text") or "").replace("\n", " ")
    chat = (m.get("chat") or {}).get("id", "")
    print("msg|%s|%s|%s" % (uid, chat, text))'
    else
        # fallback grep: hanya pesan teks, 1 update per respons
        printf '%s' "$raw" | grep -o '"update_id":[0-9]*' | head -1 | cut -d: -f2 \
            | while read -r uid; do
                local chat text
                chat=$(printf '%s' "$raw" | grep -o '"chat":{"id":[0-9-]*' | head -1 | sed 's/.*://')
                text=$(printf '%s' "$raw" | grep -o '"text":"[^"]*"' | head -1 | sed 's/"text":"//; s/"$//')
                echo "msg|${uid}|${chat}|${text}"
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
            resp="<b>Perintah tersedia:</b>
/add USER PASS DAY   - tambah akun
/del USER            - hapus akun
/list                - daftar user aktif
/info USER           - info + link akun
/renew USER DAY      - perpanjang expiry
/passwd USER PASS    - ganti password
/bughost HOST        - set bug host
/bug                 - kelola bug &amp; SNI
/status              - status layanan
/restart             - restart Xray
/backup              - backup database
/traffic             - trafik per user
/help                - bantuan ini"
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
        /bug)
            bugs_init
            if [[ -z "$args" ]]; then
                resp="<b>Bug &amp; SNI</b> (aktif: #$(bug_active))"$'\n'
                resp+="<pre>$(bug_table 2>/dev/null | sed -e 's/&/\\&amp;/g' -e 's/</\\&lt;/g' -e 's/>/\\&gt;/g')</pre>"$'\n'
                resp+="Set aktif: /bug ID   |   0 = polos"
            elif [[ "$args" == "0" ]]; then
                bug_set_active ""
                reload_xray >/dev/null 2>&1 || true
                resp="Bug dinonaktifkan (config polos)."
            elif [[ -n "$(bug_get "$args" 2>/dev/null)" ]]; then
                bug_set_active "$args"
                reload_xray >/dev/null 2>&1 || true
                resp="Bug aktif: #$args"
            else
                resp="Bug #$args tidak ada. /bug untuk daftar."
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
            svc restart xray >/dev/null 2>&1
            if svc status xray >/dev/null 2>&1; then
                resp="Xray di-restart: $(svc status xray 2>/dev/null)"
            else
                resp="Gagal restart Xray, cek log. (manual: svc restart xray)"
            fi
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

set_commands
echo "Bot NETMEDIA-PanelXray jalan. Long-polling..."
while true; do
    RAW="$(curl -fsS --max-time 45 "$API/getUpdates?offset=$((OFFSET+1))&timeout=30" 2>/dev/null || echo '{"result":[]}')"
    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        kind="${line%%|*}"
        if [[ "$kind" == "cb" ]]; then
            # cb|update_id|chat|message_id|callback_id|data
            IFS='|' read -r _ uid chat mid cbq data <<< "$line"
            [[ "$uid" =~ ^[0-9]+$ ]] && OFFSET="$uid"
            if [[ -n "$ADMIN_CHAT" && "$chat" != "$ADMIN_CHAT" ]]; then
                answer_cb "$cbq" ""
                continue
            fi
            answer_cb "$cbq" ""
            bot_cb "$data"
            if [[ -n "$CB_FILE" && -f "$CB_FILE" ]]; then
                send_file "$chat" "$CB_FILE" "$CB_TEXT"
            elif (( ${#CB_TEXT} > 4000 )); then
                # Teks kepanjangan: pecah jadi beberapa pesan biasa (bukan file), lalu kirim menu.
                chunk=""; first=1
                while IFS= read -r line2 || [[ -n "$line2" ]]; do
                    if (( ${#chunk} + ${#line2} + 1 > 3500 )); then
                        send "$chat" "$chunk" "$( (( first )) && echo "$CB_KB" )"
                        first=0; chunk=""
                    fi
                    chunk+="${line2}"$'\n'
                done <<< "$CB_TEXT"
                [[ -n "$chunk" ]] && send "$chat" "$chunk" "$( (( first )) && echo "$CB_KB" )"
                (( first )) || send "$chat" "Pilih lagi:" "$CB_KB"
            elif ! edit_menu "$chat" "$mid" "$CB_TEXT" "$CB_KB"; then
                send "$chat" "$CB_TEXT" "$CB_KB"
            fi
            continue
        fi
        # msg|update_id|chat|text
        IFS='|' read -r _ uid chat text <<< "$line"
        [[ "$uid" =~ ^[0-9]+$ ]] && OFFSET="$uid"
        [[ -n "$ADMIN_CHAT" && "$chat" != "$ADMIN_CHAT" ]] && continue
        cb="$(bot_reply_to_cb "$text")"
        if [[ -n "$cb" ]]; then
            bot_cb "$cb"
            send "$chat" "$CB_TEXT" "$CB_KB"
            continue
        fi
        if [[ "$text" != /* ]] && bstate_get | grep -q '^add|'; then
            # pesan tombol/reply keyboard TIDAK boleh tertelan wizard
            if [[ -n "$(bot_reply_to_cb "$text")" ]]; then
                bstate_clear
            elif bot_wizard_add "$text"; then
                send "$chat" "$CB_TEXT" "$CB_KB"
                continue
            fi
        fi
        if [[ "$text" == "/start" || "$text" == "/menu" ]]; then
            # Hanya menu utama DI DALAM chat (inline). Reply keyboard bawah
            # dikirim sekali per chat saja supaya tidak dobel.
            kbmark="$RUN_DIR/bot_kb_sent_${chat}"
            if [[ ! -f "$kbmark" ]]; then
                send "$chat" "Menu bawah diaktifkan. Ketik /start kapan saja." "$(reply_main)"
                : > "$kbmark" 2>/dev/null || true
            fi
            bot_cb "main"
            send "$chat" "$CB_TEXT" "$CB_KB"
            continue
        fi
        handle_cmd "$uid|$chat|$text"
    done < <(parse_updates "$RAW")
    sleep 1
done
