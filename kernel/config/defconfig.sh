#!/usr/bin/env bash
# ======================================================
# ✨ SAGA — Kernel Config
# Applied after gki_defconfig via scripts/config
# ======================================================

config() {
    "${KERNEL_SRC}/scripts/config" --file "${OUT_DIR}/.config" "$@"
}

# Merge SAGA fragment
log "Merging saga.fragment..."
"${KERNEL_SRC}/scripts/kconfig/merge_config.sh" -m -O "${OUT_DIR}" \
    "${OUT_DIR}/.config" \
    "${SAGA_PATCH_DIR}/kernel/config/saga.fragment"
log "Fragment merged ✅"

# LTO
if [ "${LTO_MODE}" = "THIN" ]; then
    config --disable CONFIG_LTO_CLANG_NONE
    config --enable  CONFIG_LTO_CLANG_THIN
    log "LTO: THIN ✅"
elif [ "${LTO_MODE}" = "FULL" ]; then
    config --disable CONFIG_LTO_CLANG_NONE
    config --disable CONFIG_LTO_CLANG_THIN
    config --enable  CONFIG_LTO_CLANG_FULL
    log "LTO: FULL ✅"
else
    # Covers both the explicit "NONE" value and any unrecognized value —
    # NONE is the safe fallback either way, only the log line differs.
    [ "${LTO_MODE}" = "NONE" ] \
        || warn "Unknown LTO_MODE value '${LTO_MODE}', defaulting to NONE"
    config --enable  CONFIG_LTO_CLANG_NONE
    config --disable CONFIG_LTO_CLANG_THIN
    log "LTO: NONE ✅"
fi

log "SAGA defconfig applied ✅"

# pgo addon, generate mode: instrumented kernel. Counters are per-function CFG based (IR PGO), so a
# profile taken without LTO stays valid for the LTO build; forcing NONE keeps the instrumented build
# smaller/faster. CFI (KCFI) MUST stay on: vendor modules are built with KCFI and check a type hash at the
# word before every indirect-call target; a kernel without CFI has no hash there -> BRK trap at the first
# module indirect call (seen: mtk_syst_handler, bootloop). Needs debugfs to expose the profile.
if [ "${PGO_MODE:-off}" = "generate" ]; then
    config --disable CONFIG_LTO_CLANG_THIN
    config --disable CONFIG_LTO_CLANG_FULL
    config --enable  CONFIG_LTO_CLANG_NONE
    config --enable  CONFIG_DEBUG_FS
    config --enable  CONFIG_PGO_CLANG
    log "PGO: generate — CONFIG_PGO_CLANG=y, DEBUG_FS=y, LTO off, CFI kept ✅"
fi

# DAMON_RECLAIM / DAMON_LRU_SORT are compiled in via the fragment above,
# but each only activates through its own module_param ("enabled",
# defaulting to false) — there's no Kconfig default for that, the kernel
# devs' own comment says it's meant to be set "via command line". Append
# it to CONFIG_CMDLINE (string config, must read-then-append or we'd
# clobber the existing console=/kasan.*/kvm-arm.* params already there).
# CONFIG_CMDLINE_EXTEND=y means this still gets merged with whatever
# cmdline the bootloader/vendor_boot provides on top of this.
DAMON_CMDLINE_EXTRA="damon_reclaim.enabled=1 damon_lru_sort.enabled=1"
CURRENT_CMDLINE=$(config --state CONFIG_CMDLINE 2>/dev/null | tr -d '"' || true)
if echo "$CURRENT_CMDLINE" | grep -q "damon_reclaim.enabled"; then
    log "DAMON: cmdline params already present ✅"
elif [ -z "$CURRENT_CMDLINE" ] || [ "$CURRENT_CMDLINE" = "undef" ]; then
    warn "DAMON: CONFIG_CMDLINE state unknown — skipping cmdline patch"
else
    config --set-str CONFIG_CMDLINE "${CURRENT_CMDLINE} ${DAMON_CMDLINE_EXTRA}"
    log "DAMON: reclaim+lru_sort enabled via CONFIG_CMDLINE ✅"
fi

# mega_port_test only: make TEO (6.12 version, installed by the addon) the cpuidle governor from boot.
# On the POCO X7 the device otherwise boots on MediaTek's out-of-tree "lpm_gov_mhsp" (rating higher than teo),
# so this is a deliberate behaviour change: cpuidle_register_governor() keeps the governor named in
# cpuidle.governor= even when a higher-rated one registers later. If idle/battery gets worse, drop this block
# (runtime A/B without flashing: echo lpm_gov_mhsp > /sys/devices/system/cpu/cpuidle/current_governor).
if [ "${ADDON_PROFILE:-}" = "mega_port_test" ]; then
    _CL=$(config --state CONFIG_CMDLINE 2>/dev/null | tr -d '"' || true)
    if echo "$_CL" | grep -q "cpuidle.governor="; then
        log "MPT: cpuidle.governor already in cmdline ✅"
    elif [ -z "$_CL" ] || [ "$_CL" = "undef" ]; then
        warn "MPT: CONFIG_CMDLINE state unknown — cpuidle.governor=teo NOT applied"
    else
        config --set-str CONFIG_CMDLINE "${_CL} cpuidle.governor=teo"
        log "MPT: cpuidle.governor=teo added to CONFIG_CMDLINE ✅"
    fi
fi

if [ "${LZ4KD_ENABLED:-false}" = "true" ]; then
    config --enable CONFIG_CRYPTO_LZ4HC
    config --enable CONFIG_CRYPTO_LZ4K
    config --enable CONFIG_CRYPTO_LZ4KD
    config --enable CONFIG_LZ4K_COMPRESS
    config --enable CONFIG_LZ4K_DECOMPRESS
    config --enable CONFIG_LZ4KD_COMPRESS
    config --enable CONFIG_LZ4KD_DECOMPRESS
    config --enable CONFIG_ZRAM
    config --disable CONFIG_ZRAM_DEF_COMP_LZ4
    config --enable CONFIG_ZRAM_DEF_COMP_LZ4KD
    LZ4KD_STATE=$(config --state CONFIG_CRYPTO_LZ4KD 2>/dev/null || echo "unknown")
    ZRAM_STATE=$(config --state CONFIG_ZRAM 2>/dev/null || echo "unknown")
    ZRAM_DEF_STATE=$(config --state CONFIG_ZRAM_DEF_COMP_LZ4KD 2>/dev/null || echo "unknown")
    log "LZ4KD: CONFIG_CRYPTO_LZ4KD state after scripts/config --enable: ${LZ4KD_STATE}"
    log "LZ4KD: CONFIG_ZRAM state after scripts/config --enable (should be 'y', not 'm'): ${ZRAM_STATE}"
    log "LZ4KD: CONFIG_ZRAM_DEF_COMP_LZ4KD state after scripts/config --enable: ${ZRAM_DEF_STATE}"
fi

# BBG requires baseband_guard in CONFIG_LSM — patch here because .config
# is not available when bbg.sh runs (before make defconfig)
if [ "${BBG_ENABLED:-false}" = "true" ]; then
    CURRENT_LSM=$(config --state CONFIG_LSM 2>/dev/null | tr -d '"' || true)
    if [ -z "$CURRENT_LSM" ] || [ "$CURRENT_LSM" = "undef" ]; then
        warn "BBG: CONFIG_LSM state unknown — skipping LSM patch"
    elif echo "$CURRENT_LSM" | grep -q "baseband_guard"; then
        log "BBG: baseband_guard already in CONFIG_LSM ✅"
    else
        config --set-str CONFIG_LSM "${CURRENT_LSM},baseband_guard"
        log "BBG: baseband_guard appended to CONFIG_LSM ✅"
    fi
fi

# GOVERNOR DEFAULT: o compile-time default fica no padrão do Kconfig
# (schedutil). O cc_governor assume ~20s após o boot via enforcer no
# kernel (kernel/addons/cc-governor/enforcer.py). Nada aqui força
# governor default nem DEFAULT_GOV_CC -- ver cc-governor.sh.

# REFLEX: disponibiliza o governor "reflex" como alternativa ao
# schedutil, sem trocar o default — ver kernel/addons/reflex/reflex.sh.
if [ "${REFLEX_ENABLED:-false}" = "true" ]; then
    config --enable CONFIG_CPU_FREQ_GOV_REFLEX
    REFLEX_STATE=$(config --state CONFIG_CPU_FREQ_GOV_REFLEX 2>/dev/null || echo "unknown")
    log "REFLEX: CONFIG_CPU_FREQ_GOV_REFLEX state after scripts/config --enable: ${REFLEX_STATE}"
fi
