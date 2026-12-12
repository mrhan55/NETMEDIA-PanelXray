#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray - scripts/keepalive.sh
#  Watchdog untuk host tanpa systemd (sandbox/container):
#  pastikan cron, xray, nginx, dropbear, bot, cloudflared hidup.
#  Dipakai dari crontab: @reboot dan tiap menit.
# ============================================================
CODE_DIR="${NETMEDIA_CODE_DIR:-/opt/netmedia-panel}"
# shellcheck source=../lib/common.sh
. "$CODE_DIR/lib/common.sh" 2>/dev/null || exit 0

proc_comm_running() { grep -qs "^$1\$" /proc/[0-9]*/comm 2>/dev/null; }

# cron: tempat watchdog ini sendiri dijalankan
if ! proc_comm_running cron; then
    [ -x /etc/init.d/cron ] && /etc/init.d/cron start >/dev/null 2>&1 || true
fi

# service panel (xray dulu, baru nginx yang mem-proxy ke situ)
for s in xray nginx dropbear bot; do
    st="$(svc status "$s" 2>/dev/null || true)"
    case "$st" in
        running*|active) : ;;
        *) svc start "$s" >/dev/null 2>&1 || true ;;
    esac
done

# cloudflared (tunnel)
if ! proc_comm_running cloudflared && [ -x /usr/local/bin/cf-keepalive.sh ]; then
    /usr/local/bin/cf-keepalive.sh >/dev/null 2>&1 || true
fi
