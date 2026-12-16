#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/gen-sub.sh
#  Generate halaman subscription HTML ber-tab per akun.
#    gen-sub.sh            -> render semua akun (SUB_DIR)
#    gen-sub.sh USER      -> render 1 akun
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# di repo: <root>/lib/gen-sub.sh ; di VPS: /opt/netmedia-panel/lib/gen-sub.sh
LIB_DIR="$SCRIPT_DIR"
[[ -f "$LIB_DIR/common.sh" ]] || LIB_DIR="$SCRIPT_DIR/lib"
. "$LIB_DIR/common.sh"
. "$LIB_DIR/vpn.sh"
. "$LIB_DIR/sub.sh"

TARGET="${1:-}"

if [[ -n "$TARGET" ]]; then
    sub_write_one "$TARGET" || { msg_err "Gagal render subscription '$TARGET'."; exit 1; }
    msg_ok "Subscription diperbarui: $(sub_base_url)/$TARGET"
else
    [[ -s "$USER_DB" ]] || { msg_err "users.db kosong."; exit 1; }
    sub_write_pages
fi
