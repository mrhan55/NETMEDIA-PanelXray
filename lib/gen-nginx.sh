#!/usr/bin/env bash
# Generate config nginx untuk NETMEDIA-PanelXray
#
# nginx sebagai gerbang tunggal di 443 (TLS/SNI/WC) dan 80 (non-TLS),
# route by path ke Xray internal (localhost) + Dropbear SSH WS.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$SCRIPT_DIR/lib/common.sh"
panel_env >/dev/null 2>&1 || true

DOMAIN="${DOMAIN:-$(get_env DOMAIN xray.local)}"
PORT_TLS="${PORT_TLS:-$(get_env PORT_TLS 443)}"
PORT_NONTLS="${PORT_NONTLS:-$(get_env PORT_NONTLS 80)}"
PORT_DB="${PORT_DB:-$(get_env PORT_DB 143)}"
SSH_WS_PATH="${SSH_WS_PATH:-$(get_env SSH_WS_PATH /ssh)}"
PATH_VLESS="${PATH_VLESS:-$(get_env PATH_VLESS /vless)}"
PATH_VMESS="${PATH_VMESS:-$(get_env PATH_VMESS /vmess)}"
PATH_TROJAN="${PATH_TROJAN:-$(get_env PATH_TROJAN /trojan)}"
CERT_FILE="/etc/netmedia-panel/cert/fullchain.pem"
KEY_FILE="/etc/netmedia-panel/cert/privkey.pem"

cat <<CONF
# ---- HTTP (non-TLS) :80 ----
server {
    listen ${PORT_NONTLS};
    server_name _;
    client_max_body_size 0;

    # SSH over WebSocket (non-TLS)
    location ${SSH_WS_PATH} {
        proxy_pass http://127.0.0.1:${PORT_DB};
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_read_timeout 300s;
        proxy_send_timeout 300s;
    }

    # Xray VLESS WS non-TLS
    location ${PATH_VLESS} {
        proxy_pass http://127.0.0.1:10001;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_read_timeout 300s;
    }

    # Xray VMESS WS non-TLS
    location ${PATH_VMESS} {
        proxy_pass http://127.0.0.1:10002;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_read_timeout 300s;
    }

    # Xray TROJAN WS non-TLS
    location ${PATH_TROJAN} {
        proxy_pass http://127.0.0.1:10003;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_read_timeout 300s;
    }

    # VLESS HTTPUpgrade
    location /vlessupgrade {
        proxy_pass http://127.0.0.1:10004;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_read_timeout 300s;
    }

    # VLESS gRPC
    location /vless-service {
        proxy_pass http://127.0.0.1:10005;
        proxy_http_version 1.1;
        grpc_read_timeout 300s;
        grpc_send_timeout 300s;
    }
}

# ---- HTTPS (TLS + wildcard SNI) :443 ----
server {
    listen ${PORT_TLS} ssl;
    http2 on;
    server_name *.${DOMAIN} ${DOMAIN};
    client_max_body_size 0;

    ssl_certificate     ${CERT_FILE};
    ssl_certificate_key ${KEY_FILE};
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;
    ssl_session_cache shared:SSL:10m;
    ssl_session_timeout 10m;

    # Terima SNI apa pun (wildcard): default server behavior + cert *.domain
    # rejectUnknownSni di Xray side sudah false.

    location ${SSH_WS_PATH} {
        proxy_pass http://127.0.0.1:${PORT_DB};
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_read_timeout 300s;
    }

    location ${PATH_VLESS} {
        proxy_pass http://127.0.0.1:10001;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_read_timeout 300s;
    }

    location ${PATH_VMESS} {
        proxy_pass http://127.0.0.1:10002;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_read_timeout 300s;
    }

    location ${PATH_TROJAN} {
        proxy_pass http://127.0.0.1:10003;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_read_timeout 300s;
    }

    location /vlessupgrade {
        proxy_pass http://127.0.0.1:10004;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_read_timeout 300s;
    }

    location /vless-service {
        proxy_pass http://127.0.0.1:10005;
        proxy_http_version 1.1;
        grpc_read_timeout 300s;
        grpc_send_timeout 300s;
    }
}
CONF
