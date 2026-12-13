#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray - scripts/keepalive.sh
#  Watchdog yang otomatis memilih cara kerja sesuai host:
#   * VPS biasa (systemd) : pastikan unit netmedia-* / nginx /
#     cloudflared / cron aktif, start kalau mati.
#   * Sandbox (tanpa systemd): jalankan proses lewat svc + cron
#     init.d, termasuk cloudflared dari token.
#  Dipasang dari crontab (tiap menit) oleh install.sh.
#  Paksa mode tertentu: NETMEDIA_KEEPALIVE_MODE=systemd|sandbox
# ============================================================
NB="${NETMEDIA_ROOT:-}"
CODE_DIR="${NETMEDIA_CODE_DIR:-$NB/opt/netmedia-panel}"
# shellcheck source=../lib/common.sh
. "$CODE_DIR/lib/common.sh" 2>/dev/null || exit 0

# run: hormati NETMEDIA_DRY_RUN (dipakai self-test / uji aman)
run() {
    if [[ "${NETMEDIA_DRY_RUN:-0}" == "1" ]]; then
        echo "dry-run: $*"
        return 0
    fi
    "$@"
}

proc_comm_running() { grep -qs "^$1\$" /proc/[0-9]*/comm 2>/dev/null; }

# ---------- konfigurasi: VPS biasa (systemd) ----------
keepalive_systemd() {
    local u
    for u in cron nginx cloudflared netmedia-xray netmedia-dropbear netmedia-bot; do
        systemctl cat "$u" >/dev/null 2>&1 || continue   # unit tidak terpasang
        if ! systemctl is-active --quiet "$u" 2>/dev/null; then
            run systemctl start "$u" >/dev/null 2>&1 || true
        fi
    done
}

# ---------- konfigurasi: sandbox (tanpa systemd) ----------
keepalive_sandbox() {
    local s st
    # cron: tempat watchdog ini sendiri dijalankan
    if ! proc_comm_running cron; then
        [ -x /etc/init.d/cron ] && run /etc/init.d/cron start >/dev/null 2>&1 || true
    fi

    # service panel (xray dulu, baru nginx yang mem-proxy ke situ)
    for s in xray nginx dropbear bot; do
        st="$(svc status "$s" 2>/dev/null || true)"
        case "$st" in
            running*|active) : ;;
            *) run svc start "$s" >/dev/null 2>&1 || true ;;
        esac
    done

    # cloudflared (tunnel): pakai cf-keepalive lama kalau ada,
    # kalau tidak, langsung dari token.
    if ! proc_comm_running cloudflared; then
        if [ -x /usr/local/bin/cf-keepalive.sh ]; then
            run /usr/local/bin/cf-keepalive.sh >/dev/null 2>&1 || true
        elif [ -s /etc/cloudflared.token ] && have_cmd cloudflared; then
            run bash -c 'nohup cloudflared tunnel --no-autoupdate run --token "$(cat /etc/cloudflared.token)" >>"'"$LOG_FILE"'" 2>&1 &'
        fi
    fi
}

MODE="${NETMEDIA_KEEPALIVE_MODE:-}"
if [[ -z "$MODE" ]]; then
    if have_systemd; then MODE="systemd"; else MODE="sandbox"; fi
fi
case "$MODE" in
    systemd) keepalive_systemd ;;
    sandbox) keepalive_sandbox ;;
    *) msg_err "mode keepalive tidak dikenal: $MODE"; exit 1 ;;
esac
