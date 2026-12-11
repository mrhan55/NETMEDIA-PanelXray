#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/license.sh
#  Validasi password installer.
#  * Password bake bawaan: base64 di bawah (decode saat runtime)
#  * Jika admin mengganti via menu, hash SHA-256 disimpan di
#    LICENSE_PASS dan bake default tidak berlaku lagi.
# ============================================================

LICENSE_BAKE_PASS_B64="a2F0c3VraQ=="

license_hash() {  # license_hash STRING -> sha256 hex
    printf '%s' "$1" | sha256sum | awk '{print $1}'
}

license_bake_pass() {
    printf '%s' "$LICENSE_BAKE_PASS_B64" | base64 -d 2>/dev/null || printf '%s' "$LICENSE_BAKE_PASS_B64" | python3 -c 'import sys,base64; sys.stdout.write(base64.b64decode(sys.stdin.read()).decode())'
}

license_check() {  # license_check INPUT_PASSWORD -> 0 jika valid
    local input_pass="$1" stored bake
    [[ -z "$input_pass" ]] && return 1
    stored="$(get_env LICENSE_PASS "")"
    if [[ -n "$stored" ]]; then
        [[ "$stored" == "$(license_hash "$input_pass")" ]] && return 0
        return 1
    fi
    bake="$(license_bake_pass)"
    [[ "$input_pass" == "$bake" ]]
}

license_set() {  # license_set PASSWORD_BARU (simpan hash, bukan plain)
    set_env LICENSE_PASS "$(license_hash "$1")"
    log "password lisensi installer diubah"
}
