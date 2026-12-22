#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/slowdns.sh
#  Modul DNS tunnel (dnstt-server + hc-server).
#
#  Penamaan global:
#    netmedia-dnstt     / dnstt-server  -> jalur dnstt (dns_type TXT, dnstt-client)
#    netmedia-dnstt-hc  / hc-server     -> jalur HTTP Custom (Method SlowDNS, Type FT)
#
#  Layout dual-NS (satu VPS, satu domain, satu keypair):
#    dnsdist       UDP/TCP :53   -> dispatcher (opsional, default y)
#    dnstt-server  UDP :5300      -> NS utama
#    hc-server     UDP :5301      -> NS HC
#  Upstream bisa SSH (127.0.0.1:22) atau port Xray mana pun,
#  termasuk inbound vless/vmess/trojan (10001-10007).
#
#  Sumber binary: github.com/risqinf/autoscript releases
#  (tiap asset punya pasangan .sha256 -> diverifikasi sebelum dipakai).
#
#  Dipanggil dari install.sh (saat instalasi) dan menu.sh (kelola).
# ============================================================

SLOWDNS_BIN_DIR="$NB/opt/slowdns"
SLOWDNS_ETC_DIR="$NB/etc/slowdns"
SLOWDNS_GH_REPO="risqinf/autoscript"
# Release default bila API tidak bisa dihubungi (fallback teruji).
SLOWDNS_GH_TAG_DEFAULT="v5.6.4"
# Satu keypair untuk kedua jalur (kompatibel dengan instalasi lama).
SLOWDNS_KEY_MAIN="$SLOWDNS_ETC_DIR/slowdns-server.key"

slowdns_enabled() { [[ "$(get_env SLOWDNS n)" == "y" ]]; }
dnsdist_enabled() { [[ "$(get_env DNSDIST y)" == "y" ]]; }

slowdns_ns_domain() { echo "$(get_env SLOWDNS_NS ns).$(get_env DOMAIN xray.local)"; }
slowdns_ns2_domain() { echo "$(get_env SLOWDNS_NS2 ns-hc).$(get_env DOMAIN xray.local)"; }
# Port DNS tunnel: dnstt (NS utama) dan hc-server (NS HC).
slowdns_port_dnstt() { echo "$(get_env PORT_DNSTT 5300)"; }
slowdns_port_hc() { echo "$(get_env PORT_SLOWDNS 5301)"; }

# ---------- rilis GitHub ----------
slowdns_release_tag() {
    local cached; cached="$(get_env SLOWDNS_GH_TAG '')"
    [[ -n "$cached" ]] && { echo "$cached"; return 0; }
    local tag=""
    if have_cmd curl; then
        tag="$(curl -fsSL -m 15 "https://api.github.com/repos/$SLOWDNS_GH_REPO/releases/latest" 2>/dev/null \
            | grep -oE '"tag_name": *"[^"]+"' | head -1 | sed 's/.*"tag_name": *"//;s/"$//')"
    fi
    echo "${tag:-$SLOWDNS_GH_TAG_DEFAULT}"
}

slowdns_arch() {
    case "$(uname -m)" in
        x86_64|amd64)  echo "amd64" ;;
        aarch64|arm64) echo "arm64" ;;
        armv7l|armv6l) echo "armv7" ;;
        *)             echo "amd64" ;;
    esac
}

# ---------- download + verifikasi binary ----------
slowdns_fetch_binaries() {
    local tag="$1" arch; arch="$(slowdns_arch)"
    local tmp; tmp="$(mktemp -d "${TMPDIR:-/tmp}/slowdns-dl.XXXXXX")"
    mkdir -p "$tmp" "$SLOWDNS_BIN_DIR"
    local rc=0
    local pkg_name bin_name
    for spec in "dnstt-server:dnstt-server" "slowdns-epro:hc-server"; do
        pkg_name="${spec%%:*}"; bin_name="${spec##*:}"
        local base="https://github.com/$SLOWDNS_GH_REPO/releases/download/$tag"
        local tgz="${pkg_name}-linux-${arch}.tar.gz" sha="${pkg_name}-linux-${arch}.sha256"
        if [[ -x "$SLOWDNS_BIN_DIR/$bin_name" ]]; then
            msg_ok "$bin_name sudah ada."
            continue
        fi
        msg_info "Download $tgz ..."
        if ! curl -fsSL --retry 3 "$base/$tgz" -o "$tmp/$tgz"; then
            msg_err "Gagal download $tgz (cek koneksi VPS)."; rc=1; continue
        fi
        if ! curl -fsSL --retry 3 "$base/$sha" -o "$tmp/$sha"; then
            msg_err "Gagal download checksum $sha."; rc=1; continue
        fi
        # file .sha256 berisi "<hash>  <namafile>" -> verifikasi manual (nama boleh beda)
        local want got
        want="$(awk '{print $1}' "$tmp/$sha" 2>/dev/null)"
        got="$(sha256sum "$tmp/$tgz" 2>/dev/null | awk '{print $1}')"
        if [[ -z "$want" || "$want" != "$got" ]]; then
            msg_err "Checksum $tgz TIDAK cocok ($got != $want). Download dibuang."; rc=1; continue
        fi
        tar -xzf "$tmp/$tgz" -C "$tmp" || { msg_err "Ekstrak $tgz gagal."; rc=1; continue; }
        if [[ -f "$tmp/$bin_name" ]]; then
            install -m 0755 "$tmp/$bin_name" "$SLOWDNS_BIN_DIR/$bin_name"
        else
            # tarball bisa membungkus binary di subfolder (nama di tarball: slowdns)
            local found; found="$(find "$tmp" -maxdepth 3 \( -name "$bin_name" -o -name slowdns \) -type f 2>/dev/null | head -1)"
            [[ -n "$found" ]] && install -m 0755 "$found" "$SLOWDNS_BIN_DIR/$bin_name"
        fi
        if [[ -x "$SLOWDNS_BIN_DIR/$bin_name" ]]; then
            msg_ok "$bin_name terpasang (checksum OK)."
        else
            msg_err "Binary $bin_name tidak ditemukan di dalam $tgz."; rc=1
        fi
    done
    rm -rf "$tmp"
    return "$rc"
}

# ---------- keypair (SATU keypair untuk kedua jalur) ----------
slowdns_gen_keys() {
    mkdir -p "$SLOWDNS_ETC_DIR"
    local dnstt="$SLOWDNS_BIN_DIR/dnstt-server" hc="$SLOWDNS_BIN_DIR/hc-server"
    # migrasi: instalasi lama punya key terpisah -> pakai dnstt-server.key yang ada
    if [[ ! -s "$SLOWDNS_KEY_MAIN" && -s "$SLOWDNS_ETC_DIR/dnstt-server.key" ]]; then
        cp "$SLOWDNS_ETC_DIR/dnstt-server.key" "$SLOWDNS_KEY_MAIN"
    fi
    if [[ ! -s "$SLOWDNS_KEY_MAIN" ]]; then
        if [[ -x "$hc" ]]; then
            "$hc" -gen-key -privkey-file "$SLOWDNS_KEY_MAIN" \
                        -pubkey-file "$SLOWDNS_KEY_MAIN.pub" >/dev/null 2>&1 \
                && chmod 600 "$SLOWDNS_KEY_MAIN" \
                && msg_ok "Keypair bersama dibuat (hc-server)." \
                || msg_warn "Gagal generate keypair SlowDNS."
        elif [[ -x "$dnstt" ]]; then
            "$dnstt" -gen-key -privkey-file "$SLOWDNS_KEY_MAIN" \
                           -pubkey-file "$SLOWDNS_KEY_MAIN.pub" >/dev/null 2>&1 \
                && chmod 600 "$SLOWDNS_KEY_MAIN" \
                && msg_ok "Keypair bersama dibuat (dnstt-server)." \
                || msg_warn "Gagal generate keypair SlowDNS."
        fi
    else
        msg_ok "Keypair bersama sudah ada ($SLOWDNS_KEY_MAIN)."
    fi
    # kedua layanan menunjuk file yang sama
    local f
    for f in dnstt-server.key slowdns-server.key; do
        [[ -e "$SLOWDNS_ETC_DIR/$f" ]] || ln -s "$SLOWDNS_KEY_MAIN" "$SLOWDNS_ETC_DIR/$f"
    done
    # pub key disimpan di env panel (kartu koneksi di menu/bot/panel)
    if [[ -s "$SLOWDNS_KEY_MAIN.pub" ]]; then
        local pub; pub="$(cat "$SLOWDNS_KEY_MAIN.pub")"
        set_env SLOWDNS_DNS_PUB "$pub"
        set_env SLOWDNS_HC_PUB "$pub"
    fi
}

# ---------- dnsdist (dispatcher :53, opsional) ----------
slowdns_write_dnsdist() {
    have_systemd || return 0
    if ! dnsdist_enabled; then
        systemctl disable --now dnsdist >/dev/null 2>&1 || true
        return 0
    fi
    have_cmd dnsdist || { msg_warn "dnsdist tidak terpasang (apt dnsdist) — SlowDNS tetap jalan di port sendiri."; return 0; }
    local dnstt_port hc_port
    dnstt_port="$(slowdns_port_dnstt)"; hc_port="$(slowdns_port_hc)"
    mkdir -p /etc/dnsdist
    cat > /etc/dnsdist/dnsdist.conf <<EOF
-- NETMEDIA: dispatcher SlowDNS
-- ns.*    -> dnstt-server UDP ${dnstt_port}
-- ns-hc.* -> hc-server    UDP ${hc_port}
setLocal('0.0.0.0:53')
newServer({address='127.0.0.1:${dnstt_port}', name='dnstt'})
newServer({address='127.0.0.1:${hc_port}', name='hc'})
setServerPolicy(firstAvailable)
setACL({'0.0.0.0/0'})
EOF
    systemctl enable --now dnsdist >/dev/null 2>&1 || msg_warn "dnsdist gagal start (cek UDP/TCP 53)."
}

# ---------- systemd unit ----------
slowdns_write_units() {
    have_systemd || return 0
    local dnstt_port;  dnstt_port="$(slowdns_port_dnstt)"
    local hc_port;     hc_port="$(slowdns_port_hc)"
    local up1; up1="$(get_env SLOWDNS_UP 127.0.0.1:22)"
    local up2; up2="$(get_env SLOWDNS_UP2 "$up1")"
    local ns1 ns2
    ns1="$(slowdns_ns_domain)"; ns2="$(slowdns_ns2_domain)"

    cat > /etc/systemd/system/netmedia-dnstt.service <<EOF
[Unit]
Description=NETMEDIA SlowDNS - dnstt-server (NS $ns1, UDP $dnstt_port)
After=network.target

[Service]
ExecStart=$SLOWDNS_BIN_DIR/dnstt-server -udp :$dnstt_port -privkey-file $SLOWDNS_KEY_MAIN $ns1 $up1
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

    cat > /etc/systemd/system/netmedia-dnstt-hc.service <<EOF
[Unit]
Description=NETMEDIA SlowDNS - hc-server (NS $ns2, UDP $hc_port)
After=network.target

[Service]
ExecStart=$SLOWDNS_BIN_DIR/hc-server -udp :$hc_port -privkey-file $SLOWDNS_KEY_MAIN $ns2 $up2
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
    # unit lama (sebelum penamaan global)
    systemctl disable --now netmedia-slowdns >/dev/null 2>&1 || true
    rm -f /etc/systemd/system/netmedia-slowdns.service
    systemctl daemon-reload || true
}

# ---------- kontrol (systemd / pidfile sandbox) ----------
slowdns_svc_action() {  # slowdns_svc_action start|stop|restart|status dnstt|hc
    local action="$1" name="$2" unit
    local bin key port up ns
    case "$name" in
        dnstt) unit="netmedia-dnstt"
               bin="$SLOWDNS_BIN_DIR/dnstt-server"; key="$SLOWDNS_KEY_MAIN"
               port="$(slowdns_port_dnstt)"; up="$(get_env SLOWDNS_UP 127.0.0.1:22)"
               ns="$(slowdns_ns_domain)" ;;
        hc)    unit="netmedia-dnstt-hc"
               bin="$SLOWDNS_BIN_DIR/hc-server"; key="$SLOWDNS_KEY_MAIN"
               port="$(slowdns_port_hc)"; up="$(get_env SLOWDNS_UP2 "$(get_env SLOWDNS_UP 127.0.0.1:22)")"
               ns="$(slowdns_ns2_domain)" ;;
        *) msg_err "layanan tidak dikenal: $name (dnstt|hc)"; return 1 ;;
    esac
    if have_systemd; then
        case "$action" in
            start)   [[ -x "$bin" ]] || { msg_err "binary belum ada: $bin"; return 1; }
                     systemctl start "$unit" 2>/dev/null && echo "started" || { msg_err "$unit gagal start (port $port dipakai proses lain?)"; return 1; } ;;
            stop)    systemctl stop "$unit" 2>/dev/null || true; echo "stopped" ;;
            restart) systemctl restart "$unit" 2>/dev/null && echo "restarted" || return 1 ;;
            status)  systemctl is-active "$unit" 2>/dev/null || echo "inactive" ;;
        esac
        return 0
    fi
    # sandbox: lewat pidfile
    case "$action" in
        start)   [[ -x "$bin" ]] || { msg_err "binary belum ada: $bin"; return 1; }
                 _launch "slowdns-$name" "$bin" -udp ":$port" -privkey-file "$key" "$ns" "$up" ;;
        stop)    stop_pidfile "slowdns-$name" ;;
        restart) stop_pidfile "slowdns-$name" >/dev/null; sleep 0.3; _launch "slowdns-$name" "$bin" -udp ":$port" -privkey-file "$key" "$ns" "$up" ;;
        status)  local pid; pid="$(pid_from_file "slowdns-$name")"
                 if pid_alive "$pid"; then echo "running (pid $pid)"; else echo "stopped"; fi ;;
    esac
}

# ---------- setup orkestrasi (dipanggil install.sh) ----------
slowdns_setup() {
    local tag; tag="$(slowdns_release_tag)"
    set_env SLOWDNS_GH_TAG "$tag"
    msg_info "SlowDNS: pakai release $tag ($SLOWDNS_GH_REPO)."
    if ! slowdns_fetch_binaries "$tag"; then
        msg_warn "Sebagian binary SlowDNS gagal diunduh — unit tidak akan start. Jalankan ulang install nanti."
        return 1
    fi
    slowdns_gen_keys
    slowdns_write_units
    slowdns_svc_action start dnstt >/dev/null 2>&1 || msg_warn "dnstt-server gagal start (cek UDP $(slowdns_port_dnstt), security group)."
    slowdns_svc_action start hc    >/dev/null 2>&1 || msg_warn "hc-server gagal start (cek UDP $(slowdns_port_hc))."
    slowdns_write_dnsdist || msg_warn "dnsdist (dispatcher :53) gagal disiapkan."
    return 0
}

# ---------- kartu koneksi (untuk menu/bot) ----------
slowdns_info() {
    local ns1 ns2 pub1 dport hport up1 up2
    ns1="$(slowdns_ns_domain)"; ns2="$(slowdns_ns2_domain)"
    pub1="$(get_env SLOWDNS_DNS_PUB '-')"
    dport="$(slowdns_port_dnstt)"; hport="$(slowdns_port_hc)"
    up1="$(get_env SLOWDNS_UP 127.0.0.1:22)"; up2="$(get_env SLOWDNS_UP2 "$up1")"
    cat <<EOF
NS utama (dnstt-client / Tomato Tunnel, dns_type TXT)
  NS      : $ns1
  Port    : UDP $dport
  PubKey  : $pub1
  Upstream: $up1

NS HC (HTTP Custom, Method SlowDNS, Type FT)
  NS      : $ns2
  Port    : UDP $hport
  PubKey  : $pub1   (satu keypair)
  DNS     : 1.1.1.1
  Upstream: $up2

Dispatcher dnsdist (opsional): UDP/TCP 53 -> $dport / $hport

DNS publik yang wajib ada (Cloudflare, DNS-only):
  A  $ns1 -> IP VPS      NS $ns1 -> $ns1
  A  $ns2 -> IP VPS      NS $ns2 -> $ns2
EOF
}

slowdns_upstream_set() {  # slowdns_upstream_set dnstt|hc HOST:PORT
    local name="$1" up="$2"
    case "$name" in
        dnstt) set_env SLOWDNS_UP "$up" ;;
        hc)    set_env SLOWDNS_UP2 "$up" ;;
        *) msg_err "target tidak dikenal: $name"; return 1 ;;
    esac
    slowdns_write_units
    slowdns_svc_action restart "$name" >/dev/null 2>&1 \
        && msg_ok "Upstream $name -> $up (unit direstart)." \
        || msg_err "Gagal restart $name setelah ganti upstream."
}
