#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/sub.sh
#  Halaman subscription ber-tab (HTML) per akun:
#    SSH+OpenVPN+ZVPN | TROJAN | VLESS | VMESS
#  URL: https://DOMAIN/sub/USER  (dilayani nginx langsung, bukan Xray)
#  Isi: masa aktif, kuota/devices, host, port, payload links, tombol OVPN.
# ============================================================

sub_enabled() { [[ "$(get_env SUBPAGE n)" == "y" ]]; }

sub_base_url() { echo "https://$(get_env DOMAIN xray.local)/sub"; }

# ---------- Data akun ----------
sub_account_line() { user_get "$1"; }

sub_expiry_html() {  # sub_expiry_html EPOCH -> teks + badge
    local exp="$1"
    if [[ -z "$exp" || "$exp" == "0" ]]; then
        printf 'Lifetime <span class="badge ok">AKTIF</span>'
    elif is_expired "$exp"; then
        printf '%s <span class="badge bad">EXPIRED</span>' "$(fmt_exp "$exp")"
    else
        printf '%s <span class="badge ok">AKTIF</span>' "$(fmt_exp "$exp")"
    fi
}

sub_traffic_html() {  # sub_traffic_html USER
    local t up down
    t="$(user_traffic "$1" 2>/dev/null || true)"
    up="${t%%|*}"; down="${t##*|}"
    [[ -z "$t" ]] && { printf '&mdash;'; return 0; }
    printf '%s up / %s down' "$(fmt_bytes "${up:-0}")" "$(fmt_bytes "${down:-0}")"
}

# ---------- Client config (untuk tombol unduh) ----------
sub_ovpn_config() {  # sub_ovpn_config USER [PORT]
    local u="$1" port="${2:-$(ovpn_ports | awk '{print $1}')}"
    local dom; dom="$(get_env DOMAIN xray.local)"
    local d="$OVPN_DIR"
    cat <<EOF
client
dev tun
proto tcp
remote ${dom} ${port}
resolv-retry infinite
nobind
persist-key
persist-tun
remote-cert-tls server
cipher AES-256-GCM
auth SHA256
auth-user-pass
verb 3
<ca>
$(cat "$d/ca.crt" 2>/dev/null)
</ca>
<cert>
$(cat "$d/client.crt" 2>/dev/null)
</cert>
<key>
$(cat "$d/client.key" 2>/dev/null)
</key>
<tls-auth>
$(cat "$d/ta.key" 2>/dev/null)
</tls-auth>
key-direction 1
EOF
}

# ---------- HTML ----------
sub_html_escape() { local s="$1"; s="${s//&/&amp;}"; s="${s//</&lt;}"; s="${s//>/&gt;}"; printf '%s' "$s"; }

sub_render() {  # sub_render USER
    local u="$1"
    local line; line="$(sub_account_line "$u")"
    [[ -z "$line" ]] && return 1
    local uuid pass exp protos
    IFS='|' read -r _ uuid pass exp protos <<< "$line"
    local dom; dom="$(get_env DOMAIN xray.local)"
    local ptls pntls pssh pdb
    ptls="$(get_env PORT_TLS 443)"; pntls="$(get_env PORT_NONTLS 80)"
    pssh="$(get_env SSH_WS_PATH /ssh)"; pdb="$(get_env PORT_DB 143)"
    local zport oport
    zport="$(get_env ZIVPN_PORT 5667)"; oport="$(ovpn_ports)"

    # Links per tab
    local ssh_links ovpn_links trojan_links vless_links vmess_links
    ssh_links="$(printf '<li><b>SSH WS</b>: %s:%s (path <code>%s</code>)</li><li><b>SSH non-TLS</b>: %s:%s</li><li><b>SSH Dropbear</b>: %s:%s</li>' \
        "$dom" "$ptls" "$pssh" "$dom" "$pntls" "$dom" "$pdb")"
    ovpn_links="<li><b>OpenVPN TCP</b>: $(echo "$oport" | tr ' ' ',' ) (user: <code>$u</code>)</li>"
    [[ "$(get_env ZIVPN n)" == "y" ]] && ovpn_links+="<li><b>ZIVPN UDP</b>: ${dom}:${zport}</li>"
    trojan_links="$(sub_proto_links "$u" trojan)"
    vless_links="$(sub_proto_links "$u" vless)"
    vmess_links="$(sub_proto_links "$u" vmess)"
    local ovpn_b64; ovpn_b64="$(sub_ovpn_config "$u" | b64 | tr -d '\n')"

    cat <<EOF
<!doctype html>
<html lang="id"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>NETMEDIA - $u</title>
<style>
:root{--bg:#0b1220;--card:#121c2e;--fg:#e7eefc;--mut:#8ea2c4;--acc:#38bdf8;--ok:#22c55e;--bad:#ef4444;--bd:#22304a}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:14px/1.5 system-ui,Segoe UI,Roboto,sans-serif;padding:16px}
.wrap{max-width:860px;margin:0 auto}
h1{font-size:18px;margin:0 0 4px}.sub{color:var(--mut);font-size:12px;margin-bottom:14px}
.card{background:var(--card);border:1px solid var(--bd);border-radius:12px;padding:14px;margin-bottom:14px}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(160px,1fr));gap:10px}
.kv .k{color:var(--mut);font-size:11px;text-transform:uppercase;letter-spacing:.04em}
.kv .v{font-weight:600;word-break:break-all}
.badge{font-size:10px;padding:1px 7px;border-radius:999px;vertical-align:middle}
.badge.ok{background:rgba(34,197,94,.15);color:var(--ok);border:1px solid rgba(34,197,94,.4)}
.badge.bad{background:rgba(239,68,68,.15);color:var(--bad);border:1px solid rgba(239,68,68,.4)}
.tabs{display:flex;gap:6px;flex-wrap:wrap;margin-bottom:12px}
.tab{cursor:pointer;padding:8px 14px;border-radius:999px;border:1px solid var(--bd);background:transparent;color:var(--mut);font:inherit}
.tab.on{background:var(--acc);border-color:var(--acc);color:#04121f;font-weight:700}
.pane{display:none}.pane.on{display:block}
ul{margin:6px 0;padding-left:18px}li{margin:4px 0}code{background:#0a1627;padding:1px 5px;border-radius:4px;font-size:12px;word-break:break-all}
.btn{display:inline-block;margin:8px 6px 0 0;padding:8px 14px;border-radius:8px;background:var(--acc);color:#04121f;font-weight:700;text-decoration:none}
.btn.alt{background:#1d2b44;color:var(--fg);border:1px solid var(--bd)}
.note{color:var(--mut);font-size:12px;margin-top:10px}
</style></head><body><div class="wrap">
<h1>NETMEDIA Subscription</h1>
<div class="sub">${dom} &middot; halaman akun <b>$u</b></div>

<div class="card"><div class="grid">
  <div class="kv"><div class="k">Akun</div><div class="v">$u</div></div>
  <div class="kv"><div class="k">Masa aktif</div><div class="v">$(sub_expiry_html "$exp")</div></div>
  <div class="kv"><div class="k">Kuota / devices</div><div class="v">$(get_env DEVICE_LIMIT 'Tanpa batas')</div></div>
  <div class="kv"><div class="k">Traffic</div><div class="v">$(sub_traffic_html "$u")</div></div>
  <div class="kv"><div class="k">Host</div><div class="v">$dom</div></div>
  <div class="kv"><div class="k">UUID</div><div class="v">$uuid</div></div>
</div></div>

<div class="tabs">
  <button class="tab on" data-p="p-ssh">SSH+OpenVPN+ZVPN</button>
  <button class="tab" data-p="p-trojan">TROJAN</button>
  <button class="tab" data-p="p-vless">VLESS</button>
  <button class="tab" data-p="p-vmess">VMESS</button>
</div>

<div class="card pane on" id="p-ssh">
  <ul>${ssh_links}${ovpn_links}</ul>
  <a class="btn" href="/sub/${u}.ovpn">Unduh .ovpn</a>
  <div class="note">Password SSH / OpenVPN: lihat menu akun panel (tidak ditampilkan di halaman publik).</div>
</div>
<div class="card pane" id="p-trojan"><ul>${trojan_links}</ul></div>
<div class="card pane" id="p-vless"><ul>${vless_links}</ul></div>
<div class="card pane" id="p-vmess"><ul>${vmess_links}</ul></div>

<script>
document.querySelectorAll('.tab').forEach(function(t){t.addEventListener('click',function(){
  document.querySelectorAll('.tab').forEach(function(x){x.classList.remove('on')});
  document.querySelectorAll('.pane').forEach(function(x){x.classList.remove('on')});
  t.classList.add('on');document.getElementById(t.dataset.p).classList.add('on');
})});
</script>
</div></body></html>
EOF
}

sub_user_links() {  # sub_user_links USER -> link mentah (sumber tunggal: gen-links.sh)
    local u="$1" gl="$CODE_DIR/lib/gen-links.sh"
    [[ -f "$gl" ]] || gl="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/gen-links.sh"
    [[ -f "$gl" ]] || return 0
    bash "$gl" "$u" --raw 2>/dev/null || true
}

sub_proto_links() {  # sub_proto_links USER PROTO -> <li> per route
    local u="$1" want="$2" scheme
    case "$want" in
        vless)  scheme="vless://" ;;
        vmess)  scheme="vmess://" ;;
        trojan) scheme="trojan://" ;;
        *)      return 0 ;;
    esac
    local ln out="" label t
    while IFS= read -r ln; do
        [[ "$ln" == "$scheme"* ]] || continue
        t="$(printf '%s' "$ln" | sed -n 's/.*[&?]type=\([a-z]*\).*/\1/p')"
        if [[ "$want" == "vmess" ]]; then
            label="VMESS"
        else
            label="$(printf '%s' "$want" | tr '[:lower:]' '[:upper:]')-$([[ -n "$t" ]] && printf '%s' "$t" | tr '[:lower:]' '[:upper:]' || echo LINK)"
        fi
        out+="<li><b>${label}</b><br><code>$(sub_html_escape "$ln")</code></li>"
    done <<< "$(sub_user_links "$u")"
    printf '%s' "$out"
}

# ---------- File statis (nginx root) ----------
sub_write_pages() {  # sub_write_pages -> tulis HTML setiap akun ke SUB_DIR
    local dir="$SUB_DIR" u line n=0
    mkdir -p "$dir"
    while IFS='|' read -r u _ _ _ _; do
        [[ -z "$u" ]] && continue
        sub_render "$u" > "$dir/$u.html" 2>/dev/null && n=$((n+1))
        [[ "$(get_env OVPN n)" == "y" ]] && sub_ovpn_config "$u" > "$dir/$u.ovpn" 2>/dev/null || true
    done < "$USER_DB"
    msg_ok "$n halaman subscription ditulis ke $dir"
}

sub_write_one() {  # sub_write_one USER -> render ulang 1 akun
    local u="$1"
    mkdir -p "$SUB_DIR"
    sub_render "$u" > "$SUB_DIR/$u.html" || return 1
    [[ "$(get_env OVPN n)" == "y" ]] && sub_ovpn_config "$u" > "$SUB_DIR/$u.ovpn" 2>/dev/null || true
    return 0
}
