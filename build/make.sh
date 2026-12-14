#!/usr/bin/env bash

# ======================================================
# 🏗️ BUILD — MAKE
# ======================================================

# T23: parallel jobs. nproc + MAKE_JOBS_EXTRA (default 2) keeps the CPUs busy
# while some jobs wait on disk I/O. Override with MAKE_JOBS=<n> (absolute) or
# MAKE_JOBS_EXTRA=0 to go back to plain nproc. Compare the "Build time" of
# runs with a WARM ccache (see build/ccache_report.sh) before keeping a value.
MAKE_JOBS="${MAKE_JOBS:-$(( $(nproc --all) + ${MAKE_JOBS_EXTRA:-2} ))}"
# ThinLTO link jobs (ld.lld): default nproc/2 as before. The link step is the
# memory-hungry one, so raise THINLTO_JOBS only after checking RAM/swap use.
export THINLTO_JOBS="${THINLTO_JOBS:-$(( $(nproc --all) / 2 ))}"
log "Parallelism: make -j${MAKE_JOBS} (nproc $(nproc --all)), ThinLTO jobs ${THINLTO_JOBS}"

MAKE_ARGS=(
    -C "$KERNEL_SRC"
    O="$OUT_DIR"
    ARCH="$ARCH"
    CROSS_COMPILE="$TOOL_CROSS_COMPILE"
    CROSS_COMPILE_COMPAT="$TOOL_CROSS_COMPILE_COMPAT"
    CC_COMPAT="${TOOL_CROSS_COMPILE_COMPAT}gcc"
    LLVM=1
    LLVM_IAS=1
    BRANCH="${KERNEL_BRANCH}"
    KMI_GENERATION="${KMI_GENERATION}"
    LOCALVERSION="${LOCALVERSION}"
    KBUILD_BUILD_USER="${KBUILD_BUILD_USER}"
    KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST}"
    -j"${MAKE_JOBS}"
)

# Ensure LTO cache dir exists on RAM disk
mkdir -p "$LTO_CACHE_DIR"

# LTO link wrapper (ld.lld). Two knobs:
#  - THIN: thinlto cache on RAM disk + parallel thin-lto link jobs (nproc/2)
#  - FULL: cap the full-LTO codegen thread pool (--lto-jobs=2). The full-LTO
#    link loads the whole kernel's IR into RAM per codegen thread — with
#    Greenforce+KSU forks it exceeds the hosted runner's 15 GB and kills the
#    runner ("lost communication"). 2 jobs keeps the same FULL optimization,
#    only slower; cache-hot builds are unaffected in wall time (the link is
#    never cached anyway, and at the memory ceiling serialized codegen is
#    faster than thrashing workers).
LDFULL_JOBS="${LDFULL_JOBS:-2}"
LD_WRAPPER="${KERNEL_SRC}/ld-wrapper"
if [ "${LTO_MODE}" = "THIN" ]; then
    cat > "$LD_WRAPPER" << 'WRAPPER_EOF'
#!/usr/bin/env bash
exec ld.lld "$@" \
    --thinlto-cache-dir=/dev/shm/ldcache \
    --thinlto-jobs="${THINLTO_JOBS:-$(( $(nproc --all) / 2 ))}"
WRAPPER_EOF
elif [ "${LTO_MODE}" = "FULL" ]; then
    # --thinlto-jobs é o knob de paralelismo de codegen do ld.lld para
    # qualquer modo LTO (full incluído); --lto-jobs não existe.
    # Apenas LD, não HOSTLD: o probe de linker do kconfig roda o wrapper
    # sem argumentos e rejeita qualquer saída estranha.
    cat > "$LD_WRAPPER" << WRAPPER_EOF
#!/usr/bin/env bash
exec ld.lld "\$@" --thinlto-jobs=${LDFULL_JOBS}
WRAPPER_EOF
fi
if [ -f "$LD_WRAPPER" ]; then
    chmod +x "$LD_WRAPPER"
    MAKE_ARGS+=(LD="$LD_WRAPPER")
    if [ "${LTO_MODE}" = "THIN" ]; then
        log "ThinLTO ld-wrapper enabled (cache: /dev/shm/ldcache) ✅"
    else
        log "FullLTO ld-wrapper enabled (--thinlto-jobs=${LDFULL_JOBS}) ✅"
    fi
fi

# Defconfig + patches
touch "${KERNEL_SRC}/.scmversion"

log "Generating defconfig..."
make "${MAKE_ARGS[@]}" "$DEFCONFIG" || error "Defconfig failed!"

log "Applying SAGA configs..."
source "${SAGA_PATCH_DIR}/kernel/config/defconfig.sh"

log "Syncing config..."
make "${MAKE_ARGS[@]}" olddefconfig || error "olddefconfig failed!"

log "Applying version patches..."
for patch in "${VERSION_PATCH_DIR}/patches/"*.patch; do
    [ -f "$patch" ] || continue
    log "Applying: $(basename "$patch")..."
    if patch -p1 --fuzz=3 --dry-run --forward -d "$KERNEL_SRC" < "$patch" > /dev/null 2>&1; then
        patch -p1 --fuzz=3 -d "$KERNEL_SRC" < "$patch" || error "Patch failed: $(basename "$patch")"
        log "$(basename "$patch") applied ✅"
    elif patch -p1 --fuzz=3 --dry-run --reverse -d "$KERNEL_SRC" < "$patch" > /dev/null 2>&1; then
        log "$(basename "$patch") already applied, skipping."
    else
        error "$(basename "$patch") failed — conflict!"
    fi
done

# Build
# Timestamp freezing via libfakestat/libfaketimeMT is disabled —
# the prebuilt .so files are not compatible with the GitHub Actions
# Ubuntu runner libc and cause segfaults in all spawned processes.
# ccache-ECS still provides significant cache improvement via
# CCACHE_IS_KERNEL_COMPILING=true and content-hash validation.
CC_ARG="${TOOL_CCACHE_WRAPPERS}/clang"

if [ "${DRY_RUN:-false}" = "true" ]; then
    write_dry_run_image "${OUT_DIR}/arch/${ARCH}/boot/Image"
    BUILD_SECONDS=0
else
    log "Building kernel..."
    # ccache keeps its counters inside the restored cache (they accumulate over
    # every past build). Zero them so build/ccache_report.sh measures THIS build.
    "${TOOL_CCACHE_BIN}" --zero-stats > /dev/null 2>&1 || true
    START_TIME=$(date +%s)

    # -k (keep going after an error) only in Warm Run: there the goal is to compile
    # as much as possible into ccache. Build/Release fail fast instead of burning
    # runner minutes on a build that is already lost.
    MAKE_KEEP_GOING=()
    [ "${RUN_MODE^^}" = "WARM RUN" ] && MAKE_KEEP_GOING=(-k)
    make "${MAKE_ARGS[@]}" CC="$CC_ARG" ${MAKE_KEEP_GOING[@]+"${MAKE_KEEP_GOING[@]}"} || error "Build failed!"

    BUILD_SECONDS=$(( $(date +%s) - START_TIME ))
    log "Build completed in ${BUILD_SECONDS}s ✅"
fi
echo "BUILD_SECONDS=${BUILD_SECONDS}" >> "${GITHUB_ENV:-/dev/null}" 2>/dev/null || true
