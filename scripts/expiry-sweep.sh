#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — scripts/expiry-sweep.sh
#  Cek user expired: hapus dari DB + user Linux + reload Xray,
#  kirim notifikasi Telegram. Dipanggil cron tiap 10 menit.
# ============================================================
set -uo pipefail
BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$BASE/lib/common.sh"

NOW="$(date +%s)"
CHANGED=0
NOTIFIED_ANY=""

while IFS='|' read -r u uuid pass exp proto; do
    [[ -z "$u" ]] && continue
    if is_epoch "$exp" && [[ "$exp" -gt 0 && "$exp" -le "$NOW" ]]; then
        msg="⏰ User <b>$u</b> expired ($(fmt_exp "$exp")). Akun dihapus."
        # kirim notifikasi SEKALI (pakai file tanda)
        flag="$RUN_DIR/notified-$u"
        if [[ ! -f "$flag" ]]; then
            tg_send "$msg" || true
            touch "$flag"
            NOTIFIED_ANY="$NOTIFIED_ANY $u"
        fi
        # hapus dari DB + OS
        user_del "$u"
        userdel "$u" 2>/dev/null || true
        CHANGED=1
        log "expired user dihapus: $u"
    fi
done < <([[ -f "$USER_DB" ]] && cat "$USER_DB" || true)

if [[ "$CHANGED" -eq 1 ]]; then
    bash "$BASE/lib/gen-xray.sh" > "$CONF_DIR/config.json.new" 2>/dev/null || exit 1
    xray_config_ok "$CONF_DIR/config.json.new" || exit 1
    mv "$CONF_DIR/config.json.new" "$CONF_DIR/config.json"
    svc restart xray >/dev/null 2>&1 || true
    log "expiry-sweep: config di-reload"
fi
exit 0
