#!/usr/bin/env bash

# ======================================================
# 🧪 ADDON — mega_port_test (SAGA / Malachite)
# ======================================================
# Pacote de backports e correcoes pos-6.1 para o android14-6.1 do POCO X7
# (MT6878), aplicado SOBRE a cadeia padrao (eevdf-bore, mglru, le9uo,
# kcompressd, ...). Cada patch em patches/NNNN-*.patch e independente,
# idempotente (reverse dry-run) e verificado contra a arvore real.
# Ver docs/MEGA-PORT-TEST.md para a lista, a fonte e o status de cada um.
#
# Patches ausentes ou que nao aplicam param o build: este addon e para
# TESTE, entao falhar alto e melhor que entregar um kernel pela metade.

ADDON_DIR="$(dirname "${BASH_SOURCE[0]}")"

log "🧪 mega_port_test: applying backports..."
cd "${KERNEL_SRC}"

shopt -s nullglob
_mp_patches=( "${ADDON_DIR}"/patches/*.patch )
[ "${#_mp_patches[@]}" -gt 0 ] || error "MEGA_PORT_TEST: no patches found in ${ADDON_DIR}/patches"

_mp_applied=0; _mp_skipped=0
for _mp in "${_mp_patches[@]}"; do
    _mp_name="$(basename "$_mp")"
    if patch -p1 --fuzz=0 --dry-run --reverse < "$_mp" > /dev/null 2>&1; then
        log "MEGA_PORT_TEST: ${_mp_name}: already applied, skipping."
        _mp_skipped=$((_mp_skipped + 1))
    elif patch -p1 --fuzz=0 --dry-run --forward < "$_mp" > /dev/null 2>&1; then
        patch -p1 --fuzz=0 --forward < "$_mp" > /dev/null || error "MEGA_PORT_TEST: ${_mp_name}: apply failed!"
        log "MEGA_PORT_TEST: ${_mp_name}: applied ✅"
        _mp_applied=$((_mp_applied + 1))
    else
        error "MEGA_PORT_TEST: ${_mp_name}: does not apply cleanly — a cadeia anterior mudou?"
    fi
done
unset _mp _mp_name _mp_patches
cd "${ROOT_DIR}"
log "mega_port_test integrated ✅ (${_mp_applied} applied, ${_mp_skipped} already present)"
