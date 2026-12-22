#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/gen-xray.sh
#  Menghasilkan config Xray ke stdout (dipanggil reload_xray).
#
#  Arsitektur:
#    nginx :443 / :80  ->  route per path  ->  Xray 127.0.0.1:100xx
#    Semua inbound Xray listen localhost, security=none
#    (TLS/SNI/wildcard ditangani nginx, jadi 1 port publik cukup).
#
#  Client diambil dari users.db, user expired otomatis dilewati.
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$SCRIPT_DIR/lib/common.sh"

PROTO_OK() {  # PROTO_OK USER_PROTO_FIELD PROTO -> 0 jika user punya proto ini
    local list=",${1:-},"
    [[ "$list" == *",$2,"* ]]
}

clients_json() {  # clients_json vless|vmess|trojan
    local proto="$1" u uuid pass exp protos first=1
    while IFS='|' read -r u uuid pass exp protos; do
        [[ -z "$u" ]] && continue
        PROTO_OK "$protos" "$proto" || continue
        if (( first == 0 )); then printf ',\n'; fi
        first=0
        case "$proto" in
            vless)  printf '          {"id": "%s", "email": "%s", "level": 0}' "$uuid" "$u" ;;
            vmess)  printf '          {"id": "%s", "email": "%s", "level": 0, "alterId": 0}' "$uuid" "$u" ;;
            trojan) printf '          {"password": "%s", "email": "%s", "level": 0}' "$uuid" "$u" ;;
        esac
    done < <(users_active)
}

inbound_stream() {  # inbound_stream TRANSPORT PATH
    local transport="$1" path="$2"
    case "$transport" in
        ws)
            printf '      "streamSettings": {\n'
            printf '        "network": "ws",\n'
            printf '        "security": "none",\n'
            printf '        "wsSettings": {"path": "%s", "headers": {}}\n' "$(json_esc "$path")"
            printf '      },\n'
            ;;
        httpupgrade)
            printf '      "streamSettings": {\n'
            printf '        "network": "httpupgrade",\n'
            printf '        "security": "none",\n'
            printf '        "httpupgradeSettings": {"path": "%s", "host": ""}\n' "$(json_esc "$path")"
            printf '      },\n'
            ;;
        xhttp)
            printf '      "streamSettings": {\n'
            printf '        "network": "xhttp",\n'
            printf '        "security": "none",\n'
            printf '        "xhttpSettings": {"path": "%s", "host": "", "mode": "auto"}\n' "$(json_esc "$path")"
            printf '      },\n'
            ;;
        grpc)
            printf '      "streamSettings": {\n'
            printf '        "network": "grpc",\n'
            printf '        "security": "none",\n'
            printf '        "grpcSettings": {"serviceName": "%s"}\n' "$(json_esc "$path")"
            printf '      },\n'
            ;;
    esac
}

gen_config() {
    local proto transport path port label first=1

    printf '{\n'
    printf '  "log": {"loglevel": "warning"},\n'
    printf '  "stats": {},\n'
    printf '  "api": {"tag": "api", "services": ["StatsService"]},\n'
    printf '  "policy": {"levels": {"0": {"statsUserUplink": true, "statsUserDownlink": true}}},\n'
    printf '  "inbounds": [\n'

    # API stats (localhost saja, dipakai menu/bot untuk cek pemakaian)
    printf '    {\n'
    printf '      "tag": "api",\n'
    printf '      "listen": "127.0.0.1",\n'
    printf '      "port": 10085,\n'
    printf '      "protocol": "dokodemo-door",\n'
    printf '      "settings": {"address": "127.0.0.1"}\n'
    printf '    }'

    while IFS='|' read -r proto transport path port label; do
        [[ -z "$proto" ]] && continue
        printf ',\n'
        printf '    {\n'
        printf '      "tag": "%s",\n' "$(echo "$label" | tr 'A-Z' 'a-z')"
        printf '      "listen": "127.0.0.1",\n'
        printf '      "port": %s,\n' "$port"
        printf '      "protocol": "%s",\n' "$proto"
        case "$proto" in
            vless)
                printf '      "settings": {"decryption": "none", "clients": [\n'
                clients_json vless
                printf '\n      ]},\n'
                ;;
            vmess)
                printf '      "settings": {"clients": [\n'
                clients_json vmess
                printf '\n      ]},\n'
                ;;
            trojan)
                printf '      "settings": {"clients": [\n'
                clients_json trojan
                printf '\n      ]},\n'
                ;;
        esac
        printf '      "sniffing": {"enabled": false},\n'
        inbound_stream "$transport" "$path"
        printf '      "allocate": {"strategy": "always"}\n'
        printf '    }'
    done < <(route_table)

    printf '\n  ],\n'

    # Routing: koneksi dari inbound API harus ke outbound "api" (StatsService),
    # kalau tidak statsquery gagal dan trafik user selalu 0.
    printf '  "routing": {\n'
    printf '    "domainStrategy": "AsIs",\n'
    printf '    "rules": [\n'
    printf '      {"type": "field", "inboundTag": ["api"], "outboundTag": "api"},\n'
    if [[ "$(get_env BLOCK_PRIVATE 0)" == "1" ]]; then
        # Blokir akses ke jaringan privat VPS bila diminta
        printf '      {"type": "field", "ip": ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "127.0.0.0/8", "169.254.0.0/16", "::1/128", "fc00::/7"], "outboundTag": "block"},\n'
    fi
    printf '      {"type": "field", "network": "tcp,udp", "outboundTag": "direct"}\n'
    printf '    ]\n'
    printf '  },\n'

    printf '  "outbounds": [\n'
    printf '    {"tag": "direct", "protocol": "freedom", "settings": {"domainStrategy": "UseIP"}},\n'
    printf '    {"tag": "block", "protocol": "blackhole", "settings": {}}\n'
    printf '  ]\n'
    printf '}\n'
}

gen_config
