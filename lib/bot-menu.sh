#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray - lib/bot-menu.sh
#  Menu bot Telegram: Reply Keyboard, Command Menu, Inline Keyboard.
# ============================================================

# Hasil handler: CB_TEXT (HTML), CB_KB (JSON keyboard), CB_FILE
CB_TEXT=""; CB_KB=""; CB_FILE=""

html_escape() {  # html_escape TEXT -> aman untuk parse_mode=HTML
    local s="${1:-}"
    s="${s//&/&amp;}"
    s="${s//</&lt;}"
    s="${s//>/&gt;}"
    printf '%s' "$s"
}

# ---------- State wizard per admin (file kecil, aman restart bot) ----------
bstate_file() { printf '%s/bot_state_%s' "$RUN_DIR" "${ADMIN_CHAT:-0}"; }
bstate_set()   { printf '%s' "${1:-}" > "$(bstate_file)" 2>/dev/null || true; }
bstate_get()   { [[ -f "$(bstate_file)" ]] && cat "$(bstate_file)" 2>/dev/null || true; }
bstate_clear() { rm -f "$(bstate_file)" 2>/dev/null || true; }

# ---------- Builder inline keyboard (JSON) ----------
_KB_ROWS=()
kb_new() { _KB_ROWS=(); }
kb_btn() {  # kb_btn LABEL CALLBACK_DATA
    local l="${1//\"/\\\"}" d="${2//\"/\\\"}"
    printf '{"text":"%s","callback_data":"%s"}' "$l" "$d"
}
kb_row() {  # kb_row BUTTON_JSON [BUTTON_JSON ...]
    local r="" b
    for b in "$@"; do r+="${r:+,}$b"; done
    _KB_ROWS+=("[$r]")
}
kb_out() {
    local IFS=,
    printf '{"inline_keyboard":[%s]}' "${_KB_ROWS[*]}"
}

# ---------- Pustaka keyboard ----------
kb_bugs() {  # kb_bugs PREFIX BACK_CB  -> tombol tiap bug (label = host/URL) + polos + kembali
    local prefix="$1" back="$2" id name typ host bspec r label
    bugs_init
    kb_new
    r=""
    r+="$(kb_btn "0 · Tanpa bug" "${prefix}0"),"
    while IFS='|' read -r id name typ host _ _ _ _ _ bspec; do
        [[ -z "$id" ]] && continue
        # Bug tidak punya nama pasti: tampilkan host/URL-nya (+ tipe singkat).
        label="${host:-$name} [${typ}]"
        # Telegram membatasi 64 byte callback data; label boleh panjang, data pakai id.
        r+="$(kb_btn "$label" "${prefix}${id}"),"
    done < "$BUG_DB"
    r+="$(kb_btn "⬅️ Kembali" "$back")"
    IFS=, read -ra _PARTS <<< "$r"
    local row=() i=0
    for ((i=0; i<${#_PARTS[@]}; i+=2)); do
        row=("${_PARTS[i]}")
        (( i+1 < ${#_PARTS[@]} )) && row+=("${_PARTS[i+1]}")
        kb_row "${row[@]}"
    done
    kb_out
}

kb_users() {  # kb_users PREFIX PAGE NAV_CB BACK_CB [PER_PAGE]
    local prefix="$1" page="$2" nav="$3" back="$4" per="${5:-8}"
    local u exp pt total start end i=0 b r
    kb_new
    total="$(users_active | grep -c . || true)"
    start=$(( page * per )); end=$(( start + per ))
    r=""
    while IFS='|' read -r u _ _ exp pt; do
        [[ -z "$u" ]] && continue
        (( i < start )) && { i=$((i+1)); continue; }
        (( i >= end )) && break
        b="$(kb_btn "👤 $u" "${prefix}${u}")"
        if (( (i - start) % 2 == 0 )); then r="$b"; else r+=",$b"; kb_row "$r"; r=""; fi
        i=$((i+1))
    done < <(users_active)
    [[ -n "$r" ]] && kb_row "$r"
    if (( start > 0 )); then
        kb_row "$(kb_btn "⬅️ Halaman" "${nav}:$((page-1))")" "$(kb_btn "Kembali" "$back")"
    else
        kb_row "$(kb_btn "Kembali" "$back")"
    fi
    (( end < total )) && kb_row "$(kb_btn "Halaman ➡️" "${nav}:$((page+1))")"
    kb_out
}

# ---------- Teks menu ----------
bot_text_main() {
    printf '%s\n' "<b>NETMEDIA PanelXray</b>" "Pilih menu:"
}
reply_main() {
    # is_persistent=false: user bisa menyembunyikan menu dan membukanya lagi (ikon keyboard).
    printf '%s' '{"keyboard":[["👤 User","🐛 Generate"],["📊 Status","💾 Backup"],["📈 Trafik"]],"resize_keyboard":true,"is_persistent":false}'
}
bot_commands_json() {
    printf '%s' '{"commands":['
    printf '%s' '{"command":"start","description":"Menu utama"},'
    printf '%s' '{"command":"menu","description":"Menu utama"},'
    printf '%s' '{"command":"list","description":"Daftar user"},'
    printf '%s' '{"command":"add","description":"Tambah akun: /add USER PASS HARI"},'
    printf '%s' '{"command":"info","description":"Info akun: /info USER"},'
    printf '%s' '{"command":"del","description":"Hapus akun: /del USER"},'
    printf '%s' '{"command":"bug","description":"Kelola bug/addon"},'
    printf '%s' '{"command":"status","description":"Status layanan panel"},'
    printf '%s' '{"command":"traffic","description":"Trafik per user"},'
    printf '%s' '{"command":"backup","description":"Backup database"},'
    printf '%s' '{"command":"restart","description":"Restart layanan"},'
    printf '%s' '{"command":"help","description":"Bantuan"}'
    printf '%s' ']}'
}

kb_main() {
    kb_new
    kb_row "$(kb_btn "👤 User" "u")" "$(kb_btn "🐛 Generate akun" "g")"
    kb_row "$(kb_btn "📊 Status" "st")" "$(kb_btn "💾 Backup" "bk")"
    kb_row "$(kb_btn "📈 Trafik" "tr")"
    kb_out
}

# Ringkasan akun (dipakai semua tipe generate): Akun, Masa aktif, Kuota, Host, Subscription.
bot_acct_head() {  # bot_acct_head USER -> HTML
    local u="$1" line exp dom
    line="$(user_get "$u")"
    exp="$(printf '%s' "$line" | cut -d'|' -f4)"
    dom="$(get_env DOMAIN xray.local)"
    printf '<b>Akun</b>      : %s\n' "$(html_escape "$u")"
    printf '<b>Masa aktif</b>: %s\n' "$(html_escape "$(fmt_exp "$exp")")"
    printf '<b>Kuota/Dev</b>: %s\n' "$(html_escape "$(get_env DEVICE_LIMIT 'Tanpa batas')")"
    printf '<b>Host</b>      : %s\n' "$(html_escape "$dom")"
    if declare -F sub_enabled >/dev/null && sub_enabled; then
        printf '<b>Subscription</b>: %s\n' "$(html_escape "$(sub_url "$u")")"
    fi
}

bot_gen_links() {  # bot_gen_links USER BUGID [PROTO]  (0 = polos, kosong = aktif)
    local u="$1" bid="${2:-}" proto="${3:-}" args=() raw head
    if [[ "$bid" == "0" ]]; then
        args=(--bug "" --spec-brief)
    elif [[ -n "$bid" ]]; then
        args=(--bug "$bid")
    fi
    [[ -n "$proto" ]] && args+=(--proto "$proto")
    raw="$(bash "$CODE_DIR/lib/gen-links.sh" "$u" "${args[@]+"${args[@]}"}" --raw 2>/dev/null)"
    head="$(bot_acct_head "$u")"
    if [[ "$proto" == "ssh" ]]; then
        # Buang header "[SSH]" milik gen-links; kredensial SSH sudah ada di bawah.
        raw="$(printf '%s\n' "$raw" | grep -vE '^----- \[SSH\] -----$')"
    fi
    printf '%s\n<pre>%s</pre>' "$head" "$(html_escape "$raw")"
}

# Info tipe bug (untuk judul hasil generate)
bot_bug_info() {  # bot_bug_info BUGID -> "type|host"
    local bid="$1" line
    [[ "$bid" == "0" ]] && { echo "polos|-"; return 0; }
    line="$(bug_get "$bid")"
    [[ -z "$line" ]] && { echo "?|-"; return 0; }
    IFS='|' read -r _ _ typ host _ <<< "$line"
    echo "${typ}|${host}"
}

# Keyboard pilih tipe akun setelah bug dipilih (hemat chat: hanya satu pesan).
kb_gen_types() {  # kb_gen_types USER BUGID [BACK_CB]
    local u="$1" bid="$2" back="${3:-g}"
    kb_new
    kb_row "$(kb_btn "SSH" "gt:$bid:$u:ssh")" "$(kb_btn "Trojan" "gt:$bid:$u:trojan")"
    kb_row "$(kb_btn "VMess" "gt:$bid:$u:vmess")" "$(kb_btn "VLESS" "gt:$bid:$u:vless")"
    kb_row "$(kb_btn "⬅️ Kembali" "$back")"
    kb_out
}

bot_status_text() {
    { service_report; echo; vnstat_report; } | html_escape
}

kb_status() {
    kb_new
    kb_row "$(kb_btn "🔄 Refresh" "st")" "$(kb_btn "📈 Trafik" "tr")"
    kb_row "$(kb_btn "↻ Restart layanan" "rsm")"
    kb_row "$(kb_btn "⬅️ Kembali" "main")"
    kb_out
}

kb_restart() {
    kb_new
    kb_row "$(kb_btn "↻ Xray" "rs:xray")" "$(kb_btn "↻ Nginx" "rs:nginx")"
    kb_row "$(kb_btn "↻ Bot" "rs:bot")" "$(kb_btn "↻ Dropbear" "rs:dropbear")"
    kb_row "$(kb_btn "⬅️ Kembali" "st")"
    kb_out
}

bot_cb() {  # bot_cb CALLBACK_DATA -> isi CB_TEXT/CB_KB/CB_FILE
    local data="$1" u="" bid="" page=""
    CB_TEXT=""; CB_KB=""; CB_FILE=""

    case "$data" in
        main)
            CB_TEXT="$(bot_text_main)"; CB_KB="$(kb_main)" ;;
        u)
            CB_TEXT="<b>User</b>$(printf '\n')Pilih aksi:"
            kb_new
            kb_row "$(kb_btn "📋 List semua" "ul")" "$(kb_btn "➕ Tambah akun" "ua")"
            kb_row "$(kb_btn "🔗 Info / generate" "ui:0")" "$(kb_btn "🗑 Hapus" "dl:0")"
            kb_row "$(kb_btn "⬅️ Kembali" "main")"
            CB_KB="$(kb_out)" ;;
        ul)
            CB_TEXT="<b>User aktif ($(users_count_active))</b>$(printf '\n')"
            local uu ex pt
            while IFS='|' read -r uu _ _ ex pt; do
                [[ -z "$uu" ]] && continue
                is_expired "$ex" && continue
                CB_TEXT+="• $(html_escape "$uu") - $(fmt_exp "$ex") - $(html_escape "$pt")"$'\n'
            done < "$USER_DB"
            CB_TEXT+=$'\n'"<b>Semua user:</b>"$'\n'
            while IFS='|' read -r uu _ _ ex pt; do
                [[ -z "$uu" ]] && continue
                is_expired "$ex" && CB_TEXT+="• $(html_escape "$uu") - expired $(fmt_exp "$ex")"$'\n'
            done < "$USER_DB"
            kb_new; kb_row "$(kb_btn "⬅️ Kembali" "u")"; CB_KB="$(kb_out)" ;;
        ua)
            CB_TEXT="<b>Tambah akun</b>$(printf '\n')Pilih bug yang mau ditempel (0 = config polos):"
            CB_KB="$(kb_bugs "ab:" "u")" ;;
        ab:*|ag:*)
            bid="${data#*:}"
            bstate_set "add|$bid"
            back="u"; [[ "$data" == ag:* ]] && back="main"
            CB_TEXT="<b>Tambah akun + bug #$(html_escape "$bid")</b>$(printf '\n')Kirim: <code>USER PASS DAY</code>$(printf '\n')Contoh: <code>budi rahasia 30</code>"
            kb_new; kb_row "$(kb_btn "❌ Batal" "$back")"; CB_KB="$(kb_out)" ;;
        g)
            CB_TEXT="<b>Generate config</b>$(printf '\n')Pilih user dulu:"
            CB_KB="$(kb_users "gb:" 0 "gup" "main")" ;;
        gup:*)
            page="${data#*:}"
            CB_TEXT="<b>Pilih user</b> (halaman $(( page + 1 ))):"
            CB_KB="$(kb_users "gb:" "$page" "gup" "main")" ;;
        ui:*|up:*)
            page="${data#*:}"
            CB_TEXT="<b>Pilih user</b> (halaman $(( page + 1 ))):"
            CB_KB="$(kb_users "i:" "$page" "up" "u")" ;;
        i:*)
            u="${data#i:}"
            if ! user_exists "$u"; then
                CB_TEXT="User $(html_escape "$u") tidak ada."
                kb_new; kb_row "$(kb_btn "⬅️ Kembali" "ui:0")"; CB_KB="$(kb_out)"
            else
                # Ringkas: ringkasan akun + pilih tipe (detail per tipe dipisah, bukan satu file).
                CB_TEXT="$(bot_acct_head "$u")"
                kb_new
                kb_row "$(kb_btn "SSH" "gt:0:$u:ssh")" "$(kb_btn "Trojan" "gt:0:$u:trojan")"
                kb_row "$(kb_btn "VMess" "gt:0:$u:vmess")" "$(kb_btn "VLESS" "gt:0:$u:vless")"
                kb_row "$(kb_btn "🐛 Generate pakai bug" "gb:$u")"
                kb_row "$(kb_btn "🗑 Hapus user" "dx:$u")"
                kb_row "$(kb_btn "⬅️ Kembali" "ui:0")"
                CB_KB="$(kb_out)"
            fi ;;
        gb:*)
            u="${data#gb:}"
            CB_TEXT="<b>Generate config: $(html_escape "$u")</b>"$'\n'"Pilih bug dulu (0 = tanpa bug):"
            CB_KB="$(kb_bugs "gx:$u:" "i:$u")" ;;
        gx:*:*)
            # bug dipilih -> tanya tipe akun (SSH/Trojan/VMess/VLESS), jangan dump semua.
            u="${data#gx:}"; u="${u%%:*}"; bid="${data##*:}"
            local bi btyp bhost
            bi="$(bot_bug_info "$bid")"; btyp="${bi%%|*}"; bhost="${bi##*|}"
            CB_TEXT="<b>$(html_escape "$u")</b> · bug: <code>$(html_escape "$bhost")</code> [$(html_escape "$btyp")]"$'\n'"Pilih tipe akun yang mau di-generate:"
            CB_KB="$(kb_gen_types "$u" "$bid" "g")" ;;
        gt:*)
            # gt:BUGID:USER:PROTO
            local rest="${data#gt:}"
            bid="${rest%%:*}"; rest="${rest#*:}"
            u="${rest%%:*}"; local proto="${rest##*:}"
            local links bi2 btyp2 bhost2 tlabel
            links="$(bot_gen_links "$u" "$bid" "$proto")"
            bi2="$(bot_bug_info "$bid")"; btyp2="${bi2%%|*}"; bhost2="${bi2##*|}"
            tlabel="$(printf '%s' "$proto" | tr '[:lower:]' '[:upper:]')"
            if [[ -n "$links" ]]; then
                # bot_gen_links sudah mengembalikan HTML siap kirim.
                CB_TEXT="<b>${tlabel} $(html_escape "$u")</b> · bug: <code>$(html_escape "$bhost2")</code> [$(html_escape "$btyp2")]"$'\n'"${links}"
            else
                CB_TEXT="Tidak ada link ${tlabel} untuk $(html_escape "$u") (bug $(html_escape "$bhost2") / $(html_escape "$btyp2"))."
            fi
            kb_new
            kb_row "$(kb_btn "🔁 Tipe lain" "gx:$u:$bid")" "$(kb_btn "🐛 Bug lain" "gb:$u")"
            kb_row "$(kb_btn "⬅️ Kembali" "i:$u")"; CB_KB="$(kb_out)" ;;
        dl:*|dp:*)
            page="${data#*:}"
            CB_TEXT="<b>Hapus user</b> - pilih user:"
            CB_KB="$(kb_users "dx:" "$page" "dp" "u")" ;;
        dx:*)
            u="${data#dx:}"
            CB_TEXT="Yakin hapus <b>$(html_escape "$u")</b>?"
            kb_new; kb_row "$(kb_btn "✅ Ya, hapus" "dy:$u")" "$(kb_btn "❌ Batal" "i:$u")"; CB_KB="$(kb_out)" ;;
        dy:*)
            u="${data#dy:}"
            user_del "$u"; userdel "$u" 2>/dev/null || true
            reload_xray >/dev/null 2>&1 || true
            CB_TEXT="User $(html_escape "$u") dihapus."
            kb_new; kb_row "$(kb_btn "⬅️ Kembali" "u")"; CB_KB="$(kb_out)" ;;
        st)
            CB_TEXT="<b>Status layanan</b>"$'\n'"<pre>$(bot_status_text)</pre>"
            CB_KB="$(kb_status)" ;;
        rsm)
            CB_TEXT="<b>Restart layanan</b> - pilih layanan yang mau di-restart:"
            CB_KB="$(kb_restart)" ;;
        rs:*)
            u="${data#rs:}"
            svc restart "$u" >/dev/null 2>&1 || true
            CB_TEXT="<b>Status layanan</b> (setelah restart $u)"$'\n'"<pre>$(bot_status_text)</pre>"
            CB_KB="$(kb_status)" ;;
        bk)
            local f; f="$(do_backup)"
            if [[ -n "$f" && -f "$f" ]]; then
                CB_FILE="$f"; CB_TEXT="Backup $(date '+%F %T')"
                backup_prune 7
            else
                CB_TEXT="Backup gagal."
            fi
            kb_new; kb_row "$(kb_btn "⬅️ Kembali" "main")"; CB_KB="$(kb_out)" ;;
        tr)
            CB_TEXT="<b>Trafik per user</b>"$'\n'
            local tu up down
            while IFS='|' read -r tu _ _ _ _; do
                [[ -z "$tu" ]] && continue
                IFS='|' read -r up down <<< "$(user_traffic "$tu")"
                CB_TEXT+="• $(html_escape "$tu"): ↑$(fmt_bytes "$up") ↓$(fmt_bytes "$down")"$'\n'
            done < "$USER_DB"
            [[ "$CB_TEXT" == *"•"* ]] || CB_TEXT+="Belum ada pemakaian tercatat."
            kb_new; kb_row "$(kb_btn "⬅️ Kembali" "main")"; CB_KB="$(kb_out)" ;;
        *)
            CB_TEXT="Menu tidak dikenal."; CB_KB="$(kb_main)" ;;
    esac
    return 0
}

# ---------- Reply keyboard -> callback ----------
bot_reply_to_cb() {  # bot_reply_to_cb TEXT -> cetak callback data (kosong jika bukan tombol)
    case "${1:-}" in
        "👤 User")     echo "u" ;;
        "🐛 Generate") echo "g" ;;
        "📊 Status")   echo "st" ;;
        "💾 Backup")   echo "bk" ;;
        "📈 Trafik")   echo "tr" ;;
        *)             echo "" ;;
    esac
}

# ---------- Wizard tambah akun (setelah pilih bug) ----------
bot_wizard_add() {  # bot_wizard_add "USER PASS DAY" -> CB_TEXT/CB_KB
    local text="$1" state bid name pass days exp links out
    state="$(bstate_get)"
    [[ "$state" == add\|* ]] || return 1
    bid="${state#add|}"
    # shellcheck disable=SC2086
    set -- $text
    if (( $# < 3 )); then
        CB_TEXT="Format: <code>USER PASS DAY</code> (contoh: <code>budi rahasia 30</code>)"
        kb_new; kb_row "$(kb_btn "❌ Batal" "u")"; CB_KB="$(kb_out)"
        return 0
    fi
    name="$1"; pass="$2"; days="$3"
    if [[ ! "$name" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || [[ ! "$days" =~ ^[0-9]+$ ]] || [[ -z "$pass" ]]; then
        CB_TEXT="Format salah. Kirim: <code>USER PASS DAY</code>"$'\n'"USER huruf kecil/angka, DAY angka. Contoh: <code>budi rahasia 30</code>"
        kb_new; kb_row "$(kb_btn "❌ Batal" "u")"; CB_KB="$(kb_out)"
        return 0
    fi
    if user_exists "$name"; then
        CB_TEXT="User $(html_escape "$name") sudah ada. Pakai nama lain."
        kb_new; kb_row "$(kb_btn "❌ Batal" "u")"; CB_KB="$(kb_out)"
        return 0
    fi
    exp="$(expiry_from_days "$days")"
    user_add "$name" "$(uuid_gen)" "$pass" "$exp" "all"
    if [[ "${NETMEDIA_DRY_RUN:-0}" != "1" ]]; then
        bash "$CODE_DIR/scripts/add-ssh-user.sh" "$name" "$pass" "$days" >/dev/null 2>&1 || true
    fi
    reload_xray >/dev/null 2>&1 || true
    if [[ "$bid" == "0" ]]; then
        links="$(bot_gen_links "$name" "0")"
    else
        links="$(bot_gen_links "$name" "$bid")"
    fi
    out="<b>Akun dibuat: $(html_escape "$name")</b>"$'\n'
    out+="Expiry: $(fmt_exp "$exp")  Bug: $( [[ "$bid" == 0 ]] && echo 'tanpa bug' || echo "#$(html_escape "$bid")" )"$'\n'
    if [[ -n "$links" ]]; then out+="<pre>$(html_escape "$links")</pre>"
    else out+="Gagal generate link, cek panel."
    fi
    CB_TEXT="$out"
    kb_new; kb_row "$(kb_btn "👤 Menu user" "u")" "$(kb_btn "🏠 Menu utama" "main")"; CB_KB="$(kb_out)"
    bstate_clear
    return 0
}
