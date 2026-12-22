#!/usr/bin/env bash
# NETMEDIA WebPanel compat: keep /etc/netmedia-panel/users.db in sync with
# accounts created through the web panel, so menu.sh, the bot and the sub
# pages see one single source of truth.
set -u
CODE_DIR="${NETMEDIA_CODE_DIR:-/opt/netmedia-panel}"
# shellcheck disable=SC1091
. "$CODE_DIR/lib/common.sh" 2>/dev/null || exit 1

cmd="${1:-}"; shift || true
user="${1:-}"; shift || true

do_registry() {
    python3 - "$PANEL_DIR/users.db" "${1:-}" <<'PY'
import csv, json, os, sys, time
path, svc = sys.argv[1], (sys.argv[2] or "")
rows, seen = [], set()
if os.path.exists(path):
    with open(path, newline="") as fh:
        for r in csv.reader(fh, delimiter="|"):
            if len(r) < 5:
                continue
            name, exp, protos = r[0], r[1], r[4]
            try:
                exp_iso = time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(int(exp))) if int(exp or 0) > 0 else ""
            except Exception:
                exp_iso = ""
            for proto in [p.strip() for p in protos.split(",") if p.strip()]:
                if svc and proto != svc:
                    continue
                if (proto, name) in seen:
                    continue
                seen.add((proto, name))
                rows.append({
                    "id": len(rows) + 1, "tg_id": "", "service": proto, "category": "create",
                    "username": name, "is_trial": 0, "created_at": "",
                    "expires_at": exp_iso, "active": 1,
                })
print(json.dumps(rows))
PY
}

case "$cmd" in
    register)
        # register USER DAYS PROTO [PASSWORD]
        days="${1:-30}"; proto="${2:-ssh}"; pass="${3:-}"
        [[ -z "$pass" ]] && pass="$(head -c 18 /dev/urandom | base64 | tr -d '/+=' | head -c 16)"
        if user_exists "$user"; then
            # already known: just refresh expiry
            user_expiry_set "$user" "$(expiry_from_days "$(as_int "$days" 30)")"
        else
            user_add "$user" "$(uuid_gen)" "$pass" "$(expiry_from_days "$(as_int "$days" 30)")" "$proto"
        fi
        ;;
    renew)
        days="${1:-30}"
        user_exists "$user" && user_expiry_set "$user" "$(expiry_from_days "$(as_int "$days" 30)")"
        ;;
    reduce)
        days="${1:-30}"
        if user_exists "$user"; then
            cur="$(user_get "$user" | awk -F'|' '{print $4}')"
            cur="$(as_int "$cur" 0)"
            (( cur <= 0 )) && cur=$(( $(date +%s) + $(as_int "$days" 30)*86400 ))
            new=$(( cur - $(as_int "$days" 30)*86400 ))
            (( new < $(date +%s) )) && new=$(( $(date +%s) ))
            user_expiry_set "$user" "$new"
        fi
        ;;
    setexpiry)
        # setexpiry USER EPOCH
        ts="$(as_int "${1:-0}" 0)"
        user_exists "$user" && user_expiry_set "$user" "$ts"
        ;;
    delete)
        user_del "$user"
        reload_xray >/dev/null 2>&1 || true
        ;;
    suspend)
        user_suspend "$user" "${1:-manual}"
        reload_xray >/dev/null 2>&1 || true
        ;;
    unsuspend)
        user_unsuspend "$user"
        reload_xray >/dev/null 2>&1 || true
        ;;
    rows)
        # rows -> satu baris per akun: user|uuid|pass|exp_epoch|protocols
        [[ -f "$USER_DB" ]] && cat "$USER_DB"
        ;;
    bugs)
        # bugs -> ID|LABEL|TYPE|HOST untuk dropdown SNI (dari bugs.db)
        [[ -f "$PANEL_DIR/bugs.db" ]] && awk -F'|' 'NF>=4 && $2!="" && $4!="" && $4!="-"{print $1"|"$2"|"$3"|"$4}' "$PANEL_DIR/bugs.db"
        ;;
    services)
        # services -> KEY=VALUE status layanan tambahan (zivpn, ovpn, slowdns)
        . "$CODE_DIR/lib/vpn.sh" 2>/dev/null || true
        . "$CODE_DIR/lib/slowdns.sh" 2>/dev/null || true
        unit_state() { systemctl is-active "$1" 2>/dev/null || echo inactive; }
        echo "zivpn_enabled=$(zivpn_enabled && echo y || echo n)"
        echo "zivpn_installed=$(zivpn_installed && echo y || echo n)"
        echo "zivpn_port=$(zivpn_port)"
        echo "zivpn_status=$(unit_state netmedia-zivpn)"
        echo "ovpn_enabled=$(ovpn_enabled && echo y || echo n)"
        echo "ovpn_installed=$(ovpn_installed && echo y || echo n)"
        echo "ovpn_ports=$(ovpn_ports | tr '\n' ' ')"
        echo "ovpn_clients=$(ls "$OVPN_DIR"/*.crt 2>/dev/null | grep -v -e ca.crt -e server.crt -e client.crt | wc -l)"
        for p in $(ovpn_ports); do
            echo "ovpn_status_$p=$(unit_state "netmedia-openvpn-$p")"
        done
        echo "slowdns_enabled=$(slowdns_enabled && echo y || echo n)"
        echo "slowdns_ns=$(slowdns_ns_domain)"
        echo "slowdns_ns2=$(slowdns_ns2_domain)"
        echo "slowdns_pub=$(get_env SLOWDNS_DNS_PUB "$(cat "$SLOWDNS_ETC_DIR/slowdns-server.pub" /etc/slowdns/slowdns-server.pub 2>/dev/null | head -n1 | tr -d ' \r\n\t')")"
        echo "slowdns_port_dnstt=$(slowdns_port_dnstt)"
        echo "slowdns_port_hc=$(slowdns_port_hc)"
        echo "slowdns_upstream=$(get_env SLOWDNS_UP "$(get_env SLOWDNS_UPSTREAM "127.0.0.1:22")")"
        echo "slowdns_status_dnstt=$(unit_state netmedia-dnstt)"
        echo "slowdns_status_hc=$(unit_state netmedia-dnstt-hc)"
        echo "xray_status=$(unit_state netmedia-xray)"
        echo "dropbear_status=$(unit_state netmedia-dropbear)"
        echo "squid_status=$(unit_state squid)"
        echo "udpgw_status=$(unit_state netmedia-udpgw)"
        echo "dnsdist_status=$(unit_state dnsdist)"
        ;;
    service-action)
        # service-action zivpn|ovpn|dnstt|hc start|stop|restart
        # $user sudah berisi nama layanan (argumen pertama), $1 aksi
        name="$user"; act="${1:-status}"
        case "$name" in
            zivpn) . "$CODE_DIR/lib/vpn.sh"; zivpn_svc_action "$act" ;;
            ovpn)  . "$CODE_DIR/lib/vpn.sh"; ovpn_svc_action "$act" ;;
            dnstt|hc) . "$CODE_DIR/lib/slowdns.sh"; slowdns_svc_action "$act" "$name" ;;
            *) echo "layanan tidak dikenal: $name" >&2; exit 2 ;;
        esac
        ;;
    ovpn-client)
        # ovpn-client USER -> isi file .ovpn
        . "$CODE_DIR/lib/vpn.sh"
        ovpn_client_config "$user"
        ;;
    info)
        # info USER -> KEY=VALUE dari users.db (uuid, exp iso, protokol)
        python3 - "$PANEL_DIR/users.db" "$user" <<'PY'
import csv, os, sys, time
path, want = sys.argv[1], sys.argv[2]
if os.path.exists(path):
    with open(path, newline="") as fh:
        for r in csv.reader(fh, delimiter="|"):
            if len(r) >= 5 and r[0] == want:
                try:
                    exp_iso = time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(int(r[1]))) if int(r[1] or 0) > 0 else ""
                except Exception:
                    exp_iso = ""
                print(f"uuid={r[1]}")
                print(f"password={r[2]}")
                print(f"expires_at={exp_iso}")
                print(f"protocols={r[4]}")
                break
PY
        ;;
    registry)
        # registry [SERVICE] -> JSON rows shaped like the panel's account_registry
        do_registry "${1:-}"
        ;;
    list)
        svc="${1:-}"
        do_registry "$svc" | python3 -c 'import sys,json;[print(r["service"], r["username"], r["expires_at"]) for r in json.load(sys.stdin)]'
        ;;
    *)
        echo "usage: netmedia-db register|renew|delete|suspend|unsuspend|info|registry|list ..." >&2
        exit 2
        ;;
esac
