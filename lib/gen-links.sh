#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/gen-links.sh
#  Cetak config klien untuk 1 user.
#
#  Pemakaian:
#    gen-links.sh USER            # tampilan lengkap (menu)
#    gen-links.sh USER --raw      # hanya link (dipakai bot)
#    gen-links.sh USER --json     # ringkasan JSON sederhana
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$SCRIPT_DIR/lib/common.sh"

USER_NAME="${1:-}"
MODE="${2:-full}"
[[ -z "$USER_NAME" ]] && { msg_err "Pemakaian: gen-links.sh USER [--raw|--json]"; exit 1; }

LINE="$(user_get "$USER_NAME")"
[[ -z "$LINE" ]] && { msg_err "User '$USER_NAME' tidak ada."; exit 1; }
IFS='|' read -r U UUID PASS EXP PROTOS <<< "$LINE"

DOMAIN="$(get_env DOMAIN xray.local)"
PORT_TLS="$(get_env PORT_TLS 443)"
PORT_NONTLS="$(get_env PORT_NONTLS 80)"
TLS_MODE="$(get_env TLS_MODE 3)"
BUG_HOST="$(get_env BUG_HOST '')"
SSH_WS_PATH="$(get_env SSH_WS_PATH /ssh)"
SNI="${BUG_HOST:-$DOMAIN}"
WS_HOST="${BUG_HOST:-$DOMAIN}"
FP="$(get_env FINGERPRINT chrome)"

exp_h="$(fmt_exp "$EXP")"
expired_note=""
is_expired "$EXP" && expired_note=" (EXPIRED)"

# ---------- helper link ----------
vless_link() {  # vless_link TRANSPORT PATH PORT SECURITY LABEL
    local tr="$1" path="$2" port="$3" sec="$4" label="$5"
    local q="encryption=none&security=${sec}&fp=${FP}&type=${tr}"
    case "$tr" in
        grpc) q="${q}&serviceName=${path}&mode=gun" ;;
        *)    q="${q}&host=$(urlenc "$WS_HOST")&path=$(urlenc "$path")" ;;
    esac
    [[ "$sec" == "tls" ]] && q="${q}&sni=$(urlenc "$SNI")&alpn=http%2F1.1"
    printf 'vless://%s@%s:%s?%s#%s' "$UUID" "$DOMAIN" "$port" "$q" "$(urlenc "${label}-${U}")"
}

vmess_link() {  # vmess_link TRANSPORT PATH PORT SECURITY LABEL
    local tr="$1" path="$2" port="$3" sec="$4" label="$5"
    local net="$tr" j
    case "$tr" in
        ws|httpupgrade) net="$tr" ;;
        grpc) net="grpc" ;;
    esac
    local tls_field="none" sni_field="" alpn_field=""
    if [[ "$sec" == "tls" ]]; then tls_field="tls"; sni_field="$SNI"; alpn_field="http/1.1"; fi
    local type_field="none"
    [[ "$tr" == "grpc" ]] && type_field="gun"
    j=$(printf '{"v":"2","ps":"%s","add":"%s","port":"%s","id":"%s","aid":"0","scy":"auto","net":"%s","type":"%s","host":"%s","path":"%s","tls":"%s","sni":"%s","alpn":"%s","fp":"%s"}' \
        "${label}-${U}" "$DOMAIN" "$port" "$UUID" "$net" "$type_field" "$WS_HOST" "$path" "$tls_field" "$sni_field" "$alpn_field" "$FP")
    printf 'vmess://%s' "$(printf '%s' "$j" | b64)"
}

trojan_link() {  # trojan_link TRANSPORT PATH PORT SECURITY LABEL
    local tr="$1" path="$2" port="$3" sec="$4" label="$5"
    local q="security=${sec}&fp=${FP}&type=${tr}"
    case "$tr" in
        grpc) q="${q}&serviceName=${path}&mode=gun" ;;
        *)    q="${q}&host=$(urlenc "$WS_HOST")&path=$(urlenc "$path")" ;;
    esac
    [[ "$sec" == "tls" ]] && q="${q}&sni=$(urlenc "$SNI")&alpn=http%2F1.1"
    printf 'trojan://%s@%s:%s?%s#%s' "$UUID" "$DOMAIN" "$port" "$q" "$(urlenc "${label}-${U}")"
}

emit_all() {  # emit_all SECURITY PORT PREFIX
    local sec="$1" port="$2" pfx="$3" proto tr path iport label
    while IFS='|' read -r proto tr path iport label; do
        [[ -z "$proto" ]] && continue
        [[ "$PROTOS" == *"$proto"* ]] || continue
        case "$proto" in
            vless)  echo "[$pfx] $label"; vless_link  "$tr" "$path" "$port" "$sec" "$label"; echo ;;
            vmess)  echo "[$pfx] $label"; vmess_link  "$tr" "$path" "$port" "$sec" "$label"; echo ;;
            trojan) echo "[$pfx] $label"; trojan_link "$tr" "$path" "$port" "$sec" "$label"; echo ;;
        esac
    done < <(route_table)
}

emit_raw() {
    local proto tr path iport label
    while IFS='|' read -r proto tr path iport label; do
        [[ -z "$proto" ]] && continue
        [[ "$PROTOS" == *"$proto"* ]] || continue
        if [[ "$TLS_MODE" != "2" ]]; then
            case "$proto" in
                vless)  vless_link  "$tr" "$path" "$PORT_TLS" tls "$label" ;;
                vmess)  vmess_link  "$tr" "$path" "$PORT_TLS" tls "$label" ;;
                trojan) trojan_link "$tr" "$path" "$PORT_TLS" tls "$label" ;;
            esac
            echo
        fi
        if [[ "$TLS_MODE" != "1" ]]; then
            case "$proto" in
                vless)  vless_link  "$tr" "$path" "$PORT_NONTLS" none "$label" ;;
                vmess)  vmess_link  "$tr" "$path" "$PORT_NONTLS" none "$label" ;;
                trojan) trojan_link "$tr" "$path" "$PORT_NONTLS" none "$label" ;;
            esac
            echo
        fi
    done < <(route_table)
}

case "$MODE" in
    --raw)  emit_raw ;;
    --json)
        printf '{"user":"%s","uuid":"%s","exp":"%s","proto":"%s","host":"%s","port_tls":"%s","port_nontls":"%s","sni":"%s","ssh_path":"%s","expired":%s}\n' \
            "$U" "$UUID" "$exp_h" "$PROTOS" "$DOMAIN" "$PORT_TLS" "$PORT_NONTLS" "$SNI" "$SSH_WS_PATH" \
            "$([[ "$expired_note" == " (EXPIRED)" ]] && echo true || echo false)"
        ;;
    *)
        echo "============================================================"
        echo " AKUN      : $U$expired_note"
        echo " Expired   : $exp_h"
        echo " Protokol  : $PROTOS"
        echo " Domain    : $DOMAIN"
        echo " SNI/Host  : $SNI$([[ -n "$BUG_HOST" ]] && echo "  (bug host)")"
        echo "============================================================"
        echo
        if [[ "$TLS_MODE" != "2" ]]; then
            echo "### TLS / SNI / WC (port $PORT_TLS) ###"
            echo
            emit_all tls "$PORT_TLS" TLS
        fi
        if [[ "$TLS_MODE" != "1" ]]; then
            echo "### NON-TLS (port $PORT_NONTLS) ###"
            echo
            emit_all none "$PORT_NONTLS" NONTLS
        fi
        echo "### SSH ###"
        echo " Host      : $DOMAIN"
        echo " Port      : $PORT_TLS  (lewat WS path $SSH_WS_PATH)  /  $PORT_NONTLS (non-TLS)"
        echo " User      : $U"
        echo " Password  : $PASS"
        echo
        ;;
esac
