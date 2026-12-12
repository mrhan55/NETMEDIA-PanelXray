#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — install.sh v2
#  Xray (VLESS/VMess/Trojan x WS/HTTPUpgrade/gRPC) + nginx gateway
#  + Dropbear SSH-over-WS + menu TUI + bot Telegram + backup cron
#
#  Support: VPS biasa (systemd) & sandbox unprivileged (non-systemd).
#  Sandbox-safe: TANPA pkill (pakai kill via pidfile), tanpa jq/wajib.
#
#  Lisensi: password installer wajib benar (bake bawaan di lib/license.sh).
#  Password bisa diganti dari menu (11) setelah install.
# ============================================================
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
: "${TERM:=xterm}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/lib/common.sh"
. "$SCRIPT_DIR/lib/license.sh"

banner() {
    clear 2>/dev/null || true
    echo -e "${CYAN}"
    cat <<'EOF'
============================================================
   NETMEDIA-PanelXray   |   Xray + SSH + SNI/WC/TLS
   VLESS | VMESS | TROJAN  x  WS | gRPC | HTTPUpgrade
============================================================
EOF
    echo -e "${NC}"
}

pause_msg() { echo; read -rp " Tekan Enter untuk lanjut..." _; }

# ----------------------------------------------------------
# 0. Pre-check
# ----------------------------------------------------------
[[ $EUID -ne 0 ]] && die "Harus dijalankan sebagai root."
have_cmd bash || die "bash dibutuhkan."
have_cmd curl || die "curl dibutuhkan (apt-get install -y curl)."

banner
msg_info "Mulai instalasi NETMEDIA-PanelXray..."

# ----------------------------------------------------------
# 1. Lisensi installer (password wajib)
# ----------------------------------------------------------
echo -e "${WHITE}--- Validasi Lisensi ---${NC}"
ATTEMPTS=0
while true; do
    if ! read -rsp " Password installer: " LPASS; then
        echo
        msg_err "Input tidak tersedia (stdin tertutup). Instalasi dibatalkan."
        exit 1
    fi
    echo
    if license_check "$LPASS"; then
        msg_ok "Lisensi valid."
        break
    fi
    ATTEMPTS=$((ATTEMPTS+1))
    if [[ "$ATTEMPTS" -ge 3 ]]; then
        msg_err "Password salah 3x. Instalasi dibatalkan."
        exit 1
    fi
    msg_err "Password salah. Sisa percobaan: $((3-ATTEMPTS))"
done

# ----------------------------------------------------------
# 2. Deteksi environment
# ----------------------------------------------------------
IS_SANDBOX="no"
have_systemd || IS_SANDBOX="yes"
ARCH="$(uname -m)"
case "$ARCH" in
    x86_64)  XRAY_ARCH="64" ;;
    aarch64|arm64) XRAY_ARCH="arm64-v8a" ;;
    armv7l)  XRAY_ARCH="arm32-v7a" ;;
    *) die "Arsitektur tidak didukung: $ARCH" ;;
esac
msg_info "Mode: $([[ "$IS_SANDBOX" == "yes" ]] && echo 'sandbox non-systemd' || echo 'VPS systemd') | arch $ARCH"

# ----------------------------------------------------------
# 3. Konfigurasi interaktif
# ----------------------------------------------------------
echo
echo -e "${WHITE}--- Konfigurasi Panel ---${NC}"

read -rp " Domain (contoh: publicsourcenetmedia.my.id): " IN_DOMAIN
[[ -z "$IN_DOMAIN" ]] && die "Domain wajib diisi."

read -rp " TLS mode (1=TLS/WC  2=non-TLS  3=keduanya, default 3): " TLS_MODE
case "${TLS_MODE:-3}" in 1|2|3) TLS_MODE="${TLS_MODE:-3}" ;; *) TLS_MODE=3 ;; esac

read -rsp " Cloudflare API Token (untuk ACME DNS-01, kosongkan = skip TLS): " CF_TOKEN; echo

read -rp " Bot Telegram token (kosongkan = skip bot): " BOT_TOKEN
read -rp " Chat ID Telegram (ID admin): " CHAT_ID

read -rp " Bug host inject (kosongkan = tanpa bug): " BUG_HOST

read -rp " SSH over WS path (default /ssh): " SSH_WS_PATH
SSH_WS_PATH="${SSH_WS_PATH:-/ssh}"

read -rp " Path WS VLESS (default /vless): " PATH_VLESS
PATH_VLESS="${PATH_VLESS:-/vless}"
read -rp " Path WS VMESS (default /vmess): " PATH_VMESS
PATH_VMESS="${PATH_VMESS:-/vmess}"
read -rp " Path WS TROJAN (default /trojan): " PATH_TROJAN
PATH_TROJAN="${PATH_TROJAN:-/trojan}"

read -rp " Port TLS (default 443): " PORT_TLS
PORT_TLS="${PORT_TLS:-443}"
read -rp " Port non-TLS (default 80): " PORT_NONTLS
PORT_NONTLS="${PORT_NONTLS:-80}"
read -rp " Port Dropbear internal localhost (default 143): " PORT_DB
PORT_DB="${PORT_DB:-143}"

echo
echo -e "${WHITE}--- User admin pertama ---${NC}"
read -rp " Username admin: " ADMIN_USER
[[ -z "$ADMIN_USER" ]] && die "Username admin wajib."
read -rp " Password SSH admin (kosongkan = auto-generate): " ADMIN_PASS
if [[ -z "$ADMIN_PASS" ]]; then ADMIN_PASS="$(pass_gen 14)"; AUTOGEN_PASS="yes"; else AUTOGEN_PASS="no"; fi
read -rp " Expiry admin (hari, 0 = unlimited, default 30): " ADMIN_EXP
ADMIN_EXP="${ADMIN_EXP:-30}"

echo
echo -e "${WHITE}--- Ringkasan ---${NC}"
echo "  Domain     : $IN_DOMAIN"
echo "  TLS mode   : $TLS_MODE (1=TLS 2=nonTLS 3=keduanya)"
echo "  Bug host   : ${BUG_HOST:-tidak ada}"
echo "  Port       : TLS=$PORT_TLS nonTLS=$PORT_NONTLS dropbear-int=127.0.0.1:$PORT_DB"
echo "  Admin      : $ADMIN_USER (exp ${ADMIN_EXP:-0} hari)"
echo "  Bot        : $([[ -n "$BOT_TOKEN" && -n "$CHAT_ID" ]] && echo aktif || echo skip)"
read -rp " Lanjut install? (y/n, default y): " GO_YN
GO_YN="${GO_YN:-y}"
[[ "$GO_YN" != "y" ]] && die "Dibatalkan oleh user."

# ----------------------------------------------------------
# 4. Simpan env + siapkan direktori
# ----------------------------------------------------------
db_init
set_env DOMAIN "$IN_DOMAIN"
set_env TLS_MODE "$TLS_MODE"
set_env CF_TOKEN "$CF_TOKEN"
set_env BOT_TOKEN "$BOT_TOKEN"
set_env CHAT_ID "$CHAT_ID"
set_env BUG_HOST "$BUG_HOST"
set_env SSH_WS_PATH "$SSH_WS_PATH"
set_env PATH_VLESS "$PATH_VLESS"
set_env PATH_VMESS "$PATH_VMESS"
set_env PATH_TROJAN "$PATH_TROJAN"
set_env PORT_TLS "$PORT_TLS"
set_env PORT_NONTLS "$PORT_NONTLS"
set_env PORT_DB "$PORT_DB"
set_env PUBIP "$(public_ip)"
set_env XRAY_ARCH "$XRAY_ARCH"
msg_ok "Konfigurasi disimpan: $ENV_FILE"

# ----------------------------------------------------------
# 5. Dependensi (best-effort, sandbox bisa gagal sebagian)
# ----------------------------------------------------------
msg_info "Install dependensi (best-effort)..."
if have_cmd apt-get; then
    apt-get update -y >/dev/null 2>&1 || true
    apt-get install -y curl wget unzip openssl cron ca-certificates \
        nginx dropbear-bin dropbear qrencode bc vnstat vnstati \
        >/dev/null 2>&1 || msg_warn "Sebagian paket gagal terpasang (normal di sandbox), lanjut."
fi
have_cmd unzip || msg_warn "unzip tidak ada — instalasi Xray bisa gagal."

# ----------------------------------------------------------
# 5b. vnstat: pastikan interface terpantau (tanpa intervensi manual)
# ----------------------------------------------------------
if have_cmd vnstat; then
    IF_DEFAULT=""
    if [[ -r /proc/net/route ]]; then
        IF_DEFAULT="$(awk '$2 ~ /^[0-9A-Fa-f]{8}$/ && $1 !~ /^Iface/ {print $1; exit}' /proc/net/route 2>/dev/null)"
    fi
    [[ -z "$IF_DEFAULT" && -r /sys/class/net ]] && IF_DEFAULT="$(ls /sys/class/net 2>/dev/null | grep -v '^lo$' | head -1)"
    [[ -z "$IF_DEFAULT" ]] && IF_DEFAULT="eth0"
    VNDB="$(vnstat --showconfig 2>/dev/null | awk -F'"' '/DatabaseDir/ {print $2; exit}')"
    VNDB="${VNDB:-/var/lib/vnstat}"
    if [[ ! -e "$VNDB/$IF_DEFAULT" ]]; then
        vnstat --add -i "$IF_DEFAULT" >/dev/null 2>&1 \
            && msg_ok "vnstat memantau interface $IF_DEFAULT" \
            || msg_warn "vnstat terpasang tapi interface $IF_DEFAULT gagal didaftarkan (trafik harian di menu 5 bisa kosong)."
    else
        msg_ok "vnstat sudah memantau interface $IF_DEFAULT"
    fi
    if have_cmd systemctl && systemctl restart vnstat >/dev/null 2>&1; then
        :
    elif have_cmd service; then
        service vnstat restart >/dev/null 2>&1 || true
    elif have_cmd vnstatd && ! pgrep -x vnstatd >/dev/null 2>&1; then
        vnstatd --daemon >/dev/null 2>&1 || true
    fi
    have_cmd vnstatd && pgrep -x vnstatd >/dev/null 2>&1 \
        || msg_warn "vnstatd tidak berjalan — data trafik tidak akan bertambah sampai daemon dinyalakan."
else
    msg_warn "vnstat tidak terpasang — trafik harian di menu 5 tidak tersedia."
fi

# ----------------------------------------------------------
# 6. Xray core
# ----------------------------------------------------------
XRAY_BIN="$(xray_bin)"
if [[ ! -x "$XRAY_BIN" ]]; then
    msg_info "Download Xray core ($XRAY_ARCH)..."
    XRAY_VER="$(get_env XRAY_VER v25.1.1)"
    XRAY_URL="https://github.com/XTLS/Xray-core/releases/download/${XRAY_VER}/Xray-linux-${XRAY_ARCH}.zip"
    TMPX="$(mktemp -d)"
    if curl -fsSL --retry 3 "$XRAY_URL" -o "$TMPX/xray.zip"; then
        unzip -o "$TMPX/xray.zip" -d "$TMPX" >/dev/null 2>&1 || die "unzip gagal."
        install -m 0755 "$TMPX/xray" "$XRAY_BIN"
        mkdir -p "$NB/usr/local/share/xray" 2>/dev/null || true
        [[ -f "$TMPX/geoip.dat" ]] && install -m 0644 "$TMPX/geoip.dat" "$NB/usr/local/share/xray/" 2>/dev/null || true
        [[ -f "$TMPX/geosite.dat" ]] && install -m 0644 "$TMPX/geosite.dat" "$NB/usr/local/share/xray/" 2>/dev/null || true
        msg_ok "Xray $("$XRAY_BIN" version 2>/dev/null | awk 'NR==1{print $2}') terpasang."
    else
        die "Gagal download Xray dari $XRAY_URL"
    fi
    rm -rf "$TMPX"
else
    msg_ok "Xray sudah terpasang: $("$XRAY_BIN" version 2>/dev/null | awk 'NR==1{print $2}')"
fi

# ----------------------------------------------------------
# 7. Dropbear (SSH internal utk SSH-over-WS)
# ----------------------------------------------------------
msg_info "Setup Dropbear internal (127.0.0.1:$PORT_DB)..."
DROPBEAR_BIN="$(dropbear_bin)"
if have_cmd dropbear || have_cmd dropbearkey; then
    mkdir -p "$NB/etc/dropbear"
    KEY_EC="$NB/etc/dropbear/dropbear_ecdsa_host_key"
    KEY_RSA="$NB/etc/dropbear/dropbear_rsa_host_key"
    if have_cmd dropbearkey; then
        [[ -f "$KEY_EC" ]]  || dropbearkey -t ecdsa -f "$KEY_EC"  >/dev/null 2>&1 || true
        [[ -f "$KEY_RSA" ]] || dropbearkey -t rsa -f "$KEY_RSA" >/dev/null 2>&1 || true
    fi
    msg_ok "Dropbear siap."
else
    msg_warn "dropbear tidak tersedia. SSH-over-WS tidak aktif (Xray tetap jalan)."
fi

# ----------------------------------------------------------
# 8. Salin kode panel ke CODE_DIR + CLI helper
# ----------------------------------------------------------
msg_info "Salin kode panel ke $CODE_DIR ..."
mkdir -p "$(dirname "$CODE_DIR")" "$CODE_DIR"
cp -a "$SCRIPT_DIR/." "$CODE_DIR/" 2>/dev/null || cp -a "$SCRIPT_DIR"/* "$CODE_DIR/"
rm -rf "$CODE_DIR/.git" 2>/dev/null || true
chmod +x "$CODE_DIR/menu.sh" "$CODE_DIR"/lib/*.sh "$CODE_DIR"/scripts/*.sh 2>/dev/null || true

# wrapper CLI
mkdir -p "$NB/usr/local/bin"
cat > "$NB/usr/local/bin/netmedia" <<EOF
#!/usr/bin/env bash
exec bash "$CODE_DIR/menu.sh"
EOF
chmod +x "$NB/usr/local/bin/netmedia"

# ----------------------------------------------------------
# 9. Generate config Xray + nginx (dengan validasi)
# ----------------------------------------------------------
msg_info "Generate config Xray..."
mkdir -p "$CONF_DIR"
if ! bash "$CODE_DIR/lib/gen-xray.sh" > "$CONF_DIR/config.json"; then
    die "Gagal generate config Xray."
fi
if ! xray_config_ok "$CONF_DIR/config.json"; then
    die "Config Xray tidak valid."
fi
msg_ok "Config Xray valid: $CONF_DIR/config.json"

msg_info "Generate config nginx..."
if have_cmd nginx; then
    mkdir -p "$NB/etc/nginx/sites-available" "$NB/etc/nginx/sites-enabled" 2>/dev/null || true
    if bash "$CODE_DIR/lib/gen-nginx.sh" > "$NB/etc/nginx/sites-available/netmedia.conf"; then
        # enable site (Debian layout); untuk layout lain tetap aman
        ln -sf "$NB/etc/nginx/sites-available/netmedia.conf" "$NB/etc/nginx/sites-enabled/netmedia.conf" 2>/dev/null || true
        rm -f "$NB/etc/nginx/sites-enabled/default" 2>/dev/null || true
        if nginx -t >/dev/null 2>&1; then
            msg_ok "Config nginx valid."
            svc restart nginx >/dev/null 2>&1 || true
        else
            msg_warn "nginx -t gagal — cek $NB/etc/nginx/sites-available/netmedia.conf"
        fi
    else
        msg_warn "Gagal generate config nginx."
    fi
else
    msg_warn "nginx tidak terpasang — WAJIB ada untuk WS routing."
fi

# ----------------------------------------------------------
# 10. TLS wildcard via acme.sh (jika mode TLS + token CF)
# ----------------------------------------------------------
if [[ "$TLS_MODE" != "2" && -n "$CF_TOKEN" ]]; then
    msg_info "Issue cert wildcard via acme.sh (DNS-01 Cloudflare)..."
    export CF_Token="$CF_TOKEN"
    ACME="$HOME/.acme.sh/acme.sh"
    if [[ ! -x "$ACME" ]]; then
        curl -fsSL https://get.acme.sh | sh -s email="admin@$IN_DOMAIN" >/dev/null 2>&1 || true
    fi
    if [[ -x "$ACME" ]]; then
        "$ACME" --set-default-ca --server letsencrypt >/dev/null 2>&1 || true
        if "$ACME" --issue --dns dns_cf -d "$IN_DOMAIN" -d "*.$IN_DOMAIN" \
            --installcert -d "$IN_DOMAIN" \
            --fullchainpath "$CERT_DIR/fullchain.pem" --keypath "$CERT_DIR/privkey.pem" \
            --reloadcmd "nginx -s reload 2>/dev/null || true" \
            >/dev/null 2>&1; then
            msg_ok "Cert wildcard (*.${IN_DOMAIN}) terpasang."
            have_cmd nginx && nginx -s reload 2>/dev/null || true
        else
            msg_warn "Issue cert gagal — cek CF token/DNS. Panel tetap jalan dengan self-signed."
        fi
    else
        msg_warn "acme.sh gagal terpasang. TLS pakai self-signed sementara."
    fi
elif [[ "$TLS_MODE" != "2" ]]; then
    msg_warn "CF token kosong → cert self-signed dipakai (browser/client perlu allowInsecure=1)."
fi

# ----------------------------------------------------------
# 11. User admin pertama
# ----------------------------------------------------------
ADMIN_UUID="$(uuid_gen)"
ADMIN_EPOCH=0
[[ "$ADMIN_EXP" != "0" ]] && ADMIN_EPOCH=$(( $(date +%s) + ADMIN_EXP*86400 ))
user_add "$ADMIN_USER" "$ADMIN_UUID" "$ADMIN_PASS" "$ADMIN_EPOCH" "vless,vmess,trojan"
if have_cmd useradd; then
    bash "$CODE_DIR/scripts/add-ssh-user.sh" "$ADMIN_USER" "$ADMIN_PASS" "$ADMIN_EXP" >/dev/null 2>&1 || \
        msg_warn "Gagal buat user SSH sistem (cek manual)."
fi
reload_xray >/dev/null 2>&1 || msg_warn "reload xray gagal (cek log)."
msg_ok "User admin: $ADMIN_USER (UUID: $ADMIN_UUID)"
[[ "$AUTOGEN_PASS" == "yes" ]] && msg_ok "Password SSH admin (auto): $ADMIN_PASS"

# ----------------------------------------------------------
# 12. Cron: backup harian + expiry sweep
# ----------------------------------------------------------
msg_info "Pasang cron (backup 03:00 + sweep tiap 10 menit)..."
CRON_ADD() {
    (crontab -l 2>/dev/null | grep -vF "$2"; echo "$1 $2") | crontab - 2>/dev/null || true
}
CRON_ADD "0 3 * * *" "$CODE_DIR/scripts/backup.sh >> $LOG_FILE 2>&1"
CRON_ADD "*/10 * * * *" "$CODE_DIR/scripts/expiry-sweep.sh >> $LOG_FILE 2>&1"
msg_ok "Cron terpasang."

# systemd unit (kalau ada)
if have_systemd; then
    cat > /etc/systemd/system/netmedia-xray.service <<EOF
[Unit]
Description=NETMEDIA PanelXray - Xray core
After=network.target

[Service]
ExecStart=$XRAY_BIN run -c $CONF_DIR/config.json
Restart=on-failure
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF
    if have_cmd dropbear; then
        cat > /etc/systemd/system/netmedia-dropbear.service <<EOF
[Unit]
Description=NETMEDIA PanelXray - Dropbear SSH (internal for WS)
After=network.target

[Service]
ExecStart=$DROPBEAR_BIN -F -E -r $NB/etc/dropbear/dropbear_ecdsa_host_key -p 127.0.0.1:$PORT_DB -j -k
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
    fi
    cat > /etc/systemd/system/netmedia-bot.service <<EOF
[Unit]
Description=NETMEDIA PanelXray - Telegram bot
After=network.target

[Service]
ExecStart=/bin/bash $CODE_DIR/scripts/bot.sh
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload || true
    systemctl enable --now netmedia-xray >/dev/null 2>&1 || true
    have_cmd dropbear && systemctl enable --now netmedia-dropbear >/dev/null 2>&1 || true
    [[ -n "$BOT_TOKEN" ]] && systemctl enable --now netmedia-bot >/dev/null 2>&1 || true
else
    svc start xray || true
    have_cmd dropbear && svc start dropbear || true
    [[ -n "$BOT_TOKEN" ]] && svc start bot || true
fi

# ----------------------------------------------------------
# 13. Notifikasi Telegram + ringkasan akhir
# ----------------------------------------------------------
PUB="$(get_env PUBIP unknown)"
tg_send "$(printf '✅ <b>NETMEDIA-PanelXray</b> terpasang!\nDomain: %s\nIP: %s\nTLS mode: %s\nAdmin: %s\nWaktu: %s' \
    "$IN_DOMAIN" "$PUB" "$TLS_MODE" "$ADMIN_USER" "$(date "+%F %T")")" || true

banner
msg_ok "Instalasi selesai!"
echo "  Domain    : $IN_DOMAIN ($PUB)"
echo "  Menu      : netmedia   (atau: bash $CODE_DIR/menu.sh)"
echo "  Bot       : svc status bot"
echo
echo -e "${WHITE}Config klien admin:${NC}"
bash "$CODE_DIR/lib/gen-links.sh" "$ADMIN_USER" || true
echo
msg_info "Simpan password admin di tempat aman."
