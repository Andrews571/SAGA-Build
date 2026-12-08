#!/usr/bin/env bash

# ======================================================
# 📈 ADDON — pgo (SAGA / Malachite)
# ======================================================
# Suporte a Profile Guided Optimization no kernel 6.1.
#
#   PGO_MODE=generate     kernel instrumentado (-fprofile-generate, CONFIG_PGO_CLANG). Em runtime:
#                           mount -t debugfs none /sys/kernel/debug
#                           echo 1 > /sys/kernel/debug/pgo/reset        # opcional, zera contadores
#                           ... usar o aparelho ...
#                           cat /sys/kernel/debug/pgo/vmlinux.profraw > /sdcard/vmlinux.profraw
#   PGO_MODE=use          build normal otimizado com o perfil: todo kernel/pgo-profiles/*.profraw (ou
#                         *.profraw.gz) e fundido com o llvm-profdata do clang do CI em vmlinux.profdata
#                         e passado como -fprofile-use. Perfil de fonte/config diferente so perde
#                         precisao (funcoes sem match sao ignoradas), nao quebra o build.
#   PGO_MODE=autofdo_use  build otimizado com perfil de amostragem (kernel/pgo-profiles/vmlinux.afdo,
#                         formato LLVM sample profile) via -fprofile-sample-use.
#   PGO_MODE=autofdo_collect  build normal + info de debug/discriminators p/ amostrar com perf/simpleperf.
#
# So muda geracao de codigo (generate adiciona codigo de contagem): nenhum layout de struct publico, CRC
# ou KMI e alterado. Ver docs/PGO.md.

ADDON_DIR="$(dirname "${BASH_SOURCE[0]}")"
PGO_MODE="${PGO_MODE:-generate}"

log "📈 pgo: installing kernel/pgo support (mode=${PGO_MODE})..."
cd "${KERNEL_SRC}"

# 1) hooks (Makefile, Makefile.lib, vmlinux.lds.h, Kconfig, kernel/Makefile)
_pg_patch="${ADDON_DIR}/patches/0001-pgo-clang-hooks.patch"
if patch -p1 --fuzz=0 --dry-run --reverse < "$_pg_patch" > /dev/null 2>&1; then
    log "PGO: hooks already applied, skipping."
elif patch -p1 --fuzz=0 --dry-run --forward < "$_pg_patch" > /dev/null 2>&1; then
    patch -p1 --fuzz=0 --forward < "$_pg_patch" > /dev/null || error "PGO: hook patch failed!"
    log "PGO: hooks applied ✅"
else
    error "PGO: hook patch does not apply cleanly — Makefile/lds/Kconfig changed upstream?"
fi

# 2) arquivos novos (new/<caminho com / trocado por __>), sempre sobrescritos (cmp)
mkdir -p kernel/pgo
for _pf in "${ADDON_DIR}"/new/*; do
    [ -f "$_pf" ] || continue
    _pf_dest="$(basename "$_pf" | sed 's/__/\//g')"
    cmp -s "$_pf" "${KERNEL_SRC}/${_pf_dest}" 2>/dev/null || cp "$_pf" "${KERNEL_SRC}/${_pf_dest}" || error "PGO: copy failed: ${_pf_dest}"
done
log "PGO: kernel/pgo files in place ✅"

# 3) modo
_pg_dir="${ROOT_DIR}/kernel/pgo-profiles"
_pg_clang_bin="${TOOL_CLANG_DIR:-}/bin"
case "${PGO_MODE}" in
    generate)
        log "PGO: generate — kernel instrumentado (defconfig liga CONFIG_PGO_CLANG; LTO forcado para NONE, CFI mantido)."
        ;;
    use)
        shopt -s nullglob
        _pg_raw=( "${_pg_dir}"/*.profraw "${_pg_dir}"/*.profraw.gz )
        [ "${#_pg_raw[@]}" -gt 0 ] || error "PGO use: nenhum kernel/pgo-profiles/*.profraw[.gz] encontrado — gere um com PGO_MODE=generate primeiro."
        _pg_prof="${ROOT_DIR}/vmlinux.profdata"
        _pg_merge="${_pg_clang_bin}/llvm-profdata"
        [ -x "$_pg_merge" ] || _pg_merge="$(command -v llvm-profdata || true)"
        [ -n "$_pg_merge" ] || error "PGO use: llvm-profdata nao encontrado no toolchain do CI."
        _pg_tmp="$(mktemp -d)"; _pg_in=()
        for _r in "${_pg_raw[@]}"; do
            case "$_r" in
                *.gz) gzip -dc "$_r" > "${_pg_tmp}/$(basename "${_r%.gz}")" ; _pg_in+=("${_pg_tmp}/$(basename "${_r%.gz}")") ;;
                *)    _pg_in+=("$_r") ;;
            esac
        done
        "$_pg_merge" merge --sparse -o "$_pg_prof" "${_pg_in[@]}" || error "PGO use: llvm-profdata merge falhou (versao do raw profile incompativel com o llvm-profdata do toolchain?)"
        rm -rf "$_pg_tmp"
        export KCFLAGS="${KCFLAGS:-} -fprofile-use=${_pg_prof} -Wno-profile-instr-unprofiled -Wno-profile-instr-out-of-date -Wno-profile-instr-missing"
        log "PGO: use — ${#_pg_raw[@]} perfil(is) fundido(s) em ${_pg_prof} ✅"
        ;;
    autofdo_use)
        _pg_afdo="${_pg_dir}/vmlinux.afdo"
        [ -f "$_pg_afdo" ] || error "PGO autofdo_use: ${_pg_afdo} nao existe."
        export KCFLAGS="${KCFLAGS:-} -fprofile-sample-use=${_pg_afdo} -fprofile-sample-accurate -Wno-backend-plugin -Wno-profile-sample-unused -Wno-profile-sample-accurate"
        log "PGO: autofdo_use — ${_pg_afdo} ✅"
        ;;
    autofdo_collect)
        export KCFLAGS="${KCFLAGS:-} -fdebug-info-for-profiling -mllvm -enable-fs-discriminator=true -mllvm -improved-fs-discriminator=true"
        log "PGO: autofdo_collect — discriminators/debug-info p/ amostragem ✅"
        ;;
    *) error "PGO: PGO_MODE invalido '${PGO_MODE}' (generate|use|autofdo_use|autofdo_collect)" ;;
esac
cd "${ROOT_DIR}"
log "pgo integrated ✅"
