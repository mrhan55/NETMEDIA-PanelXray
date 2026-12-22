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
WITH_SPEC=0
DETAIL=0
PROTO_FILTER=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --raw)  MODE="raw" ;;
        --json) MODE="json" ;;
        --detail) DETAIL=1 ;;
        --spec) WITH_SPEC=1 ;;
        --spec-brief) WITH_SPEC=2 ;;
        --bug)  BUG_ID="${2:-}"; BUG_EXPLICIT=1; shift ;;
        --proto) PROTO_FILTER="${2:-}"; shift ;;
        *)      ;;
    esac
    shift
done
[[ -z "$USER_NAME" ]] && { msg_err "Pemakaian: gen-links.sh USER [--raw|--json] [--bug ID]"; exit 1; }

LINE="$(user_get "$USER_NAME")"
[[ -z "$LINE" ]] && { msg_err "User '$USER_NAME' tidak ada."; exit 1; }
IFS='|' read -r U UUID PASS EXP PROTOS <<< "$LINE"

# PROTOS bisa berisi daftar Xray (vless,vmess,trojan) atau "all" (semua akses).
[[ "$PROTOS" == "all" ]] && PROTOS="vless,vmess,trojan"
proto_allowed() {  # proto_allowed PROTO -> 0 jika akun berhak atas PROTO
    local p="$1"
    [[ "$PROTOS" == "all" ]] && return 0
    [[ ",$PROTOS," == *",$p,"* ]] && return 0
    [[ "$PROTOS" == *"$p"* ]] && return 0
    return 1
}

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
                "$( [[ "$sec" == "none" ]] && echo "${label}-nTLS-${U}" || echo "${label}-${U}" )" "$addr" "$port" "$UUID" "$net" "$type_field" "$hosthdr" "$path" "$tls_field" "$sni_field" "$alpn_field" "$FP" "$insecure_field")
            printf 'vmess://%s\n' "$(printf '%s' "$j" | b64)"
            ;;
    esac
}

# ---------- Spek manual per-mode (untuk bikin config sendiri) ----------
# Diturunkan dari route_table + params_for, jadi path/serviceName selalu sama
# dengan yang dipakai Xray di server.
port_alt_tls()  { echo "$(get_env PORT_ALT_TLS '8443' | tr ' ' ',')"; }
port_alt_ntls() { echo "$(get_env PORT_ALT_NTLS '2086 8080 8880' | tr ' ' ',')"; }

port_alt_without() {  # port_alt_without LIST PORT -> LIST tanpa PORT
    local list="$1" skip="$2" out="" p
    for p in ${list//,/ }; do
        [[ "$p" == "$skip" ]] && continue
        out+="${out:+, }$p"
    done
    echo "$out"
}

net_desc() {  # net_desc NET -> keterangan singkat
    case "$1" in
        ws)          echo "WebSocket" ;;
        httpupgrade) echo "HTTPUpgrade" ;;
        xhttp)       echo "XHTTP" ;;
        grpc)        echo "gRPC" ;;
        *)           echo "$1" ;;
    esac
}

spec_block() {  # spec_block PROTO NET ROUTE_PATH SEC
    local proto="$1" tr="$2" path="$3" sec="$4"
    local addr sni hosthdr alpn insec bpath port tlsval pathlabel
    IFS='|' read -r addr sni hosthdr alpn insec bpath <<< "$(params_for "$sec")"
    [[ -n "$bpath" && "$bpath" != "-" ]] && path="$bpath"
    case "$tr" in
        grpc) alpn="h2" ;;
        *)    alpn="${alpn:-http/1.1}" ;;
    esac
    port="$PORT_TLS"; tlsval="true"
    if [[ "$sec" == "none" ]]; then port="$PORT_NONTLS"; tlsval="false"; fi

    echo "------------------------------------------------------------"
    printf ' MODE        : %s  [%s]\n' "$(route_label "$proto" "$tr" "$sec")" "$(net_desc "$tr")"
    printf ' Protocol    : %s\n' "$(echo "$proto" | tr '[:lower:]' '[:upper:]')"
    printf ' Network     : %s\n' "$tr"
    case "$tr" in
        grpc) pathlabel="serviceName" ;;
        *)    pathlabel="path" ;;
    esac
    printf ' %-11s : %s\n' "$pathlabel" "$path"
    printf ' Address     : %s\n' "$addr"
    printf ' Port        : %s  (TLS: %s)\n' "$port" "$tlsval"
    if [[ "$sec" == "tls" ]]; then
        printf ' Alternatif  : %s  (sudah dibuka di server)\n' "$(port_alt_without "$(port_alt_tls)" "$port")"
    else
        printf ' Alternatif  : %s  (sudah dibuka di server)\n' "$(port_alt_without "$(port_alt_ntls)" "$port")"
    fi
    printf ' TLS         : %s\n' "$tlsval"
    if [[ "$sec" != "none" ]]; then
        printf ' SNI         : %s\n' "${sni:-$addr}"
    else
        printf ' SNI         : - (tidak dipakai saat non-TLS)\n'
    fi
    [[ "$tr" != "grpc" ]] && printf ' Host header : %s\n' "$hosthdr"
    printf ' ALPN        : %s\n' "$alpn"
    printf ' allowInsecure: %s\n' "$([[ "$insec" == "1" ]] && echo true || echo false)"
    printf ' Fingerprint : %s\n' "$FP"
    if [[ "$tr" == "grpc" ]]; then
        printf ' Mode gRPC   : gun\n'
    fi
    echo
}

emit_spec_brief() {  # versi ringkas untuk bot Telegram (batas 4096 char)
    local skip_aktif="${1:-0}"
    # --proto ssh: cukup blok SSH (tanpa spec Xray)
    if [[ "$PROTO_FILTER" == "ssh" ]]; then
        ssh_block
        return 0
    fi
    echo "=====-XRAY&SSH by NETMEDIA======="
    echo "Remarks : $U"
    echo "Domain  : $DOMAIN"
    echo "Uuid/Id : $UUID"
    echo "Quota   : $exp_h"
    echo "================================="
    echo "Port TLS   : $PORT_TLS   (alternatif: $(port_alt_without "$(port_alt_tls)" "$PORT_TLS"))"
    echo "Port nonTLS: $PORT_NONTLS   (alternatif: $(port_alt_without "$(port_alt_ntls)" "$PORT_NONTLS"))"
    echo "================================="
    echo "network: ws/httpupgrade/grpc"
    echo "---------------------------------"
    echo "path Websocket, HTTPUpgrade & gRPC serviceName:"
    local proto tr path iport label n=0 ws hu gr pname
    for proto in ${PROTOS//,/ }; do
        [[ -n "$PROTO_FILTER" && "$PROTO_FILTER" != "$proto" ]] && continue
        ws=""; hu=""; gr=""
        while IFS='|' read -r p tr path iport label; do
            [[ "$p" == "$proto" ]] || continue
            case "$tr" in
                ws)          [[ -z "$ws" ]] && ws="$path" ;;
                httpupgrade) [[ -z "$hu" ]] && hu="$path" ;;
                grpc)        [[ -z "$gr" ]] && gr="$path" ;;
            esac
        done < <(route_table)
        n=$((n+1))
        pname="$(echo "$proto" | tr '[:lower:]' '[:upper:]')"
        printf ' %s.) %s WS: %s\t| HU: %s\t| gRPC: %s\n' \
            "$(printf "\\$(printf '%03o' $((96+n)))")" "$pname" "${ws:--}" "${hu:--}" "${gr:--}"
    done
    echo "================================="
    echo "alpn:"
    echo " a.) WS/HU: http/1.1"
    echo " b.) GRPC : h2"
    echo "================================="
    echo "tls:"
    echo " a.) WS/HU: true (tls), false (nontls)"
    echo " b.) GRPC : true"
    echo "================================="
    echo "allowInsecure: false   fingerprint: $FP"
    echo "================================="
    if [[ "$skip_aktif" != "1" ]]; then
    echo "MODE AKTIF (server ini):"
    local sec addr sni hosthdr alpn insec bpath rpath port tlsval
    for proto in ${PROTOS//,/ }; do
        [[ -n "$PROTO_FILTER" && "$PROTO_FILTER" != "$proto" ]] && continue
        echo "----- $(echo "$proto" | tr '[:lower:]' '[:upper:]') -----"
        while IFS='|' read -r p tr path iport label; do
            [[ "$p" == "$proto" ]] || continue
            net_allowed "$tr" || continue
            for sec in tls none; do
                sec_allowed "$sec" || continue
                IFS='|' read -r addr sni hosthdr alpn insec bpath <<< "$(params_for "$sec")"
                rpath="$path"
                [[ -n "$bpath" && "$bpath" != "-" ]] && rpath="$bpath"
                case "$tr" in
                    grpc) alpn="h2" ;;
                    *)    alpn="${alpn:-http/1.1}" ;;
                esac
                port="$PORT_TLS"; tlsval="true"
                [[ "$sec" == "none" ]] && { port="$PORT_NONTLS"; tlsval="false"; }
                printf '%s | :%s | %s %s | host %s | sni %s | alpn %s | tls %s | insec %s\n' \
                    "$(route_label "$proto" "$tr" "$sec")" "$port" \
                    "$([[ "$tr" == "grpc" ]] && echo svc || echo path)" "$rpath" \
                    "$hosthdr" "${sni:--}" "$alpn" "$tlsval" \
                    "$([[ "$insec" == "1" ]] && echo true || echo false)"
            done
        done < <(route_table)
    done
    fi
    if [[ "$skip_aktif" != "1" ]]; then
    echo "================================="
    ssh_block
    fi
    echo "================================="
    case "$TLS_MODE" in
        1) echo "Catatan: non-TLS tidak aktif di server ini (TLS_MODE=1)." ;;
        2) echo "Catatan: TLS tidak aktif di server ini (TLS_MODE=2), jadi hanya mode non-TLS yang muncul." ;;
        *) echo "Catatan: TLS dan non-TLS dua-duanya aktif." ;;
    esac
    echo "Port alternatif hanya jalan kalau port itu dibuka/di-proxy. Path harus persis."
}

emit_spec_all() {  # emit_spec_all -> spek semua mode yang aktif
    echo "============================================================"
    echo " SPESIFIKASI MANUAL CONFIG (tanpa bug / config polos)"
    echo " Domain   : $DOMAIN"
    echo " Akun     : $U   (UUID/ID: $UUID)"
    echo " Port TLS : $PORT_TLS      Port nonTLS: $PORT_NONTLS"
    echo " Alpn     : WS/HU = http/1.1 , gRPC = h2"
    echo "============================================================"
    echo
    local proto tr path iport label
    while IFS='|' read -r proto tr path iport label; do
        [[ -z "$proto" ]] && continue
        proto_allowed "$proto" || continue
        net_allowed "$tr" || continue
        sec_allowed tls  && spec_block "$proto" "$tr" "$path" tls
        sec_allowed none && spec_block "$proto" "$tr" "$path" none
    done < <(route_table)
    echo "============================================================"
    echo " Catatan:"
    echo "  - Port alternatif hanya jalan kalau port itu memang dibuka"
    echo "    (nginx listen / Cloudflare proxy), bukan otomatis aktif."
    echo "  - WS & HTTPUpgrade pakai http/1.1, gRPC wajib h2."
    echo "  - TLS true = pakai tls, false = tanpa tls (non-TLS)."
    echo "  - Path harus persis sama, huruf besar/kecil berpengaruh."
    echo "============================================================"
}

route_label() {  # route_label PROTO NET SEC -> label rute
    local proto="$1" tr="$2" sec="$3" tag
    case "$tr" in
        ws)          tag="WS" ;;
        httpupgrade) tag="HTTPUpgrade" ;;
        xhttp)       tag="XHTTP" ;;
        grpc)        tag="gRPC" ;;
        *)           tag="$tr" ;;
    esac
    local s=""; [[ "$sec" == "none" ]] && s="-nTLS"
    echo "$(echo "$proto" | tr '[:lower:]' '[:upper:]')-${tag}${s}"
}

# ---------- Iterasi ----------
ssh_block() {  # blok SSH (dipakai mode penuh dan --spec-brief)
    echo "----- [SSH] -----"
    echo " Host       : $DOMAIN"
    echo " Port WS    : $PORT_TLS (lewat WS path $SSH_WS_PATH)"
    echo " Port nonTLS: $PORT_NONTLS (langsung, tanpa WS)"
    echo " User       : $U"
    echo " Password   : $PASS"
}

emit_sec() {  # emit_sec tls|none [show_head]
    local sec="$1" show_head="${2:-1}"
    sec_allowed "$sec" || return 0
    local hdr="### TLS / port $PORT_TLS ###"
    [[ "$sec" == "none" ]] && hdr="### NON-TLS / port $PORT_NONTLS ###"
    [[ -n "$BUG_TYPE" ]] && hdr="${hdr}  [bug ${BUG_TYPE}: $(bug_placement "$BUG_TYPE")]"
    local any=0 proto tr path iport
    while IFS='|' read -r proto tr path iport label; do
        [[ -z "$proto" ]] && continue
        proto_allowed "$proto" || continue
        [[ -n "$PROTO_FILTER" && "$PROTO_FILTER" != "$proto" ]] && continue
        net_allowed "$tr" || continue
        (( any == 0 )) && { (( show_head == 1 )) && { echo "$hdr"; echo; }; }
        local ln; ln="$(build_one "$proto" "$tr" "$path" "$iport" "$sec")"
        if (( show_head == 1 )); then
            echo "----- [${label}$( [[ "$sec" == none ]] && echo ' / non-TLS' )] -----"
            echo "$ln"; echo
        else
            echo "$ln"
        fi
        any=1
    done < <(route_table)
    return 0
}

# ---------- Detail: template generate akun (Xray + SSH) ----------
detail_links() {  # detail_links: #LABEL-user / link / garis, persis template
    local proto tr path iport label sec ln
    for sec in tls none; do
        sec_allowed "$sec" || continue
        while IFS='|' read -r proto tr path iport label; do
            [[ -z "$proto" ]] && continue
            proto_allowed "$proto" || continue
            net_allowed "$tr" || continue
            ln="$(build_one "$proto" "$tr" "$path" "$iport" "$sec")"
            [[ -z "$ln" ]] && continue
            echo "#$(route_label "$proto" "$tr" "$sec")-${U}"
            echo "$ln"
            echo "================================="
        done < <(route_table)
    done
    ssh_block
}

# ---------- Ringkasan JSON per-mode ----------
json_routes() {
    local first=1 proto tr path iport label sec addr sni hosthdr alpn insec bpath
    local rpath port tlsval
    while IFS='|' read -r proto tr path iport label; do
        [[ -z "$proto" ]] && continue
        proto_allowed "$proto" || continue
        net_allowed "$tr" || continue
        for sec in tls none; do
            sec_allowed "$sec" || continue
            IFS='|' read -r addr sni hosthdr alpn insec bpath <<< "$(params_for "$sec")"
            rpath="$path"
            [[ -n "$bpath" && "$bpath" != "-" ]] && rpath="$bpath"
            case "$tr" in
                grpc) alpn="h2" ;;
                *)    alpn="${alpn:-http/1.1}" ;;
            esac
            port="$PORT_TLS"; tlsval="true"
            [[ "$sec" == "none" ]] && { port="$PORT_NONTLS"; tlsval="false"; }
            (( first )) || printf ','
            first=0
            printf '{"mode":"%s","proto":"%s","net":"%s","path":"%s","port":"%s","tls":%s,"sni":"%s","host":"%s","alpn":"%s","allowInsecure":%s,"fingerprint":"%s"}' \
                "$(route_label "$proto" "$tr" "$sec")" "$proto" "$tr" "$(json_esc "$rpath")" "$port" "$tlsval" \
                "$(json_esc "${sni:-$addr}")" "$(json_esc "$hosthdr")" "$(json_esc "$alpn")" \
                "$([[ "$insec" == "1" ]] && echo true || echo false)" "$(json_esc "$FP")"
        done
    done < <(route_table)
}

case "$MODE" in
    raw)
        if (( WITH_SPEC == 1 )); then
            emit_spec_all
        elif (( WITH_SPEC == 2 )); then
            emit_spec_brief
        elif (( DETAIL )); then
            emit_spec_brief 1
            echo
            detail_links
        else
            if [[ "$PROTO_FILTER" == "ssh" ]]; then
                ssh_block
            else
                emit_sec tls 0
                emit_sec none 0
                if (( DETAIL )); then echo; ssh_block; fi
            fi
        fi
        ;;
    json)
        printf '{"user":"%s","uuid":"%s","exp":"%s","proto":"%s","domain":"%s","port_tls":"%s","port_nontls":"%s","tls_mode":"%s","ssh_path":"%s","bug_id":"%s","bug_label":"%s","bug_type":"%s","bug_nets":"%s","expired":%s,"routes":[' \
            "$U" "$UUID" "$exp_h" "$PROTOS" "$DOMAIN" "$PORT_TLS" "$PORT_NONTLS" "$TLS_MODE" "$SSH_WS_PATH" \
            "$BUG_ID" "$BUG_LABEL" "$BUG_TYPE" "$BUG_NETS" \
            "$([[ "$expired_note" == " (EXPIRED)" ]] && echo true || echo false)"
        json_routes
        printf ']}\n'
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
        if (( WITH_SPEC )) || [[ -z "$BUGLINE" ]]; then
            echo
            emit_spec_all
            echo
        fi
        echo "### SSH ###"
        ssh_block
        echo
        ;;
esac
