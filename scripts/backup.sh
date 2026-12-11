#!/usr/bin/env bash
# Backup config panel + kirim notifikasi Telegram
. /etc/netmedia-panel/../netmedia-panel/lib/common.sh 2>/dev/null \
  || . /root/NETMEDIA-PanelXray/lib/common.sh 2>/dev/null \
  || true

BACKUP_DIR="${BACKUP_DIR:-/root/backups}"
KEEP_DAYS=7

F=$(do_backup "$BACKUP_DIR") || { echo "backup gagal"; exit 1; }
# Hapus backup > KEEP_DAYS
find "$BACKUP_DIR" -name 'netmedia-backup-*.tar.gz' -mtime +${KEEP_DAYS} -delete 2>/dev/null

# Kirim via Telegram jika bot token & chat id tersedia
if [[ -f "$ENV_FILE" ]]; then
    . "$ENV_FILE"
    if [[ -n "${BOT_TOKEN:-}" && -n "${CHAT_ID:-}" ]]; then
        SIZE=$(du -h "$F" | awk '{print $1}')
        curl -s --max-time 20 "https://api.telegram.org/bot${BOT_TOKEN}/sendDocument" \
            -F chat_id="$CHAT_ID" -F document=@"$F" \
            -F caption="Backup NETMEDIA-PanelXray (${SIZE})" >/dev/null
    fi
fi
echo "backup selesai: $F"
