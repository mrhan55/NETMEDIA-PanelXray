#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/ports.sh
#  Satu sumber kebenaran untuk port & layanan di panel.
#  Dipakai lib/sub.sh (halaman akun) dan lib/gen-status.sh.
#
#  Semua nilai dibaca dari env (/etc/netmedia-panel/env) hasil
#  installer, jadi apa yang diubah di server ikut berubah di
#  panel setelah halaman di-generate ulang.
# ============================================================

# Daftar "angka angka ..." -> "angka, angka"
ports_csv() { local s="$1"; [[ -n "$s" ]] && echo "${s// /, }" || true; }

# HTML escape minimal
html_esc() { local s="$1"; s="${s//&/&amp;}"; s="${s//</&lt;}"; s="${s//>/&gt;}"; s="${s//\"/&quot;}"; echo "$s"; }

# Elem HTML yang bisa disalin: <code id="ID">ISI</code> + tombol.
# cpy() sudah ada di sub.sh/gen-status.sh; kalau tidak, tombol tanpa aksi.
copyable() {  # copyable ID LABEL
    local id="$1" label="$2"
    printf '<code id="%s">%s</code><button class="cp-btn" onclick="cpy('"'"'%s'"'"')" title="Salin">Salin</button>' \
        "$id" "$(html_esc "$label")" "$id"
}

# Ringkasan port untuk halaman akun:
#   ports_summary_html  -> baris "kunci: nilai" siap tempel di template
#   ports_missing_html  -> daftar layanan yang punya port tapi unitnya mati
ports_summary_html() {
    local dom ptls pntls palt_tls palt_ntls pdb pssh pdnstt phc pslow_udp
    local squid_ports badvpn_ports oport ovpn_udp zport hcr bhttp
    dom="$(get_env DOMAIN xray.local)"
    ptls="$(get_env PORT_TLS 443)"; pntls="$(get_env PORT_NONTLS 80)"
    palt_tls="$(ports_csv "$(get_env PORT_ALT_TLS '8443')")"
    palt_ntls="$(ports_csv "$(get_env PORT_ALT_NTLS '2086 8080 8880')")"
    pdb="$(get_env PORT_DB 143)"; pssh="$(get_env SSH_WS_PATH /ssh)"
    pdnstt="$(get_env PORT_DNSTT 5300)"; phc="$(get_env PORT_SLOWDNS 5301)"
    squid_ports="$(ports_csv "$(get_env SQUID_PORTS '3128 8000')")"
    badvpn_ports="$(ports_csv "$(get_env UDPGW_PORTS '7100 7200 7300')")"
    oport="$(ports_csv "$(ovpn_ports 2>/dev/null)")"
    ovpn_udp="$(ports_csv "$(ovpn_ports_udp 2>/dev/null)")"
    zport="$(get_env ZIVPN_PORT 5667)"
    hcr="$(ports_csv "$(get_env HCR_PORTS '')")"
    bhttp="$(ports_csv "$(get_env BHTTP_PORTS '')")"

    cat <<EOF
<div class="pr"><span class="k">SSH WS (TLS)</span><span class="v">${ptls} — path <code>${pssh}</code></span></div>
<div class="pr"><span class="k">SSH WS (non-TLS)</span><span class="v">${pntls} — path <code>${pssh}</code></span></div>
<div class="pr"><span class="k">SSH WS SSL alternatif</span><span class="v">${palt_tls}</span></div>
<div class="pr"><span class="k">SSH WS non-TLS alternatif</span><span class="v">${palt_ntls}</span></div>
<div class="pr"><span class="k">SSH Dropbear</span><span class="v">${pdb}</span></div>
<div class="pr"><span class="k">Squid</span><span class="v">${squid_ports}</span></div>
<div class="pr"><span class="k">UDP Custom (udpgw)</span><span class="v">${badvpn_ports}</span></div>
<div class="pr"><span class="k">OpenVPN TCP</span><span class="v">${oport}</span></div>
<div class="pr"><span class="k">OpenVPN UDP</span><span class="v">${ovpn_udp}</span></div>
<div class="pr"><span class="k">ZIVPN UDP</span><span class="v">${zport}</span></div>
<div class="pr"><span class="k">SlowDNS</span><span class="v">UDP ${pdnstt} (NS) · UDP ${phc} (NS HC)</span></div>
<div class="pr"><span class="k">HCR</span><span class="v">${hcr:-—}</span></div>
<div class="pr"><span class="k">BHTTP</span><span class="v">${bhttp:-—}</span></div>
EOF
}
