#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — menu.sh
#  Menu TUI untuk manage user & info panel.
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/lib/common.sh"
. "$SCRIPT_DIR/lib/license.sh"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; WHITE='\033[1;37m'; NC='\033[0m'

banner() {
    clear
    echo -e "${CYAN}"
    cat <<'EOF'
============================================================
   NETMEDIA-PanelXray  |  Menu Panel
   VLESS | VMESS | TROJAN x WS | gRPC | HTTPUpgrade
============================================================
EOF
    echo -e "${NC}"
}

menu_home() {
    banner
    echo -e "  ${WHITE}Total user:${NC} $(wc -l < "$USER_DB" 2>/dev/null || echo 0)"
    echo
    echo -e "  ${WHITE}[1]${NC} Tambah user"
    echo -e "  ${WHITE}[2]${NC} Hapus user"
    echo -e "  ${WHITE}[3]${NC} List user"
    echo -e "  ${WHITE}[4]${NC} Info akun user (config klien)"
    echo -e "  ${WHITE}[5]${NC} Lihat status layanan"
    echo -e "  ${WHITE}[6]${NC} Backup sekarang"
    echo -e "  ${WHITE}[7]${NC} Ganti bug host"
    echo -e "  ${WHITE}[8]${NC} Buat backup TAR.ENC (protect)"
    echo -e "  ${WHITE}[9]${NC} Ubah password lisensi"
    echo -e "  ${WHITE}[0]${NC} Keluar"
    echo
    read -rp "  Pilih: " CH
    case "$CH" in
        1) menu_add ;;
        2) menu_del ;;
        3) menu_list ;;
        4) menu_info ;;
        5) menu_status ;;
        6) do_backup ;;
        7) menu_bughost ;;
        8) menu_encrypt ;;
        9) menu_license ;;
        0) exit 0 ;;
        *) menu_home ;;
    esac
}

menu_add() {
    banner
    read -rp " Username baru: " U
    [[ -z "$U" ]] && return
    if user_exists "$U"; then msg_err "User $U sudah ada."; read -p " Enter..."; return; fi
    read -rp " Password SSH: " P
    read -rp " Expiry hari (default 30): " E
    E=${E:-30}
    ADDUUID=$(uuid_gen)
    user_add "$U" "$ADDUUID" "$P" "$(( $(date +%s) + E*86400 ))" "vless,vmess,trojan"
    bash "$SCRIPT_DIR/scripts/add-ssh-user.sh" "$U" "$P" "$E" >/dev/null
    # regenerate xray config dgn clients user aktif
    bash "$SCRIPT_DIR/lib/gen-xray.sh" > "$CONF_DIR/config.json"
    svc_run restart netmedia-xray >/dev/null 2>&1
    msg_ok "User $U ditambah (exp $E hari)."
    read -rp " Enter..."
}

menu_del() {
    banner
    read -rp " Username yg dihapus: " U
    [[ -z "$U" ]] && return
    user_del "$U"
    userdel "$U" 2>/dev/null || true
    bash "$SCRIPT_DIR/lib/gen-xray.sh" > "$CONF_DIR/config.json"
    svc_run restart netmedia-xray >/dev/null 2>&1
    msg_ok "User $U dihapus."
    read -rp " Enter..."
}

menu_list() {
    banner
    echo -e "${WHITE}USER | UUID | EXPIRE | PROTO${NC}"
    while IFS='|' read -r u uuid p exp proto; do
        ex=$(date -d "@$exp" '+%Y-%m-%d' 2>/dev/null || echo "$exp")
        echo -e "  $u | $uuid | $ex | $proto"
    done < "$USER_DB"
    echo
    read -rp " Enter..."
}

menu_info() {
    banner
    read -rp " Username: " U
    [[ -z "$U" ]] && return
    line=$(grep "^$U|" "$USER_DB" 2>/dev/null || true)
    if [[ -z "$line" ]]; then msg_err "Tidak ada."; read -rp " Enter..."; return; fi
    IFS='|' read -r u uuid p exp proto <<< "$line"
    DOMAIN=$(get_env DOMAIN)
    BUG=${BUG_HOST:-$(get_env BUG_HOST)}
    echo
    echo -e "${WHITE}--- Akun Xray: $u ---${NC}"
    echo -e "  VLESS WS : vless://$uuid@${DOMAIN}:443?encryption=none&type=ws&path=/vless&host=${BUG:-$DOMAIN}#$u"
    echo -e "  VMESS WS : vmess://<base64 dari config ws path /vmess>"
    echo -e "  TROJAN WS: trojan://$uuid@${DOMAIN}:443?type=ws&path=/trojan&security=tls#$u"
    echo
    echo -e "${WHITE}--- Akun SSH: $u ---${NC}"
    echo -e "  SSH / WS: user $u (pass $p), port $DOMAIN:443 path /ssh"
    read -rp " Enter..."
}

menu_status() {
    banner
    svc_run status netmedia-xray
    svc_run status netmedia-dropbear
    if have_systemd; then systemctl is-active nginx || true; fi
    read -rp " Enter..."
}

menu_bughost() {
    banner
    read -rp " Bug host baru (kosongkan utk hapus): " B
    set_env BUG_HOST "$B"
    bash "$SCRIPT_DIR/lib/gen-xray.sh" > "$CONF_DIR/config.json"
    svc_run restart netmedia-xray >/dev/null 2>&1
    msg_ok "Bug host: ${B:-kosong}"
    read -rp " Enter..."
}

menu_encrypt() {
    banner
    read -rp " Password encrypt (buat .tar.gz.enc): " P
    [[ -z "$P" ]] && return
    OUT=/root/panelxray-$(date +%Y%m%d-%H%M%S).tar.gz
    tar -czf "$OUT" -C / "etc/netmedia-panel" 2>/dev/null
    openssl enc -aes-256-cbc -salt -pbkdf2 -pass pass:"$P" -in "$OUT" -out "$OUT.enc"
    rm -f "$OUT"
    msg_ok "Encrypted: $OUT.enc"
    read -rp " Enter..."
}

menu_license() {
    banner
    read -rp " Username lisensi baru (default katsuki): " U
    U=${U:-katsuki}
    read -rsp " Password lisensi: " P; echo
    [[ -z "$P" ]] && return
    license_set "$U" "$P"
    msg_ok "Lisensi di-set untuk $U."
    read -rp " Enter..."
}

while true; do menu_home; done
