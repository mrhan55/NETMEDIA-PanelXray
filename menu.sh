#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — menu.sh
#  Panel TUI dengan antarmuka warna.
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/lib/common.sh"

# ---------- Tampilan header ----------
show_header() {
    clear 2>/dev/null || true
    cat <<EOF
${CYAN}
=============================================================
   NETMEDIA-PanelXray  |  Menu Panel
   VLESS | VMESS | TROJAN x WS | gRPC | HTTPUpgrade
=============================================================${NC}
EOF
    local active; active=$(users_count_active)
    echo -e "  ${WHITE}Total user aktif:${NC} $active"
    echo
}

# ---------- Menu utama ----------
menu_main() {
    show_header
    echo -e "  ${WHITE}[1]${NC} Tambah user"
    echo -e "  ${WHITE}[2]${NC} Hapus user"
    echo -e "  ${WHITE}[3]${NC} List user (aktif)"
    echo -e "  ${WHITE}[4]${NC} Info akun user (config klien)"
    echo -e "  ${WHITE}[5]${NC} Status layanan & Trafik"
    echo -e "  ${WHITE}[6]${NC} Ganti password user"
    echo -e "  ${WHITE}[7]${NC} Ubah expiry / perpanjang user"
    echo -e "  ${WHITE}[8]${NC} Ganti bug host"
    echo -e "  ${WHITE}[9]${NC} Backup sekarang"
    echo -e "  ${WHITE}[10]${NC} Restore backup"
    echo -e "  ${WHITE}[11]${NC} Ubah password lisensi panel"
    echo -e "  ${WHITE}[12]${NC} Uninstall panel"
    echo -e "  ${WHITE}[0]${NC} Keluar"
    echo
    read -rp "  Pilih: " choice
    case "$choice" in
        1) menu_add ;;
        2) menu_del ;;
        3) menu_list ;;
        4) menu_info ;;
        5) menu_status ;;
        6) menu_passwd ;;
        7) menu_renew ;;
        8) menu_bughost ;;
        9) menu_backup ;;
        10) menu_restore ;;
        11) menu_license ;;
        12) menu_uninstall ;;
        0) exit 0 ;;
        *) menu_main ;;
    esac
}

# ---------- Tambah user ----------
menu_add() {
    show_header
    echo -e "${WHITE}-- Tambah user baru --${NC}"
    read -rp " Username baru: " uname
    [[ -z "$uname" ]] && { pause; return; }
    if ! valid_user_name "$uname"; then
        msg_err "Username tidak valid (huruf kecil/angka/_/-, maks 32, mulai huruf atau _)."; pause; return
    fi
    if user_exists "$uname"; then
        msg_err "User $uname sudah ada."; pause; return
    fi
    read -rp " Password SSH: " pass
    if ! valid_password "$pass"; then
        msg_err "Password tidak boleh kosong, mengandung '|' atau karakter kontrol."; pause; return
    fi
    read -rp " Expiry (hari, 0 = tanpa expiry): " days
    days="$(as_int "${days:-0}")"
    exp="$(expiry_from_days "$days")"
    # protokol
    echo -e " Pilih protokol (bisa banyak dipisah koma):"
    echo -e " 1) vless   2) vmess   3) trojan"
    read -rp " (default: vless,vmess,trojan): " protos
    protos="${protos:-vless,vmess,trojan}"
    protos=$(echo "$protos" | tr ',' '
' | sed -e 's/ //g' -e 's/^1$/vless/' -e 's/^2$/vmess/' -e 's/^3$/trojan/' | grep -v '^$' | tr '
' ',' | sed 's/,$//')
    [[ -z "$protos" ]] && protos="vless,vmess,trojan"
    uuid=$(uuid_gen)
    user_add "$uname" "$uuid" "$pass" "$exp" "$protos"
    # tambah SSH
    bash "$CODE_DIR/scripts/add-ssh-user.sh" "$uname" "$pass" "$days" >/dev/null 2>&1
    # reconfig xray
    reload_xray && msg_ok "User $uname ditambah." || msg_err "User ditambah tapi reload Xray gagal."
    # kirim notifikasi Telegram
    if tg_enabled; then
        tg_send "👤 User baru: <b>$uname</b>
Expire: $(fmt_exp "$exp")
Protokol: $protos
Domain: $DOMAIN"
    fi
    pause
}

# ---------- Hapus user ----------
menu_del() {
    show_header
    echo -e "${WHITE}-- Hapus user --${NC}"
    read -rp " Username: " uname
    [[ -z "$uname" ]] && { pause; return; }
    if ! user_exists "$uname"; then
        msg_err "User tidak ada."; pause; return
    fi
    read -rp " Yakin hapus $uname? (y/N) " yn
    if [[ "${yn,,}" != "y" ]]; then return; fi
    user_del "$uname"
    userdel "$uname" 2>/dev/null || true
    # reconfig xray
    reload_xray && msg_ok "User $uname dihapus." || msg_err "User dihapus tapi reload Xray gagal."
    if tg_enabled; then
        tg_send "❌ User dihapus: <b>$uname</b>"
    fi
    pause
}

# ---------- List user ----------
menu_list() {
    show_header
    echo -e "${WHITE}-- Daftar user aktif --${NC}"
    local line u uuid pass exp proto
    if [[ ! -f "$USER_DB" ]] || [[ ! -s "$USER_DB" ]]; then
        echo "  (belum ada user)"
    else
        printf "  %-12s %-38s %-12s %s\n" "Username" "UUID" "Expiry" "Protocols"
        while IFS='|' read -r u uuid pass exp proto; do
            if is_expired "$exp"; then continue; fi
            printf "  %-12s %-38s %-12s %s\n" "$u" "$uuid" "$(fmt_exp "$exp")" "$proto"
        done < "$USER_DB"
    fi
    pause
}

# ---------- Info user ----------
menu_info() {
    show_header
    echo -e "${WHITE}-- Info akun user --${NC}"
    read -rp " Username: " uname
    [[ -z "$uname" ]] && { pause; return; }
    if ! user_exists "$uname"; then
        msg_err "User tidak ada."; pause; return
    fi
    echo
    bash "$CODE_DIR/lib/gen-links.sh" "$uname"
    pause
}

# ---------- Status layanan & Trafik ----------
menu_status() {
    show_header
    echo -e "${WHITE}-- Status layanan --${NC}"
    echo " Xray: $(svc status xray)"
    echo " Nginx: $(svc status nginx)"
    echo " Dropbear: $(svc status dropbear)"
    echo " Bot Telegram: $(svc status bot)"
    echo
    if have_cmd vnstat; then
        echo " Trafik harian (vnstat):"
        vnstat -d 2>/dev/null | tail -n +3 || echo " (vnstat tidak tersedia)"
    else
        echo " vnstat tidak terpasang. Install: apt install vnstat"
    fi
    echo
    # stats xray via API 10085 (tanpa socat/jq)
    local stats name val shown=0
    while IFS='|' read -r name val; do
        [[ "$name" == *">>>traffic>>>"* ]] || continue
        (( shown == 0 )) && { echo " Trafik per user:"; shown=1; }
        printf "  %-24s %s\n" "$(echo "$name" | cut -d'>' -f3)" "$(fmt_bytes "$val")"
    done < <(stats_raw "user>>>" 2>/dev/null || true)
    (( shown == 0 )) && echo " (statistik Xray belum tersedia / Xray mati)"
    pause
}

# ---------- Ganti password user ----------
menu_passwd() {
    show_header
    echo -e "${WHITE}-- Ganti password SSH user --${NC}"
    read -rp " Username: " uname
    [[ -z "$uname" ]] && { pause; return; }
    if ! user_exists "$uname"; then
        msg_err "User tidak ada."; pause; return
    fi
    read -rp " Password baru: " newpass
    if ! valid_password "$newpass"; then
        msg_err "Password tidak valid (kosong / mengandung '|' / karakter kontrol)."; pause; return
    fi
    # ubah di DB
    local tmp; tmp=$(mktemp)
    awk -F'|' -v u="$uname" -v p="$newpass" 'BEGIN{OFS="|"} $1==u {$3=p} {print}' "$USER_DB" > "$tmp" && mv "$tmp" "$USER_DB"
    # ubah di sistem
    echo "$uname:$newpass" | chpasswd 2>/dev/null || true
    msg_ok "Password $uname diubah."
    if tg_enabled; then
        tg_send "🔑 Password diubah: <b>$uname</b>"
    fi
    pause
}

# ---------- Perpanjang expiry ----------
menu_renew() {
    show_header
    echo -e "${WHITE}-- Perpanjang / ubah expiry user --${NC}"
    read -rp " Username: " uname
    [[ -z "$uname" ]] && { pause; return; }
    if ! user_exists "$uname"; then
        msg_err "User tidak ada."; pause; return
    fi
    local oldexp; oldexp=$(user_get "$uname" | cut -d'|' -f4)
    echo " Expiry saat ini: $(fmt_exp "$oldexp")"
    read -rp " Expiry baru (hari, 0 = tanpa expiry): " days
    days="$(as_int "${days:-0}")"
    exp="$(expiry_from_days "$days")"
    user_expiry_set "$uname" "$exp"
    chage -E "$(fmt_exp "$exp")" "$uname" 2>/dev/null || true
    msg_ok "Expiry $uname diubah menjadi $(fmt_exp "$exp")."
    if tg_enabled; then
        tg_send "📅 Perpanjang user: <b>$uname</b> hingga $(fmt_exp "$exp")"
    fi
    pause
}

# ---------- Ganti bug host ----------
menu_bughost() {
    show_header
    echo -e "${WHITE}-- Ganti bug host --${NC}"
    echo " Bug host sekarang: $(get_env BUG_HOST '(tidak ada)')"
    read -rp " Bug host baru (kosongkan untuk hapus): " bug
    set_env BUG_HOST "$bug"
    reload_xray && msg_ok "Bug host diubah menjadi: $bug" || msg_err "Reload Xray gagal"
    if tg_enabled; then
        tg_send "🪲 Bug host diubah: <b>$bug</b>"
    fi
    pause
}

# ---------- Backup sekarang ----------
menu_backup() {
    show_header
    echo -e "${WHITE}-- Backup sekarang --${NC}"
    local out; out=$(do_backup) || { msg_err "Backup gagal."; pause; return; }
    msg_ok "Backup sukses: $out"
    backup_prune 7
    if tg_enabled; then
        tg_doc "$out" "Backup NETMEDIA-PanelXray $(date '+%F %T')"
    fi
    pause
}

# ---------- Restore backup ----------
menu_restore() {
    show_header
    echo -e "${WHITE}-- Restore backup --${NC}"
    local backups=()
    while IFS= read -r f; do backups+=("$f"); done < <(find "$BACKUP_DIR" -maxdepth 1 -name 'netmedia-backup-*.tar.gz' -o -name 'netmedia-backup-*.tar.gz.enc' 2>/dev/null | sort -r)
    if [[ ${#backups[@]} -eq 0 ]]; then
        msg_err "Tidak ada file backup."; pause; return
    fi
    echo " Pilih file backup:"
    local i
    for i in "${!backups[@]}"; do
        printf "  [%2d] %s\n" "$i" "$(basename "${backups[$i]}")"
    done
    read -rp " Nomor: " n
    if ! [[ "$n" =~ ^[0-9]+$ ]] || [[ "$n" -ge ${#backups[@]} ]]; then
        msg_err "Pilihan tidak valid."; pause; return
    fi
    local f="${backups[$n]}" tmp="" pass=""
    if [[ "$f" == *.enc ]]; then
        read -rsp " Password decrypt: " pass; echo
        tmp="$(mktemp "${TMPDIR:-/tmp}/restore.XXXXXX").tar.gz"
        if ! openssl enc -d -aes-256-cbc -salt -pbkdf2 -pass "pass:$pass" -in "$f" -out "$tmp" 2>/dev/null; then
            msg_err "Dekripsi gagal (password salah?)."; rm -f "$tmp"; pause; return
        fi
        f="$tmp"
    fi
    read -rp " Restore akan mengganti data panel saat ini. Lanjut? (y/N) " yn
    if [[ "${yn,,}" != "y" ]]; then
        [[ -n "$tmp" ]] && rm -f "$tmp"
        pause; return
    fi
    # stop layanan dulu
    svc stop xray >/dev/null 2>&1
    svc stop nginx >/dev/null 2>&1
    svc stop dropbear >/dev/null 2>&1
    svc stop bot >/dev/null 2>&1
    # ekstrak
    tar -xzf "$f" -C "${NB:-/}" || { msg_err "Ekstrak gagal."; [[ -n "$tmp" ]] && rm -f "$tmp"; pause; return; }
    [[ -n "$tmp" ]] && rm -f "$tmp"
    # start kembali
    svc start nginx
    svc start dropbear
    svc start xray
    svc start bot
    msg_ok "Restore selesai."
    if tg_enabled; then
        tg_send "🔄 Restore panel dilakukan dari backup: $(basename "${backups[$n]}")"
    fi
    pause
}

# ---------- Ubah password lisensi ----------
menu_license() {
    show_header
    echo -e "${WHITE}-- Ganti password lisensi installer --${NC}"
    echo " Password ini diminta saat menjalankan install.sh"
    echo " Password saat ini: $(get_env LICENSE_PASS '(belum diset)')"
    read -rsp " Password baru (kosong = batal): " pass; echo
    [[ -z "$pass" ]] && { msg_info "Dibatalkan."; pause; return; }
    # Simpan hash SHA-256 agar tidak plain-text
    local h; h=$(printf '%s' "$pass" | sha256sum | awk '{print $1}')
    set_env LICENSE_PASS "$h"
    msg_ok "Password lisensi diubah."
    log "license password changed"
    if tg_enabled; then
        tg_send "🔐 Password lisensi installer diubah"
    fi
    pause
}

# ---------- Uninstall ----------
menu_uninstall() {
    show_header
    echo -e "${WHITE}-- Uninstall panel --${NC}"
    read -rp " Konfirmasi hapus seluruh panel? (y/N) " yn
    if [[ "${yn,,}" != "y" ]]; then pause; return; fi
    read -rp " Hapus juga semua user? (y/N) " delusers
    if [[ "${delusers,,}" == "y" ]]; then
        # hapus user SSH
        while IFS='|' read -r u _ _ _ _; do
            userdel "$u" 2>/dev/null || true
        done < "$USER_DB"
    fi
    # stop & disable systemd service
    if have_systemd; then
        systemctl stop netmedia-xray netmedia-dropbear netmedia-bot 2>/dev/null || true
        systemctl disable netmedia-xray netmedia-dropbear netmedia-bot 2>/dev/null || true
        rm -f /etc/systemd/system/netmedia-*.service
        systemctl daemon-reload
    fi
    # hapus crontab
    (crontab -l 2>/dev/null | grep -v "$PANEL_DIR/scripts/backup.sh") | crontab -
    # hapus file
    rm -rf "$PANEL_DIR" "$CODE_DIR" /usr/local/bin/xray 2>/dev/null || true
    msg_ok "Uninstall selesai. File di $CODE_DIR dan $PANEL_DIR sudah dihapus."
    pause
    exit 0
}

# ---------- Pause menunggu input ----------
pause() {
    echo
    read -rp " Tekan Enter untuk kembali..." dummy
}

# ---------- Jalankan ----------
while true; do menu_main; done
