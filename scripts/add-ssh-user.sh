#!/usr/bin/env bash
# Tambah user SSH (Linux) dengan expiry via usermod -e
# Pemakaian: add-ssh-user.sh USER PASSWORD EXPIRY_HARI
set -euo pipefail
USER_="$1"; PASS_="$2"; EXP_DAYS="${3:-30}"
EXP_DATE=$(date -d "+${EXP_DAYS} days" +%Y-%m-%d)

if id "$USER_" &>/dev/null; then
    echo "$USER_:$PASS_" | chpasswd
else
    useradd -M -N -s /usr/sbin/nologin -e "$EXP_DATE" "$USER_" 2>/dev/null \
        || useradd -M -s /usr/sbin/nologin -e "$EXP_DATE" "$USER_"
    echo "$USER_:$PASS_" | chpasswd
fi
chage -E "$EXP_DATE" "$USER_" 2>/dev/null || true
echo "OK: $USER_ (exp $EXP_DATE)"
