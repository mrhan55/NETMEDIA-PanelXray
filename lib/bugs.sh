#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/bugs.sh
#  Registry "bug" (bug host / SNI / WS / WC) + CRUD.
#
#  Format bugs.db (11 field):
#    id|label|type|host|addr|sni|alpn|insecure|path|nets|note
#
#  ------------------------------------------------------------
#  MODEL YANG BENAR (koreksi dari Kakak):
#
#  TLS / non-TLS  = hanya PORT + security schema. Itu bukan tipe bug.
#  ws / httpupgrade / grpc = NETWORK TYPE (transport Xray). Juga bukan tipe bug.
#
#  TIPE BUG = DI MANA HOST BUG DITEMPEL di config klien:
#
#   sni  -> ditempel di field `sni` / `serverName` (lapisan TLS).
#           Host bug menggantikan nama domain di SNI; address tetap
#           server kita. ISP membaca SNI = host bug.
#           Hanya bermakna kalau security = TLS.
#
#   ws   -> ditempel di header `Host` (lapisan HTTP), address = host bug.
#           Jalan di network WS dan HTTPUpgrade (dua-duanya punya Host).
#           Bisa TLS maupun non-TLS; yang menentukan hanya port+security.
#
#   wc   -> wildcard: ditempel di `Host` DAN `SNI` sekaligus, address = host
#           bug di belakang edge/CDN. Umumnya TLS :443 karena lewat CDN.
#           Jalan di WS / HTTPUpgrade.
#
#  Jadi tipe bug hanya mengatur: (a) field mana yang dioverride,
#  (b) network type apa yang valid, (c) apakah TLS diwajibkan.
#  Port dan security tetap urusan panel (PORT_TLS / PORT_NONTLS / TLS_MODE).
#  ------------------------------------------------------------
# ============================================================

BUG_DB="${BUG_DB:-$PANEL_DIR/bugs.db}"

bugs_init() {
    mkdir -p "$PANEL_DIR"
    [[ -f "$BUG_DB" ]] || : > "$BUG_DB"
    chmod 600 "$BUG_DB" 2>/dev/null || true
}

bug_next_id() {
    local max=0 id
    while IFS='|' read -r id _; do
        [[ "$id" =~ ^[0-9]+$ ]] && (( id > max )) && max="$id"
    done < "$BUG_DB"
    echo $(( max + 1 ))
}

# bug_add LABEL TYPE HOST [ADDR] [SNI] [ALPN] [INSECURE] [PATH] [NETS] [NOTE]
bug_add() {
    local label="$1" type="$2" host="$3"
    local addr="${4:--}" sni="${5:--}" alpn="${6:--}" insec="${7:-0}"
    local path="${8:--}" nets="${9:-}" note="${10:--}"
    [[ -z "$nets" ]] && nets="$(bug_default_nets "$type")"
    bugs_init
    local id; id="$(bug_next_id)"
    echo "${id}|${label}|${type}|${host}|${addr}|${sni}|${alpn}|${insec}|${path}|${nets}|${note}" >> "$BUG_DB"
    echo "$id"
}

bug_get() {  # bug_get ID -> baris (kosong jika tidak ada)
    [[ -f "$BUG_DB" ]] || return 0
    awk -F'|' -v id="${1:-}" '$1==id{print; exit}' "$BUG_DB"
}

bug_del() {  # bug_del ID
    [[ -f "$BUG_DB" ]] || return 0
    local tmp; tmp="$(mktemp "${TMPDIR:-/tmp}/.bug.XXXXXX")"
    awk -F'|' -v id="$1" '$1!=id' "$BUG_DB" > "$tmp" && cat "$tmp" > "$BUG_DB"
    rm -f "$tmp"
    [[ "$(bug_active)" == "$1" ]] && set_env BUG_ACTIVE ""
    return 0
}

bug_count() { [[ -f "$BUG_DB" ]] && grep -c . "$BUG_DB" || echo 0; }

# Normalisasi tipe: 1/sni -> sni, 2/ws -> ws, 3/wc -> wc
bug_type_norm() {
    case "${1,,}" in
        1|sni) echo sni ;;
        2|ws)  echo ws ;;
        3|wc|wildcard) echo wc ;;
        *)     echo "" ;;
    esac
}

bug_type_desc() {
    case "$1" in
        sni) echo "SNI (di field sni/serverName)" ;;
        ws)  echo "WS (di header Host)" ;;
        wc)  echo "WC (wildcard: Host+SNI)" ;;
        *)   echo "?" ;;
    esac
}

# Field config mana yang dioverride tipe ini
bug_placement() {
    case "$1" in
        sni) echo "sni" ;;
        ws)  echo "host" ;;
        wc)  echo "host+sni" ;;
        *)   echo "-" ;;
    esac
}

# Network type yang valid untuk tipe bug
bug_default_nets() {
    case "$1" in
        sni) echo "ws,httpupgrade,xhttp,grpc" ;;
        ws)  echo "ws,httpupgrade,xhttp" ;;
        wc)  echo "ws,httpupgrade,xhttp" ;;
        *)   echo "ws" ;;
    esac
}

# Apakah tipe bug ini mendukung network tertentu
bug_supports_net() {  # bug_supports_net TYPE NETS NET
    local type="$1" nets="$2" net="$3"
    [[ -z "$nets" || "$nets" == "-" ]] && nets="$(bug_default_nets "$type")"
    [[ ",${nets}," == *",${net},"* ]]
}

# Apakah tipe bug ini butuh TLS (1) atau boleh dua-duanya (kosong)
bug_needs_tls() {
    case "$1" in
        sni|wc) echo 1 ;;
        *)      echo "" ;;
    esac
}

# Pecah baris bug jadi variabel (B_ID B_LABEL B_TYPE B_HOST B_ADDR B_SNI B_ALPN B_INSEC B_PATH B_NETS B_NOTE)
bug_split() {  # bug_split LINE
    local line="$1"
    IFS='|' read -r B_ID B_LABEL B_TYPE B_HOST B_ADDR B_SNI B_ALPN B_INSEC B_PATH B_NETS B_NOTE <<< "$line" || true
    # kompatibilitas baris lama (10 field): field ke-10 adalah note, nets kosong
    if [[ "${B_NETS:-}" == "" && "${B_NOTE:-}" != "" ]]; then
        B_NOTE="$B_NETS"; B_NETS=""
    fi
    [[ -z "${B_NETS:-}" || "$B_NETS" == "-" ]] && B_NETS="$(bug_default_nets "${B_TYPE:-}")"
    [[ -z "${B_INSEC:-}" || "$B_INSEC" == "-" ]] && B_INSEC="0"
    return 0
}

bug_active() { get_env BUG_ACTIVE ''; }
bug_set_active() { set_env BUG_ACTIVE "${1:-}"; }

# Migrasi BUG_HOST lama (v1) menjadi entry bug bertipe sni.
bug_migrate() {
    bugs_init
    local old; old="$(get_env BUG_HOST '')"
    [[ -z "$old" ]] && return 0
    [[ "$(bug_count)" != "0" ]] && return 0
    local id
    id="$(bug_add "bug-host lama" sni "$old" "" "$old" "" 1 "" "" "dimigrasi dari BUG_HOST")"
    bug_set_active "$id"
    log "BUG_HOST lama dimigrasi ke bugs.db id=$id"
    echo "$id"
}

# Parameter efektif untuk satu bug + satu security mode.
#   cetak "ADDR|SNI|HOST_HEADER|ALPN|INSECURE|PATH"
# Security hanya mempengaruhi sni/alpn/insecure (kalau non-TLS: sni kosong).
bug_params_sec() {  # bug_params_sec LINE SEC
    local line="$1" sec="$2"
    bug_split "$line"
    local domain; domain="$(get_env DOMAIN xray.local)"
    local addr sni hosthdr alpn insec path
    hosthdr="$domain"; addr="$domain"; sni=""; alpn=""; insec="0"; path=""
    [[ "$B_ALPN" != "-" && -n "$B_ALPN" ]] && alpn="$B_ALPN" || alpn="http/1.1"
    [[ "$B_INSEC" == "1" ]] && insec="1"
    [[ "$B_PATH" != "-" ]] && path="$B_PATH"

    case "$B_TYPE" in
        sni)
            # SNI bug: address tetap server kita, SNI = host bug
            addr="$domain"
            sni="$B_HOST"
            [[ "$B_SNI" != "-" && -n "$B_SNI" ]] && sni="$B_SNI"
            [[ "$B_ADDR" != "-" && -n "$B_ADDR" ]] && addr="$B_ADDR"
            hosthdr="$domain"
            ;;
        ws)
            # WS bug: address + Host = host bug, tidak pakai SNI
            addr="$B_HOST"; hosthdr="$B_HOST"; sni=""
            [[ "$B_ADDR" != "-" && -n "$B_ADDR" ]] && addr="$B_ADDR"
            ;;
        wc)
            # WC wildcard: address + Host + SNI = host bug
            addr="$B_HOST"; hosthdr="$B_HOST"; sni="$B_HOST"
            [[ "$B_ADDR" != "-" && -n "$B_ADDR" ]] && addr="$B_ADDR"
            [[ "$B_SNI" != "-" && -n "$B_SNI" ]] && sni="$B_SNI"
            ;;
        *)
            addr="$domain"; hosthdr="$domain"
            ;;
    esac

    if [[ "$sec" != "tls" ]]; then
        sni=""; alpn=""; insec="0"
    elif [[ -z "$sni" ]]; then
        # TLS tapi bug hanya mengatur Host: SNI tetap domain panel agar handshake valid
        sni="$domain"
    fi
    echo "${addr}|${sni}|${hosthdr}|${alpn}|${insec}|${path}"
}

bug_table() {  # tabel rapi untuk menu
    if [[ "$(bug_count)" == "0" ]]; then echo "  (belum ada bug terdaftar)"; return; fi
    local active; active="$(bug_active)"
    printf "  %-3s %-3s %-9s %-16s %-22s %-22s %s\n" "ID" "AKT" "TIPE" "LABEL" "HOST" "ADDR" "NETWORK"
    local id label type host addr sni alpn insec path nets note mark
    while IFS='|' read -r id label type host addr sni alpn insec path nets note; do
        [[ -z "$id" ]] && continue
        # baris lama (10 field): nets berisi note
        if [[ -z "$note" ]]; then note="$nets"; nets=""; fi
        [[ -z "$nets" || "$nets" == "-" ]] && nets="$(bug_default_nets "$type")"
        mark="-"; [[ "$id" == "$active" ]] && mark="*"
        printf "  %-3s %-3s %-9s %-16s %-22s %-22s %s\n" \
            "$id" "$mark" "$type" "$label" "$host" "${addr:--}" "$nets"
    done < "$BUG_DB"
}
