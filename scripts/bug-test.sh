#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — scripts/bug-test.sh
#  Tes satu bug host: DNS -> TCP -> TLS -> HTTP -> WebSocket.
#
#  Pemakaian:
#    bug-test.sh HOST [TYPE] [SNI] [PATH]
#      TYPE: sni | ws | wc   (default ws)
#      SNI : default = HOST
#      PATH: default = /health
#
#  Catatan: tes ini mengukur apakah host bug hidup dan apakah upgrade
#  WebSocket sampai. Hasil 101/400/426 dari server kita = jalur tembus.
# ============================================================
set -uo pipefail
HOST="${1:-}"
TYPE="${2:-ws}"
SNI="${3:-$HOST}"
PATH_="${4:-/health}"
[[ -z "$HOST" ]] && { echo "pemakaian: $0 HOST [sni|ws|wc] [SNI] [PATH]"; exit 2; }

case "$TYPE" in
    sni) PORT=443; SCHEME=https ;;
    wc)  PORT=443; SCHEME=https ;;
    *)   PORT=80;  SCHEME=http ;;
esac

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  [OK]   $1"; }
bad() { FAIL=$((FAIL+1)); echo "  [FAIL] $1${2:+ -- $2}"; }

echo "Tes bug: host=$HOST tipe=$TYPE sni=$SNI port=$PORT path=$PATH_"
echo

# 1. DNS
IPS="$(getent ahosts "$HOST" 2>/dev/null | awk '{print $1}' | sort -u | grep -v ':')"
if [[ -n "$IPS" ]]; then ok "DNS resolve: $(echo "$IPS" | tr '\n' ' ')"; else bad "DNS resolve $HOST"; fi
IP1="$(echo "$IPS" | head -1)"

# 2. TCP
if [[ -n "$IP1" ]] && timeout 6 bash -c "exec 3<>/dev/tcp/$IP1/$PORT" 2>/dev/null; then
    ok "TCP $IP1:$PORT terbuka"
else
    bad "TCP $IP1:$PORT" "tidak bisa connect"
fi

# 3. TLS handshake (hanya untuk sni/wc)
if [[ "$SCHEME" == "https" ]]; then
    if have_openssl=$(command -v openssl); then
        CERT="$(echo | timeout 8 openssl s_client -connect "$HOST:$PORT" -servername "$SNI" 2>/dev/null | openssl x509 -noout -subject -issuer 2>/dev/null | tr '\n' ' ')"
        if [[ -n "$CERT" ]]; then ok "TLS handshake SNI=$SNI -- $CERT"; else bad "TLS handshake SNI=$SNI"; fi
    else
        echo "  [SKIP] TLS (openssl tidak ada)"
    fi
fi

# 4. HTTP
CODE="$(curl -k -sS -o /dev/null -w '%{http_code}' --max-time 10 \
    -H "Host: $HOST" "$SCHEME://$HOST:$PORT/" 2>/dev/null || echo 000)"
if [[ "$CODE" != "000" ]]; then ok "HTTP GET / -> $CODE"; else bad "HTTP GET /" "tidak ada respons"; fi

# 5. WebSocket upgrade
WCODE="$(curl -k -sS -o /dev/null -w '%{http_code}' --max-time 10 \
    -H "Host: $HOST" \
    -H "Upgrade: websocket" -H "Connection: Upgrade" \
    -H "Sec-WebSocket-Version: 13" -H "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==" \
    "$SCHEME://$HOST:$PORT$PATH_" 2>/dev/null || echo 000)"
case "$WCODE" in
    101) ok "WebSocket upgrade $PATH_ -> 101 (tembus)" ;;
    400|426) ok "WebSocket upgrade $PATH_ -> $WCODE (sampai server, path/perintah salah)" ;;
    000) bad "WebSocket upgrade $PATH_" "tidak ada respons" ;;
    *)   bad "WebSocket upgrade $PATH_" "HTTP $WCODE" ;;
esac

echo
echo "HASIL: $PASS OK, $FAIL FAIL"
[[ "$FAIL" -eq 0 ]]
