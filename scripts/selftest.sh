#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — scripts/selftest.sh
#  Tes E2E di prefix sementara (NETMEDIA_ROOT), tidak menyentuh sistem.
#
#  Pemakaian:  bash scripts/selftest.sh          # semua tes
#              bash scripts/selftest.sh -v       # tampilkan perintah yang jalan
#
#  Yang diuji: user DB, guard input, link 7 route, config Xray
#  (xray -test), config nginx (nginx -t), backup + restore terenkripsi.
# ============================================================
set -uo pipefail
BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERBOSE="${1:-}"

T="$(mktemp -d "${TMPDIR:-/tmp}/netmedia-selftest.XXXXXX")"
export NETMEDIA_ROOT="$T"
export NETMEDIA_CODE_DIR="$BASE"
export NETMEDIA_LOG_DIR="$T/var/log"
export NETMEDIA_DRY_RUN=1          # svc start/stop jadi no-op
export NO_COLOR=1
export BACKUP_PASS="selftest-pass"
export TMPDIR="$T"
. "$BASE/lib/common.sh"

PASS=0; FAIL=0; FAILED_NAMES=()
ok()   { PASS=$((PASS+1)); printf '  \033[0;32mPASS\033[0m %s\n' "$1"; }
bad()  { FAIL=$((FAIL+1)); FAILED_NAMES+=("$1"); printf '  \033[0;31mFAIL\033[0m %s\n' "$1"; [[ -n "${2:-}" ]] && printf '       %s\n' "$2"; }
check(){ local name="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi; }
run()  { [[ "$VERBOSE" == "-v" ]] && { echo "       \$ $*"; "$@"; } || "$@"; }

cleanup() { rm -rf "$T"; }
trap cleanup EXIT

db_init

echo
echo "=== 1. User DB (nama mirip tidak boleh bentrok) ==="
user_add "a.b" "uuid-1" "pass1" 0 "vless"
user_add "aXb" "uuid-2" "pass2" 0 "vless"
check "user a.b ada"            user_exists "a.b"
check "user aXb ada"            user_exists "aXb"
[[ "$(user_get "a.b" | cut -d'|' -f2)" == "uuid-1" ]] && ok "user_get a.b tepat (uuid-1)" || bad "user_get a.b tepat" "regex masih bocor"
user_del "a.b"
check "hapus a.b tidak menghapus aXb" user_exists "aXb"
! user_exists "a.b" && ok "a.b benar-benar terhapus" || bad "a.b benar-benar terhapus"
user_del "aXb"

echo
echo "=== 2. Guard input (tidak boleh crash di bawah set -e) ==="
[[ "$(as_int abc)" == "0" ]] && ok "as_int abc -> 0" || bad "as_int abc -> 0"
[[ "$(as_int 30)" == "30" ]] && ok "as_int 30 -> 30" || bad "as_int 30 -> 30"
[[ "$(expiry_from_days abc)" == "0" ]] && ok "expiry abc -> 0" || bad "expiry abc -> 0"
valid_user_name "savana"   && ok "username savana valid"   || bad "username savana valid"
! valid_user_name "Bad Name" && ok "username 'Bad Name' ditolak" || bad "username 'Bad Name' ditolak"
! valid_password "pa|ss"     && ok "password berisi '|' ditolak"  || bad "password berisi '|' ditolak"
valid_password "S3cret!"    && ok "password S3cret! diterima"    || bad "password S3cret! diterima"

echo
echo "=== 3. Link klien: 10 route x TLS/non-TLS ==="
user_add "budi" "11111111-2222-3333-4444-555555555555" "rahasia" 0 "vless,vmess,trojan"
set_env DOMAIN "panel.test"
set_env PORT_TLS "443"
set_env PORT_NONTLS "80"
set_env TLS_MODE "3"
LINKS="$(bash "$BASE/lib/gen-links.sh" budi --raw 2>&1)" || true
n_vless=$(printf '%s\n' "$LINKS" | grep -c '^vless://')
n_vmess=$(printf '%s\n' "$LINKS" | grep -c '^vmess://')
n_trojan=$(printf '%s\n' "$LINKS" | grep -c '^trojan://')
[[ "$n_vless" == "8" ]] && ok "vless: 8 link (4 route x 2 security)" || bad "vless: 8 link" "dapat $n_vless"
[[ "$n_vmess" == "6" ]] && ok "vmess: 6 link (3 route x 2 security)" || bad "vmess: 6 link" "dapat $n_vmess"
[[ "$n_trojan" == "6" ]] && ok "trojan: 6 link (3 route x 2 security)" || bad "trojan: 6 link" "dapat $n_trojan"
printf '%s\n' "$LINKS" | grep -q 'type=grpc&serviceName=vless-grpc' && ok "gRPC serviceName ikut" || bad "gRPC serviceName ikut"
printf '%s\n' "$LINKS" | grep -q 'sni=panel.test' && ok "SNI default = domain" || bad "SNI default = domain"
JSON="$(bash "$BASE/lib/gen-links.sh" budi --json 2>&1)"
python3 -c "import json,sys; json.loads(sys.argv[1])" "$JSON" >/dev/null 2>&1 && ok "--json valid JSON" || bad "--json valid JSON" "$JSON"

echo
echo "=== 4. Config Xray (xray -test) ==="
bash "$BASE/lib/gen-xray.sh" > "$T/config.json" 2>"$T/genx.err" && ok "gen-xray.sh sukses" || bad "gen-xray.sh sukses" "$(cat "$T/genx.err")"
python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$T/config.json" >/dev/null 2>&1 && ok "config Xray JSON valid" || bad "config Xray JSON valid"
if [[ -x "$(xray_bin)" ]]; then
    check "xray -test config" xray_config_ok "$T/config.json"
else
    echo "  (lewati xray -test: binary xray tidak ada)"
fi
n_in=$(python3 -c "import json,sys; print(len(json.load(open(sys.argv[1]))['inbounds']))" "$T/config.json" 2>/dev/null || echo 0)
[[ "$n_in" == "11" ]] && ok "11 inbound (api + 10 route)" || bad "11 inbound (api + 10 route)" "dapat $n_in"

echo
echo "=== 5. Config nginx (nginx -t) ==="
mkdir -p "$T/etc/nginx"
bash "$BASE/lib/gen-nginx.sh" > "$T/etc/nginx/netmedia" 2>"$T/genn.err" && ok "gen-nginx.sh sukses" || bad "gen-nginx.sh sukses" "$(cat "$T/genn.err")"
if [[ -x "$(nginx_bin)" ]]; then
    mkdir -p "$T/var/lib/nginx" "$T/var/log/nginx"
    cat > "$T/etc/nginx/nginx.conf" <<EOF
pid $T/run-nginx.pid;
error_log $T/var/log/nginx/error.log;
events { worker_connections 256; }
http {
    access_log off;
    client_body_temp_path $T/var/lib/nginx/body;
    proxy_temp_path $T/var/lib/nginx/proxy;
    fastcgi_temp_path $T/var/lib/nginx/fastcgi;
    uwsgi_temp_path $T/var/lib/nginx/uwsgi;
    scgi_temp_path $T/var/lib/nginx/scgi;
    include $T/etc/nginx/netmedia;
}
EOF
    check "nginx -t config generated" "$(nginx_bin)" -t -c "$T/etc/nginx/nginx.conf"
    grep -q 'listen 443 ssl default_server\|listen 443 ssl http2 default_server' "$T/etc/nginx/netmedia" && ok "TLS default_server (SNI bebas)" || bad "TLS default_server (SNI bebas)"
else
    echo "  (lewati nginx -t: binary nginx tidak ada)"
fi

echo
echo "=== 6. Backup + restore terenkripsi ==="
B="$(do_backup "$T/backups" --encrypt 2>&1)" || true
[[ -f "$B" && "$B" == *.enc ]] && ok "backup terenkripsi dibuat" || bad "backup terenkripsi dibuat" "$B"
DEC="$T/decrypted.tar.gz"
openssl enc -d -aes-256-cbc -salt -pbkdf2 -pass "pass:$BACKUP_PASS" -in "$B" -out "$DEC" 2>/dev/null && ok "dekripsi backup" || bad "dekripsi backup"
# ambil listing dulu, baru grep (hindari pipefail + SIGPIPE saat grep -q keluar awal)
LIST="$(tar -tzf "$DEC" 2>/dev/null)"
printf '%s' "$LIST" | grep -q 'users.db' && ok "isi backup memuat users.db" || bad "isi backup memuat users.db" "PANEL_DIR=$PANEL_DIR USER_DB=$USER_DB isi: $(printf '%s' "$LIST" | tr '\n' ' ' | cut -c1-300)"

echo
echo "=== 7. Registry bug: tipe menentukan field + network, bukan port ==="
ID_SNI="$(bug_add "sni-test" sni "bugsni.test" "" "" "" 1)"      # address default = domain
ID_WS="$(bug_add "ws-test"  ws  "bugws.test" "" "" "" 0)"
ID_WC="$(bug_add "wc-test"  wc  "bugwc.test" "" "" "" 1)"
[[ "$(bug_count)" == "3" ]] && ok "3 bug terdaftar (sni/ws/wc)" || bad "3 bug terdaftar" "dapat $(bug_count)"
bug_supports_net sni "$(bug_default_nets sni)" grpc && ok "bug SNI boleh gRPC" || bad "bug SNI boleh gRPC"
! bug_supports_net ws "$(bug_default_nets ws)" grpc && ok "bug WS menolak gRPC (tidak ada Host header)" || bad "bug WS menolak gRPC"
[[ "$(bug_needs_tls sni)" == "1" ]] && ok "bug SNI wajib TLS" || bad "bug SNI wajib TLS"
[[ -z "$(bug_needs_tls ws)" ]] && ok "bug WS boleh non-TLS" || bad "bug WS boleh non-TLS"
[[ "$(bug_placement wc)" == "host+sni" ]] && ok "bug WC override Host+SNI" || bad "bug WC override Host+SNI"

# SNI: hanya TLS, SNI=host bug, address tetap domain, gRPC tetap ada
bug_set_active "$ID_SNI"
L="$(bash "$BASE/lib/gen-links.sh" budi --raw 2>&1)"
printf '%s\n' "$L" | grep -q 'sni=bugsni.test' && ok "SNI bug: sni=host bug" || bad "SNI bug: sni=host bug"
! printf '%s\n' "$L" | grep -q 'security=none' && ok "SNI bug: non-TLS tidak dibuat" || bad "SNI bug: non-TLS tidak dibuat"
printf '%s\n' "$L" | grep -q 'type=grpc' && ok "SNI bug: route gRPC tetap ada" || bad "SNI bug: route gRPC tetap ada"
printf '%s\n' "$L" | grep -q '@panel.test:' && ok "SNI bug: address tetap domain panel" || bad "SNI bug: address tetap domain panel"

# WS: Host=host bug, TLS dan non-TLS dua-duanya ada, tanpa gRPC
bug_set_active "$ID_WS"
L="$(bash "$BASE/lib/gen-links.sh" budi --raw 2>&1)"
printf '%s\n' "$L" | grep -q 'host=bugws.test' && ok "WS bug: host header = host bug" || bad "WS bug: host header = host bug"
printf '%s\n' "$L" | grep -q 'security=tls' && ok "WS bug: link TLS ada" || bad "WS bug: link TLS ada"
printf '%s\n' "$L" | grep -q 'security=none' && ok "WS bug: link non-TLS ada" || bad "WS bug: link non-TLS ada"
! printf '%s\n' "$L" | grep -q 'type=grpc' && ok "WS bug: route gRPC dilewati" || bad "WS bug: route gRPC dilewati"
printf '%s\n' "$L" | grep -q '@bugws.test:' && ok "WS bug: address = host bug" || bad "WS bug: address = host bug"

# WC: Host+SNI = host bug, hanya TLS
bug_set_active "$ID_WC"
L="$(bash "$BASE/lib/gen-links.sh" budi --raw 2>&1)"
printf '%s\n' "$L" | grep -q 'sni=bugwc.test' && ok "WC bug: sni=host bug" || bad "WC bug: sni=host bug"
printf '%s\n' "$L" | grep -q 'host=bugwc.test' && ok "WC bug: host=host bug" || bad "WC bug: host=host bug"
! printf '%s\n' "$L" | grep -q 'security=none' && ok "WC bug: non-TLS tidak dibuat" || bad "WC bug: non-TLS tidak dibuat"

# TLS_MODE=2 (non-TLS saja) + bug SNI -> tidak ada link sama sekali
bug_set_active "$ID_SNI"; set_env TLS_MODE 2
L="$(bash "$BASE/lib/gen-links.sh" budi --raw 2>&1)"
[[ -z "$L" ]] && ok "SNI bug + mode non-TLS saja -> tanpa link" || bad "SNI bug + mode non-TLS saja -> tanpa link" "$(printf '%s' "$L" | head -2)"
set_env TLS_MODE 3

# hapus bug aktif -> BUG_ACTIVE kosong
bug_del "$ID_SNI"
[[ -z "$(bug_active)" ]] && ok "hapus bug aktif mengosongkan BUG_ACTIVE" || bad "hapus bug aktif mengosongkan BUG_ACTIVE"

# generate per bug: --bug ID memaksa bug tertentu, --bug "" = polos, --bug 99 = error
ID2="$(bug_add "paksa" ws "forced.test" "" "" "" 0)"
L="$(bash "$BASE/lib/gen-links.sh" budi --bug "$ID2" --raw 2>&1)"
printf '%s\n' "$L" | grep -q 'host=forced.test' && ok "--bug ID memaksa bug tertentu" || bad "--bug ID memaksa bug tertentu"
printf '%s\n' "$L" | grep -q 'sni=panel.test' && ok "bug WS di TLS tetap pakai SNI panel" || bad "bug WS di TLS tetap pakai SNI panel"
L="$(bash "$BASE/lib/gen-links.sh" budi --bug "" --raw 2>&1)"
! printf '%s\n' "$L" | grep -q 'forced.test' && ok "--bug '' menghasilkan config polos" || bad "--bug '' menghasilkan config polos"
if bash "$BASE/lib/gen-links.sh" budi --bug 99 --raw >/dev/null 2>&1; then
    bad "--bug 99 harus error"
else
    ok "--bug 99 error (bug tidak ada)"
fi
bug_del "$ID2"
bug_del "$ID_WS"; bug_del "$ID_WC"

echo
echo "=== 8. Bot Telegram: menu tombol, callback, wizard ==="
. "$BASE/lib/bot-menu.sh"
json_ok() { have_cmd python3 || return 1; printf '%s' "$1" | python3 -c 'import json,sys; json.load(sys.stdin)' >/dev/null 2>&1; }
json_ok "$(bot_commands_json)" && ok "cmd-menu: JSON daftar command valid" || bad "cmd-menu: JSON daftar command valid"
[[ "$(bot_reply_to_cb "👤 User")" == "u" ]] && ok "Reply Keyboard 'User' -> callback u" || bad "Reply Keyboard 'User' -> callback u"
bot_cb "main"
printf '%s' "$CB_TEXT" | grep -q 'NETMEDIA' && ok "menu utama: teks tampil" || bad "menu utama: teks tampil"
json_ok "$CB_KB" && ok "menu utama: inline keyboard JSON valid" || bad "menu utama: inline keyboard JSON valid" "$CB_KB"
B1="$(bug_add "bot-bug" ws "botws.test" "" "" "" 0)"
bot_cb "ab:$B1"
[[ "$(bstate_get)" == "add|$B1" ]] && ok "pilih bug: state wizard tersimpan" || bad "pilih bug: state wizard tersimpan" "$(bstate_get)"
bot_wizard_add "wifi pass123 7"
user_exists wifi && ok "wizard: user dibuat" || bad "wizard: user dibuat"
printf '%s' "$CB_TEXT" | grep -q 'Akun dibuat' && ok "wizard: konfirmasi akun" || bad "wizard: konfirmasi akun"
printf '%s' "$CB_TEXT" | grep -q 'botws.test' && ok "wizard: link memakai bug pilihan" || bad "wizard: link memakai bug pilihan"
[[ -z "$(bstate_get)" ]] && ok "wizard: state dibersihkan" || bad "wizard: state dibersihkan"
bot_cb "st"
printf '%s' "$CB_TEXT" | grep -q 'Status layanan' && ok "status: laporan layanan" || bad "status: laporan layanan"
printf '%s' "$CB_KB" | grep -q 'rsm' && ok "status: tombol restart layanan" || bad "status: tombol restart layanan"
bot_cb "rsm"
printf '%s' "$CB_KB" | grep -q 'rs:xray' && ok "restart: tombol xray" || bad "restart: tombol xray"
bot_cb "g"
printf '%s' "$CB_KB" | grep -q 'gb:wifi' && ok "generate: pilih user dulu" || bad "generate: pilih user dulu"
bot_cb "gb:wifi"
printf '%s' "$CB_KB" | grep -q 'gx:wifi:' && ok "generate: pilih bug setelah user" || bad "generate: pilih bug setelah user"
bot_cb "ui:0"
printf '%s' "$CB_KB" | grep -q 'i:wifi' && ok "info: daftar user jadi tombol" || bad "info: daftar user jadi tombol"
json_ok "$CB_KB" && ok "info: inline keyboard user JSON valid" || bad "info: inline keyboard user JSON valid" "$CB_KB"
bug_del "$B1"; user_del wifi

echo
echo "=== 9. Skrip lain: syntax bash ==="
for f in "$BASE"/install.sh "$BASE"/menu.sh "$BASE"/lib/*.sh "$BASE"/scripts/*.sh; do
    [[ -f "$f" ]] || continue
    if bash -n "$f" 2>"$T/syntax.err"; then ok "syntax $(basename "$f")"; else bad "syntax $(basename "$f")" "$(cat "$T/syntax.err")"; fi
done

echo
echo "============================================================"
printf ' HASIL: %d PASS, %d FAIL\n' "$PASS" "$FAIL"
[[ ${#FAILED_NAMES[@]} -gt 0 ]] && printf ' GAGAL: %s\n' "${FAILED_NAMES[*]}"
echo "============================================================"
[[ "$FAIL" -eq 0 ]]
