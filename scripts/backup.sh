#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — scripts/backup.sh
#  Backup /etc/netmedia-panel -> tar.gz, kirim ke Telegram, prune 7 hari.
#  Dipanggil cron 03:00. Aman dijalankan manual.
# ============================================================
set -uo pipefail
BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export NETMEDIA_CODE_DIR="${NETMEDIA_CODE_DIR:-$BASE}"
. "$BASE/lib/common.sh"

KEEP_DAYS="${KEEP_DAYS:-7}"

MODE=""
[[ -n "${BACKUP_PASS:-}" ]] && MODE="--encrypt"
F="$(do_backup "$BACKUP_DIR" "$MODE")" || { log "backup GAGAL"; echo "backup gagal"; exit 1; }
backup_prune "$KEEP_DAYS"
SIZE="$(du -h "$F" 2>/dev/null | awk '{print $1}')"
log "backup selesai: $F ($SIZE)"

# Kirim ke Telegram jika bot aktif
if tg_enabled; then
    if tg_doc "$F" "Backup NETMEDIA-PanelXray (${SIZE}) - $(date '+%F %T')"; then
        log "backup terkirim ke Telegram"
    else
        log "kirim backup ke Telegram gagal"
    fi
fi
echo "backup selesai: $F"
