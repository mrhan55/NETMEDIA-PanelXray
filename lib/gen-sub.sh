#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/gen-sub.sh
#  Generate halaman subscription HTML ber-tab per akun.
#    gen-sub.sh            -> render semua akun (SUB_DIR)
#    gen-sub.sh USER      -> render 1 akun
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/lib/common.sh"
. "$SCRIPT_DIR/lib/vpn.sh"
. "$SCRIPT_DIR/lib/sub.sh"

TARGET="${1:-}"

if [[ -n "$TARGET" ]]; then
    sub_write_one "$TARGET" || { msg_err "Gagal render subscription '$TARGET'."; exit 1; }
    msg_ok "Subscription diperbarui: $(sub_base_url)/$TARGET"
else
    [[ -s "$USER_DB" ]] || { msg_err "users.db kosong."; exit 1; }
    sub_write_pages
fi
