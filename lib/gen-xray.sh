#!/usr/bin/env bash
# Generate config Xray dari env yang sudah di-set saat install
#
# ARSITEKTUR:
#   nginx :443 (TLS wildcard / SNI bebas) -> route by path:
#     /vless  -> 127.0.0.1:10001 (vless+ws)
#     /vmess  -> 127.0.0.1:10002 (vmess+ws)
#     /trojan -> 127.0.0.1:10003 (trojan+ws)
#     /vlessupgrade -> 127.0.0.1:10004 (vless+httpupgrade)
#     /vless-service -> 127.0.0.1:10005 (vless+grpc)
#     /ssh    -> 127.0.0.1:143  (dropbear SSH over ws)
#
# Xray hanya listen di localhost — aman di sandbox (1 port publik).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$SCRIPT_DIR/lib/common.sh"
panel_env >/dev/null 2>&1 || true

DOMAIN="${DOMAIN:-$(get_env DOMAIN xray.local)}"
PATH_VLESS="${PATH_VLESS:-$(get_env PATH_VLESS /vless)}"
PATH_VMESS="${PATH_VMESS:-$(get_env PATH_VMESS /vmess)}"
PATH_TROJAN="${PATH_TROJAN:-$(get_env PATH_TROJAN /trojan)}"
BUG_HOST="${BUG_HOST:-$(get_env BUG_HOST '')}"

U=$'\u2026'  # unused

cat > /dev/stdout <<'CONF'
{
  "log": {"loglevel": "warning"},
  "inbounds": [
    {
      "listen": "127.0.0.1",
      "port": 10001, "protocol": "vless",
      "settings": {"decryption": "none", "clients": []},
      "streamSettings": {"network": "ws", "security": "none",
        "wsSettings": {"path": "__PATH_VLESS__"}}
    },
    {
      "listen": "127.0.0.1",
      "port": 10002, "protocol": "vmess",
      "settings": {"clients": []},
      "streamSettings": {"network": "ws", "security": "none",
        "wsSettings": {"path": "__PATH_VMESS__"}}
    },
    {
      "listen": "127.0.0.1",
      "port": 10003, "protocol": "trojan",
      "settings": {"clients": []},
      "streamSettings": {"network": "ws", "security": "none",
        "wsSettings": {"path": "__PATH_TROJAN__"}}
    },
    {
      "listen": "127.0.0.1",
      "port": 10004, "protocol": "vless",
      "settings": {"decryption": "none", "clients": []},
      "streamSettings": {"network": "http", "security": "none",
        "httpSettings": {"path": "/vlessupgrade"}}
    },
    {
      "listen": "127.0.0.1",
      "port": 10005, "protocol": "vless",
      "settings": {"decryption": "none", "clients": []},
      "streamSettings": {"network": "grpc", "security": "none",
        "grpcSettings": {"serviceName": "vless-service"}}
    }
  ],
  "outbounds": [
    {"protocol": "freedom", "tag": "direct"},
    {"protocol": "blackhole", "tag": "block"}
  ]
}
CONF

# Isi placeholder path
sed -i "s|__PATH_VLESS__|${PATH_VLESS}|g" /dev/stdout 2>/dev/null || true
