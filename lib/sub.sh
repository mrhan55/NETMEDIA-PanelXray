#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/sub.sh
#  Halaman subscription detail per akun (gaya autoscript).
#  URL: https://DOMAIN/sub/USER  (nginx static, bukan Xray)
#  Isi: akun + password, port tiap layanan, NS+pubkey, link Xray
#       per transport dengan tombol salin, unduh .ovpn.
# ============================================================

sub_enabled() { [[ "$(get_env SUBPAGE n)" == "y" ]]; }
# Port & layanan dari satu sumber (lib/ports.sh) bila tersedia.
if ! declare -F ports_summary_html >/dev/null; then
    for _p in "$(dirname "${BASH_SOURCE[0]}")/ports.sh" "$CODE_DIR/lib/ports.sh"; do
        [[ -f "$_p" ]] && { . "$_p"; break; }
    done
    unset _p
fi
# Host halaman subscription: SUB_HOST bila diset (mis. ini.domain), jatuh ke DOMAIN.
sub_host() { local h; h="$(get_env SUB_HOST "")"; echo "${h:-$(get_env DOMAIN xray.local)}"; }
sub_base_url() { echo "https://$(sub_host)/sub"; }
# URL siap-bagikan per akun: https://HOST/sub?id=USER
sub_url() { echo "$(sub_base_url)?id=$1"; }

# ---- helper ----
sub_esc() {
    local s="$1"; s="${s//&/&amp;}"; s="${s//</&lt;}"; s="${s//>/&gt;}"; s="${s//\"/&quot;}"; printf '%s' "$s"
}

sub_proto_links() {  # sub_proto_links USER PROTO -> list HTML
    local u="$1" want="$2" scheme
    case "$want" in
        vless)  scheme="vless://" ;;
        vmess)  scheme="vmess://" ;;
        trojan) scheme="trojan://" ;;
        *)      return 0 ;;
    esac
    local ln out="" label t ntls
    while IFS= read -r ln; do
        [[ "$ln" == "$scheme"* ]] || continue
        t="$(printf '%s' "$ln" | sed -n 's/.*[&?]type=\([a-z]*\).*/\1/p')"
        ntls=""
        printf '%s' "$ln" | grep -q 'security=none' && ntls="-NTLS"
        if [[ "$want" == "vmess" ]]; then
            local decoded; decoded="$(printf '%s' "$ln" | sed 's/^vmess:\/\///' | base64 -d 2>/dev/null || true)"
            t="$(printf '%s' "$decoded" | sed -n 's/.*"net":"\([a-z]*\)".*/\1/p')"
            [[ -z "$t" ]] && t="ws"
            label="VMESS-$(printf '%s' "$t" | tr '[:lower:]' '[:upper:]')${ntls}"
        else
            [[ -z "$t" ]] && t="ws"
            label="$(printf '%s' "$want" | tr '[:lower:]' '[:upper:]')-$(printf '%s' "$t" | tr '[:lower:]' '[:upper:]')${ntls}"
        fi
        local id; id="$(printf '%s' "${u}-${label}" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9-')"
        out+="<li>
  <span class=\"link-name\">${label}</span>
  <div class=\"link-row\">
    <code class=\"link-text\" id=\"lk-${id}\">$(sub_esc "$ln")</code>
    <button class=\"cp-btn\" onclick=\"cpy('lk-${id}')\" title=\"Salin\">Salin</button>
  </div>
</li>"
    done <<< "$(sub_user_links "$u")"
    printf '%s' "$out"
}

sub_user_links() {
    local u="$1" gl="${CODE_DIR:+$CODE_DIR/lib/gen-links.sh}"
    [[ -f "$gl" ]] || gl="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/gen-links.sh"
    [[ -f "$gl" ]] || return 0
    bash "$gl" "$u" --raw 2>/dev/null || true
}

# ---- data tampilan ----
sub_expiry_html() {
    local exp="$1"
    if [[ -z "$exp" || "$exp" == "0" ]] || ! is_epoch "$exp"; then
        printf 'Lifetime <span class="badge ok">AKTIF</span>'
    elif is_expired "$exp"; then
        printf '%s <span class="badge bad">EXPIRED</span>' "$(fmt_exp "$exp")"
    else
        local days=$(( (exp - $(date +%s)) / 86400 ))
        printf '%s <span class="badge ok">AKTIF</span> <span class="muted">(%d hari)</span>' "$(fmt_exp "$exp")" "$days"
    fi
}

sub_traffic_html() {
    # Live: ambil selisih counter dalam jendela 1 detik -> 0 bila akun tidak dipakai.
    local u="$1" t1 t2 up1 down1 up2 down2 dup ddown
    t1="$(user_traffic "$u" 2>/dev/null || true)"
    [[ -z "$t1" ]] && { printf '&mdash;'; return 0; }
    up1="${t1%%|*}"; down1="${t1##*|}"
    sleep 1
    t2="$(user_traffic "$u" 2>/dev/null || true)"
    up2="${t2%%|*}"; down2="${t2##*|}"
    dup=$(( $(as_int "${up2:-0}") - $(as_int "${up1:-0}") ))
    ddown=$(( $(as_int "${down2:-0}") - $(as_int "${down1:-0}") ))
    (( dup < 0 )) && dup=0
    (( ddown < 0 )) && ddown=0
    printf '↑ %s / ↓ %s' "$(fmt_bytes "$dup")" "$(fmt_bytes "$ddown")"
}

# Pemakaian data akun (persisten): akumulasi uplink+downlink dari stats Xray per user
# ke $PANEL_DIR/usage.db, sehingga tidak hilang saat service/stat di-reset.
# Traffic = counter live Xray; Data Usage = total kumulatif akun ini.
SUB_USAGE_DB="${SUB_USAGE_DB:-$PANEL_DIR/usage.db}"
sub_usage_sync() {  # sub_usage_sync USER UPLINK DOWNLINK -> baris akumulasi baru
    local u="$1" up="$2" down="$3" last_up=0 last_down=0 tot_up=0 tot_down=0 line
    line="$(grep -m1 "^${u}|" "$SUB_USAGE_DB" 2>/dev/null || true)"
    if [[ -n "$line" ]]; then
        IFS='|' read -r _ last_up last_down tot_up tot_down <<< "$line"
    fi
    # Counter Xray bisa turun (service restart) -> anggap sisa pemakaian baru.
    if (( up < ${last_up:-0} )); then tot_up=$(( tot_up + up )); else tot_up=$(( tot_up + up - ${last_up:-0} )); fi
    if (( down < ${last_down:-0} )); then tot_down=$(( tot_down + down )); else tot_down=$(( tot_down + down - ${last_down:-0} )); fi
    local out="${u}|${up}|${down}|${tot_up}|${tot_down}"
    mkdir -p "$(dirname "$SUB_USAGE_DB")" 2>/dev/null || true
    if [[ -n "$line" ]]; then
        local tmp; tmp="$(mktemp)"
        awk -F'|' -v u="$u" -v repl="$out" 'BEGIN{OFS="|"} $1==u{$0=repl} {print}' "$SUB_USAGE_DB" > "$tmp" && mv -f "$tmp" "$SUB_USAGE_DB"
    else
        echo "$out" >> "$SUB_USAGE_DB"
    fi
    echo "$tot_up|$tot_down"
}

sub_usage_html() {
    local u="$1" t up down exp tot_up tot_down days avg
    t="$(user_traffic "$u" 2>/dev/null || true)"
    [[ -z "$t" ]] && { printf '&mdash;'; return 0; }
    up="${t%%|*}"; down="${t##*|}"
    IFS='|' read -r tot_up tot_down < <(sub_usage_sync "$u" "$(as_int "${up:-0}")" "$(as_int "${down:-0}")")
    exp="$(user_get "$u" | cut -d'|' -f4)"
    days=""
    if [[ "$exp" =~ ^[0-9]+$ ]] && (( exp > 0 )); then
        days=$(( ( $(date +%s) - ( exp - 30 * 86400 ) ) / 86400 ))
        (( days < 1 )) && days=1
    fi
    if [[ -n "$days" ]]; then
        avg="$(fmt_bytes "$(( (tot_up + tot_down) / days ))")"
        printf '%s <span class="muted">~%s/hari</span>' "$(fmt_bytes "$(( tot_up + tot_down ))")" "$avg"
    else
        printf '%s' "$(fmt_bytes "$(( tot_up + tot_down ))")"
    fi
}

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

# ---- render HTML ----
sub_render() {
    local u="$1"
    local line; line="$(user_get "$u")"
    [[ -z "$line" ]] && return 1
    local uuid pass exp; IFS='|' read -r _ uuid pass exp _ <<< "$line"

    local dom ptls pntls pdb pssh squid_ports badvpn_ports pdnstt pslow
    dom="$(get_env DOMAIN xray.local)"
    ptls="$(get_env PORT_TLS 443)"; pntls="$(get_env PORT_NONTLS 80)"
    pdnstt="$(get_env PORT_DNSTT 53)"; pslow="$(get_env PORT_SLOWDNS 5300)"
    pdb="$(get_env PORT_DB 143)"; pssh="$(get_env SSH_WS_PATH /ssh)"
    squid_ports="$(get_env PORT_ALT_NTLS '2082 2083 3128' | tr ' ' ',' | sed 's/,/, /g')"
    badvpn_ports="$(get_env UDPGW_PORTS '7100 7200 7300' | tr ' ' ',' | sed 's/,/, /g')"

    local alt_tls; alt_tls="$(get_env PORT_ALT_TLS '8443 8880' | tr ' ' ',' | sed 's/,/, /g')"
    local oport zport ns1 ns2 pub_slow
    oport="$(ovpn_ports | tr ' ' ',' | sed 's/,/, /g')"
    zport="$(get_env ZIVPN_PORT 5667)"
    ns1="$(get_env SLOWDNS_NS ns).${dom}"
    ns2="$(get_env SLOWDNS_NS2 ns-hc).${dom}"
    local bughost; bughost="$(get_env BUG_HOST "$dom")"
    # satu keypair dipakai dua jalur (dnstt 5300 dan hc-server 5301) -> satu pubkey
    pub_slow="$(sub_pubkey)"

    local trojan_links vless_links vmess_links
    trojan_links="$(sub_proto_links "$u" trojan)"
    vless_links="$(sub_proto_links "$u" vless)"
    vmess_links="$(sub_proto_links "$u" vmess)"

    cat <<EOF
<!doctype html>
<html lang="id"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>NETMEDIA Subscription - $u</title>
<style>
:root{--bg:#0b1220;--card:#131d2d;--card2:#0d1624;--fg:#dce8f8;--mut:#7a95bc;--acc:#38bdf8;--ok:#22c55e;--bad:#ef4444;--bd:#1e3050;--ln:#0a1627}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:14px/1.55 system-ui,Segoe UI,sans-serif;padding:16px}
a{color:var(--acc);text-decoration:none}
.wrap{max-width:900px;margin:0 auto}
h1{font-size:18px;margin:0 0 2px}.sub{color:var(--mut);font-size:12px;margin-bottom:18px}
.sep{margin:18px 0;border:none;border-top:1px solid var(--bd)}
.card{background:var(--card);border:1px solid var(--bd);border-radius:12px;padding:14px;margin-bottom:12px}
.g{grid-template-columns:repeat(auto-fit,minmax(148px,1fr))}
.grid{display:grid;gap:10px}
.kv .k{color:var(--mut);font-size:11px;text-transform:uppercase;letter-spacing:.04em}
.kv .v{font-weight:600;word-break:break-all;font-size:13px}
.badge{font-size:10px;padding:2px 8px;border-radius:999px;vertical-align:middle}
.badge.ok{background:rgba(34,197,94,.15);color:var(--ok);border:1px solid rgba(34,197,94,.4)}
.badge.bad{background:rgba(239,68,68,.15);color:var(--bad);border:1px solid rgba(239,68,68,.4)}
.muted{color:var(--mut);font-size:12px;font-weight:400}
.box{background:var(--card2);border:1px solid var(--bd);border-radius:8px;padding:10px 12px;margin:8px 0}
.pg{margin-bottom:10px}.pt{color:var(--acc);font-size:11px;text-transform:uppercase;letter-spacing:.06em;font-weight:700;margin-bottom:4px}
.pr{display:flex;justify-content:space-between;gap:10px;padding:5px 0;border-bottom:1px dashed rgba(30,48,80,.8)}
.pr:last-child{border-bottom:0}.pr .k{color:var(--mut);font-size:13px}.pr .v{font-weight:600;text-align:right;word-break:break-all;font-size:13px}
.pw{display:flex;align-items:center;gap:6px}
.pw-val{font-family:ui-monospace,monospace;font-size:13px;background:var(--ln);padding:5px 10px;border-radius:6px;border:1px solid var(--bd);flex:1;word-break:break-all;min-width:120px}
.tabs{display:flex;gap:5px;flex-wrap:wrap;margin-bottom:12px}
.tab{cursor:pointer;padding:8px 13px;border-radius:999px;border:1px solid var(--bd);background:transparent;color:var(--mut);font:inherit;font-size:13px}
.tab.on{background:var(--acc);border-color:var(--acc);color:#04121f;font-weight:700}
.pane{display:none}.pane.on{display:block}
ul.lst{list-style:none;margin:0;padding:0}
ul.lst li{padding:8px 0;border-bottom:1px dashed rgba(30,48,80,.7)}
ul.lst li:last-child{border-bottom:0}
.link-name{font-weight:700;font-size:11px;color:var(--acc);text-transform:uppercase;display:block;margin-bottom:4px;letter-spacing:.04em}
.link-row{display:flex;align-items:flex-start;gap:8px;min-width:0}
.link-text{font-family:ui-monospace,monospace;font-size:11.5px;color:#c4d7f0;background:var(--ln);padding:7px 9px;border-radius:6px;word-break:break-all;flex:1 1 auto;min-width:0;border:1px solid var(--bd);line-height:1.5;max-height:120px;overflow:auto}
.cp-btn{cursor:pointer;border:none;padding:7px 12px;border-radius:7px;background:var(--acc);color:#04121f;font-weight:700;font-size:12px;white-space:nowrap;flex-shrink:0}
.cp-btn:hover{opacity:.85}
.pl-row{display:flex;align-items:center;gap:8px;padding:6px 0;border-bottom:1px dashed rgba(30,48,80,.7);min-width:0}
.pl-row:last-of-type{border-bottom:0}
.pl-name{flex:0 0 62px;font-weight:700;font-size:11px;color:var(--acc);text-transform:uppercase;letter-spacing:.03em}
.pl-prev{flex:1 1 auto;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;font-family:ui-monospace,monospace;font-size:11px;color:#c4d7f0;background:var(--ln);padding:6px 8px;border-radius:6px;border:1px solid var(--bd)}
.btn{display:inline-block;margin:10px 4px 0 0;padding:8px 16px;border-radius:8px;background:var(--acc);color:#04121f;font-weight:700;text-decoration:none;font-size:13px}
.btn:hover{opacity:.85}
.note{color:var(--mut);font-size:12px;margin-top:8px}
.cmt{color:var(--mut);font-size:11px;text-align:center;margin-top:14px}
.next-link{display:flex;align-items:center;gap:10px;margin-top:12px;padding:12px 14px;background:var(--card);border:1px solid var(--bd);border-radius:12px;text-decoration:none}
.next-link:hover{border-color:var(--acc)}
.next-link .nl-t{color:var(--acc);font-weight:700;font-size:13px;letter-spacing:.03em}
.next-link .nl-d{color:var(--mut);font-size:12px;flex:1}
.next-link .nl-a{color:var(--acc);font-weight:700;font-size:18px}
</style></head><body><div class="wrap">
<h1>NETMEDIA Subscription</h1>
<div class="sub">${dom} &middot; halaman akun <b>${u}</b></div>

<!-- INFO AKUN -->
<div class="card grid g">
  <div class="kv"><div class="k">Akun</div><div class="v">${u}</div></div>
  <div class="kv"><div class="k">Host</div><div class="v">${dom}</div></div>
  <div class="kv"><div class="k">Masa aktif</div><div class="v">$(sub_expiry_html "$exp")</div></div>
  <div class="kv"><div class="k">UUID</div><div class="v" style="font-size:12px">${uuid}</div></div>
  <div class="kv"><div class="k">Kuota / Devices</div><div class="v">$(get_env DEVICE_LIMIT 'Tanpa batas')</div></div>
  <div class="kv"><div class="k">Traffic</div><div class="v">$(sub_traffic_html "$u")</div></div>
  <div class="kv"><div class="k">Data Usage</div><div class="v">$(sub_usage_html "$u")</div></div>
  <div class="kv"><div class="k">NS Host</div><div class="v">$(copyable ns1 "${ns1}")</div></div>
  <div class="kv"><div class="k">NS Host HC</div><div class="v">$(copyable ns2 "${ns2}")</div></div>
  <div class="kv"><div class="k">Port SlowDNS</div><div class="v">UDP $(copyable p_dnstt "${pdnstt}") (NS) / UDP $(copyable p_hc "${pslow}") (NS HC)</div></div>
</div>

<!-- CREDENTIALS -->
<div class="card">
  <div class="box"><div class="pt">Kredensial Login</div>
    <div class="pw">
      <span class="k" style="color:var(--mut);font-size:13px;min-width:80px">Username</span>
      <span class="pw-val" id="user-val">${u}</span>
      <button class="cp-btn" onclick="cpy('user-val')" title="Salin">Salin</button>
    </div>
    <div class="pw" style="margin-top:6px">
      <span class="k" style="color:var(--mut);font-size:13px;min-width:80px">Password</span>
      <span class="pw-val" id="pass-val">$(sub_esc "$pass")</span>
      <button class="cp-btn" onclick="cpy('pass-val')" title="Salin">Salin</button>
    </div>
  </div>
  <div class="note">Gunakan kredensial di atas untuk login SSH, SlowDNS, dan OpenVPN.</div>
</div>

<!-- PORT LAYANAN -->
<div class="card">
  <div class="pt" style="margin-bottom:10px">Port &amp; Konfigurasi Layanan</div>

  <div class="box">
  <div class="pg"><div class="pt">SSH &amp; Tunnel</div>
$(ports_summary_html)
    <div class="pr"><span class="k">NS Host</span><span class="v">$(copyable pr_ns1 "${ns1}") / Port: $(copyable pr_pd "${pdnstt}")</span></div>
    <div class="pr"><span class="k">NS Host HC</span><span class="v">$(copyable pr_ns2 "${ns2}") / Port: $(copyable pr_ph "${pslow}")</span></div>
    <div class="pr"><span class="k">PubKey SlowDNS</span><span class="v">$(copyable pr_pub "${pub_slow}")</span></div>
  </div>
  </div>

  <!-- PAYLOADS SSH (template HTTP Custom: [crlf] [bug] [ua] [split] tetap utuh) -->
  <div class="box">
  <div class="pg"><div class="pt">SSH Payloads</div></div>
  <div class="pl-row"><span class="pl-name">WS</span><code class="pl-prev" id="pl-ws">GET / HTTP/1.1[crlf]Host: [bug][crlf]Connection: Upgrade[crlf]User-Agent: [ua][crlf]Upgrade: websocket[crlf][crlf]</code><button class="cp-btn" onclick="cpy('pl-ws')" title="Salin">Salin</button></div>
  <div class="pl-row"><span class="pl-name">WS TLS</span><code class="pl-prev" id="pl-wstls">GET wss://[bug]/ HTTP/1.1[crlf]Host: [bug][crlf]Connection: Upgrade[crlf]User-Agent: [ua][crlf]Upgrade: websocket[crlf][crlf]</code><button class="cp-btn" onclick="cpy('pl-wstls')" title="Salin">Salin</button></div>
  <div class="pl-row"><span class="pl-name">Enhanced</span><code class="pl-prev" id="pl-enh">HEAD / HTTP/1.1[crlf]Host: [bug][crlf][crlf]PATCH / HTTP/1.1[crlf]Host: [bug][crlf]Upgrade: websocket[crlf][crlf][split]HTTP/1.1[crlf][crlf]</code><button class="cp-btn" onclick="cpy('pl-enh')" title="Salin">Salin</button></div>
  <div class="note">Ganti <code>[bug]</code> otomatis oleh HTTP Custom sesuai bug host yang kamu pilih.</div>
  </div>

  <div class="box">
  <div class="pg"><div class="pt">OpenVPN &amp; ZVPN</div>
    <div class="pr"><span class="k">OpenVPN TCP</span><span class="v">${oport} (user: <code>${u}</code> / pass di atas)</span></div>
    <div class="pr"><span class="k">OpenVPN SSL (via nginx)</span><span class="v">${alt_tls} (SSL mode)</span></div>
    <div class="pr"><span class="k">ZIVPN UDP</span><span class="v">${zport}</span></div>
    <div class="pr"><span class="k">BadVPN / UDP Custom</span><span class="v">${badvpn_ports}</span></div>
  </div>
  </div>
</div>

<!-- TAB LINK -->
<div class="tabs">
  <button class="tab on" data-p="p-trojan">TROJAN</button>
  <button class="tab" data-p="p-vless">VLESS</button>
  <button class="tab" data-p="p-vmess">VMESS</button>
</div>

<div class="card pane on" id="p-trojan"><ul class="lst">${trojan_links}</ul></div>
<div class="card pane" id="p-vless"><ul class="lst">${vless_links}</ul></div>
<div class="card pane" id="p-vmess"><ul class="lst">${vmess_links}</ul></div>

<!-- DOWNLOAD -->
<div class="card">
  <div class="pt">Download Config</div>
  <a class="btn" href="/sub/${u}.ovpn" download>Unduh OpenVPN (.ovpn)</a>
  <div class="note">Import file .ovpn di aplikasi OpenVPN (Android/iOS/PC). Gunakan username &amp; password di atas.</div>
</div>

<div class="cmt">NETMEDIA &middot; ${dom}</div>

<!-- SHORTCUT KE PANEL BERIKUTNYA -->
<a class="next-link" href="/status">
  <span class="nl-t">SERVER STATUS</span>
  <span class="nl-d">resource, bandwidth, layanan &amp; info server</span>
  <span class="nl-a">›</span>
</a>

<script>
function cpy(id){const el=document.getElementById(id);navigator.clipboard.writeText(el.textContent).then(()=>{const b=el.closest('.link-row,.pw').querySelector('.cp-btn');const o=b.textContent;b.textContent='Tersalin!';setTimeout(()=>b.textContent=o,1200)})||(el.select&&document.execCommand('copy'))}
document.querySelectorAll('.tab').forEach(function(t){t.addEventListener('click',function(){
  document.querySelectorAll('.tab').forEach(function(x){x.classList.remove('on')});
  document.querySelectorAll('.pane').forEach(function(x){x.classList.remove('on')});
  t.classList.add('on');document.getElementById(t.dataset.p).classList.add('on');
})});
</script>
</div></body></html>
EOF
}

# ---- file statis (nginx root) ----
sub_write_pages() {
    local dir="$SUB_DIR" u n=0
    mkdir -p "$dir"
    # indeks: /sub/ tanpa id -> daftar akun
    sub_index_page > "$dir/index.html" 2>/dev/null || true
    while IFS='|' read -r u _ _ _ _; do
        [[ -z "$u" ]] && continue
        sub_render "$u" > "$dir/$u.html" 2>/dev/null && n=$((n+1))
        [[ "$(get_env OVPN n)" == "y" ]] && sub_ovpn_config "$u" > "$dir/$u.ovpn" 2>/dev/null || true
    done < "$USER_DB"
    msg_ok "$n halaman subscription ditulis ke $dir"
}

# Daftar akun (halaman /sub/)
sub_index_page() {
    local u list=""
    while IFS='|' read -r u _ _ _ _; do
        [[ -z "$u" ]] && continue
        list+="<a class=\"link-row\" href=\"/sub/${u}\"><span>${u}</span><span class=\"ar\">›</span></a>"
    done < "$USER_DB"
    cat <<EOF
<!doctype html><html lang="id"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>NETMEDIA · Subscription</title>
<style>
:root{--bg:#0b1220;--card:#131d2d;--fg:#dce8f8;--mut:#7a95bc;--acc:#38bdf8;--bd:#1e3050}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:14px/1.55 system-ui,Segoe UI,sans-serif;padding:16px}
.wrap{max-width:640px;margin:0 auto}h1{font-size:18px;margin:0 0 2px}.sub{color:var(--mut);font-size:12px;margin-bottom:18px}
.card{background:var(--card);border:1px solid var(--bd);border-radius:12px;padding:14px;margin-bottom:12px}
.link-row{display:flex;justify-content:space-between;padding:10px 4px;border-bottom:1px dashed rgba(30,48,80,.8);color:var(--fg);text-decoration:none}
.link-row:last-child{border-bottom:0}.ar{color:var(--mut)}
.btn{display:inline-block;margin-top:6px;padding:8px 16px;border-radius:8px;background:var(--acc);color:#04121f;font-weight:700;font-size:13px;text-decoration:none}
</style></head><body><div class="wrap">
<h1>NETMEDIA Subscription</h1>
<div class="sub">$(get_env DOMAIN xray.local) · pilih akun</div>
<div class="card">${list:-<div style="color:var(--mut)">belum ada akun</div>}</div>
<a class="btn" href="/status">SERVER STATUS</a>
</div></body></html>
EOF
}

sub_write_one() {
    local u="$1"; mkdir -p "$SUB_DIR"
    sub_render "$u" > "$SUB_DIR/$u.html" || return 1
    [[ "$(get_env OVPN n)" == "y" ]] && sub_ovpn_config "$u" > "$SUB_DIR/$u.ovpn" 2>/dev/null || true
    return 0
}

# pubkey slowdns: HANYA dibaca, tidak pernah menulis/menimpa key
sub_pubkey() {
    local f="/etc/slowdns/slowdns-server.pub"
    if [[ -s "$f" ]]; then cat "$f"; return 0; fi
    sub_pubkey_from_key /etc/slowdns/slowdns-server.key
}

sub_pubkey_from_key() {  # sub_pubkey_from_key PRIVKEY -> hex pubkey (read-only)
    local kf="$1"
    [[ -s "$kf" ]] || { echo "-"; return 0; }
    have_cmd openssl || { echo "-"; return 0; }
    local raw hex out
    raw="$(tr -d ' \n\r' < "$kf")"
    [[ "$raw" =~ ^[0-9a-fA-F]{64}$ ]] || { echo "-"; return 0; }
    # satu pipe penuh: jangan pernah simpan DER biner di variabel bash (null byte hilang)
    hex="$(printf '302e020100300506032b656e04220420%s' "$raw" | xxd -r -p \
        | openssl pkey -inform DER -pubout -outform DER 2>/dev/null \
        | xxd -p -c 200 | tr -d '\n')"
    out="${hex: -64}"
    [[ "$out" =~ ^[0-9a-f]{64}$ ]] || { echo "-"; return 0; }
    echo "$out"
}
