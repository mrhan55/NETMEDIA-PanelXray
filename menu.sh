#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — menu.sh
#  Panel TUI dengan antarmuka warna.
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/lib/common.sh"
[[ -f "$SCRIPT_DIR/lib/license.sh" ]] && . "$SCRIPT_DIR/lib/license.sh"
[[ -f "$SCRIPT_DIR/lib/slowdns.sh" ]] && . "$SCRIPT_DIR/lib/slowdns.sh"
[[ -f "$SCRIPT_DIR/lib/tunnel.sh" ]] && . "$SCRIPT_DIR/lib/tunnel.sh"
[[ -f "$SCRIPT_DIR/lib/vpn.sh" ]] && . "$SCRIPT_DIR/lib/vpn.sh"
[[ -f "$SCRIPT_DIR/lib/sub.sh" ]] && . "$SCRIPT_DIR/lib/sub.sh"

DOMAIN="$(get_env DOMAIN xray.local)"

# ---------- Pause menunggu input ----------
pause() {
    echo
    read -rp " Tekan Enter untuk kembali..." dummy || true
}

# ---------- Tampilan header ----------
show_header() {
    clear 2>/dev/null || true
    cat <<EOF
${CYAN}
=============================================================
   NETMEDIA-PanelXray  |  Menu Panel
   VLESS | VMESS | TROJAN x WS | gRPC | HTTPUpgrade | XHTTP
=============================================================${NC}
EOF
    local active; active=$(users_count_active)
    echo -e "  ${WHITE}Total user aktif:${NC} $active   ${WHITE}Bug aktif:${NC} $(bug_label_active)"
    echo
}

bug_label_active() {
    local id line label
    id="$(bug_active)"
    [[ -z "$id" ]] && { echo "-"; return; }
    line="$(bug_get "$id")"
    IFS='|' read -r _ label _ <<< "$line"
    echo "${label:-#$id}"
}

# ---------- Menu utama ----------
menu_main() {
    show_header
    echo -e "  ${WHITE}[1]${NC} Tambah user"
    echo -e "  ${WHITE}[2]${NC} Hapus user"
    echo -e "  ${WHITE}[3]${NC} List user (aktif + expired)"
    echo -e "  ${WHITE}[4]${NC} Info akun user (link, QR, export)"
    echo -e "  ${WHITE}[5]${NC} Status layanan & trafik per user"
    echo -e "  ${WHITE}[6]${NC} Ganti password user"
    echo -e "  ${WHITE}[7]${NC} Ubah expiry / perpanjang user"
    echo -e "  ${WHITE}[8]${NC} Bug & SNI (daftar / tambah / tes / aktif)"
    echo -e "  ${WHITE}[9]${NC} Kelola domain, port, sertifikat"
    echo -e "  ${WHITE}[10]${NC} Start / stop / restart layanan"
    echo -e "  ${WHITE}[11]${NC} Backup sekarang"
    echo -e "  ${WHITE}[12]${NC} Restore backup"
    echo -e "  ${WHITE}[13]${NC} Ubah password lisensi panel"
    echo -e "  ${WHITE}[14]${NC} Uninstall panel"
    echo -e "  ${WHITE}[15]${NC} Generate ulang halaman subscription"
    echo -e "  ${WHITE}[16]${NC} Generate ulang halaman server status"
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
        8) menu_bug ;;
        9) menu_domain ;;
        10) menu_services ;;
        11) menu_backup ;;
        12) menu_restore ;;
        13) menu_license ;;
        14) menu_uninstall ;;
        15) show_header
            if declare -F sub_enabled >/dev/null && sub_enabled; then
                sub_write_pages && reload_nginx >/dev/null 2>&1 || true
            else
                msg_err "Halaman subscription tidak aktif di env (SUBPAGE=y untuk mengaktifkan)."
            fi
            pause ;;
        16) show_header
            bash "$CODE_DIR/lib/gen-status.sh" && msg_ok "Halaman status ditulis: $PANEL_DIR/status.html" || msg_err "Gagal generate halaman status."
            pause ;;
        0) exit 0 ;;
        *) menu_main ;;
    esac
}

# ---------- Tambah user ----------
menu_add() {
    show_header
    echo -e "${WHITE}-- Tambah user baru --${NC}"
    local uname pass days exp protos uuid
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
    echo -e " Pilih akses akun:"
    echo -e "   ${WHITE}[1]${NC} Semua akses (SSH, OVPN, ZVPN, VLESS, VMESS, TROJAN)  ${GREEN:-}<== default"
    echo -e "   ${WHITE}[2]${NC} Pilih manual (per layanan)"
    read -rp " Pilih [1/2] (default 1): " akses
    akses="${akses:-1}"
    if [[ "$akses" == "2" ]]; then
        echo -e " Pilih layanan (bisa banyak, pisah koma):"
        echo -e "   1) SSH   2) OVPN   3) ZVPN   4) VLESS   5) VMESS   6) TROJAN"
        read -rp " (default: 1,2,3,4,5,6): " pilihan
        pilihan="${pilihan:-1,2,3,4,5,6}"
        protos="$(echo "$pilihan" | tr ',' '\n' | sed -e 's/ //g' \
            -e 's/^1$/ssh/' -e 's/^2$/ovpn/' -e 's/^3$/zvpn/' \
            -e 's/^4$/vless/' -e 's/^5$/vmess/' -e 's/^6$/trojan/' \
            | grep -v '^$' | tr '\n' ',' | sed 's/,$//')"
        [[ -z "$protos" ]] && protos="all"
    else
        protos="all"
    fi
    uuid=$(uuid_gen)
    user_add "$uname" "$uuid" "$pass" "$exp" "$protos"
    if ! bash "$CODE_DIR/scripts/add-ssh-user.sh" "$uname" "$pass" "$days" >/dev/null 2>&1; then
        msg_warn "User masuk DB, tapi user SSH gagal dibuat (jalankan sebagai root?)."
    fi
    reload_xray && msg_ok "User $uname ditambah." || msg_err "User ditambah tapi reload Xray gagal."
    if declare -F sub_enabled >/dev/null && sub_enabled; then
        sub_write_one "$uname" >/dev/null 2>&1 && echo -e " ${GREEN:-}Subscription:${NC:-} $(declare -F sub_url >/dev/null && sub_url "$uname" || echo "$(sub_base_url)/$uname")"
    fi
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
    local uname yn
    read -rp " Username: " uname
    [[ -z "$uname" ]] && { pause; return; }
    if ! user_exists "$uname"; then
        msg_err "User tidak ada."; pause; return
    fi
    read -rp " Yakin hapus $uname? (y/N) " yn
    if [[ "${yn,,}" != "y" ]]; then pause; return; fi
    user_del "$uname"
    userdel "$uname" 2>/dev/null || true
    [[ -n "${SUB_DIR:-}" ]] && rm -f "$SUB_DIR/$uname.html" "$SUB_DIR/$uname.ovpn"
    reload_xray && msg_ok "User $uname dihapus." || msg_err "User dihapus tapi reload Xray gagal."
    if tg_enabled; then
        tg_send "❌ User dihapus: <b>$uname</b>"
    fi
    pause
}

# ---------- List user ----------
menu_list() {
    show_header
    echo -e "${WHITE}-- Daftar user --${NC}"
    local u uuid pass exp proto status
    if [[ ! -f "$USER_DB" ]] || [[ ! -s "$USER_DB" ]]; then
        echo "  (belum ada user)"
    else
        printf "  %-14s %-38s %-12s %-8s %s\n" "Username" "UUID" "Expiry" "Status" "Protocols"
        while IFS='|' read -r u uuid pass exp proto; do
            [[ -z "$u" ]] && continue
            if is_expired "$exp"; then status="EXPIRED"; else status="aktif"; fi
            printf "  %-14s %-38s %-12s %-8s %s\n" "$u" "$uuid" "$(fmt_exp "$exp")" "$status" "$(proto_label "$proto")"
        done < "$USER_DB"
    fi
    pause
}

# ---------- Info user: link + QR + export ----------
menu_info() {
    show_header
    echo -e "${WHITE}-- Info akun user --${NC}"
    local uname yn link out choice args
    read -rp " Username: " uname
    [[ -z "$uname" ]] && { pause; return; }
    if ! user_exists "$uname"; then
        msg_err "User tidak ada."; pause; return
    fi

    # ---- Pilih bug untuk generate config ini ----
    echo
    echo -e " ${WHITE}Pilih bug untuk config ini:${NC}"
    bug_table
    echo "   0) Tanpa bug (config polos)"
    local def; def="$(bug_active)"
    read -rp " Pilih [Enter = bug aktif $( [[ -n "$def" ]] && echo "#$def" || echo '-') / 0 = tanpa bug]: " choice
    args=()
    if [[ "$choice" == "0" ]]; then
        args=(--bug "")
    elif [[ -n "$choice" ]]; then
        args=(--bug "$choice")
    fi

    echo
    bash "$CODE_DIR/lib/gen-links.sh" "$uname" "${args[@]+"${args[@]}"}" || { msg_err "Generate gagal (bug tidak valid?)."; pause; return; }
    read -rp " Tampilkan QR? (y/N) " yn
    if [[ "${yn,,}" == "y" ]]; then
        if have_cmd qrencode; then
            while IFS= read -r link; do
                [[ -z "$link" ]] && continue
                echo
                echo "--- $(echo "$link" | cut -c1-60)... ---"
                qrencode -t ANSIUTF8 -m 1 "$link" || true
            done < <(bash "$CODE_DIR/lib/gen-links.sh" "$uname" "${args[@]+"${args[@]}"}" --raw 2>/dev/null)
        else
            msg_warn "qrencode tidak terpasang."
        fi
    fi
    read -rp " Simpan link ke file? (y/N) " yn
    if [[ "${yn,,}" == "y" ]]; then
        mkdir -p "$PANEL_DIR/exports"
        out="$PANEL_DIR/exports/${uname}-$(date +%Y%m%d-%H%M%S).txt"
        bash "$CODE_DIR/lib/gen-links.sh" "$uname" "${args[@]+"${args[@]}"}" --detail > "$out" 2>/dev/null || true
        msg_ok "Disimpan: $out"
    fi
    pause
}

# ---------- Status layanan & trafik ----------
menu_status() {
    show_header
    echo -e "${WHITE}-- Status layanan --${NC}"
    service_report
    echo
    vnstat_report
    echo
    echo -e "${WHITE}-- Trafik per user (API Xray) --${NC}"
    local u _ _ exp _ up down any=0
    if [[ -f "$USER_DB" ]]; then
        while IFS='|' read -r u _ _ exp _; do
            [[ -z "$u" ]] && continue
            is_expired "$exp" && continue
            IFS='|' read -r up down <<< "$(user_traffic "$u")"
            if (( up > 0 || down > 0 )); then
                printf "  %-16s ↑ %-10s ↓ %s\n" "$u" "$(fmt_bytes "$up")" "$(fmt_bytes "$down")"
                any=1
            fi
        done < "$USER_DB"
    fi
    (( any == 0 )) && echo "  (belum ada pemakaian tercatat / Xray mati)"
    echo
    if have_cmd vnstat; then
        echo " Trafik harian (vnstat):"
        vnstat -d 2>/dev/null | tail -n +3 || true
        echo
    fi
    local yn
    read -rp " Reset statistik trafik semua user? (y/N) " yn
    if [[ "${yn,,}" == "y" ]]; then
        stats_reset "user>>>" && msg_ok "Statistik direset." || msg_warn "Xray API tidak bisa dihubungi."
    fi
    pause
}

# ---------- Ganti password user ----------
menu_passwd() {
    show_header
    echo -e "${WHITE}-- Ganti password SSH user --${NC}"
    local uname newpass tmp
    read -rp " Username: " uname
    [[ -z "$uname" ]] && { pause; return; }
    if ! user_exists "$uname"; then
        msg_err "User tidak ada."; pause; return
    fi
    read -rp " Password baru: " newpass
    if ! valid_password "$newpass"; then
        msg_err "Password tidak valid (kosong / mengandung '|' / karakter kontrol)."; pause; return
    fi
    tmp=$(mktemp)
    awk -F'|' -v u="$uname" -v p="$newpass" 'BEGIN{OFS="|"} $1==u {$3=p} {print}' "$USER_DB" > "$tmp" && cat "$tmp" > "$USER_DB"
    rm -f "$tmp"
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
    local uname oldexp days exp
    read -rp " Username: " uname
    [[ -z "$uname" ]] && { pause; return; }
    if ! user_exists "$uname"; then
        msg_err "User tidak ada."; pause; return
    fi
    oldexp=$(user_get "$uname" | cut -d'|' -f4)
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

# ============================================================
#  BUG & SNI
# ============================================================
menu_bug() {
    show_header
    echo -e "${WHITE}-- Bug & SNI --${NC}"
    echo " Bug = host/domain 'jalan gratis' yang dipakai klien untuk menembus kuota."
    echo " Tipe bug = DI MANA host bug ditempel di config (bukan port):"
    echo "   SNI : ditempel di field sni/serverName. Wajib TLS. Network bebas."
    echo "   WS  : ditempel di header Host. Jalan di WS & HTTPUpgrade, TLS/non-TLS."
    echo "   WC  : wildcard, Host+SNI sekaligus lewat CDN. Wajib TLS, WS & HTTPUpgrade."
    echo " Port & TLS/non-TLS diatur terpisah di menu domain/port."
    echo
    bug_table
    echo
    echo -e "  ${WHITE}[1]${NC} Tambah bug baru"
    echo -e "  ${WHITE}[2]${NC} Tes bug (DNS/TCP/TLS/HTTP/WS)"
    echo -e "  ${WHITE}[3]${NC} Hapus bug"
    echo -e "  ${WHITE}[4]${NC} Jadikan bug aktif (dipakai link)"
    echo -e "  ${WHITE}[5]${NC} Migrasi BUG_HOST lama"
    echo -e "  ${WHITE}[0]${NC} Kembali"
    local choice id
    read -rp "  Pilih: " choice
    case "$choice" in
        1) menu_bug_add ;;
        2) menu_bug_test ;;
        3) menu_bug_del ;;
        4) menu_bug_set ;;
        5) id="$(bug_migrate)"; [[ -n "$id" ]] && msg_ok "BUG_HOST dimigrasi ke bug #$id." || msg_info "Tidak ada yang dimigrasi."; pause ;;
        0) return ;;
        *) menu_bug ;;
    esac
}

menu_bug_add() {
    show_header
    echo -e "${WHITE}-- Tambah bug --${NC}"
    local label t type host addr sni alpn yn insec path note id nets
    read -rp " Label (mis. telkomsel-1): " label
    [[ -z "$label" ]] && { pause; return; }
    echo " Tipe bug (penempatan host):"
    echo "   1) SNI  -> field sni/serverName   (wajib TLS)"
    echo "   2) WS   -> header Host           (WS & HTTPUpgrade, TLS/non-TLS)"
    echo "   3) WC   -> Host + SNI (wildcard/CDN, wajib TLS)"
    read -rp " Pilih tipe [1-3]: " t
    type="$(bug_type_norm "$t")"
    [[ -z "$type" ]] && { msg_err "Tipe tidak valid."; pause; return; }
    read -rp " Host bug: " host
    [[ -z "$host" ]] && { msg_err "Host bug kosong."; pause; return; }
    local def_addr="$DOMAIN" def_sni="-" def_insec="0"
    [[ "$type" == "ws" || "$type" == "wc" ]] && def_addr="$host"
    [[ "$type" == "sni" || "$type" == "wc" ]] && def_sni="$host"
    [[ "$type" == "sni" || "$type" == "wc" ]] && def_insec="1"
    read -rp " Address tujuan [default: $def_addr]: " addr
    addr="${addr:-$def_addr}"
    read -rp " SNI override [default: $def_sni]: " sni
    sni="${sni:-$def_sni}"
    read -rp " ALPN [default: http/1.1]: " alpn
    alpn="${alpn:-http/1.1}"
    read -rp " Allow insecure? (y/N) [default: $([[ "$def_insec" == 1 ]] && echo y || echo n)]: " yn
    insec="$def_insec"
    [[ "${yn,,}" == "y" ]] && insec="1"
    [[ "${yn,,}" == "n" ]] && insec="0"
    read -rp " Network yang diizinkan [default: $(bug_default_nets "$type")]: " nets
    read -rp " Path override (kosong = pakai path route): " path
    path="${path:--}"
    read -rp " Catatan (opsional): " note
    note="${note:--}"
    id="$(bug_add "$label" "$type" "$host" "$addr" "$sni" "$alpn" "$insec" "$path" "$nets" "$note")"
    msg_ok "Bug #$id ditambahkan."
    read -rp " Jadikan bug aktif sekarang? (y/N) " yn
    [[ "${yn,,}" == "y" ]] && { bug_set_active "$id"; msg_ok "Bug #$id aktif; link klien otomatis mengikuti."; }
    pause
}

menu_bug_test() {
    show_header
    echo -e "${WHITE}-- Tes bug --${NC}"
    bug_table
    echo
    local id host type sni path t line
    read -rp " ID bug (kosong = tes host manual): " id
    if [[ -n "$id" ]]; then
        line="$(bug_get "$id")"
        [[ -z "$line" ]] && { msg_err "Bug #$id tidak ada."; pause; return; }
        IFS='|' read -r _ _ type host _ sni _ _ path _ _ <<< "$line"
        [[ "$sni" == "-" || -z "$sni" ]] && sni="$host"
        [[ "$path" == "-" || -z "$path" ]] && path="/health"
    else
        read -rp " Host: " host
        [[ -z "$host" ]] && { pause; return; }
        echo " Tipe: 1) SNI  2) WS  3) WC"
        read -rp " Pilih [1-3, default 2]: " t
        type="$(bug_type_norm "${t:-2}")"
        read -rp " SNI [default: $host]: " sni
        sni="${sni:-$host}"
        path="/health"
    fi
    echo
    bash "$CODE_DIR/scripts/bug-test.sh" "$host" "$type" "$sni" "$path" || true
    pause
}

menu_bug_del() {
    show_header
    echo -e "${WHITE}-- Hapus bug --${NC}"
    bug_table
    local id yn
    read -rp " ID yang dihapus: " id
    [[ -z "$id" ]] && { pause; return; }
    if [[ -z "$(bug_get "$id")" ]]; then msg_err "Tidak ada bug #$id."; pause; return; fi
    read -rp " Yakin hapus bug #$id? (y/N) " yn
    [[ "${yn,,}" == "y" ]] || { pause; return; }
    bug_del "$id"
    msg_ok "Bug #$id dihapus."
    pause
}

menu_bug_set() {
    show_header
    echo -e "${WHITE}-- Set bug aktif --${NC}"
    bug_table
    local id
    read -rp " ID bug aktif (0 = tanpa bug): " id
    [[ -z "$id" ]] && { pause; return; }
    if [[ "$id" == "0" ]]; then
        bug_set_active ""
        msg_ok "Bug aktif dikosongkan (link pakai domain biasa)."
    elif [[ -n "$(bug_get "$id")" ]]; then
        bug_set_active "$id"
        msg_ok "Bug #$id aktif. Link klien otomatis mengikuti bug ini."
    else
        msg_err "Bug #$id tidak ada."
    fi
    pause
}

# ============================================================
#  DOMAIN / PORT / SERTIFIKAT
# ============================================================
menu_domain() {
    show_header
    echo -e "${WHITE}-- Kelola domain, port, sertifikat --${NC}"
    echo " Domain        : $DOMAIN"
    echo " Port TLS      : $(get_env PORT_TLS 443)"
    echo " Port non-TLS  : $(get_env PORT_NONTLS 80)"
    echo " Mode TLS      : $(case "$(get_env TLS_MODE 3)" in 1) echo '1 = TLS saja';; 2) echo '2 = non-TLS saja';; *) echo '3 = keduanya';; esac)"
    echo " Path SSH-WS   : $(get_env SSH_WS_PATH /ssh)"
    echo " Sertifikat    : $( [[ -s "$CERT_DIR/fullchain.pem" ]] && echo "ada di $CERT_DIR" || echo "belum ada (self-signed otomatis)" )"
    echo
    echo -e "  ${WHITE}[1]${NC} Ganti domain"
    echo -e "  ${WHITE}[2]${NC} Ganti port TLS"
    echo -e "  ${WHITE}[3]${NC} Ganti port non-TLS"
    echo -e "  ${WHITE}[4]${NC} Ganti mode TLS (1/2/3)"
    echo -e "  ${WHITE}[5]${NC} Ganti path SSH-WS"
    echo -e "  ${WHITE}[6]${NC} Pasang sertifikat (fullchain + privkey)"
    echo -e "  ${WHITE}[0]${NC} Kembali"
    local choice v
    read -rp "  Pilih: " choice
    case "$choice" in
        1) read -rp " Domain baru: " v; [[ -n "$v" ]] && set_env DOMAIN "$v" || true ;;
        2) read -rp " Port TLS baru: " v; if valid_port "$v"; then set_env PORT_TLS "$v"; else msg_err "Port tidak valid."; fi ;;
        3) read -rp " Port non-TLS baru: " v; if valid_port "$v"; then set_env PORT_NONTLS "$v"; else msg_err "Port tidak valid."; fi ;;
        4) read -rp " Mode TLS (1=TLS, 2=non-TLS, 3=keduanya): " v; [[ "$v" =~ ^[123]$ ]] && set_env TLS_MODE "$v" || msg_err "Mode tidak valid." ;;
        5) read -rp " Path SSH-WS (mis. /ssh): " v; if valid_route_path "$v"; then set_env SSH_WS_PATH "$v"; else msg_err "Path tidak valid."; fi ;;
        6)
            read -rp " Path fullchain.pem: " v
            if [[ -s "$v" ]]; then mkdir -p "$CERT_DIR"; cp -f "$v" "$CERT_DIR/fullchain.pem"; else msg_err "File tidak ada."; fi
            read -rp " Path privkey.pem: " v
            if [[ -s "$v" ]]; then cp -f "$v" "$CERT_DIR/privkey.pem"; chmod 600 "$CERT_DIR/privkey.pem"; else msg_err "File tidak ada."; fi
            ;;
        0) return ;;
        *) menu_domain; return ;;
    esac
    DOMAIN="$(get_env DOMAIN xray.local)"
    if reload_nginx && reload_xray; then msg_ok "Konfigurasi diterapkan."; else msg_err "Sebagian konfigurasi gagal diterapkan (cek status)."; fi
    pause
}

# ============================================================
#  LAYANAN
# ============================================================
menu_services() {
    show_header
    echo -e "${WHITE}-- Layanan --${NC}"
    echo " Xray     : $(svc status xray)"
    echo " Nginx    : $(svc status nginx)"
    echo " Dropbear : $(svc status dropbear)"
    echo " Bot      : $(svc status bot)"
    echo " Cloudflare Tunnel : $(cf_tunnel_status)"
    if declare -F slowdns_enabled >/dev/null && slowdns_enabled; then
        echo " SlowDNS dnstt  : $(slowdns_svc_action status dnstt 2>/dev/null)  (UDP $(slowdns_port_dnstt))"
        echo " SlowDNS hc     : $(slowdns_svc_action status hc 2>/dev/null)  (UDP $(slowdns_port_hc))"
        declare -F dnsdist_enabled >/dev/null && dnsdist_enabled && \
            echo " DNSDist        : $(systemctl is-active dnsdist 2>/dev/null || echo inactive)  (UDP/TCP 53)"
    fi
    if declare -F udpgw_enabled >/dev/null && udpgw_enabled; then
        echo " BadVPN udpgw   : $(tunnel_svc_action status udpgw 2>/dev/null)  (UDP custom: $(udpgw_ports))"
    fi
    if declare -F squid_enabled >/dev/null && squid_enabled; then
        echo " Squid proxy    : $(tunnel_svc_action status squid 2>/dev/null)  (port: $(squid_ports))"
    fi
    if declare -F ovpn_enabled >/dev/null && ovpn_enabled; then
        echo " OpenVPN        : $(ovpn_svc_action status 2>/dev/null)  (TCP: $(ovpn_ports))"
    fi
    if declare -F zivpn_enabled >/dev/null && zivpn_enabled; then
        echo " ZIVPN          : $(zivpn_svc_action status 2>/dev/null)  (UDP: $(get_env ZIVPN_PORT 5667))"
    fi
    echo
    echo -e "  ${WHITE}[1]${NC} Restart semua"
    echo -e "  ${WHITE}[2]${NC} Restart Xray"
    echo -e "  ${WHITE}[3]${NC} Restart Nginx"
    echo -e "  ${WHITE}[4]${NC} Restart Dropbear"
    echo -e "  ${WHITE}[5]${NC} Restart Bot"
    echo -e "  ${WHITE}[6]${NC} Stop semua"
    echo -e "  ${WHITE}[7]${NC} Start semua"
    if declare -F slowdns_enabled >/dev/null && slowdns_enabled; then
        echo -e "  ${WHITE}[8]${NC} Restart SlowDNS (dnstt + hc)"
        echo -e "  ${WHITE}[9]${NC} Info koneksi SlowDNS"
        echo -e "  ${WHITE}[10]${NC} Ganti upstream SlowDNS"
    fi
    echo -e "  ${WHITE}[0]${NC} Kembali"
    local choice s
    read -rp "  Pilih: " choice
    case "$choice" in
        1) for s in xray nginx dropbear bot; do echo "$s: $(svc restart "$s" 2>&1)"; done
           if declare -F udpgw_enabled >/dev/null && udpgw_enabled; then echo "udpgw: $(tunnel_svc_action restart udpgw 2>&1)"; fi
           if declare -F squid_enabled >/dev/null && squid_enabled; then echo "squid: $(tunnel_svc_action restart squid 2>&1)"; fi
           if declare -F ovpn_enabled >/dev/null && ovpn_enabled; then echo "ovpn: $(ovpn_svc_action restart 2>&1)"; fi
           if declare -F zivpn_enabled >/dev/null && zivpn_enabled; then echo "zivpn: $(zivpn_svc_action restart 2>&1)"; fi ;;
        2) echo "xray: $(svc restart xray 2>&1)" ;;
        3) echo "nginx: $(svc restart nginx 2>&1)" ;;
        4) echo "dropbear: $(svc restart dropbear 2>&1)" ;;
        5) echo "bot: $(svc restart bot 2>&1)" ;;
        6) for s in xray nginx dropbear bot; do echo "$s: $(svc stop "$s" 2>&1)"; done
           if declare -F udpgw_enabled >/dev/null && udpgw_enabled; then echo "udpgw: $(tunnel_svc_action stop udpgw 2>&1)"; fi
           if declare -F squid_enabled >/dev/null && squid_enabled; then echo "squid: $(tunnel_svc_action stop squid 2>&1)"; fi
           if declare -F ovpn_enabled >/dev/null && ovpn_enabled; then echo "ovpn: $(ovpn_svc_action stop 2>&1)"; fi
           if declare -F zivpn_enabled >/dev/null && zivpn_enabled; then echo "zivpn: $(zivpn_svc_action stop 2>&1)"; fi ;;
        7) for s in nginx dropbear xray bot; do echo "$s: $(svc start "$s" 2>&1)"; done
           if declare -F udpgw_enabled >/dev/null && udpgw_enabled; then echo "udpgw: $(tunnel_svc_action start udpgw 2>&1)"; fi
           if declare -F squid_enabled >/dev/null && squid_enabled; then echo "squid: $(tunnel_svc_action start squid 2>&1)"; fi
           if declare -F ovpn_enabled >/dev/null && ovpn_enabled; then echo "ovpn: $(ovpn_svc_action start 2>&1)"; fi
           if declare -F zivpn_enabled >/dev/null && zivpn_enabled; then echo "zivpn: $(zivpn_svc_action start 2>&1)"; fi ;;
        8) if declare -F slowdns_enabled >/dev/null && slowdns_enabled; then
               echo "dnstt  : $(slowdns_svc_action restart dnstt 2>&1)"
               echo "hc     : $(slowdns_svc_action restart hc 2>&1)"
           else msg_err "SlowDNS tidak aktif di env."; fi ;;
        9) if declare -F slowdns_enabled >/dev/null && slowdns_enabled; then slowdns_info; else msg_err "SlowDNS tidak aktif di env."; fi ;;
        10) if declare -F slowdns_enabled >/dev/null && slowdns_enabled; then
                local tgt name
                echo " Upstream saat ini:"
                echo "   dnstt : $(get_env SLOWDNS_UP 127.0.0.1:22)"
                echo "   hc    : $(get_env SLOWDNS_UP2 "$(get_env SLOWDNS_UP 127.0.0.1:22)")"
                read -rp "  Ganti [1] dnstt / [2] hc / Enter batal: " tgt
                case "$tgt" in
                    1) read -rp "  Upstream dnstt baru (host:port): " name; slowdns_upstream_set dnstt "$name" ;;
                    2) read -rp "  Upstream hc baru (host:port): " name; slowdns_upstream_set hc "$name" ;;
                    *) : ;;
                esac
           else msg_err "SlowDNS tidak aktif di env."; fi ;;
        0) return ;;
        *) menu_services; return ;;
    esac
    pause
}

# ---------- Backup sekarang ----------
menu_backup() {
    show_header
    echo -e "${WHITE}-- Backup sekarang --${NC}"
    local pass out
    read -rsp " Password enkripsi (kosong = tanpa enkripsi): " pass; echo
    if [[ -n "$pass" ]]; then
        out="$(BACKUP_PASS="$pass" do_backup "$BACKUP_DIR" --encrypt)" || { msg_err "Backup gagal."; pause; return; }
    else
        out="$(do_backup)" || { msg_err "Backup gagal."; pause; return; }
    fi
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
    local backups=() i n yn f
    while IFS= read -r f; do backups+=("$f"); done < <(find "$BACKUP_DIR" -maxdepth 1 \( -name 'netmedia-backup-*.tar.gz' -o -name 'netmedia-backup-*.tar.gz.enc' \) 2>/dev/null | sort -r)
    if [[ ${#backups[@]} -eq 0 ]]; then
        msg_err "Tidak ada file backup."; pause; return
    fi
    echo " Pilih file backup:"
    for i in "${!backups[@]}"; do
        printf "  [%2d] %s\n" "$i" "$(basename "${backups[$i]}")"
    done
    read -rp " Nomor: " n
    if ! [[ "$n" =~ ^[0-9]+$ ]] || [[ "$n" -ge ${#backups[@]} ]]; then
        msg_err "Pilihan tidak valid."; pause; return
    fi
    local pick="${backups[$n]}" tmp="" pass=""
    f="$pick"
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
    svc stop xray >/dev/null 2>&1 || true
    svc stop nginx >/dev/null 2>&1 || true
    svc stop dropbear >/dev/null 2>&1 || true
    svc stop bot >/dev/null 2>&1 || true
    tar -xzf "$f" -C "${NB:-/}" || { msg_err "Ekstrak gagal."; [[ -n "$tmp" ]] && rm -f "$tmp"; pause; return; }
    [[ -n "$tmp" ]] && rm -f "$tmp"
    svc start nginx || true
    svc start dropbear || true
    svc start xray || true
    svc start bot || true
    msg_ok "Restore selesai."
    if tg_enabled; then
        tg_send "🔄 Restore panel dilakukan dari backup: $(basename "$pick")"
    fi
    pause
}

# ---------- Ubah password lisensi ----------
menu_license() {
    show_header
    echo -e "${WHITE}-- Ganti password lisensi installer --${NC}"
    echo " Password ini diminta saat menjalankan install.sh"
    if [[ -n "$(get_env LICENSE_PASS '')" ]]; then
        echo " Status: password sudah diganti dari default (hash tersimpan)."
    else
        echo " Status: masih memakai password default installer."
    fi
    local pass
    read -rsp " Password baru (kosong = batal): " pass; echo
    [[ -z "$pass" ]] && { msg_info "Dibatalkan."; pause; return; }
    license_set "$pass"
    msg_ok "Password lisensi diubah."
    if tg_enabled; then
        tg_send "🔐 Password lisensi installer diubah"
    fi
    pause
}

# ---------- Uninstall ----------
menu_uninstall() {
    show_header
    echo -e "${WHITE}-- Uninstall panel --${NC}"
    local yn delusers u s
    read -rp " Konfirmasi hapus seluruh panel? (y/N) " yn
    if [[ "${yn,,}" != "y" ]]; then pause; return; fi
    read -rp " Hapus juga semua user? (y/N) " delusers
    if [[ "${delusers,,}" == "y" ]]; then
        while IFS='|' read -r u _ _ _ _; do
            [[ -z "$u" ]] && continue
            userdel "$u" 2>/dev/null || true
        done < "$USER_DB"
    fi
    for s in xray nginx dropbear bot; do svc stop "$s" >/dev/null 2>&1 || true; done
    if have_systemd; then
        systemctl disable netmedia-xray netmedia-dropbear netmedia-bot 2>/dev/null || true
        rm -f /etc/systemd/system/netmedia-*.service
        systemctl daemon-reload
    fi
    (crontab -l 2>/dev/null | grep -v "$PANEL_DIR/scripts/" | grep -v "$CODE_DIR/scripts/") | crontab - 2>/dev/null || true
    rm -rf "$PANEL_DIR" "$CODE_DIR" /usr/local/bin/xray /usr/local/bin/netmedia 2>/dev/null || true
    msg_ok "Uninstall selesai. File di $CODE_DIR dan $PANEL_DIR sudah dihapus."
    pause
    exit 0
}

# ---------- Jalankan ----------
while true; do menu_main; done
