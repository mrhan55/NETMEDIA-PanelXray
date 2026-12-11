#!/usr/bin/env bash
# ============================================================
#  NETMEDIA-PanelXray — lib/license.sh
#  Validasi username/password installer.
#  - Username BAKE   : katsuki (wajib sama, case-insensitive)
#  - Password        : opsional, dicek jika LICENSE_HASH ter-set
# ============================================================

BAKE_USER="katsuki"

license_check() {
    local input_user="$1" input_pass="$2"
    local auth_user auth_hash

    # Username wajib cocok dengan bake user
    if [[ "${input_user,,}" != "${BAKE_USER}" ]]; then
        return 1
    fi

    # Password dicek hanya jika hash sudah di-set
    auth_hash=$(get_env LICENSE_HASH "")
    if [[ -n "$auth_hash" ]]; then
        local calc
        calc=$(printf '%s' "$input_pass" | sha256sum | awk '{print $1}')
        [[ "$calc" == "$auth_hash" ]] || return 1
    fi
    return 0
}

license_required() {
    # Selalu butuh validasi (karena bake user aktif)
    return 0
}

license_set() {  # license_set PASSWORD
    local h
    h=$(printf '%s' "$1" | sha256sum | awk '{print $1}')
    set_env LICENSE_USER "${BAKE_USER}"
    set_env LICENSE_HASH "$h"
    log "license user di-set: ${BAKE_USER}"
}
