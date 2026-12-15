#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/tunnel.sh
#  Layanan tambahan: BadVPN (udpgw) + Squid proxy.
#
#  Duduk di samping Xray/nginx, bukan di belakangnya:
#    udpgw  : UDP 7100/7200/7300  (game / UDP over SSH)
#    squid  : TCP 3128/8000      (HTTP proxy)
# ============================================================

BADVPN_GH_REPO="ambrop72/badvpn"
BADVPN_SRC_URL="https://github.com/ambrop72/badvpn/archive/refs/tags/1.999.130.tar.gz"
BADVPN_DIR="${NETMEDIA_ROOT:-}/opt/netmedia-panel/badvpn"

udpgw_enabled() { [[ "$(get_env UDPGW n)" == "y" ]]; }

squid_enabled() { [[ "$(get_env SQUID n)" == "y" ]]; }

udpgw_ports() { echo "$(get_env UDPGW_PORTS '7100 7200 7300')"; }

squid_ports() { echo "$(get_env SQUID_PORTS '3128 8000')"; }

# ---------- BadVPN/udpgw ----------

udpgw_bin() { echo "${BADVPN_DIR}/badvpn-udpgw"; }

udpgw_fetch_build() {  # kompilasi udpgw dari source resmi badvpn
    have_cmd cc || have_cmd gcc || { msg_err "compiler (gcc) dibutuhkan untuk build udpgw"; return 1; }
    mkdir -p "$BADVPN_DIR"
    local tarball="${BADVPN_DIR}/badvpn.tar.gz"
    local src="${BADVPN_DIR}/src"
    [[ -x "$(udpgw_bin)" ]] && return 0
    msg_info "Download source badvpn 1.999.130..."
    curl -fsSL "$BADVPN_SRC_URL" -o "$tarball" || { msg_err "download badvpn gagal"; return 1; }
    rm -rf "$src"; mkdir -p "$src"
    tar xzf "$tarball" -C "$src" --strip-components=1 || { msg_err "extract badvpn gagal"; return 1; }
    msg_info "Build udpgw (cmake)..."
    mkdir -p "$src/build" && cd "$src/build" || return 1
    cmake .. -DBUILD_NOTHING_BY_DEFAULT=1 -DBUILD_UDPGW=1 >/dev/null 2>&1 || { msg_err "cmake gagal"; cd "$OLDPWD"; return 1; }
    make -j"$(nproc 2>/dev/null || echo 2)" >/dev/null 2>&1 || { msg_err "make gagal"; cd "$OLDPWD"; return 1; }
    local found
    found="$(find "$src/build" -type f -name 'badvpn-udpgw' | head -1)"
    [[ -n "$found" ]] || { msg_err "binary udpgw tidak ditemukan setelah build"; cd "$OLDPWD"; return 1; }
    install -m 755 "$found" "$(udpgw_bin)"
    cd "$OLDPWD"
    rm -f "$tarball"
    msg_ok "udpgw terpasang: $(udpgw_bin)"
}

udpgw_write_units() {
    local p exec=""
    for p in $(udpgw_ports); do
        exec+="${exec:+ }--listen-addr 0.0.0.0:${p}"
    done
    cat > /etc/systemd/system/netmedia-udpgw.service <<EOF
[Unit]
Description=NETMEDIA PanelXray - BadVPN udpgw
After=network.target

[Service]
ExecStart=$(udpgw_bin)${exec:+ ${exec}} --max-clients 1000 --max-connections-for-client 512 --client-socket-sndbuf 1048576 --loglevel warning
Restart=on-failure
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF
}

# ---------- Squid ----------

squid_installed() { have_cmd squid; }

squid_setup() {
    if ! squid_installed; then
        msg_info "Install squid (apt)..."
        DEBIAN_FRONTEND=noninteractive apt-get install -y squid >/dev/null 2>&1 || { msg_err "apt install squid gagal"; return 1; }
    fi
    local conf=/etc/squid/squid.conf p
    local http_ports=""
    for p in $(squid_ports); do
        http_ports+="${http_ports:+
}http_port ${p}"
    done
    if ! grep -q "^# NETMEDIA-BEGIN" "$conf" 2>/dev/null; then
        cp -a "$conf" "${conf}.bak.$(date +%s)" 2>/dev/null || true
        cat >> "$conf" <<EOF

# NETMEDIA-BEGIN
# dikelola NETMEDIA-PanelXray - jangan edit manual
acl netmedia_all src all
http_access allow netmedia_all
${http_ports}
dns_v4_first on
# NETMEDIA-END
EOF
    else
        # perbarui port di blok NETMEDIA
        python3 - "$conf" "$http_ports" <<'PY'
import re, sys
conf, ports = sys.argv[1], sys.argv[2]
s = open(conf).read()
begin, end = s.find('# NETMEDIA-BEGIN'), s.find('# NETMEDIA-END')
if begin >= 0 and end > begin:
    block = s[begin:end]
    block = re.sub(r'(?m)^(http_port .*\n)+', '', block)
    block = block.replace('# NETMEDIA-BEGIN', '# NETMEDIA-BEGIN\n' + ports + '\n', 1)
    s = s[:begin] + block + s[end:]
    open(conf, 'w').write(s)
PY
    fi
    squid -k parse >/dev/null 2>&1 || { msg_err "squid config tidak valid"; return 1; }
    if have_systemd; then systemctl restart squid 2>/dev/null || true; fi
}

# ---------- Kontrol service dari menu ----------

tunnel_svc_action() {  # tunnel_svc_action start|stop|restart|status udpgw|squid
    local action="$1" name="$2" unit
    case "$name" in
        udpgw) unit="netmedia-udpgw" ;;
        squid) unit="squid" ;;
        *) msg_err "service tambahan tidak dikenal: $name"; return 1 ;;
    esac
    if have_systemd; then
        case "$action" in
            status) systemctl is-active "$unit" 2>/dev/null || echo inactive ;;
            *)      systemctl "$action" "$unit" 2>&1 | tail -1 || return 1 ;;
        esac
    else
        echo "butuh systemd"
    fi
}

# ---------- Entry: dipanggil install.sh ----------

tunnel_setup() {
    if udpgw_enabled; then
        udpgw_fetch_build || msg_warn "udpgw dilewati (build gagal)"
        if [[ -x "$(udpgw_bin)" ]]; then
            udpgw_write_units
            if have_systemd; then
                systemctl daemon-reload 2>/dev/null || true
                systemctl enable --now netmedia-udpgw >/dev/null 2>&1 || msg_warn "netmedia-udpgw gagal start"
            fi
        fi
    fi
    if squid_enabled; then
        squid_setup || msg_warn "squid dilewati (setup gagal)"
    fi
}
