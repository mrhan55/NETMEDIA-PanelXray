#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — scripts/add-ssh-user.sh
#  Tambah/ubah user SSH sistem + expiry.
#  Pemakaian: add-ssh-user.sh USER PASSWORD EXPIRY_HARI
#  Shell /bin/bash: WAJIB, kalau nologin maka SSH-over-WS mati.
# ============================================================
set -euo pipefail
USER_="${1:-}"; PASS_="${2:-}"; EXP_DAYS="${3:-30}"
[[ -z "$USER_" || -z "$PASS_" ]] && { echo "pemakaian: $0 USER PASSWORD [DAYS]"; exit 1; }

EXP_DATE="never"
if [[ "$EXP_DAYS" != "0" ]]; then
    EXP_DATE="$(date -d "+${EXP_DAYS} days" +%Y-%m-%d 2>/dev/null || date -v+${EXP_DAYS}d +%Y-%m-%d 2>/dev/null || echo never)"
fi

if id "$USER_" >/dev/null 2>&1; then
    usermod -s /bin/bash "$USER_" 2>/dev/null || true
else
    useradd -m -s /bin/bash "$USER_" 2>/dev/null \
        || useradd -s /bin/bash "$USER_" 2>/dev/null \
        || adduser -D -s /bin/sh "$USER_" 2>/dev/null \
        || { echo "gagal useradd $USER_"; exit 1; }
fi
echo "$USER_:$PASS_" | chpasswd
if [[ "$EXP_DATE" != "never" ]]; then
    chage -E "$EXP_DATE" "$USER_" 2>/dev/null || passwd -e "$USER_" 2>/dev/null || true
fi
echo "OK: $USER_ (exp $EXP_DATE)"
