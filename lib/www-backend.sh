#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/www-backend.sh
#  Backend Web Panel (CGI nginx): aksi dari form HTML dijalankan
#  lewat fungsi panel yang sudah ada (bukan tulis ulang logika).
#
#  Dipasang oleh www_setup() di lib/www.sh ke $PANEL_DIR/web/cgi-bin.
#  Setiap request CGI: baca REQUEST_METHOD + stdin (urlencoded),
#  cek sesi cookie, jalankan aksi, lalu redirect 303 kembali.
# ============================================================

WWW_SCRIPT="${WWW_SCRIPT:-/usr/local/bin/netmedia}"
WWW_SESSION_TTL="${WWW_SESSION_TTL:-86400}"   # 1 hari

# ---------- util ----------
www_urldecode() {  # www_urldecode "+"|"%20"|"a%2Fb"
    local s="${1//+/ }"
    printf '%b' "${s//%/\\x}"
}

www_html_esc() {
    local s="$1"
    s="${s//&/&amp;}"; s="${s//</&lt;}"; s="${s//>/&gt;}"; s="${s//\"/&quot;}"
    echo "$s"
}

www_redirect() {  # www_redirect URL
    printf 'Status: 303 See Other\r\nLocation: %s\r\nContent-Type: text/plain\r\n\r\n' "$1"
}

www_fail() {  # www_fail STATUS PESAN
    local st="$1" msg="$2"
    printf 'Status: %s\r\nContent-Type: text/html; charset=utf-8\r\n\r\n' "$st"
    printf '<!doctype html><meta charset="utf-8"><p style="font:15px system-ui">%s</p><p><a href="/">kembali</a></p>\n' "$(www_html_esc "$msg")"
}

# ---------- sesi (cookie) ----------
www_cookie_file() { echo "$PANEL_DIR/web/sessions.db"; }

www_session_new() {  # www_session_new -> token
    local f tok; f="$(www_cookie_file)"; mkdir -p "$(dirname "$f")"
    tok="$(head -c 18 /dev/urandom | base64 | tr '+/' '-_' | tr -d '=')"
    echo "$tok|$(( $(date +%s) + WWW_SESSION_TTL ))" >> "$f"
    chmod 600 "$f" 2>/dev/null || true
    echo "$tok"
}

www_session_valid() {  # www_session_valid TOKEN
    local f tok exp now; f="$(www_cookie_file)"; now="$(date +%s)"
    [[ -f "$f" ]] || return 1
    while IFS='|' read -r tok exp; do
        [[ "$tok" == "$1" && -n "$exp" && "$exp" -gt "$now" ]] && return 0
    done < "$f"
    return 1
}

www_cookie_token() {
    local c="${HTTP_COOKIE:-}" part
    for part in ${c//;/ }; do
        [[ "${part%%=*}" == "nm_sess" ]] && { echo "${part#*=}"; return; }
    done
}

# ---------- baca input form ----------
www_form_get() {  # www_form_get FIELD (dari BODY yang sudah dibaca)
    local k="$1" pair
    for pair in $WWW_FORM; do
        [[ "${pair%%=*}" == "$k" ]] && { www_urldecode "${pair#*=}"; return; }
    done
}

www_read_body() {
    WWW_FORM=""
    if [[ "${REQUEST_METHOD:-GET}" == "POST" ]]; then
        local len="${CONTENT_LENGTH:-0}"
        [[ "$len" =~ ^[0-9]+$ && "$len" -gt 0 ]] && WWW_FORM="$(head -c "$len")"
    fi
}

www_require_login() {
    local t; t="$(www_cookie_token)"
    [[ -n "$t" ]] && www_session_valid "$t" && return 0
    www_redirect "/login.html"
    exit 0
}

# ---------- aksi ----------
# Semua aksi dipanggil: WWW_ACTION=user-add bash backend.sh
www_action() {  # www_action NAMA
    local name="$1"
    case "$name" in
        login)
            local u p
            u="$(www_form_get username)"; p="$(www_form_get password)"
            if [[ -n "$u" && -n "$p" ]] && user_auth "$u" "$p" 2>/dev/null; then
                local tok; tok="$(www_session_new)"
                printf 'Status: 303 See Other\r\nSet-Cookie: nm_sess=%s; Path=/; HttpOnly; SameSite=Lax\r\nLocation: /\r\nContent-Type: text/plain\r\n\r\n' "$tok"
            else
                www_redirect "/login.html?e=1"
            fi
            ;;
        logout)
            rm -f "$(www_cookie_file)"
            printf 'Status: 303 See Other\r\nSet-Cookie: nm_sess=; Path=/; Max-Age=0\r\nLocation: /login.html\r\nContent-Type: text/plain\r\n\r\n'
            ;;
        user-add)
            local u p n exp uuid
            u="$(www_form_get username)"; p="$(www_form_get password)"; n="$(www_form_get days)"
            if [[ -z "$u" || -z "$p" ]]; then www_fail 400 "username/password wajib"; return; fi
            if ! valid_password "$p" 2>/dev/null; then www_fail 400 "password tidak boleh kosong / mengandung '|'"; return; fi
            n="${n:-30}"; exp="$(expiry_from_days "$(as_int "$n")")"; uuid="$(uuid_gen)"
            if user_add "$u" "$uuid" "$p" "$exp" "all" >/dev/null 2>&1; then
                bash "$CODE_DIR/scripts/add-ssh-user.sh" "$u" "$p" "$n" >/dev/null 2>&1 || true
                reload_xray >/dev/null 2>&1 || true
                sub_write_one "$u" >/dev/null 2>&1 || true
                www_redirect "/?ok=user"
            else
                www_fail 500 "gagal menambah user"
            fi
            ;;
        user-del)
            local u; u="$(www_form_get username)"
            if [[ -n "$u" ]] && user_del "$u" >/dev/null 2>&1; then
                userdel -r "$u" >/dev/null 2>&1 || true
                reload_xray >/dev/null 2>&1 || true
                www_redirect "/?ok=del"
            else
                www_redirect "/?e=del"
            fi
            ;;
        user-extend)
            local u n exp; u="$(www_form_get username)"; n="$(www_form_get days)"
            if [[ -n "$u" && -n "$n" ]]; then
                exp="$(expiry_from_days "$(as_int "$n")")"
                db_user_set "$u" 4 "$exp" >/dev/null 2>&1 || true
                www_redirect "/?ok=ext"
            else
                www_redirect "/?e=ext"
            fi
            ;;
        bug-add)
            local label type host sni path
            label="$(www_form_get label)"; type="$(www_form_get type)"; host="$(www_form_get host)"
            sni="$(www_form_get sni)"; path="$(www_form_get path)"
            if [[ -z "$label" || -z "$host" ]]; then www_fail 400 "label/host wajib"; return; fi
            bug_add "$label" "${type:-sni}" "$host" "$host" "${sni:--}" "${path:--}" >/dev/null 2>&1 \
                && www_redirect "/?ok=bug" || www_fail 500 "gagal menambah bug"
            ;;
        bug-del)
            local id; id="$(www_form_get id)"
            [[ -n "$id" ]] && bug_del "$id" && www_redirect "/?ok=bugdel" || www_redirect "/?e=bugdel"
            ;;
        bug-active)
            local id; id="$(www_form_get id)"
            [[ -n "$id" ]] && bug_set_active "$id" && www_redirect "/?ok=bughost" || www_redirect "/?e=bughost"
            ;;
        slowdns-restart)
            slowdns_svc_action restart dnstt >/dev/null 2>&1
            slowdns_svc_action restart hc >/dev/null 2>&1
            www_redirect "/?ok=slowdns"
            ;;
        nginx-reload)
            reload_nginx >/dev/null 2>&1 && www_redirect "/?ok=nginx" || www_redirect "/?e=nginx"
            ;;
        *)
            www_fail 400 "aksi tidak dikenal: $name"
            ;;
    esac
}

# ---------- entry ----------
www_main() {
    www_read_body
    if [[ -n "${WWW_ACTION:-}" ]]; then
        www_action "$WWW_ACTION"
        return
    fi
    # request biasa: /cgi/act?action=...
    local q="${QUERY_STRING:-}" pair name=""
    for pair in ${q//&/ }; do
        [[ "${pair%%=*}" == "action" ]] && name="$(www_urldecode "${pair#*=}")"
    done
    [[ -n "$name" ]] && { www_action "$name"; return; }
    printf 'Status: 404 Not Found\r\nContent-Type: text/plain\r\n\r\naksi tidak ditemukan\n'
}

# saat dieksekusi oleh nginx (bukan saat di-source)
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    www_main
fi
