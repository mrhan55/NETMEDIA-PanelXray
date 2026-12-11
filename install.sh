#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — install.sh
#  Installer: Xray (VLESS/VMess/Trojan WS) + Dropbear + nginx WS
#  Support: VPS biasa (systemd) & sandbox unprivileged (non-systemd)
# ============================================================
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/lib/common.sh"
. "$SCRIPT_DIR/lib/license.sh"

# ----------------------------------------------------------
# Pre-check: root
# ----------------------------------------------------------
if [[ $EUID -ne 0 ]]; then
    msg_err "Harus dijalankan sebagai root."
    exit 1
fi

banner() {
    clear
    echo -e "${CYAN}"
    cat <<'EOF'
============================================================
   NETMEDIA-PanelXray   |   Xray + SSH + SNI/WC/TLS
   VLESS | VMESS | TROJAN  x  WS | gRPC | HTTPUpgrade
============================================================
EOF
    echo -e "${NC}"
}

banner
msg_info "Mulai instalasi..."

# ----------------------------------------------------------
# 1. License check (username wajib = katsuki)
# ----------------------------------------------------------
banner
msg_info "Validasi lisensi installer..."
read -rp " Username installer: " LUSER
read -rsp " Password installer: " LPASS; echo
if ! license_check "$LUSER" "$LPASS"; then
    msg_err "Username/password salah. Instalasi dibatalkan."
    exit 1
fi
msg_ok "Lisensi valid."
# set hash password utk validasi di instance yg sama
set_env LICENSE_USER "${LUSER,,}"
license_set "$LPASS" >/dev/null 2>&1 || true

# ----------------------------------------------------------
# 2. Install dependensi
# ----------------------------------------------------------
msg_info "Install dependensi..."
apt-get update -y >/dev/null 2>&1 || true
apt-get install -y curl wget nginx dropbear jq cron \
    >/dev/null 2>&1 || msg_warn "Beberapa paket mungkin gagal, lanjut."

# ----------------------------------------------------------
# 3. Input interaktif
# ----------------------------------------------------------
echo -e "${WHITE}--- Konfigurasi Panel ---${NC}"

read -rp " Domain (contoh: namadomain.com): " IN_DOMAIN
[[ -z "$IN_DOMAIN" ]] && { msg_err "Domain wajib."; exit 1; }

read -rp " Subdomain wildcard aktif? (y/n, default y): " WC_YN
WC_YN=${WC_YN:-y}

read -rp " TLS mode (1=TLS wildcard / 2=non-TLS / 3=TLS + non-TLS, default 3): " TLS_MODE
TLS_MODE=${TLS_MODE:-3}

read -rp " CF API Token (kosongkan jika skip TLS): " -s CF_TOKEN; echo

read -rp " Bot Telegram token (kosongkan jika skip bot): " -s BOT_TOKEN; echo
read -rp " Chat ID Telegram (kosongkan jika skip bot): " CHAT_ID

read -rp " Bug host inject (kosongkan jika tidak perlu): " BUG_HOST

read -rp " SSH WS path (default /ssh): " SSH_WS_PATH
SSH_WS_PATH=${SSH_WS_PATH:-/ssh}

read -rp " Xray WS path VLESS (default /vless): " PATH_VLESS
PATH_VLESS=${PATH_VLESS:-/vless}
read -rp " Xray WS path VMESS (default /vmess): " PATH_VMESS
PATH_VMESS=${PATH_VMESS:-/vmess}
read -rp " Xray WS path TROJAN (default /trojan): " PATH_TROJAN
PATH_TROJAN=${PATH_TROJAN:-/trojan}

read -rp " Port utama TLS (default 443): " PORT_TLS
PORT_TLS=${PORT_TLS:-443}
read -rp " Port utama non-TLS (default 80): " PORT_NONTLS
PORT_NONTLS=${PORT_NONTLS:-80}
read -rp " Port Dropbear internal (default 143): " PORT_DB
PORT_DB=${PORT_DB:-143}

# ----------------------------------------------------------
# 4. Simpan env
# ----------------------------------------------------------
mkdir -p "$PANEL_DIR" "$CONF_DIR" "$PANEL_DIR/scripts"
db_init

set_env DOMAIN "$IN_DOMAIN"
set_env WILDCARD "$([[ "$WC_YN" == "y" ]] && echo yes || echo no)"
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
msg_ok "Konfigurasi disimpan di $ENV_FILE"

# ----------------------------------------------------------
# 5. Install Xray core (binari resmi)
# ----------------------------------------------------------
msg_info "Install Xray core..."
XRAY_VER="v25.1.1"
XRAY_URL="https://github.com/XTLS/Xray-core/releases/download/${XRAY_VER}/Xray-linux-64.zip"
TMPX=$(mktemp -d)
if curl -fsSL "$XRAY_URL" -o "$TMPX/xray.zip"; then
    apt-get install -y unzip >/dev/null 2>&1 || true
    unzip -o "$TMPX/xray.zip" -d "$TMPX" >/dev/null
    install -m 0755 "$TMPX/xray" /usr/local/bin/xray
    mkdir -p /usr/local/share/xray
    [[ -f "$TMPX/geoip.dat" ]] && install -m 0644 "$TMPX/geoip.dat" /usr/local/share/xray/
    [[ -f "$TMPX/geosite.dat" ]] && install -m 0644 "$TMPX/geosite.dat" /usr/local/share/xray/
    msg_ok "Xray $(/usr/local/bin/xray version | awk '{print $2}') terpasang."
else
    msg_err "Gagal download Xray. Cek koneksi."
    exit 1
fi
rm -rf "$TMPX"

# ----------------------------------------------------------
# 6. Konfigurasi Dropbear (internal SSH untuk WS)
# ----------------------------------------------------------
msg_info "Setup Dropbear di localhost:$PORT_DB..."
if ! command -v dropbear >/dev/null 2>&1; then
    apt-get install -y dropbear-bin >/dev/null 2>&1 || true
fi
mkdir -p /etc/dropbear
[[ -f /etc/dropbear/dropbear_rsa_host_key ]] || dropbearkey -t rsa -f /etc/dropbear/dropbear_rsa_host_key 2>/dev/null || true
[[ -f /etc/dropbear/dropbear_ecdsa_host_key ]] || dropbearkey -t ecdsa -f /etc/dropbear/dropbear_ecdsa_host_key 2>/dev/null || true

# Control script non-systemd
cat > "$PANEL_DIR/scripts/dropbear.ctl" <<EOF
#!/usr/bin/env bash
case "\$1" in
  start)   pgrep -x dropbear >/dev/null || dropbear -r /etc/dropbear/dropbear_ecdsa_host_key -p 127.0.0.1:$PORT_DB -j -k ;;
  stop)    pkill -x dropbear 2>/dev/null ;;
  restart) \$0 stop; sleep 1; \$0 start ;;
  status)  pgrep -x dropbear >/dev/null && echo running || echo stopped ;;
esac
EOF
chmod +x "$PANEL_DIR/scripts/dropbear.ctl"

if have_systemd; then
    cat > /etc/systemd/system/netmedia-dropbear.service <<EOF
[Unit]
Description=Netmedia Panel - Dropbear SSH (internal for WS)
After=network.target

[Service]
ExecStart=/usr/sbin/dropbear -r /etc/dropbear/dropbear_ecdsa_host_key -p 127.0.0.1:$PORT_DB -j -k -F -e
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable --now netmedia-dropbear >/dev/null 2>&1
else
    "$PANEL_DIR/scripts/dropbear.ctl" start
fi
msg_ok "Dropbear jalan di 127.0.0.1:$PORT_DB"

# ----------------------------------------------------------
# 7. Generate config Xray
# ----------------------------------------------------------
msg_info "Generate config Xray..."
TLS_ON=$([[ "$TLS_MODE" != "2" ]] && echo true || echo false)
NONTLS_ON=$([[ "$TLS_MODE" != "1" ]] && echo true || echo false)
CERT_FILE="/etc/netmedia-panel/cert/fullchain.pem"
KEY_FILE="/etc/netmedia-panel/cert/privkey.pem"

"$SCRIPT_DIR/lib/gen-xray.sh" > "$CONF_DIR/config.json"
msg_ok "Config Xray: $CONF_DIR/config.json"

# ----------------------------------------------------------
# 8. Konfigurasi nginx (WS routing + SSH WS)
# ----------------------------------------------------------
msg_info "Setup nginx WS routing..."
"$SCRIPT_DIR/lib/gen-nginx.sh" > /etc/nginx/sites-available/netmedia
ln -sf /etc/nginx/sites-available/netmedia /etc/nginx/sites-enabled/netmedia
rm -f /etc/nginx/sites-enabled/default
nginx -t >/dev/null 2>&1 && msg_ok "nginx config valid" || msg_warn "nginx config error, cek manual"

if have_systemd; then
    systemctl enable --now nginx >/dev/null 2>&1
    systemctl restart nginx
else
    (nginx -c /etc/nginx/nginx.conf 2>/dev/null || nginx -s reload 2>/dev/null || true)
fi

# ----------------------------------------------------------
# 9. TLS cert via acme.sh (jika mode TLS)
# ----------------------------------------------------------
if [[ "$TLS_MODE" != "2" && -n "$CF_TOKEN" ]]; then
    msg_info "Setup acme.sh + cert wildcard..."
    mkdir -p "$PANEL_DIR/cert"
    curl -fsSL https://get.acme.sh | sh -s email=admin@"$IN_DOMAIN" >/dev/null 2>&1 || true
    ~/.acme.sh/acme.sh --set-default-ca --server letsencrypt >/dev/null 2>&1 || true
    export CF_Token="$CF_TOKEN"
    ~/.acme.sh/acme.sh --issue --dns dns_cf \
        -d "$IN_DOMAIN" -d "*.$IN_DOMAIN" \
        --installcert -d "$IN_DOMAIN" \
        --fullchainpath "$CERT_FILE" --keypath "$KEY_FILE" \
        --reloadcmd "nginx -s reload 2>/dev/null || true" \
        >/dev/null 2>&1 && msg_ok "Cert wildcard terpasang" \
        || msg_warn "Cert gagal — cek token CF / DNS. Bisa lanjut non-TLS dulu."
elif [[ "$TLS_MODE" != "2" ]]; then
    msg_warn "CF Token kosong — TLS di-skip, mode non-TLS dulu."
fi

# ----------------------------------------------------------
# 10. User pertama (admin)
# ----------------------------------------------------------
echo -e "${WHITE}--- User admin pertama ---${NC}"
read -rp " Username admin: " ADMIN_USER
read -rp " Password SSH admin: " ADMIN_PASS
read -rp " Expiry hari (default 30): " ADMIN_EXP
ADMIN_EXP=${ADMIN_EXP:-30}

ADMIN_UUID=$(uuid_gen)
user_add "$ADMIN_USER" "$ADMIN_UUID" "$ADMIN_PASS" "$(( $(date +%s) + ADMIN_EXP*86400 ))" "vless,vmess,trojan"
"$SCRIPT_DIR/scripts/add-ssh-user.sh" "$ADMIN_USER" "$ADMIN_PASS" "$ADMIN_EXP"
msg_ok "User admin: $ADMIN_USER (UUID: $ADMIN_UUID)"

# ----------------------------------------------------------
# 11. Cron backup + service xray
# ----------------------------------------------------------
msg_info "Setup cron backup & service..."
cp "$SCRIPT_DIR/scripts/backup.sh" "$PANEL_DIR/scripts/" 2>/dev/null || true
chmod +x "$PANEL_DIR/scripts/backup.sh" 2>/dev/null || true
(crontab -l 2>/dev/null; echo "0 3 * * * $PANEL_DIR/scripts/backup.sh >> $LOG_FILE 2>&1") | crontab -

if have_systemd; then
    cat > /etc/systemd/system/netmedia-xray.service <<EOF
[Unit]
Description=Netmedia Panel - Xray
After=network.target

[Service]
ExecStart=/usr/local/bin/xray run -c $CONF_DIR/config.json
Restart=on-failure
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable --now netmedia-xray >/dev/null 2>&1
else
    cat > "$PANEL_DIR/scripts/xray.ctl" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  start)   pgrep -x xray >/dev/null || nohup /usr/local/bin/xray run -c /etc/netmedia-panel/conf/config.json >/var/log/netmedia-xray.log 2>&1 & ;;
  stop)    pkill -x xray 2>/dev/null ;;
  restart) $0 stop; sleep 1; $0 start ;;
  status)  pgrep -x xray >/dev/null && echo running || echo stopped ;;
esac
EOF
    chmod +x "$PANEL_DIR/scripts/xray.ctl"
    "$PANEL_DIR/scripts/xray.ctl" start
fi

# ----------------------------------------------------------
# 12. Telegram notifikasi install sukses
# ----------------------------------------------------------
tg_send "$(printf '✅ <b>NETMEDIA-PanelXray</b> terpasang!\nDomain: %s\nIP: %s\nPort TLS: %s\nAdmin: %s\nWaktu: %s' \
    "$IN_DOMAIN" "$(get_env PUBIP)" "$PORT_TLS" "$ADMIN_USER" "$(date '+%F %T')")" || true

banner
msg_ok "Instalasi selesai!"
echo -e "  Domain   : ${WHITE}$IN_DOMAIN${NC}"
echo -e "  IP Publik: ${WHITE}$(get_env PUBIP)${NC}"
echo -e "  Menu     : ${WHITE}bash $SCRIPT_DIR/menu.sh${NC}"
echo -e "  Bot      : ${WHITE}bash $SCRIPT_DIR/scripts/bot.sh${NC}"
echo
