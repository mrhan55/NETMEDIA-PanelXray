#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/gen-links.sh
#  Cetak config klien untuk 1 user, mengikuti bug aktif.
#
#  Pemakaian:
#    gen-links.sh USER                 # tampilan lengkap (menu)
#    gen-links.sh USER --raw           # hanya link (bot)
#    gen-links.sh USER --json          # ringkasan JSON
#    gen-links.sh USER --bug 2 --raw   # paksa bug id 2
#
#  Tipe bug menentukan FIELD yang dioverride + network yang valid,
#  bukan port. Port/security mengikuti TLS_MODE panel:
#    sni -> sni=host bug (wajib TLS)
#    ws  -> Host=host bug (TLS maupun non-TLS)
#    wc  -> Host+SNI=host bug lewat CDN (wajib TLS)
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$SCRIPT_DIR/lib/common.sh"

USER_NAME="${1:-}"
shift || true
MODE="full"
BUG_ID=""
BUG_EXPLICIT=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --raw)  MODE="raw" ;;
        --json) MODE="json" ;;
        --bug)  BUG_ID="${2:-}"; BUG_EXPLICIT=1; shift ;;
        *)      ;;
    esac
    shift
done
[[ -z "$USER_NAME" ]] && { msg_err "Pemakaian: gen-links.sh USER [--raw|--json] [--bug ID]"; exit 1; }

LINE="$(user_get "$USER_NAME")"
[[ -z "$LINE" ]] && { msg_err "User '$USER_NAME' tidak ada."; exit 1; }
IFS='|' read -r U UUID PASS EXP PROTOS <<< "$LINE"

DOMAIN="$(get_env DOMAIN xray.local)"
PORT_TLS="$(get_env PORT_TLS 443)"
PORT_NONTLS="$(get_env PORT_NONTLS 80)"
TLS_MODE="$(get_env TLS_MODE 3)"
SSH_WS_PATH="$(get_env SSH_WS_PATH /ssh)"
FP="$(get_env FINGERPRINT chrome)"

# ---------- Bug efektif ----------
[[ -z "$BUG_ID" ]] && BUG_ID="$(bug_active 2>/dev/null || true)"
BUG_LABEL=""; BUG_TYPE=""; BUG_NETS=""; BUG_NEEDS_TLS=""
# parameter default (tanpa bug)
P_TLS="$(printf '%s|%s|%s|%s|%s|' "$DOMAIN" "$DOMAIN" "$DOMAIN" "http/1.1" "0")"
P_NONE="$(printf '%s|%s|%s|%s|%s|' "$DOMAIN" "" "$DOMAIN" "" "0")"
BUGLINE=""
if [[ -n "$BUG_ID" ]]; then
    BUGLINE="$(bug_get "$BUG_ID" 2>/dev/null || true)"
    if [[ -n "$BUGLINE" ]]; then
        bug_split "$BUGLINE"
        BUG_LABEL="$B_LABEL"; BUG_TYPE="$B_TYPE"; BUG_NETS="$B_NETS"
        BUG_NEEDS_TLS="$(bug_needs_tls "$B_TYPE")"
        P_TLS="$(bug_params_sec "$BUGLINE" tls)"
        P_NONE="$(bug_params_sec "$BUGLINE" none)"
    else
        [[ "$BUG_EXPLICIT" == "1" ]] && { msg_err "Bug #$BUG_ID tidak ditemukan."; exit 1; }
        BUG_ID=""
    fi
fi

exp_h="$(fmt_exp "$EXP")"
expired_note=""
is_expired "$EXP" && expired_note=" (EXPIRED)"

# Apakah security mode tertentu dipakai
sec_allowed() {  # sec_allowed tls|none
    local sec="$1"
    if [[ -n "$BUG_NEEDS_TLS" && "$sec" != "tls" ]]; then return 1; fi
    case "$TLS_MODE" in
        1) [[ "$sec" == "tls" ]] ;;
        2) [[ "$sec" == "none" ]] ;;
        *) return 0 ;;
    esac
}

# Apakah network type didukung bug aktif
net_allowed() {  # net_allowed ws|httpupgrade|grpc
    local net="$1"
    [[ -z "$BUG_TYPE" ]] && return 0
    bug_supports_net "$BUG_TYPE" "$BUG_NETS" "$net"
}

# Ambil parameter sesuai security: cetak "ADDR|SNI|HOST|ALPN|INSEC|PATH"
params_for() {  # params_for tls|none
    if [[ -n "$BUGLINE" ]]; then
        if [[ "$1" == "tls" ]]; then echo "$P_TLS"; else echo "$P_NONE"; fi
    else
        if [[ "$1" == "tls" ]]; then echo "$DOMAIN|$DOMAIN|$DOMAIN|http/1.1|0|"
        else echo "$DOMAIN||$DOMAIN||0|"; fi
    fi
}

# ---------- Link builders ----------
sec_q() {  # sec_q SECURITY SNI ALPN INSEC
    local sec="$1" sni="$2" alpn="$3" insec="$4" q="security=${sec}&fp=${FP}"
    if [[ "$sec" == "tls" ]]; then
        q="${q}&sni=$(urlenc "$sni")&alpn=$(urlenc "$alpn")"
        [[ "$insec" == "1" ]] && q="${q}&allowInsecure=1"
    fi
    echo "$q"
}

build_one() {  # build_one PROTO NET ROUTE_PATH IPORT SEC
    local proto="$1" tr="$2" path="$3" iport="$4" sec="$5"
    local addr sni hosthdr alpn insec bpath q label
    IFS='|' read -r addr sni hosthdr alpn insec bpath <<< "$(params_for "$sec")"
    [[ -n "$bpath" && "$bpath" != "-" ]] && path="$bpath"
    alpn="${alpn:-http/1.1}"
    label="$(route_label "$proto" "$tr" "$sec")"
    q="$(sec_q "$sec" "$sni" "$alpn" "$insec")&type=${tr}"
    case "$tr" in
        grpc)
            q="${q}&serviceName=${path}&mode=gun"
            ;;
        *)
            q="${q}&host=$(urlenc "$hosthdr")&path=$(urlenc "$path")"
            ;;
    esac
    local port; port="$PORT_TLS"; [[ "$sec" == "none" ]] && port="$PORT_NONTLS"

    case "$proto" in
        vless)
            printf 'vless://%s@%s:%s?%s#%s\n' "$UUID" "$addr" "$port" "$q" "$(urlenc "${label}-${U}")"
            ;;
        trojan)
            printf 'trojan://%s@%s:%s?%s#%s\n' "$UUID" "$addr" "$port" "$q" "$(urlenc "${label}-${U}")"
            ;;
        vmess)
            local net="$tr" type_field="none" tls_field="none" sni_field="" alpn_field="" insecure_field="false"
            [[ "$tr" == "grpc" ]] && type_field="gun"
            if [[ "$sec" == "tls" ]]; then
                tls_field="tls"; sni_field="$sni"; alpn_field="$alpn"
                [[ "$insec" == "1" ]] && insecure_field="true"
            fi
            local j
            j=$(printf '{"v":"2","ps":"%s","add":"%s","port":"%s","id":"%s","aid":"0","scy":"auto","net":"%s","type":"%s","host":"%s","path":"%s","tls":"%s","sni":"%s","alpn":"%s","fp":"%s","allowInsecure":%s}' \
                "${label}-${U}" "$addr" "$port" "$UUID" "$net" "$type_field" "$hosthdr" "$path" "$tls_field" "$sni_field" "$alpn_field" "$FP" "$insecure_field")
            printf 'vmess://%s\n' "$(printf '%s' "$j" | b64)"
            ;;
    esac
}

route_label() {  # route_label PROTO NET SEC -> label rute
    local proto="$1" tr="$2" sec="$3" tag
    case "$tr" in
        ws)          tag="WS" ;;
        httpupgrade) tag="HTTPUpgrade" ;;
        grpc)        tag="gRPC" ;;
        *)           tag="$tr" ;;
    esac
    local s=""; [[ "$sec" == "none" ]] && s="-NT"
    echo "$(echo "$proto" | tr '[:lower:]' '[:upper:]')-${tag}${s}"
}

# ---------- Iterasi ----------
emit_sec() {  # emit_sec tls|none [show_head]
    local sec="$1" show_head="${2:-1}"
    sec_allowed "$sec" || return 0
    local hdr="### TLS / port $PORT_TLS ###"
    [[ "$sec" == "none" ]] && hdr="### NON-TLS / port $PORT_NONTLS ###"
    [[ -n "$BUG_TYPE" ]] && hdr="${hdr}  [bug ${BUG_TYPE}: $(bug_placement "$BUG_TYPE")]"
    local any=0 proto tr path iport
    while IFS='|' read -r proto tr path iport label; do
        [[ -z "$proto" ]] && continue
        [[ "$PROTOS" == *"$proto"* ]] || continue
        net_allowed "$tr" || continue
        (( any == 0 )) && { (( show_head == 1 )) && { echo "$hdr"; echo; }; }
        local ln; ln="$(build_one "$proto" "$tr" "$path" "$iport" "$sec")"
        if (( show_head == 1 )); then
            echo "[${label}$( [[ "$sec" == none ]] && echo ' / non-TLS' )]"
            echo "$ln"; echo
        else
            echo "$ln"
        fi
        any=1
    done < <(route_table)
    return 0
}

case "$MODE" in
    raw)
        emit_sec tls 0
        emit_sec none 0
        ;;
    json)
        printf '{"user":"%s","uuid":"%s","exp":"%s","proto":"%s","domain":"%s","port_tls":"%s","port_nontls":"%s","tls_mode":"%s","ssh_path":"%s","bug_id":"%s","bug_label":"%s","bug_type":"%s","bug_nets":"%s","expired":%s}\n' \
            "$U" "$UUID" "$exp_h" "$PROTOS" "$DOMAIN" "$PORT_TLS" "$PORT_NONTLS" "$TLS_MODE" "$SSH_WS_PATH" \
            "$BUG_ID" "$BUG_LABEL" "$BUG_TYPE" "$BUG_NETS" \
            "$([[ "$expired_note" == " (EXPIRED)" ]] && echo true || echo false)"
        ;;
    *)
        echo "============================================================"
        echo " AKUN      : $U$expired_note"
        echo " Expired   : $exp_h"
        echo " Protokol  : $PROTOS"
        echo " Domain    : $DOMAIN"
        echo " Bug aktif : ${BUG_LABEL:-tanpa bug}${BUG_TYPE:+ -- $(bug_type_desc "$BUG_TYPE")}"
        echo "             override: $( [[ -n "$BUG_TYPE" ]] && bug_placement "$BUG_TYPE" || echo '-' )   network: $( [[ -n "$BUG_TYPE" ]] && echo "$BUG_NETS" || echo 'semua' )"
        echo "============================================================"
        echo
        emit_sec tls 1
        emit_sec none 1
        echo "### SSH ###"
        echo " Host      : $DOMAIN"
        echo " Port      : $PORT_TLS (lewat WS path $SSH_WS_PATH)  /  $PORT_NONTLS (non-TLS)"
        echo " User      : $U"
        echo " Password  : $PASS"
        echo
        ;;
esac
