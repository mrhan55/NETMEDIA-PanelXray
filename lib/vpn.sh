#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/vpn.sh
#  Modul VPN tambahan: OpenVPN (TCP 1194/2200) + ZIVPN (UDP 5667).
#
#  Dua-duanya berdiri sendiri di samping Xray/nginx/SSH:
#    OpenVPN  : openvpn apt, PKI lokal (CA/server/crl/tls-crypt)
#    ZIVPN    : binary rilis zahidbd2/udp-zivpn, UDP 5667
#
#  Akun mengikuti users.db panel (username + password SSH),
#  sehingga satu akun membuka SSH, Xray, OpenVPN, dan ZIVPN.
#
#  Dipanggil dari install.sh (saat instalasi) dan menu.sh (kelola).
# ============================================================

OVPN_ENABLED_KEY="OVPN"
OVPN_DIR="$NB/etc/openvpn"
OVPN_CLIENT_DIR="$OVPN_DIR/client"
OVPN_PORTS_DEFAULT="1194 2200"

ZIVPN_GH_REPO="zahidbd2/udp-zivpn"
ZIVPN_GH_TAG="udp-zivpn_1.4.9"
ZIVPN_DIR="$NB/etc/zivpn"
ZIVPN_BIN="$NB/usr/local/bin/zivpn"
ZIVPN_PORT_DEFAULT="5667"

# ---------- flag dari env ----------

ovpn_enabled() { [[ "$(get_env OVPN n)" == "y" ]]; }

zivpn_enabled() { [[ "$(get_env ZIVPN n)" == "y" ]]; }

ovpn_ports() { echo "$(get_env OVPN_PORTS "$OVPN_PORTS_DEFAULT")"; }

# Subset port dengan protokol tertentu (dipakai panel & status).
ovpn_ports_by_proto() {  # ovpn_ports_by_proto tcp|udp
    local want="$1" p out=""
    for p in $(ovpn_ports); do
        [[ "$(ovpn_proto_for "$p")" == "$want" ]] && out="$out $p"
    done
    echo "${out# }"
}
ovpn_ports_udp() { ovpn_ports_by_proto udp; }

# Protokol per port OpenVPN. Standar Tomato/Dudul: TCP 1194, UDP 2200.
# OVPN_PROTO_PORTS = daftar "port:proto" yang menang atas default.
ovpn_proto_for() {  # ovpn_proto_for PORT -> tcp|udp
    local p="$1" pair override
    override="$(get_env OVPN_PROTO_PORTS "1194:tcp 2200:udp")"
    for pair in $override; do
        [[ "${pair%%:*}" == "$p" ]] && { echo "${pair##*:}"; return 0; }
    done
    echo "tcp"
}

zivpn_port() { echo "$(get_env ZIVPN_PORT "$ZIVPN_PORT_DEFAULT")"; }

# ---------- arsitektur ----------

vpn_arch() {
    case "$(uname -m)" in
        x86_64|amd64)  echo "amd64" ;;
        aarch64|arm64) echo "arm64" ;;
        armv7l|armv6l) echo "arm" ;;
        *)             echo "amd64" ;;
    esac
}

# ============================================================
#  OpenVPN
# ============================================================

ovpn_installed() { have_cmd openvpn; }

ovpn_easyrsa_dir() { echo "$OVPN_DIR/easyrsa"; }

ovpn_install_pkg() {
    ovpn_installed && return 0
    msg_info "Install openvpn (apt)..."
    DEBIAN_FRONTEND=noninteractive apt-get install -y openvpn openssl >/dev/null 2>&1 \
        || { msg_err "apt install openvpn gagal"; return 1; }
}

# PKI sederhana tanpa easy-rsa (openssl langsung): CA, server cert, ta.key, dh.
ovpn_gen_pki() {
    mkdir -p "$OVPN_DIR" "$OVPN_CLIENT_DIR"
    chmod 700 "$OVPN_DIR"
    local d="$OVPN_DIR"
    cd "$d" || return 1
    # OpenVPN 2.6 + OpenSSL 3 menolak cert tanpa keyUsage/eku (VERIFY KU ERROR):
    # cert lama yang belum punya marker dibuat ulang.
    if [[ -s server.crt ]] && ! openssl x509 -in server.crt -noout -text 2>/dev/null | grep -q "TLS Web Server Authentication"; then
        msg_info "Cert server lama tanpa EKU -> dibuat ulang."
        rm -f server.crt server.key client.crt client.key
    fi
    if [[ ! -s ca.crt ]]; then
        msg_info "Membuat CA OpenVPN..."
        openssl req -x509 -new -nodes -keyout ca.key -sha256 -days 3650 \
            -subj "/C=ID/O=NETMEDIA/CN=NETMEDIA-CA" -out ca.crt >/dev/null 2>&1 \
            || { msg_err "CA OpenVPN gagal dibuat"; cd - >/dev/null; return 1; }
    fi
    if [[ ! -s server.key ]]; then
        msg_info "Membuat cert server OpenVPN..."
        cat > server.ext <<'EXT'
basicConstraints = CA:FALSE
keyUsage = digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
EXT
        openssl genrsa -out server.key 2048 >/dev/null 2>&1
        openssl req -new -key server.key -subj "/C=ID/O=NETMEDIA/CN=server" -out server.csr >/dev/null 2>&1
        openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
            -days 3650 -sha256 -extfile server.ext -out server.crt >/dev/null 2>&1 \
            || { msg_err "cert server OpenVPN gagal"; cd - >/dev/null; return 1; }
        rm -f server.csr server.ext
    fi
    [[ -s ta.key ]] || openvpn --genkey secret ta.key >/dev/null 2>&1
    if [[ ! -s client.key ]]; then
        msg_info "Membuat cert client bersama..."
        cat > client.ext <<'EXT'
basicConstraints = CA:FALSE
keyUsage = digitalSignature
extendedKeyUsage = clientAuth
EXT
        openssl genrsa -out client.key 2048 >/dev/null 2>&1
        openssl req -new -key client.key -subj "/C=ID/O=NETMEDIA/CN=client" -out client.csr >/dev/null 2>&1
        openssl x509 -req -in client.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
            -days 3650 -sha256 -extfile client.ext -out client.crt >/dev/null 2>&1
        rm -f client.csr client.ext
    fi
    if [[ ! -s dh.pem ]]; then
        msg_info "Membuat DH param (bisa 1-2 menit)..."
        openssl dhparam -out dh.pem 2048 >/dev/null 2>&1 || msg_warn "dhparam gagal; pakai cert-based hanya."
    fi
    chmod 600 ca.key server.key ta.key 2>/dev/null || true
    cd - >/dev/null
    msg_ok "PKI OpenVPN siap di $OVPN_DIR"
}

ovpn_write_config() {
    local p listen_lines=""
    for p in $(ovpn_ports); do
        listen_lines+="port ${p}
proto $(ovpn_proto_for "$p")
"
    done
    # satu blok per port: openvpn hanya menerima satu 'port' per instance,
    # jadi jalankan instance per port dengan file config terpisah.
    local first=1 port
    for port in $(ovpn_ports); do
        local cfg="$OVPN_DIR/server-${port}.conf"
        cat > "$cfg" <<EOF
# NETMEDIA OpenVPN $(ovpn_proto_for "$port") ${port}
port ${port}
proto $(ovpn_proto_for "$port")
dev tun
dev-type tun
topology subnet
server 10.8.${first}.0 255.255.255.0
ca $OVPN_DIR/ca.crt
cert $OVPN_DIR/server.crt
key $OVPN_DIR/server.key
dh $OVPN_DIR/dh.pem
tls-auth $OVPN_DIR/ta.key 0
cipher AES-256-GCM
auth SHA256
keepalive 10 120
persist-key
persist-tun
# auth akun panel via script: script perlu baca users.db (root, 600), jadi
# daemon TIDAK boleh drop privilege ke nobody sebelum script jalan.
# script-security 3 wajib: level 2 tidak meneruskan password ke script via env.
script-security 3
status $OVPN_DIR/openvpn-status-${port}.log
verb 1
auth-user-pass-verify $CODE_DIR/scripts/ovpn-auth.sh via-env
username-as-common-name
duplicate-cn
EOF
        first=$((first+1))
    done
}

ovpn_auth_script() {
    mkdir -p "$CODE_DIR/scripts"
    cat > "$CODE_DIR/scripts/ovpn-auth.sh" <<'EOF'
#!/usr/bin/env bash
# ovpn-auth.sh - validasi akun OpenVPN terhadap users.db panel
# dipanggil openvpn: env berisi username & password
set -u
ENV_FILE="${NETMEDIA_ENV:-/etc/netmedia-panel/env}"
[[ -r "$ENV_FILE" ]] && { set -a; . "$ENV_FILE"; set +a; }
USER_DB="${NETMEDIA_PANEL_DIR:-/etc/netmedia-panel}/users.db"
u="${username:-}"; p="${password:-}"
[[ -z "$u" || -z "$p" ]] && exit 1
line="$(awk -F'|' -v u="$u" '$1==u{print; exit}' "$USER_DB" 2>/dev/null)"
[[ -z "$line" ]] && { echo "user tidak ada" >&2; exit 1; }
IFS='|' read -r _u _uuid dbpass dbexp _proto <<< "$line"
[[ "$dbpass" == "$p" ]] || { echo "password salah" >&2; exit 1; }
if [[ -n "${dbexp:-}" && "$dbexp" != "0" && "$dbexp" -gt 0 && "$(date +%s)" -ge "$dbexp" ]]; then
    echo "akun kedaluwarsa" >&2; exit 1
fi
exit 0
EOF
    chmod 755 "$CODE_DIR/scripts/ovpn-auth.sh"
}

ovpn_write_units() {
    have_systemd || return 0
    local port
    for port in $(ovpn_ports); do
        cat > "/etc/systemd/system/netmedia-openvpn-${port}.service" <<EOF
[Unit]
Description=NETMEDIA OpenVPN TCP ${port}
After=network.target

[Service]
ExecStart=/usr/sbin/openvpn --config $OVPN_DIR/server-${port}.conf
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
    done
    systemctl daemon-reload || true
}

ovpn_svc_action() {  # ovpn_svc_action start|stop|restart|status
    local action="$1" port rc=0
    for port in $(ovpn_ports); do
        local unit="netmedia-openvpn-${port}"
        if have_systemd; then
            case "$action" in
                start)   systemctl start "$unit" 2>/dev/null || rc=1 ;;
                stop)    systemctl stop "$unit" 2>/dev/null || true ;;
                restart) systemctl restart "$unit" 2>/dev/null || rc=1 ;;
                status)  echo "TCP $port: $(systemctl is-active "$unit" 2>/dev/null || echo inactive)" ;;
            esac
        fi
    done
    return "$rc"
}

# Client .ovpn per akun (inline cert) - dipakai halaman subscription.
ovpn_client_config() {  # ovpn_client_config USER
    local user="$1" port
    port="$(ovpn_ports | awk '{print $1}')"
    local domain; domain="$(get_env DOMAIN xray.local)"
    local pubip; pubip="$(get_env PUBIP)"
    local host="${pubip:-$domain}"
    cat <<EOF
client
dev tun
proto tcp
remote $host $port
resolv-retry infinite
nobind
persist-key
persist-tun
remote-cert-tls server
cipher AES-256-GCM
auth SHA256
auth-user-pass
verb 3

EOF
    local f
    for f in ca.crt client.crt client.key ta.key; do
        local title close
        case "$f" in
            ca.crt)     title="<ca>";       close="</ca>" ;;
            client.crt) title="<cert>";     close="</cert>" ;;
            client.key) title="<key>";      close="</key>" ;;
            ta.key)     title="<tls-auth>"; close="</tls-auth>" ;;
        esac
        echo "$title"
        cat "$OVPN_DIR/$f" 2>/dev/null
        echo "$close"
    done
    echo "key-direction 1"
}

# ============================================================
#  ZIVPN
# ============================================================

zivpn_installed() { [[ -x "$ZIVPN_BIN" ]]; }

zivpn_fetch_bin() {
    zivpn_installed && { msg_ok "binary zivpn sudah ada."; return 0; }
    mkdir -p "$(dirname "$ZIVPN_BIN")"
    local arch url tmp
    arch="$(vpn_arch)"
    url="https://github.com/$ZIVPN_GH_REPO/releases/download/$ZIVPN_GH_TAG/udp-zivpn-linux-${arch}"
    tmp="$(mktemp "${TMPDIR:-/tmp}/zivpn.XXXXXX")"
    msg_info "Download zivpn ($arch)..."
    if ! curl -fsSL --retry 3 "$url" -o "$tmp"; then
        msg_err "Download zivpn gagal: $url"; rm -f "$tmp"; return 1
    fi
    # sanity: ELF executable, bukan halaman HTML error
    if ! head -c 4 "$tmp" | od -An -tx1 | grep -q '7f 45 4c 46'; then
        msg_err "File zivpn bukan binary ELF (mungkin 404). Dibatalkan."; rm -f "$tmp"; return 1
    fi
    install -m 755 "$tmp" "$ZIVPN_BIN"
    rm -f "$tmp"
    msg_ok "zivpn terpasang: $ZIVPN_BIN"
}

zivpn_gen_cert() {
    mkdir -p "$ZIVPN_DIR"
    [[ -s "$ZIVPN_DIR/zivpn.crt" ]] && return 0
    msg_info "Membuat cert ZIVPN..."
    openssl req -new -newkey rsa:2048 -days 3650 -nodes -x509 \
        -subj "/C=ID/O=NETMEDIA/CN=zivpn" \
        -keyout "$ZIVPN_DIR/zivpn.key" -out "$ZIVPN_DIR/zivpn.crt" >/dev/null 2>&1 \
        || { msg_err "cert ZIVPN gagal"; return 1; }
    chmod 600 "$ZIVPN_DIR/zivpn.key"
}

zivpn_write_config() {
    mkdir -p "$ZIVPN_DIR"
    local pass; pass="$(get_env ZIVPN_PASSWORD zi)"
    cat > "$ZIVPN_DIR/config.json" <<EOF
{
  "listen": ":$(zivpn_port)",
  "cert": "$ZIVPN_DIR/zivpn.crt",
  "key": "$ZIVPN_DIR/zivpn.key",
  "obfs": "zivpn",
  "auth": {
    "mode": "passwords",
    "config": ["$pass"]
  }
}
EOF
    chmod 600 "$ZIVPN_DIR/config.json"
}

zivpn_write_unit() {
    have_systemd || return 0
    cat > /etc/systemd/system/netmedia-zivpn.service <<EOF
[Unit]
Description=NETMEDIA ZIVPN UDP $(zivpn_port)
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=$ZIVPN_DIR
ExecStart=$ZIVPN_BIN server -c $ZIVPN_DIR/config.json
Restart=always
RestartSec=3
Environment=ZIVPN_LOG_LEVEL=info
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE CAP_NET_RAW
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE CAP_NET_RAW
NoNewPrivileges=true

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload || true
    sysctl -w net.core.rmem_max=16777216 >/dev/null 2>&1 || true
    sysctl -w net.core.wmem_max=16777216 >/dev/null 2>&1 || true
}

zivpn_svc_action() {  # zivpn_svc_action start|stop|restart|status
    local action="$1"
    if have_systemd; then
        case "$action" in
            start)   systemctl start netmedia-zivpn 2>/dev/null && echo started || { msg_err "zivpn gagal start"; return 1; } ;;
            stop)    systemctl stop netmedia-zivpn 2>/dev/null || true; echo stopped ;;
            restart) systemctl restart netmedia-zivpn 2>/dev/null && echo restarted || return 1 ;;
            status)  systemctl is-active netmedia-zivpn 2>/dev/null || echo inactive ;;
        esac
    else
        echo "butuh systemd"
    fi
}

# ---------- Kontrol service dari menu ----------

vpn_svc_action() {  # vpn_svc_action start|stop|restart|status ovpn|zivpn
    local action="$1" name="$2"
    case "$name" in
        ovpn)  ovpn_svc_action "$action" ;;
        zivpn) zivpn_svc_action "$action" ;;
        *) msg_err "service VPN tidak dikenal: $name"; return 1 ;;
    esac
}

# ============================================================
#  Entry points
# ============================================================

vpn_setup() {
    if ovpn_enabled; then
        if ovpn_install_pkg; then
            ovpn_gen_pki || msg_warn "OpenVPN PKI gagal."
            ovpn_write_config
            ovpn_auth_script
            ovpn_write_units
            ovpn_svc_action start >/dev/null 2>&1 || msg_warn "OpenVPN gagal start (cek port $(ovpn_ports))."
            msg_ok "OpenVPN siap (TCP $(ovpn_ports))."
        fi
    fi
    if zivpn_enabled; then
        if zivpn_fetch_bin && zivpn_gen_cert; then
            zivpn_write_config
            zivpn_write_unit
            zivpn_svc_action start >/dev/null 2>&1 || msg_warn "ZIVPN gagal start (cek UDP $(zivpn_port))."
            msg_ok "ZIVPN siap (UDP $(zivpn_port))."
        fi
    fi
    return 0
}
