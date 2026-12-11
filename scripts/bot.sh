#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — scripts/bot.sh
#  Bot Telegram polling (long-poll) utk manage panel via chat.
#  Perintah: /add /del /list /info /bughost /backup
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$SCRIPT_DIR/lib/common.sh"

panel_env >/dev/null 2>&1 || true
BOT="${BOT_TOKEN:-}"
[[ -z "$BOT" ]] && { echo "BOT_TOKEN belum diset."; exit 1; }

OFFSET=0
echo "Bot Telegram jalan (netmedia-panel)."
while true; do
    UP=$(curl -s --max-time 30 "https://api.telegram.org/bot${BOT}/getUpdates?offset=$((OFFSET+1))&timeout=25" || true)
    NTOTAL=$(echo "$UP" | jq -r '.result|length' 2>/dev/null || echo 0)
    if [[ "$NTOTAL" -gt 0 ]]; then
        echo "$UP" | jq -c '.result[]' 2>/dev/null | while read -r upd; do
            UPDATE_ID=$(echo "$upd" | jq -r '.update_id')
            OFFSET=$UPDATE_ID
            MSG=$(echo "$upd" | jq -r '.message.text // empty' 2>/dev/null)
            CHAT=$(echo "$upd" | jq -r '.message.chat.id' 2>/dev/null)
            FROM=$(echo "$upd" | jq -r '.message.from.username // "?"' 2>/dev/null)
            [[ -z "$MSG" ]] && continue
            CMD=$(echo "$MSG" | awk '{print $1}')
            ARGS=${MSG#* }  # setelah spasi pertama
            RESP=""
            case "$CMD" in
                /start) RESP="NETMEDIA-PanelXray OK. Ketik /help" ;;
                /help)  RESP="/add USER PASS DAY | /del USER | /list | /info USER | /bughost X | /backup" ;;
                /list)  RESP=$(awk -F'|' '{printf "• %s (exp %s)\n", $1, $4}' "$USER_DB") ;;
                /add)
                    set -- $ARGS
                    [[ $# -lt 3 ]] && RESP="Format: /add USER PASS DAY" || {
                        user_add "$1" "$(uuid_gen)" "$2" "$(( $(date +%s) + $3*86400 ))" "vless,vmess,trojan"
                        bash "$SCRIPT_DIR/scripts/add-ssh-user.sh" "$1" "$2" "$3" >/dev/null
                        bash "$SCRIPT_DIR/lib/gen-xray.sh" > "$CONF_DIR/config.json"
                        svc_run restart netmedia-xray >/dev/null 2>&1
                        RESP="User $1 ditambah (exp $3 hari)." ; }
                    ;;
                /del)  user_del "$ARGS"; userdel "$ARGS" 2>/dev/null || true; RESP="User $ARGS dihapus." ;;
                /bughost) set_env BUG_HOST "$ARGS"; bash "$SCRIPT_DIR/lib/gen-xray.sh" > "$CONF_DIR/config.json"; svc_run restart netmedia-xray >/dev/null 2>&1; RESP="Bug host: $ARGS" ;;
                /backup) R=$(do_backup); RESP="Backup OK: $R" ;;
                *) RESP="Perintah tidak dikenal: $CMD" ;;
            esac
            [[ -n "$RESP" ]] && curl -s --max-time 10 "https://api.telegram.org/bot${BOT}/sendMessage" \
                -d chat_id="$CHAT" -d text="$RESP" >/dev/null 2>&1
        done
    fi
    sleep 1
done
