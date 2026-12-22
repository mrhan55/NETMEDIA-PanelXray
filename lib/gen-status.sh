#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/gen-status.sh
#  Halaman SERVER STATUS (statis, ditulis ke $PANEL_DIR/status.html).
#  Tema sama dengan halaman subscription (lib/sub.sh).
#  Isi: resources (CPU/RAM/disk), bandwidth vnstat, status layanan,
#       info server. Di-refresh otomatis oleh cron.
#  Pakai: bash lib/gen-status.sh [OUTFILE]
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$SCRIPT_DIR/lib/common.sh"

OUTFILE="${1:-$PANEL_DIR/status.html}"
DOMAIN="$(get_env DOMAIN xray.local)"

# ---------- Resources ----------
cpu_pct() {
    local u1 n1 s1 i1 w1 q1 sq1 st1 _ \
          u2 n2 s2 i2 w2 q2 sq2 st2
    read -r _ u1 n1 s1 i1 w1 q1 sq1 st1 _ < /proc/stat
    sleep 0.2
    read -r _ u2 n2 s2 i2 w2 q2 sq2 st2 _ < /proc/stat
    local busy=$(( (u2+n2+s2+w2+q2+sq2+st2) - (u1+n1+s1+w1+q1+sq1+st1) ))
    local total=$(( busy + (i2-i1) ))
    (( total > 0 )) || total=1
    echo $(( busy * 100 / total ))
}
mem_used()  { awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2} END{print (t-a)*1024}' /proc/meminfo; }
mem_total() { awk '/^MemTotal:/{print $2*1024}' /proc/meminfo; }
disk_used() { df -Pk / | awk 'NR==2{print $3*1024}'; }
disk_total(){ df -Pk / | awk 'NR==2{print $2*1024}'; }
uptime_s()  { cut -d' ' -f1 /proc/uptime | cut -d. -f1; }
load_avg()  { cut -d' ' -f1-3 /proc/loadavg; }
os_name()   { (. /etc/os-release 2>/dev/null && echo "$PRETTY_NAME") || uname -s; }
kernel()    { uname -r; }
arch()      { uname -m; }
virt()      { systemd-detect-virt 2>/dev/null || echo "-"; }
cpu_model() { awk -F: '/model name/{gsub(/^ +/,"",$2); print $2; exit}' /proc/cpuinfo; }
cores()     { nproc 2>/dev/null || grep -c ^processor /proc/cpuinfo; }
tz_name()   { cat /etc/timezone 2>/dev/null || timedatectl show -p Timezone --value 2>/dev/null || date +%Z; }
pub_loc() {  # lokasi + ISP/ASN dari ipinfo (tanpa menampilkan IP)
    local j city region country org
    j="$(curl -s -m 8 https://ipinfo.io/json 2>/dev/null || true)"
    city="$(printf '%s' "$j" | python3 -c 'import json,sys
try: print(json.load(sys.stdin).get("city",""))
except Exception: print("")' 2>/dev/null)"
    region="$(printf '%s' "$j" | python3 -c 'import json,sys
try: print(json.load(sys.stdin).get("region",""))
except Exception: print("")' 2>/dev/null)"
    org="$(printf '%s' "$j" | python3 -c 'import json,sys
try: o=json.load(sys.stdin).get("org","") or ""
except Exception: o=""
# "AS16509 Amazon.com, Inc." -> "Amazon.com (AS16509)"
import re
m=re.match(r"^(AS\d+)\s+(.*)$", o)
print(f"{m.group(2)} ({m.group(1)})" if m else o)' 2>/dev/null)"
    local loc="${city}"
    [[ -n "$loc" && -n "$region" && "$loc" != "$region" ]] && loc="$loc, $region"
    [[ -n "$loc" && -n "$org" ]] && loc="$loc · $org"
    echo "${loc:--}"
}

# ---------- Bandwidth (vnstat) ----------
bw_today_rx()  { vnstat_json day rx; }
bw_today_tx()  { vnstat_json day tx; }
bw_month_rx()  { vnstat_json month rx; }
bw_month_tx()  { vnstat_json month tx; }
vnstat_json() {  # vnstat_json day|month rx|tx  -> byte (integer)
    local period="$1" dir="$2" iface
    have_cmd vnstat || { echo 0; return 0; }
    iface="$(ip route 2>/dev/null | awk '/^default/{print $5; exit}')"
    iface="${iface:-eth0}"
    vnstat -i "$iface" --json 2>/dev/null | python3 -c '
import json, sys
period, direction = sys.argv[1], sys.argv[2]
try:
    d = json.load(sys.stdin)
except Exception:
    print(0); raise SystemExit
rows = d.get("traffic", {}).get(period + "s", [])
if not rows:
    print(0); raise SystemExit
try:
    print(int(rows[-1].get(direction, 0)))
except Exception:
    print(0)
' "$period" "$dir" 2>/dev/null || echo 0
}

# ---------- Layanan ----------
svc_line() {  # svc_line LABEL UNIT
    local label="$1" unit="$2" st
    if have_systemd; then
        st="$(systemctl is-active "$unit" 2>/dev/null || true)"
    else
        st="$(svc status "$unit" 2>/dev/null | head -1 || true)"
    fi
    case "$st" in
        active|running*) printf '      <div><span><span class="n">%s</span></span><span class="st online">online</span></div>\n' "$label" ;;
        inactive|failed|dead|"") printf '      <div><span><span class="n">%s</span></span><span class="st offline">offline</span></div>\n' "$label" ;;
        *) printf '      <div><span><span class="n">%s</span><span class="c">%s</span></span><span class="st partial">%s</span></div>\n' "$label" "$st" "$st" ;;
    esac
}
ovpn_running() {
    have_systemd || { echo 0; return 0; }
    systemctl list-units 'openvpn@*' --state=active --no-legend 2>/dev/null | wc -l
}
ovpn_total() {
    # Jumlah instance = jumlah port di OVPN_PORTS; fallback ke unit aktif.
    local n; n="$(get_env OVPN_PORTS '1194 2200' | wc -w)"
    (( n > 0 )) || n="$(ovpn_running)"
    echo "$n"
}
xray_proto_running() {  # jumlah protokol aktif: VLESS, VMESS, TROJAN (inbound, atau user di config)
    local conf="$PANEL_DIR/conf/config.json" list=""
    if [[ -s "$conf" ]] && command -v python3 >/dev/null 2>&1; then
        list="$(python3 -c '
import json, sys
try:
    d = json.load(open(sys.argv[1]))
except Exception:
    sys.exit(0)
protos = set()
for ib in d.get("inbounds", []):
    p = (ib.get("protocol") or "").lower()
    if p in ("vless", "vmess", "trojan"):
        if ib.get("settings", {}).get("clients"):
            protos.add(p)
        elif p != "vmess" and p != "trojan":
            protos.add(p)
print(" ".join(sorted(protos)))
' "$conf" 2>/dev/null)"
    fi
    if [[ -z "$list" ]] && [[ -s "$PANEL_DIR/users.db" ]]; then
        # fallback: protokol yang tercatat di users.db
        list="$(cut -d'|' -f5 "$PANEL_DIR/users.db" 2>/dev/null | tr ',' '\n' | sort -u | tr '\n' ' ')"
    fi
    local n=0 p
    for p in vless vmess trojan; do
        [[ " $list " == *" $p "* ]] && n=$((n + 1))
    done
    echo "$n"
}

# ---------- Render ----------
up="$(uptime_s)"; up_d=$(( up / 86400 )); up_h=$(( (up % 86400) / 3600 )); up_m=$(( (up % 3600) / 60 ))
uptime_txt="$( ((up_d)) && printf '%dd ' "$up_d" )$( ((up_d || up_h)) && printf '%dh ' "$up_h" )${up_m}m"

cpu="$(cpu_pct)"
cpu="$(as_int "$cpu")"
mu="$(as_int "$(mem_used)")"; mt="$(as_int "$(mem_total)")"; mem_pct=$(( mt > 0 ? mu * 100 / mt : 0 ))
du="$(as_int "$(disk_used)")"; dt="$(as_int "$(disk_total)")"; disk_pct=$(( dt > 0 ? du * 100 / dt : 0 ))
brx="$(as_int "$(bw_today_rx)")"; btx="$(as_int "$(bw_today_tx)")"
mrx="$(as_int "$(bw_month_rx)")"; mtx="$(as_int "$(bw_month_tx)")"
svc_units=( "Xray:netmedia-xray" "Nginx:nginx" "Dropbear:netmedia-dropbear" "Bot:netmedia-bot" \
            "SlowDNS dnstt:netmedia-dnstt" "SlowDNS hc:netmedia-dnstt-hc" "UDPGW:netmedia-udpgw" \
            "Squid:squid" "DNSDist:dnsdist" )
[[ -f /etc/systemd/system/zivpn.service ]] && svc_units+=( "ZiVPN:zivpn" )
online=0; total_svc=0

{
cat <<EOF
<!doctype html>
<html lang="id"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="refresh" content="60">
<title>NETMEDIA · Server Status</title>
<style>
:root{--bg:#0b1220;--card:#131d2d;--card2:#0d1624;--fg:#dce8f8;--mut:#7a95bc;--acc:#38bdf8;--ok:#22c55e;--bad:#ef4444;--bd:#1e3050;--ln:#0a1627}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:14px/1.55 system-ui,Segoe UI,sans-serif;padding:16px}
a{color:var(--acc);text-decoration:none}
.wrap{max-width:900px;margin:0 auto}
h1{font-size:18px;margin:0 0 2px}.sub{color:var(--mut);font-size:12px;margin-bottom:18px}
.card{background:var(--card);border:1px solid var(--bd);border-radius:12px;padding:14px;margin-bottom:12px}
.box{background:var(--card2);border:1px solid var(--bd);border-radius:8px;padding:10px 12px;margin:8px 0}
.pt{color:var(--acc);font-size:11px;text-transform:uppercase;letter-spacing:.06em;font-weight:700;margin-bottom:4px}
.badge{font-size:10px;padding:2px 8px;border-radius:999px;vertical-align:middle}
.badge.ok{background:rgba(34,197,94,.15);color:var(--ok);border:1px solid rgba(34,197,94,.4)}
.badge.bad{background:rgba(239,68,68,.15);color:var(--bad);border:1px solid rgba(239,68,68,.4)}
.muted{color:var(--mut);font-size:12px;font-weight:400}
.res>div{padding:6px 0;display:grid;grid-template-columns:64px 1fr auto;gap:12px;align-items:center}
.res .k{color:var(--mut);text-transform:lowercase}
.res .v{font-variant-numeric:tabular-nums;font-weight:700;text-align:right;min-width:92px}
.res .v small{color:var(--mut);font-weight:400;font-size:12px}
.bar{height:4px;background:var(--ln);border:1px solid var(--bd);border-radius:999px;overflow:hidden}
.bar i{display:block;height:100%;background:var(--acc);border-radius:999px}
.bar.hot i{background:var(--bad)}
.two>div{padding:6px 0;display:flex;flex-wrap:wrap;align-items:baseline;gap:0 8px;border-bottom:1px dashed rgba(30,48,80,.8)}
.two>div:last-child{border-bottom:0}
.two .k{flex:1 0 auto;color:var(--mut);text-transform:lowercase;white-space:nowrap}
.two .v{font-weight:700;font-variant-numeric:tabular-nums}
.two .s{flex-basis:100%;text-align:right;font-size:12px;color:var(--mut)}
.svc>div{padding:6px 0;display:flex;justify-content:space-between;align-items:baseline;gap:8px;border-bottom:1px dashed rgba(30,48,80,.8);font-size:13px}
.svc>div:last-child{border-bottom:0}
.svc .n{font-weight:700}
.svc .c{color:var(--mut);font-size:12px;margin-left:8px}
.svc .st{font-size:12px;display:flex;align-items:center;gap:6px;text-transform:lowercase}
.svc .st:before{content:"●"}
.svc .st.online{color:var(--ok)}.svc .st.offline{color:var(--bad)}.svc .st.partial{color:#e8c170}
.rows>div{padding:4px 0;display:flex;align-items:baseline;gap:8px;border-bottom:1px dashed rgba(30,48,80,.6)}
.rows>div:last-child{border-bottom:0}
.rows .k{flex:1 0 auto;color:var(--mut);text-transform:lowercase;white-space:nowrap}
.rows .v{text-align:right;font-weight:600;word-break:break-all;font-variant-numeric:tabular-nums}
.live{color:var(--mut);font-size:12px;text-align:center}
.live:before{content:"● ";color:var(--ok)}
.cmt{color:var(--mut);font-size:11px;text-align:center;margin-top:14px}
.btn{display:inline-block;margin:4px 4px 0 0;padding:8px 16px;border-radius:8px;background:var(--acc);color:#04121f;font-weight:700;font-size:13px}
</style></head><body><div class="wrap">
<h1>Server Status</h1>
<div class="sub">${DOMAIN} · $(pub_loc) · $(os_name)</div>

<div class="card res">
  <div><span class="k">cpu</span><div class="bar $(( cpu >= 85 )) && echo hot"><i style="width:${cpu}%"></i></div><span class="v">${cpu}% <small>$(cores) core</small></span></div>
  <div><span class="k">memory</span><div class="bar $(( mem_pct >= 85 )) && echo hot"><i style="width:${mem_pct}%"></i></div><span class="v">$(fmt_bytes "$mu")<small> / $(fmt_bytes "$mt")</small></span></div>
  <div><span class="k">disk</span><div class="bar $(( disk_pct >= 85 )) && echo hot"><i style="width:${disk_pct}%"></i></div><span class="v">$(fmt_bytes "$du")<small> / $(fmt_bytes "$dt")</small></span></div>
</div>

<div class="pt">Bandwidth</div>
<div class="card two">
  <div><span class="k">Today</span><span class="v">$(fmt_bytes "$(( $(bw_today_rx) + $(bw_today_tx) ))")</span><span class="s">↓ $(fmt_bytes "$(bw_today_rx)") · ↑ $(fmt_bytes "$(bw_today_tx)")</span></div>
  <div><span class="k">This month</span><span class="v">$(fmt_bytes "$(( $(bw_month_rx) + $(bw_month_tx) ))")</span><span class="s">↓ $(fmt_bytes "$(bw_month_rx)") · ↑ $(fmt_bytes "$(bw_month_tx)")</span></div>
</div>

<div class="pt">Services</div>
<div class="card svc">
EOF
for pair in "${svc_units[@]}"; do
    label="${pair%%:*}"; unit="${pair##*:}"
    if [[ "$label" == "Xray" ]]; then
        xr_n="$(xray_proto_running)"
        if [[ "$(systemctl is-active netmedia-xray 2>/dev/null || true)" == "active" ]]; then
            printf '      <div><span><span class="n">Xray</span><span class="c">%s/3 running</span></span><span class="st online">online</span></div>\n' "$xr_n"
        else
            printf '      <div><span><span class="n">Xray</span></span><span class="st offline">offline</span></div>\n'
        fi
        continue
    fi
    svc_line "$label" "$unit"
done
ovpn_n="$(ovpn_running)"; ovpn_t="$(ovpn_total)"
if (( ovpn_n > 0 )); then
    printf '      <div><span><span class="n">OpenVPN</span><span class="c">%s/%s running</span></span><span class="st online">online</span></div>\n' "$ovpn_n" "$ovpn_t"
else
    printf '      <div><span><span class="n">OpenVPN</span></span><span class="st offline">offline</span></div>\n'
fi
cat <<EOF
</div>

<div class="pt">Server</div>
<div class="card rows">
  <div><span class="k">os</span><span class="v">$(os_name)</span></div>
  <div><span class="k">kernel</span><span class="v">$(kernel)</span></div>
  <div><span class="k">architecture</span><span class="v">$(arch)</span></div>
  <div><span class="k">virtualization</span><span class="v">$(virt)</span></div>
  <div><span class="k">cpu</span><span class="v">$(cpu_model)</span></div>
  <div><span class="k">uptime</span><span class="v">${uptime_txt}</span></div>
  <div><span class="k">load</span><span class="v">$(load_avg)</span></div>
  <div><span class="k">server time</span><span class="v">$(date '+%Y-%m-%d %H:%M:%S')</span></div>
  <div><span class="k">timezone</span><span class="v">$(tz_name)</span></div>
</div>
<div class="live">Live · uptime ${uptime_txt} · updated $(date '+%H:%M:%S') $(tz_name)</div>
<div class="card" style="margin-top:12px"><a class="btn" href="/sub/" id="back-btn" onclick="back(event)">‹ Kembali</a></div>
<div class="cmt">NETMEDIA &middot; ${DOMAIN}</div>
</div>
<script>
// Kembali ke halaman user kalau /status dibuka dari sana, selain itu ke daftar.
function back(e){
  var r=document.referrer||"", a=document.getElementById("back-btn");
  if(r.indexOf(location.origin+"/sub/")===0){e.preventDefault();location.href=r}
  else{a.href="/sub/"}
}
</script>
</body></html>
EOF
} > "$OUTFILE.tmp"
mv -f "$OUTFILE.tmp" "$OUTFILE"
chmod 644 "$OUTFILE" 2>/dev/null || true
