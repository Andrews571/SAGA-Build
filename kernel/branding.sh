#!/usr/bin/env bash

# ======================================================
# 🏷️ BRANDING — CONFIG + APPLY
# ======================================================

export KERNEL_NAME="SAGA"
# Malachite_Addons builds show up as "...-android14-<gen>-Malachite-SAGA" in uname -r / Settings
[ "${ADDON_PROFILE:-}" = "Malachite_Addons" ] && KERNEL_NAME="Malachite-SAGA"
# mega_port_test (Malachite + backport pack under test) is told apart in uname -r: "...-Malachite-SAGA-MPT"
[ "${ADDON_PROFILE:-}" = "mega_port_test" ] && KERNEL_NAME="Malachite-SAGA-MPT"
# pgo addon: instrumented (profile-collecting) kernels are never to be mistaken for a normal build
[ "${PGO_MODE:-off}" = "generate" ] && KERNEL_NAME="${KERNEL_NAME}-PGOGEN"
export BUILD_USER="AndrewsPocoX7"
export BUILD_HOST="VinlandSagaFork"

export KBUILD_BUILD_USER="$BUILD_USER"
export KBUILD_BUILD_HOST="$BUILD_HOST"
export LOCALVERSION="-${ANDROID_VERSION}-${KMI_GENERATION}-${KERNEL_NAME}"
export KBUILD_BUILD_TIMESTAMP="$(date '+%a %b %d %T %Z %Y')"
export KBUILD_BUILD_VERSION="${GITHUB_RUN_NUMBER:-1}"

# env vars are enough, kernel reads them directly
log "Branding: ${BUILD_USER}@${BUILD_HOST} | ${LOCALVERSION} ✅"
