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
#
#  Update: bash install.sh --update
#    - backup otomatis, setting lama dipakai apa adanya (tanpa prompt ubah)
#    - akun user/admin tidak dibuat ulang
#    - hash users.db / bugs.db / env dicek sebelum & sesudah
#  Ubah setting saat update: --update --reconfigure
# ============================================================

# ----------------------------------------------------------
# Bootstrap: HANYA aktif kalau lib/ tidak ada di samping script
# (kasus curl | bash). Di VPS normal (repo lengkap) blok ini
# dilewati total. Matikan paksa: NETMEDIA_NO_BOOTSTRAP=1
# ----------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ ! -d "$SCRIPT_DIR/lib" && -z "${NETMEDIA_NO_BOOTSTRAP:-}" ]]; then
    echo "Mengunduh file repositori..."
    _DL="$(mktemp -d)"
    if command -v git >/dev/null 2>&1; then
        git clone --depth 1 https://github.com/mrhan55/NETMEDIA-PanelXray "$_DL/NETMEDIA-PanelXray"
    else
        if command -v tar >/dev/null 2>&1; then
            curl -fsSL https://codeload.github.com/mrhan55/NETMEDIA-PanelXray/tar.gz/refs/heads/main \
                | tar xz -C "$_DL"
            mv "$_DL"/NETMEDIA-PanelXray-* "$_DL/NETMEDIA-PanelXray"
        else
            curl -fsSL https://github.com/mrhan55/NETMEDIA-PanelXray/archive/refs/heads/main.zip -o "$_DL/panel.zip"
            unzip -q "$_DL/panel.zip" -d "$_DL"
            mv "$_DL/NETMEDIA-PanelXray-main" "$_DL/NETMEDIA-PanelXray"
        fi
    fi
    exec bash "$_DL/NETMEDIA-PanelXray/install.sh" "$@"
fi

set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
: "${TERM:=xterm}"

. "$SCRIPT_DIR/lib/common.sh"
. "$SCRIPT_DIR/lib/license.sh"
. "$SCRIPT_DIR/lib/slowdns.sh"
. "$SCRIPT_DIR/lib/tunnel.sh"
. "$SCRIPT_DIR/lib/vpn.sh"
. "$SCRIPT_DIR/lib/sub.sh"

UPDATE_MODE="no"
UPDATE_RECONFIG="no"
ASSUME_YES="no"
SKIP_DEPS="no"
for arg in "$@"; do
    case "$arg" in
        --update|-u)   UPDATE_MODE="yes" ;;
        --reconfigure) UPDATE_RECONFIG="yes" ;;
        --yes|-y)      ASSUME_YES="yes" ;;
        --no-deps)     SKIP_DEPS="yes" ;;
    esac
done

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

# ask VAR PROMPT [DEFAULT] [secret]
# - mode install : DEFAULT hanya ditampilkan sebagai saran (Enter = pakai default)
# - mode update  : DEFAULT adalah nilai lama; Enter = pertahankan nilai lama
ask() {
    local var="$1" prompt="$2" def="${3:-}" secret="${4:-no}" ans=""
    if [[ "$secret" == "yes" ]]; then
        if [[ -n "$def" ]]; then
            read -rsp " $prompt [Enter = simpan nilai lama]: " ans; echo
        else
            read -rsp " $prompt: " ans; echo
        fi
    else
        if [[ -n "$def" ]]; then
            read -rp " $prompt [$def]: " ans
        else
            read -rp " $prompt: " ans
        fi
    fi
    ans="${ans:-$def}"
    printf -v "$var" '%s' "$ans"
}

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
    x86_64|amd64)  CFL_ARCH="amd64" ;;
    aarch64|arm64) CFL_ARCH="arm64" ;;
    armv7l|armv6l) CFL_ARCH="arm" ;;
    *)             CFL_ARCH="amd64" ;;
esac
case "$ARCH" in
    x86_64)  XRAY_ARCH="64" ;;
    aarch64|arm64) XRAY_ARCH="arm64-v8a" ;;
    armv7l)  XRAY_ARCH="arm32-v7a" ;;
    *) die "Arsitektur tidak didukung: $ARCH" ;;
esac
msg_info "Mode: $([[ "$IS_SANDBOX" == "yes" ]] && echo 'sandbox non-systemd' || echo 'VPS systemd') | arch $ARCH"

# ----------------------------------------------------------
# 2b. Mode update: wajib ada instalasi lama + backup otomatis
# ----------------------------------------------------------
if [[ "$UPDATE_MODE" == "yes" ]]; then
    msg_info "Mode UPDATE: setting lama dipakai sebagai default, akun tidak dibuat ulang."
    [[ -f "$ENV_FILE" ]] || die "Belum ada instalasi lama ($ENV_FILE tidak ditemukan). Jalankan install biasa dulu."
    [[ -n "$(get_env DOMAIN)" ]] || die "$ENV_FILE tidak berisi DOMAIN. Jalankan install biasa."
    mkdir -p "$BACKUP_DIR"
    UPD_BACKUP="$BACKUP_DIR/pre-update-$(date +%Y%m%d-%H%M%S).tar.gz"
    if have_cmd tar; then
        if tar czf "$UPD_BACKUP" -C "$PANEL_DIR" --exclude=backups . 2>/dev/null; then
            msg_ok "Backup otomatis sebelum update: $UPD_BACKUP"
        else
            die "Backup gagal. Update dibatalkan agar data aman."
        fi
    else
        msg_warn "tar tidak ada; backup otomatis dilewati (data tetap tidak dihapus)."
    fi
    # Sidik jari data penting: dibandingkan lagi di akhir update.
    UPD_HASH_BEFORE=""
    UPD_HASH_FILES=("$USER_DB" "$ENV_FILE")
    [[ -f "${BUG_DB:-$PANEL_DIR/bugs.db}" ]] && UPD_HASH_FILES+=("${BUG_DB:-$PANEL_DIR/bugs.db}")
    if have_cmd sha256sum; then
        UPD_HASH_BEFORE="$(sha256sum "${UPD_HASH_FILES[@]}" 2>/dev/null || true)"
    fi
fi

# ----------------------------------------------------------
# 3. Konfigurasi interaktif
#    Mode update: setiap prompt memakai nilai lama sebagai default.
# ----------------------------------------------------------
echo
echo -e "${WHITE}--- Konfigurasi Panel ---${NC}"

OLD_DOMAIN=""; OLD_TLS=""; OLD_CF=""; OLD_BOT=""; OLD_CHAT=""; OLD_BUGHOST=""
OLD_SSHWS=""; OLD_VLESS=""; OLD_VMESS=""; OLD_TROJAN=""
OLD_PTLS=""; OLD_PNONTLS=""; OLD_PDB=""
if [[ "$UPDATE_MODE" == "yes" ]]; then
    OLD_DOMAIN="$(get_env DOMAIN)"
    OLD_TLS="$(get_env TLS_MODE 3)"
    OLD_CF="$(get_env CF_TOKEN)"
    OLD_BOT="$(get_env BOT_TOKEN)"
    OLD_CHAT="$(get_env CHAT_ID)"
    OLD_BUGHOST="$(get_env BUG_HOST)"
    OLD_SSHWS="$(get_env SSH_WS_PATH /ssh)"
    OLD_VLESS="$(get_env PATH_VLESS /vless)"
    OLD_VMESS="$(get_env PATH_VMESS /vmess)"
    OLD_TROJAN="$(get_env PATH_TROJAN /trojan)"
    OLD_PTLS="$(get_env PORT_TLS 443)"
    OLD_PNONTLS="$(get_env PORT_NONTLS 80)"
    OLD_PDB="$(get_env PORT_DB 143)"
fi

if [[ "$UPDATE_MODE" == "yes" && "$UPDATE_RECONFIG" != "yes" ]]; then
    # ---------- Update ketat: TIDAK ada prompt yang bisa mengubah setting ----------
    IN_DOMAIN="$OLD_DOMAIN"; TLS_MODE="${OLD_TLS:-3}"
    CF_TOKEN="$OLD_CF"; CF_TUNNEL_TOKEN="$(get_env CF_TOKEN_NGCF_TUNNEL)"; BOT_TOKEN="$OLD_BOT"; CHAT_ID="$OLD_CHAT"; BUG_HOST="$OLD_BUGHOST"
    SSH_WS_PATH="${OLD_SSHWS:-/ssh}"
    PATH_VLESS="${OLD_VLESS:-/vless}"; PATH_VMESS="${OLD_VMESS:-/vmess}"; PATH_TROJAN="${OLD_TROJAN:-/trojan}"
    PORT_TLS="${OLD_PTLS:-443}"; PORT_NONTLS="${OLD_PNONTLS:-80}"; PORT_DB="${OLD_PDB:-143}"
    case "$TLS_MODE" in 1|2|3) ;; *) TLS_MODE=3 ;; esac
    [[ -z "$IN_DOMAIN" ]] && die "Domain lama tidak ada di $ENV_FILE. Pakai --update --reconfigure."
    ADMIN_USER="$(get_env ADMIN_USER)"
    [[ -z "$ADMIN_USER" ]] && ADMIN_USER="$(awk -F'|' 'NR==1{print $1}' "$USER_DB" 2>/dev/null || true)"
    ADMIN_PASS=""; ADMIN_EXP=""; AUTOGEN_PASS="no"
    msg_info "Mode update ketat: setting lama dipakai apa adanya, akun tidak disentuh."
    msg_info "Admin dipertahankan: ${ADMIN_USER:-tidak diketahui}. (Ubah setting: --update --reconfigure)"
else
    ask IN_DOMAIN "Domain (contoh: publicsourcenetmedia.my.id)" "$OLD_DOMAIN"
    [[ -z "$IN_DOMAIN" ]] && die "Domain wajib diisi."

    ask TLS_MODE "TLS mode (1=TLS/WC  2=non-TLS  3=keduanya)" "${OLD_TLS:-3}"
    case "${TLS_MODE:-3}" in 1|2|3) TLS_MODE="${TLS_MODE:-3}" ;; *) TLS_MODE=3 ;; esac

    ask CF_TOKEN "Cloudflare API Token (untuk ACME DNS-01, kosongkan = skip TLS)" "$OLD_CF" yes
    ask BOT_TOKEN "Bot Telegram token (kosongkan = skip bot)" "$OLD_BOT" yes
    ask CHAT_ID "Chat ID Telegram (ID admin)" "$OLD_CHAT"

    ask CF_TUNNEL_TOKEN "Cloudflare Tunnel token (opsional, kosongkan = skip; dari Zero Trust -> Tunnels)" "" yes

    ask BUG_HOST "Bug host inject (kosongkan = tanpa bug)" "$OLD_BUGHOST"

    ask SSH_WS_PATH "SSH over WS path" "${OLD_SSHWS:-/ssh}"
    SSH_WS_PATH="${SSH_WS_PATH:-/ssh}"

    ask PATH_VLESS "Path WS VLESS" "${OLD_VLESS:-/vless}"
    PATH_VLESS="${PATH_VLESS:-/vless}"
    ask PATH_VMESS "Path WS VMESS" "${OLD_VMESS:-/vmess}"
    PATH_VMESS="${PATH_VMESS:-/vmess}"
    ask PATH_TROJAN "Path WS TROJAN" "${OLD_TROJAN:-/trojan}"
    PATH_TROJAN="${PATH_TROJAN:-/trojan}"

    ask PORT_TLS "Port TLS" "${OLD_PTLS:-443}"
    PORT_TLS="${PORT_TLS:-443}"
    ask PORT_NONTLS "Port non-TLS" "${OLD_PNONTLS:-80}"
    PORT_NONTLS="${PORT_NONTLS:-80}"
    ask PORT_DB "Port Dropbear internal localhost" "${OLD_PDB:-143}"
    PORT_DB="${PORT_DB:-143}"

    PORT_ALT_TLS="$(get_env PORT_ALT_TLS '8443')"
    PORT_ALT_NTLS="$(get_env PORT_ALT_NTLS '2086 8080 8880')"
    ask PORT_ALT_TLS "Port TLS alternatif nginx (pisah spasi)" "$PORT_ALT_TLS"
    PORT_ALT_TLS="${PORT_ALT_TLS:-8443}"
    ask PORT_ALT_NTLS "Port non-TLS alternatif nginx (pisah spasi)" "$PORT_ALT_NTLS"
    PORT_ALT_NTLS="${PORT_ALT_NTLS:-2086 8080 8880}"
    BHTTP_PORTS="$(get_env BHTTP_PORTS '')"; HCR_PORTS="$(get_env HCR_PORTS '')"
    ask BHTTP_PORTS "Port BHTTP (kosongkan = tidak dipasang)" "$BHTTP_PORTS"
    ask HCR_PORTS "Port HCR (kosongkan = tidak dipasang)" "$HCR_PORTS"

    # SlowDNS / DNS tunnel (opsional): 2 NS, dnstt-server + hc-server, dnsdist :53
    echo
    echo -e "${WHITE}--- SlowDNS / DNS tunnel (opsional) ---${NC}"
    ask SLOWDNS "Pasang SlowDNS (dnstt + hc-server)? (y/n, default n)" "${OLD_SLOWDNS:-n}"
    SLOWDNS="$(echo "${SLOWDNS:-n}" | tr '[:upper:]' '[:lower:]')"
    if [[ "$SLOWDNS" == "y" ]]; then
        ask SLOWDNS_NS "Subdomain NS utama (mis. ns)" "${OLD_SLOWDNS_NS:-ns}"
        SLOWDNS_NS="${SLOWDNS_NS:-ns}"
        ask SLOWDNS_NS2 "Subdomain NS HC (HTTP Custom, mis. ns-hc)" "${OLD_SLOWDNS_NS2:-ns-hc}"
        SLOWDNS_NS2="${SLOWDNS_NS2:-ns-hc}"
        ask PORT_DNSTT "Port UDP dnstt-server (NS utama)" "${OLD_PDNSTT:-5300}"
        PORT_DNSTT="${PORT_DNSTT:-5300}"
        ask PORT_SLOWDNS "Port UDP hc-server (NS HC)" "${OLD_PSLOWDNS:-5301}"
        PORT_SLOWDNS="${PORT_SLOWDNS:-5301}"
        ask SLOWDNS_UPSTREAM "Upstream target (biasanya 127.0.0.1:22 untuk SSH, atau port Xray)" "${OLD_SLOWDNS_UP:-127.0.0.1:22}"
        SLOWDNS_UPSTREAM="${SLOWDNS_UPSTREAM:-127.0.0.1:22}"
        ask DNSDIST "Pasang dnsdist sebagai dispatcher :53? (y/n, default y)" "$(get_env DNSDIST y)"
        DNSDIST="$(echo "${DNSDIST:-y}" | tr '[:upper:]' '[:lower:]')"
    else
        SLOWDNS_NS=""; SLOWDNS_NS2=""; PORT_DNSTT=""; PORT_SLOWDNS=""; SLOWDNS_UPSTREAM=""; DNSDIST="n"
    fi

    # --- Layanan tambahan: BadVPN (udpgw) + Squid ---
    UDPGW="$(get_env UDPGW n)"; SQUID="$(get_env SQUID n)"
    UDPGW_PORTS="$(get_env UDPGW_PORTS '7100 7200 7300')"
    SQUID_PORTS="$(get_env SQUID_PORTS '3128 8000')"
    OVPN="$(get_env OVPN n)"; ZIVPN="$(get_env ZIVPN n)"
    OVPN_PORTS="$(get_env OVPN_PORTS '1194 2200')"; ZIVPN_PORT="$(get_env ZIVPN_PORT 5667)"
    if [[ "$ASSUME_YES" != "yes" ]]; then
        echo
        echo -e "${WHITE}--- Layanan tambahan (opsional) ---${NC}"
        ask UDPGW "Pasang BadVPN udpgw (UDP game)? (y/n, default ${UDPGW:-n})" "${UDPGW:-n}"
        UDPGW="$(echo "${UDPGW:-n}" | tr '[:upper:]' '[:lower:]')"
        if [[ "$UDPGW" == "y" ]]; then
            ask UDPGW_PORTS "Port UDP udpgw (pisah spasi)" "${UDPGW_PORTS}"
            UDPGW_PORTS="${UDPGW_PORTS:-7100 7200 7300}"
        fi
        ask SQUID "Pasang Squid proxy HTTP? (y/n, default ${SQUID:-n})" "${SQUID:-n}"
        SQUID="$(echo "${SQUID:-n}" | tr '[:upper:]' '[:lower:]')"
        if [[ "$SQUID" == "y" ]]; then
            ask SQUID_PORTS "Port Squid (pisah spasi)" "${SQUID_PORTS}"
            SQUID_PORTS="${SQUID_PORTS:-3128 8000}"
        fi
        # --- VPN tambahan: OpenVPN + ZIVPN ---
        echo
        echo -e "${WHITE}--- VPN tambahan (opsional) ---${NC}"
        ask OVPN "Pasang OpenVPN (TCP)? (y/n, default ${OVPN:-n})" "${OVPN:-n}"
        OVPN="$(echo "${OVPN:-n}" | tr '[:upper:]' '[:lower:]')"
        if [[ "$OVPN" == "y" ]]; then
            ask OVPN_PORTS "Port TCP OpenVPN (pisah spasi)" "${OVPN_PORTS}"
            OVPN_PORTS="${OVPN_PORTS:-1194 2200}"
        fi
        ask ZIVPN "Pasang ZIVPN (UDP)? (y/n, default ${ZIVPN:-n})" "${ZIVPN:-n}"
        ZIVPN="$(echo "${ZIVPN:-n}" | tr '[:upper:]' '[:lower:]')"
        if [[ "$ZIVPN" == "y" ]]; then
            ask ZIVPN_PORT "Port UDP ZIVPN" "${ZIVPN_PORT}"
            ZIVPN_PORT="${ZIVPN_PORT:-5667}"
        fi
        # --- Halaman subscription (opsional, default y) ---
        SUBPAGE="$(get_env SUBPAGE y)"
        ask SUBPAGE "Halaman subscription per akun (https://domain/sub?id=USER)? (y/n, default ${SUBPAGE:-y})" "${SUBPAGE:-y}"
        SUBPAGE="$(echo "${SUBPAGE:-y}" | tr '[:upper:]' '[:lower:]')"
        if [[ "$SUBPAGE" == "y" ]]; then
            # SUB_HOST = host publik untuk link subscription (boleh beda dari DOMAIN,
            # mis. ini.domain yang dipakai sebagai endpoint SlowDNS/dnsdist).
            ask SUB_HOST "Host link subscription (default ini.\${IN_DOMAIN})" "$(get_env SUB_HOST "ini.${IN_DOMAIN}")"
            SUB_HOST="${SUB_HOST:-ini.${IN_DOMAIN}}"
        fi
    fi
    AUTOGEN_PASS="no"
    if [[ "$UPDATE_MODE" == "yes" ]]; then
        ADMIN_USER="$(get_env ADMIN_USER)"
        [[ -z "$ADMIN_USER" ]] && ADMIN_USER="$(awk -F'|' 'NR==1{print $1}' "$USER_DB" 2>/dev/null || true)"
        ADMIN_PASS=""; ADMIN_EXP=""
        echo
        msg_info "User admin dipertahankan: ${ADMIN_USER:-tidak diketahui} (tidak dibuat ulang)."
    else
        echo
        echo -e "${WHITE}--- User admin pertama ---${NC}"
        ask ADMIN_USER "Username admin"
        [[ -z "$ADMIN_USER" ]] && die "Username admin wajib."
        ask ADMIN_PASS "Password SSH admin (kosongkan = auto-generate)"
        if [[ -z "$ADMIN_PASS" ]]; then ADMIN_PASS="$(pass_gen 14)"; AUTOGEN_PASS="yes"; fi
        ask ADMIN_EXP "Expiry admin (hari, 0 = unlimited)" "30"
        ADMIN_EXP="${ADMIN_EXP:-30}"
    fi
fi

echo
echo -e "${WHITE}--- Ringkasan ---${NC}"
echo "  Mode       : $([[ "$UPDATE_MODE" == "yes" ]] && echo 'UPDATE (setting lama dipertahankan)' || echo 'INSTALL BARU')"
echo "  Domain     : $IN_DOMAIN"
echo "  TLS mode   : $TLS_MODE (1=TLS 2=nonTLS 3=keduanya)"
echo "  Bug host   : ${BUG_HOST:-tidak ada}"
echo "  Port       : TLS=$PORT_TLS nonTLS=$PORT_NONTLS dropbear-int=127.0.0.1:$PORT_DB"
echo "               TLS-alt=${PORT_ALT_TLS:-8443} nonTLS-alt=${PORT_ALT_NTLS:-2086 8080 8880}"
[[ -n "${BHTTP_PORTS:-}" ]] && echo "               BHTTP=$BHTTP_PORTS"
[[ -n "${HCR_PORTS:-}" ]] && echo "               HCR=$HCR_PORTS"
if [[ "${SLOWDNS:-n}" == "y" ]]; then
    echo "  SlowDNS    : YA  NS=${SLOWDNS_NS:-ns}.$IN_DOMAIN (UDP $PORT_DNSTT) + NS-HC=${SLOWDNS_NS2:-ns-hc}.$IN_DOMAIN (UDP $PORT_SLOWDNS)"
    echo "               upstream=$SLOWDNS_UPSTREAM  dnsdist :53=$([[ "${DNSDIST:-y}" == y ]] && echo ya || echo tidak)"
else
    echo "  SlowDNS    : tidak (bisa dipasang nanti: bash install.sh --update --reconfigure)"
fi
echo "  VPN ekstra : OVPN=$([[ "${OVPN:-n}" == y ]] && echo "ya (TCP ${OVPN_PORTS:-1194 2200})" || echo tidak)  ZIVPN=$([[ "${ZIVPN:-n}" == y ]] && echo "ya (UDP ${ZIVPN_PORT:-5667})" || echo tidak)"
echo "  Proxy/udp  : Squid=$([[ "${SQUID:-n}" == y ]] && echo "ya (${SQUID_PORTS:-3128 8000})" || echo tidak)  udpgw=$([[ "${UDPGW:-n}" == y ]] && echo "ya (${UDPGW_PORTS:-7100 7200 7300})" || echo tidak)"
if [[ "$UPDATE_MODE" == "yes" ]]; then
    echo "  Admin      : ${ADMIN_USER:-?} (dipertahankan)"
else
    echo "  Admin      : $ADMIN_USER (exp ${ADMIN_EXP:-0} hari)"
fi
echo "  Bot        : $([[ -n "$BOT_TOKEN" && -n "$CHAT_ID" ]] && echo aktif || echo skip)"
if [[ "$ASSUME_YES" == "yes" ]]; then
    GO_YN="y"
else
    read -rp " Lanjut install? (y/n, default y): " GO_YN
    GO_YN="${GO_YN:-y}"
fi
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
[[ -n "$ADMIN_USER" ]] && set_env ADMIN_USER "$ADMIN_USER"
set_env BUG_HOST "$BUG_HOST"
set_env SSH_WS_PATH "$SSH_WS_PATH"
set_env PATH_VLESS "$PATH_VLESS"
set_env PATH_VMESS "$PATH_VMESS"
set_env PATH_TROJAN "$PATH_TROJAN"
set_env PORT_TLS "$PORT_TLS"
set_env PORT_NONTLS "$PORT_NONTLS"
set_env PORT_DB "$PORT_DB"
set_env PORT_ALT_TLS "${PORT_ALT_TLS:-8443}"
set_env PORT_ALT_NTLS "${PORT_ALT_NTLS:-2086 8080 8880}"
set_env BHTTP_PORTS "${BHTTP_PORTS:-}"
set_env HCR_PORTS "${HCR_PORTS:-}"
set_env SLOWDNS "${SLOWDNS:-n}"
set_env DNSDIST "${DNSDIST:-n}"
set_env UDPGW "${UDPGW:-n}"
set_env SQUID "${SQUID:-n}"
[[ "${UDPGW:-n}" == "y" ]] && set_env UDPGW_PORTS "$UDPGW_PORTS"
[[ "${SQUID:-n}" == "y" ]] && set_env SQUID_PORTS "$SQUID_PORTS"
set_env OVPN "${OVPN:-n}"
set_env ZIVPN "${ZIVPN:-n}"
[[ "${OVPN:-n}" == "y" ]] && set_env OVPN_PORTS "${OVPN_PORTS:-1194 2200}"
[[ "${ZIVPN:-n}" == "y" ]] && set_env ZIVPN_PORT "${ZIVPN_PORT:-5667}"
set_env SUBPAGE "${SUBPAGE:-y}"
set_env SUB_HOST "${SUB_HOST:-ini.${IN_DOMAIN}}"
[[ "${SLOWDNS:-n}" == "y" ]] && {
    set_env SLOWDNS_NS "$SLOWDNS_NS"
    set_env SLOWDNS_NS2 "$SLOWDNS_NS2"
    set_env PORT_DNSTT "$PORT_DNSTT"
    set_env PORT_SLOWDNS "$PORT_SLOWDNS"
    set_env SLOWDNS_UP "$SLOWDNS_UPSTREAM"
    set_env SLOWDNS_UP2 "${SLOWDNS_UPSTREAM}"
}
if [[ "$UPDATE_MODE" == "yes" ]]; then
    # Jangan ubah IP yang tersimpan saat update (bisa berubah karena NAT/DNS sementara)
    _OLD_PUB="$(get_env PUBIP)"
    set_env PUBIP "${_OLD_PUB:-$(public_ip)}"
    unset _OLD_PUB
else
    set_env PUBIP "$(public_ip)"
fi
set_env XRAY_ARCH "$XRAY_ARCH"
msg_ok "Konfigurasi disimpan: $ENV_FILE"

# ----------------------------------------------------------
# 5. Dependensi (best-effort, sandbox bisa gagal sebagian)
#    Mode update: TIDAK menjalankan apt kecuali ada yang benar-benar hilang.
# ----------------------------------------------------------
NEED_DEPS="yes"
if [[ "$UPDATE_MODE" == "yes" ]]; then
    NEED_DEPS="no"
    for _c in curl unzip nginx; do have_cmd "$_c" || NEED_DEPS="yes"; done
    [[ "$NEED_DEPS" == "no" ]] && msg_info "Mode update: dependensi sudah ada, apt dilewati."
fi
if [[ "$SKIP_DEPS" == "yes" ]]; then
    msg_info "Dependensi dilewati (--no-deps)."
elif [[ "$NEED_DEPS" == "yes" && -n "$(command -v apt-get 2>/dev/null)" ]]; then
    msg_info "Install dependensi (best-effort)..."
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
# 7b. Cloudflare Tunnel (kalau token diisi di bagian interaktif)
#     Token: Zero Trust -> Networks -> Tunnels -> run token
#     Disimpan di /etc/cloudflared.token (mode 600) - panel hanya memantau.
# ----------------------------------------------------------
if [[ -n "${CF_TUNNEL_TOKEN:-}" ]]; then
    CF_BIN="$NB/usr/local/bin/cloudflared"
    if ! have_cmd cloudflared && [[ ! -x "$CF_BIN" ]]; then
        msg_info "Download cloudflared..."
        CF_URL="https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-${CFL_ARCH:-amd64}"
        mkdir -p "$NB/usr/local/bin"
        if curl -fsSL --retry 3 "$CF_URL" -o "$CF_BIN"; then
            chmod +x "$CF_BIN"; msg_ok "cloudflared terpasang."
        else
            msg_warn "Gagal download cloudflared (tunnel dilewati)."
            CF_TUNNEL_TOKEN=""
        fi
    fi
    if [[ -n "$CF_TUNNEL_TOKEN" ]]; then
        mkdir -p "$NB/etc"
        printf '%s\n' "$CF_TUNNEL_TOKEN" > "$(cf_token_file)"
        chmod 600 "$(cf_token_file)"
        set_env CF_TOKEN_NGCF_TUNNEL "$CF_TUNNEL_TOKEN"
        msg_ok "Token tunnel disimpan di $(cf_token_file)."
        if have_systemd; then
            CFB="$(command -v cloudflared 2>/dev/null || echo "$CF_BIN")"
            cat > /etc/systemd/system/cloudflared.service <<EOF
[Unit]
Description=Cloudflare Tunnel
After=network.target

[Service]
ExecStart=$CFB tunnel --no-autoupdate run --token-file $(cf_token_file)
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
            systemctl daemon-reload || true
            systemctl enable --now cloudflared >/dev/null 2>&1 || true
        fi
    fi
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
if [[ "$(cd "$SCRIPT_DIR" && pwd -P)" == "$(cd "$CODE_DIR" 2>/dev/null && pwd -P)" ]]; then
    msg_info "Kode panel sudah berada di $CODE_DIR (tidak perlu disalin)."
else
    msg_info "Salin kode panel ke $CODE_DIR ..."
    mkdir -p "$(dirname "$CODE_DIR")" "$CODE_DIR"
    cp -a "$SCRIPT_DIR/." "$CODE_DIR/" 2>/dev/null || cp -a "$SCRIPT_DIR"/* "$CODE_DIR/"
    rm -rf "$CODE_DIR/.git" 2>/dev/null || true
fi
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
    if bash "$CODE_DIR/lib/gen-nginx.sh" > "$NB/etc/nginx/sites-enabled/netmedia.conf"; then
        # enable site (Debian layout); untuk layout lain tetap aman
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
# 11. User admin pertama (dilewati saat mode update)
# ----------------------------------------------------------
if [[ "$UPDATE_MODE" == "yes" ]]; then
    msg_info "Mode update: akun admin dan semua user dipertahankan (tidak ada yang dibuat/diubah)."
else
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
fi

# ----------------------------------------------------------
# 12. Cron: backup harian + expiry sweep
# ----------------------------------------------------------
msg_info "Pasang cron (backup 03:00 + sweep tiap 10 menit)..."
CRON_ADD() {
    (crontab -l 2>/dev/null | grep -vF "$2"; echo "$1 $2") | crontab - 2>/dev/null || true
}
CRON_ADD "0 3 * * *" "$CODE_DIR/scripts/backup.sh >> $LOG_FILE 2>&1"
CRON_ADD "*/10 * * * *" "$CODE_DIR/scripts/expiry-sweep.sh >> $LOG_FILE 2>&1"
# watchdog: satu script, mode otomatis (systemd untuk VPS biasa, svc+cron untuk sandbox)
CRON_ADD "@reboot" "sleep 20; bash $CODE_DIR/scripts/keepalive.sh"
CRON_ADD "* * * * *" "bash $CODE_DIR/scripts/keepalive.sh"
CRON_ADD "* * * * *" "bash $CODE_DIR/lib/gen-status.sh >/dev/null 2>&1"
msg_ok "Watchdog keepalive terpasang (cron tiap menit + @reboot; mode dipilih otomatis)."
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

    # SlowDNS setup (opsional)
    if slowdns_enabled; then
        slowdns_setup
    fi
    # BadVPN udpgw / Squid (opsional)
    tunnel_setup || msg_warn "Layanan tambahan (udpgw/squid) sebagian gagal."
    # OpenVPN / ZIVPN (opsional)
    vpn_setup || msg_warn "VPN tambahan (OpenVPN/ZIVPN) sebagian gagal."
    # Halaman subscription per akun (opsional)
    if sub_enabled; then
        sub_write_pages || msg_warn "Halaman subscription gagal dibuat."
    fi
else
    svc start xray || true
    have_cmd dropbear && svc start dropbear || true
    [[ -n "$BOT_TOKEN" ]] && svc start bot || true
    if slowdns_enabled; then
        slowdns_setup || msg_warn "SlowDNS gagal dipasang."
    fi
    vpn_setup || msg_warn "VPN tambahan (OpenVPN/ZIVPN) sebagian gagal."
fi

if [[ "$UPDATE_MODE" == "yes" ]]; then
    svc restart xray >/dev/null 2>&1 || true
    svc restart nginx >/dev/null 2>&1 || true
    [[ -n "$BOT_TOKEN" ]] && svc restart bot >/dev/null 2>&1 || true
    msg_ok "Layanan direstart dengan config baru (data user & bug tetap)."
    # Verifikasi tidak ada data yang berubah selama update.
    if [[ -n "${UPD_HASH_BEFORE:-}" ]]; then
        _after="$(sha256sum "${UPD_HASH_FILES[@]}" 2>/dev/null || true)"
        if [[ "$_after" == "$UPD_HASH_BEFORE" ]]; then
            msg_ok "Verifikasi OK: users.db, bugs.db, dan env identik dengan sebelum update."
        else
            msg_warn "PERHATIAN: ada file data yang berubah saat update. Backup: ${UPD_BACKUP:-tidak ada}"
            msg_warn "Bandingkan manual; akun tidak seharusnya berubah."
        fi
        unset _after
    fi
fi

# ----------------------------------------------------------
# 13. Notifikasi Telegram + ringkasan akhir
# ----------------------------------------------------------
PUB="$(get_env PUBIP unknown)"
if [[ "$UPDATE_MODE" == "yes" ]]; then
    tg_send "$(printf '♻️ <b>NETMEDIA-PanelXray</b> diperbarui\nDomain: %s\nIP: %s\nTLS mode: %s\nAdmin: %s\nWaktu: %s' \
        "$IN_DOMAIN" "$PUB" "$TLS_MODE" "${ADMIN_USER:-?}" "$(date "+%F %T")")" || true
else
    tg_send "$(printf '✅ <b>NETMEDIA-PanelXray</b> terpasang!\nDomain: %s\nIP: %s\nTLS mode: %s\nAdmin: %s\nWaktu: %s' \
        "$IN_DOMAIN" "$PUB" "$TLS_MODE" "$ADMIN_USER" "$(date "+%F %T")")" || true
fi

banner
[[ "$UPDATE_MODE" == "yes" ]] && msg_ok "Update selesai (setting & akun lama dipertahankan)!" || msg_ok "Instalasi selesai!"
echo "  Domain    : $IN_DOMAIN ($PUB)"
echo "  Menu      : netmedia   (atau: bash $CODE_DIR/menu.sh)"
echo "  Bot       : svc status bot"
echo
echo -e "${WHITE}Config klien admin:${NC}"
bash "$CODE_DIR/lib/gen-links.sh" "$ADMIN_USER" || true
echo
msg_info "Simpan password admin di tempat aman."
