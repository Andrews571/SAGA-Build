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
        _pg_prof="${ROOT_DIR}/vmlinux.profdata"
        shopt -s nullglob
        if [ -n "${PGO_PROFILE_FILE:-}" ]; then
            # explicit single profile (bisecting a bad profile): relative to kernel/pgo-profiles/
            [ -f "${_pg_dir}/${PGO_PROFILE_FILE}" ] || error "PGO use: ${_pg_dir}/${PGO_PROFILE_FILE} nao existe."
            cp "${_pg_dir}/${PGO_PROFILE_FILE}" "$_pg_prof"
            log "PGO: use — ONLY ${PGO_PROFILE_FILE} (explicit)"
            export KCFLAGS="${KCFLAGS:-} -fprofile-use=${_pg_prof} -Wno-profile-instr-unprofiled -Wno-profile-instr-out-of-date -Wno-profile-instr-missing"
            cd "${ROOT_DIR}"; log "pgo integrated ✅"; return 0 2>/dev/null || exit 0
        fi
        _pg_raw=( "${_pg_dir}"/*.profraw "${_pg_dir}"/*.profraw.gz )
        if [ -f "${_pg_dir}/vmlinux.profdata" ] && [ "${#_pg_raw[@]}" -eq 0 ]; then
            # profile already merged (indexed) and nothing to add: use as is, no llvm-profdata needed
            cp "${_pg_dir}/vmlinux.profdata" "$_pg_prof"
            log "PGO: use — kernel/pgo-profiles/vmlinux.profdata (pre-merged)"
        else
            [ -f "${_pg_dir}/vmlinux.profdata" ] || [ "${#_pg_raw[@]}" -gt 0 ] || error "PGO use: nenhum kernel/pgo-profiles/vmlinux.profdata nem *.profraw[.gz] encontrado — gere um com PGO_MODE=generate primeiro."
            _pg_tmp="$(mktemp -d)"; _pg_in=()
            # an existing merged profile is merged together with every raw profile found
            [ -f "${_pg_dir}/vmlinux.profdata" ] && _pg_in+=("${_pg_dir}/vmlinux.profdata")
            for _r in "${_pg_raw[@]}"; do
                case "$_r" in
                    *.gz) gzip -dc "$_r" > "${_pg_tmp}/$(basename "${_r%.gz}")" ; _pg_in+=("${_pg_tmp}/$(basename "${_r%.gz}")") ;;
                    *)    _pg_in+=("$_r") ;;
                esac
            done
            # llvm-profdata must be at least as new as the compiler's raw profile version. Many CI
            # toolchains (e.g. Greenforce) ship none, and the runner's distro one is too old, so try the
            # toolchain's, then the system's, then build the one matching the compiler's LLVM revision.
            _pg_merge=""
            for _c in "${_pg_clang_bin}/llvm-profdata" "$(command -v llvm-profdata || true)"; do
                [ -n "$_c" ] && [ -x "$_c" ] || continue
                if "$_c" merge --sparse -o "$_pg_prof" "${_pg_in[@]}" > /dev/null 2>&1; then _pg_merge="$_c"; break; fi
            done
            if [ -z "$_pg_merge" ]; then
                _pg_rev="$("${_pg_clang_bin}/clang" --version 2>/dev/null | sed -n 's#.*llvm-project \([0-9a-f]\{12,40\}\).*#\1#p' | head -n1)"
                [ -n "$_pg_rev" ] || error "PGO use: sem llvm-profdata compativel e nao deu para descobrir a revisao do LLVM do clang."
                log "PGO: building llvm-profdata at llvm-project ${_pg_rev} (toolchain has none that can read the profile)..."
                _pg_llvm="$(mktemp -d)"
                ( cd "$_pg_llvm" && git init -q llvm && cd llvm \
                  && git remote add origin https://github.com/llvm/llvm-project.git \
                  && git fetch -q --depth 1 --filter=blob:none origin "$_pg_rev" \
                  && git checkout -q FETCH_HEAD ) || error "PGO: fetch of llvm-project ${_pg_rev} failed."
                ( cd "$_pg_llvm" && cmake -G Ninja llvm/llvm -B bld -DCMAKE_BUILD_TYPE=Release -DLLVM_TARGETS_TO_BUILD=host \
                    -DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_INCLUDE_DOCS=OFF \
                    -DLLVM_ENABLE_ASSERTIONS=OFF > /dev/null \
                  && ninja -C bld llvm-profdata > /dev/null ) || error "PGO: building llvm-profdata failed."
                _pg_merge="${_pg_llvm}/bld/bin/llvm-profdata"
                "$_pg_merge" merge --sparse -o "$_pg_prof" "${_pg_in[@]}" || error "PGO use: llvm-profdata merge failed."
            fi
            rm -rf "$_pg_tmp"
            log "PGO: use — ${#_pg_in[@]} perfil(is) fundido(s) com ${_pg_merge} ✅"
        fi
        export KCFLAGS="${KCFLAGS:-} -fprofile-use=${_pg_prof} -Wno-profile-instr-unprofiled -Wno-profile-instr-out-of-date -Wno-profile-instr-missing"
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
