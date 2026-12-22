#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/gen-nginx.sh
#  Menghasilkan site config nginx ke stdout.
#
#  nginx = gerbang tunggal:
#    :PORT_TLS   ssl + default_server  -> SNI apa pun diterima (WC/SNI)
#    :PORT_NONTLS                     -> WS non-TLS (HTTP Custom / Dark Tunnel)
#  Semua route (WS / HTTPUpgrade / gRPC / SSH-WS) diambil dari route_table.
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$SCRIPT_DIR/lib/common.sh"

DOMAIN="$(get_env DOMAIN xray.local)"
PORT_TLS="$(get_env PORT_TLS 443)"
PORT_NONTLS="$(get_env PORT_NONTLS 80)"
# Port alternatif (dipisah spasi). Kosongkan untuk mematikan.
# Default mengikuti standar Dudul/Dev Tomato (kompatibel Tomato Tunnel & HTTP Custom):
#   TLS : 443, 8443      HTTP: 80, 2086, 8080, 8880
PORT_ALT_TLS="$(get_env PORT_ALT_TLS "8443")"
PORT_ALT_NTLS="$(get_env PORT_ALT_NTLS "2086 8080 8880")"
PORT_DB="$(get_env PORT_DB 143)"
SSH_WS_PATH="$(get_env SSH_WS_PATH /ssh)"
TLS_MODE="$(get_env TLS_MODE 3)"
CERT_FILE="$CERT_DIR/fullchain.pem"
KEY_FILE="$CERT_DIR/privkey.pem"

# ---------- Placeholder cert (self-signed) supaya nginx bisa start ----------
ensure_cert() {
    [[ "$TLS_MODE" == "2" ]] && return 0
    [[ -s "$CERT_FILE" && -s "$KEY_FILE" ]] && return 0
    mkdir -p "$CERT_DIR"
    msg_info "Cert belum ada, buat self-signed sementara..." >&2
    openssl req -x509 -nodes -newkey rsa:2048 -days 3650 \
        -subj "/CN=*.${DOMAIN}" \
        -addext "subjectAltName=DNS:${DOMAIN},DNS:*.${DOMAIN}" \
        -keyout "$KEY_FILE" -out "$CERT_FILE" >/dev/null 2>&1 || {
        msg_warn "gagal buat self-signed cert" >&2; return 0; }
    chmod 600 "$KEY_FILE" "$CERT_FILE" 2>/dev/null || true
}

# ---------- Deteksi dukungan `http2 on;` (nginx >= 1.25.1) ----------
http2_directive() {
    local v
    v="$("$(nginx_bin)" -v 2>&1 | sed -n 's|.*nginx/\([0-9.]*\).*|\1|p')"
    [[ -z "$v" ]] && { echo "listen-port"; return; }
    local major rest minor
    major="${v%%.*}"; rest="${v#*.}"; minor="${rest%%.*}"
    if (( major > 1 )) || { (( major == 1 )) && (( minor >= 25 )); }; then
        echo "http2-on"
    else
        echo "listen-port"
    fi
}

proxy_headers() {  # proxy_headers [grpc]
    local mode="${1:-http}"
    printf '        proxy_http_version 1.1;\n'
    if [[ "$mode" == "grpc" ]]; then
        printf '        grpc_set_header Host $host;\n'
        printf '        grpc_set_header X-Real-IP $remote_addr;\n'
        printf '        grpc_read_timeout 3600s;\n'
        printf '        grpc_send_timeout 3600s;\n'
        printf '        grpc_socket_keepalive on;\n'
    else
        printf '        proxy_set_header Upgrade $http_upgrade;\n'
        printf '        proxy_set_header Connection "upgrade";\n'
        printf '        proxy_set_header Host $host;\n'
        printf '        proxy_set_header X-Real-IP $remote_addr;\n'
        printf '        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;\n'
        printf '        proxy_read_timeout 3600s;\n'
        printf '        proxy_send_timeout 3600s;\n'
        printf '        proxy_buffering off;\n'
    fi
}

emit_locations() {
    local proto transport path port label
    # SSH over WebSocket (Dropbear internal)
    printf '    # SSH over WebSocket -> Dropbear internal\n'
    printf '    location %s {\n' "$SSH_WS_PATH"
    printf '        proxy_pass http://127.0.0.1:%s;\n' "$PORT_DB"
    proxy_headers http
    printf '    }\n\n'

    while IFS='|' read -r proto transport path port label; do
        [[ -z "$proto" ]] && continue
        if [[ "$transport" == "grpc" ]]; then
            printf '    # %s (%s)\n' "$label" "$proto"
            printf '    location /%s {\n' "$path"
            printf '        grpc_pass grpc://127.0.0.1:%s;\n' "$port"
            proxy_headers grpc
            printf '    }\n\n'
        else
            printf '    # %s (%s)\n' "$label" "$proto"
            printf '    location = %s {\n' "$path"
            printf '        proxy_pass http://127.0.0.1:%s;\n' "$port"
            proxy_headers http
            printf '    }\n\n'
        fi
    done < <(route_table)
}

emit_server() {  # emit_server tls|nontls
    local kind="$1" p
    if [[ "$kind" == "tls" ]]; then
        local h2; h2="$(http2_directive)"
        printf 'server {\n'
        if [[ "$h2" == "http2-on" ]]; then
            printf '    listen %s ssl default_server;\n' "$PORT_TLS"
            printf '    http2 on;\n'
        else
            printf '    listen %s ssl http2 default_server;\n' "$PORT_TLS"
        fi
        for p in $PORT_ALT_TLS; do
            [[ "$p" == "$PORT_TLS" ]] && continue
            if [[ "$h2" == "http2-on" ]]; then
                printf '    listen %s ssl;\n' "$p"
            else
                printf '    listen %s ssl http2;\n' "$p"
            fi
        done
        printf '    server_name %s *.%s;\n' "$DOMAIN" "$DOMAIN"
        printf '\n'
        printf '    ssl_certificate     %s;\n' "$CERT_FILE"
        printf '    ssl_certificate_key %s;\n' "$KEY_FILE"
        printf '    ssl_protocols TLSv1.2 TLSv1.3;\n'
        printf '    ssl_ciphers ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305;\n'
        printf '    ssl_prefer_server_ciphers on;\n'
        printf '    ssl_session_cache shared:NETMEDIA:10m;\n'
        printf '    ssl_session_timeout 1d;\n'
        printf '    ssl_session_tickets off;\n'
    else
        printf 'server {\n'
        printf '    listen %s default_server;\n' "$PORT_NONTLS"
        for p in $PORT_ALT_NTLS; do
            [[ "$p" == "$PORT_NONTLS" ]] && continue
            printf '    listen %s;\n' "$p"
        done
        printf '    server_name %s *.%s;\n' "$DOMAIN" "$DOMAIN"
    fi
    printf '    server_tokens off;\n'
    printf '    client_max_body_size 0;\n'
    printf '    access_log off;\n'
    printf '\n'
    printf '    location = / { return 302 /sub/; }\n'
    printf '    location = /health { return 200 "ok\\n"; add_header Content-Type text/plain; }\n'
    # Halaman server status (statis, ditulis lib/gen-status.sh; refresh via cron)
    printf '    location = /status { root %s; default_type text/html; try_files /status.html =404; }\n' "$PANEL_DIR"
    if [[ "$(get_env SUBPAGE n)" == "y" ]]; then
        # /sub/USER -> USER.html (root = PANEL_DIR) ; /sub/USER.ovpn -> unduhan
        # /sub?id=USER -> redirect ke /sub/USER (format link siap-bagikan)
        printf '    location = /sub { if ($arg_id) { return 302 /sub/$arg_id; } return 404; }\n'
        printf '    location = /sub/ { if ($arg_id) { return 302 /sub/$arg_id; } root %s; try_files /sub/index.html =404; }\n' "$PANEL_DIR"
        printf '    location /sub/ { root %s; default_type text/html; try_files $uri $uri.html =404; }\n' "$PANEL_DIR"
        printf '    location ~ ^/sub/[A-Za-z0-9_.-]+\\.ovpn$ { root %s; default_type application/x-openvpn-profile; add_header Content-Disposition "attachment"; }\n' "$PANEL_DIR"
    fi
    printf '\n'
    emit_locations
    printf '}\n'
}

ensure_cert

printf '# NETMEDIA-PanelXray — generated %s\n' "$(date '+%F %T')"
printf '# Jangan edit manual: regenerate lewat menu (5) atau lib/gen-nginx.sh\n\n'

case "$TLS_MODE" in
    2) emit_server nontls ;;
    1) emit_server tls ;;
    *) emit_server nontls; printf '\n'; emit_server tls ;;
esac
