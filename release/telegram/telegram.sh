#!/usr/bin/env bash

# ======================================================
# 📨 RELEASE — TELEGRAM
# ======================================================

TELEGRAM_API_TIMEOUT="${TELEGRAM_API_TIMEOUT:-60}"
TELEGRAM_MAX_RETRIES="${TELEGRAM_MAX_RETRIES:-3}"
TELEGRAM_MAX_FILE_BYTES=$((50 * 1024 * 1024))
CAPTION_BUILDER="${SAGA_MOTOR_DIR:?SAGA_MOTOR_DIR must be set}/release/telegram/caption.py"

# Source non-sensitive Telegram config (chat ID, thread IDs, channel ID)
# shellcheck source=release/telegram/config.sh
source "${SAGA_MOTOR_DIR}/release/telegram/config.sh"
# shellcheck source=release/telegram/common.sh
source "${SAGA_MOTOR_DIR}/release/telegram/common.sh"

# ------------------------------------------------------
# Guard clauses
# ------------------------------------------------------
if [ "${DRY_RUN:-false}" = "true" ]; then
    log "Skipping Telegram: Dry Run mode (pipeline test only)"
    return 0
fi
# publish_posts desmarcado no workflow: só builda, nada é postado (o zip fica nos Artifacts do GitHub)
if [ "${PUBLISH_POSTS:-true}" != "true" ]; then
    log "Skipping Telegram: publish_posts desmarcado (build sem postagem)"
    return 0
fi
if [ -z "${TELEGRAM_BOT_TOKEN:-}" ]; then
    warn "Skipping Telegram: TELEGRAM_BOT_TOKEN not set"
    return 0
fi
if [ -z "${TELEGRAM_CHAT_ID:-}" ]; then
    warn "Skipping Telegram: TELEGRAM_CHAT_ID not set"
    return 0
fi
if [ ! -f "${ZIP_PATH:-}" ]; then
    warn "Skipping Telegram: ZIP_PATH not set or file missing (ZIP_PATH='${ZIP_PATH:-}')"
    return 0
fi

# Pick the destination topic from RUN_MODE. Warm Run mode never reaches this
# script (build.sh exits before run_release), and Dry Run returns above
# before this point — so only Build/Release are valid here, anything else
# is a misconfiguration, not a silent no-op.
RUN_MODE_UPPER="${RUN_MODE^^}"
case "$RUN_MODE_UPPER" in
    BUILD)     TARGET_THREAD_ID="${TELEGRAM_THREAD_ID_TEST:-}" ;;
    RELEASE)   TARGET_THREAD_ID="${TELEGRAM_THREAD_ID_RELEASE:-}" ;;
    *)         error "Telegram: unknown RUN_MODE '${RUN_MODE:-}' — expected Build or Release" ;;
esac
if [ -z "$TARGET_THREAD_ID" ]; then
    warn "Skipping Telegram: no thread id configured for RUN_MODE=${RUN_MODE}"
    return 0
fi

# ------------------------------------------------------
# File size check
# ------------------------------------------------------
ZIP_SIZE_BYTES=$(stat -c%s "$ZIP_PATH" 2>/dev/null || stat -f%z "$ZIP_PATH" 2>/dev/null || echo 0)
if [ "$ZIP_SIZE_BYTES" -eq 0 ]; then
    warn "Skipping Telegram: could not determine size of ${ZIP_PATH}, or file is empty"
    return 0
fi
if [ "$ZIP_SIZE_BYTES" -gt "$TELEGRAM_MAX_FILE_BYTES" ]; then
    ZIP_SIZE_MB=$(( ZIP_SIZE_BYTES / 1024 / 1024 ))
    warn "Skipping Telegram: ${ZIP_NAME} is ${ZIP_SIZE_MB}MB, exceeds Telegram's 50MB sendDocument limit"
    return 0
fi

# ------------------------------------------------------
# Build display fields for caption builder
# ------------------------------------------------------
LINUX_VER="${KERNEL_VERSION}.${SUBLEVEL}"

BUILD_SYSTEM_DISPLAY="${BUILD_SYSTEM,,}"
BUILD_SYSTEM_DISPLAY="${BUILD_SYSTEM_DISPLAY^}"
if [ "${BUILD_SYSTEM}" = "MAKE" ] && [ -n "${CLANG_VARIANT:-}" ]; then
    BUILD_SYSTEM_DISPLAY="Make - ${CLANG_VARIANT^}"
fi

case "${KERNEL_VARIANT}" in
    VANILLA)  KERNEL_VARIANT_DISPLAY="Vanilla" ;;
    RESUKISU) KERNEL_VARIANT_DISPLAY="ReSukiSU" ;;
    SUKISU)   KERNEL_VARIANT_DISPLAY="SukiSU-Ultra" ;;
    KSUNEXT)  KERNEL_VARIANT_DISPLAY="KernelSU-Next" ;;
    *)        KERNEL_VARIANT_DISPLAY="${KERNEL_VARIANT}" ;;
esac

# Each fork resolves its own version string in its integration script
# (resukisu.sh / sukisu.sh / ksunext.sh, "Version string" step) and exports
# it via $GITHUB_ENV — pick the one matching this build's fork.
KERNEL_VARIANT_VERSION=""
case "${KERNEL_VARIANT}" in
    RESUKISU) KERNEL_VARIANT_VERSION="${RESUKISU_VERSION_DISPLAY:-}" ;;
    SUKISU)   KERNEL_VARIANT_VERSION="${SUKISU_VERSION_DISPLAY:-}" ;;
    KSUNEXT)  KERNEL_VARIANT_VERSION="${KSUNEXT_VERSION_DISPLAY:-}" ;;
esac

SUSFS_VER="N/A"
if [ "$SUSFS_ENABLED" = "true" ] && [ "$KERNEL_VARIANT" != "VANILLA" ]; then
    SUSFS_H="${KERNEL_SRC}/include/linux/susfs.h"
    if [ -f "$SUSFS_H" ]; then
        SUSFS_VER=$(grep -m1 'SUSFS_VERSION' "$SUSFS_H" \
            | grep -oP 'v?\d+\.\d+\.\d+' | head -1 || true)
        if [ -n "$SUSFS_VER" ]; then
            [[ "$SUSFS_VER" == v* ]] || SUSFS_VER="v${SUSFS_VER}"
        else
            SUSFS_VER="N/A"
        fi
    fi
fi

# ------------------------------------------------------
# Build group caption (no VARIANT_LINKS_JSON yet)
# ------------------------------------------------------
CAPTION_GROUP_FILE="/tmp/telegram_caption_group.txt"
CAPTION_CHANNEL_FILE="/tmp/telegram_caption_channel.txt"

# Addons moram no clone do EcoSystem (SAGA_PATCH_DIR) — o caption.py lê as
# versões deles dali via SAGA_ADDONS_DIR (default relativo ao CWD não basta
# mais, o CWD é o workspace do motor).
SAGA_ADDONS_DIR="${SAGA_PATCH_DIR:?SAGA_PATCH_DIR must be set}/kernel/addons" \
LINUX_VER="$LINUX_VER" \
BUILD_SYSTEM_DISPLAY="$BUILD_SYSTEM_DISPLAY" \
COMPILER_STRING="${COMPILER_STRING:-N/A}" \
LTO_MODE="${LTO_MODE:-NONE}" \
KERNEL_VARIANT="${KERNEL_VARIANT:-}" \
KERNEL_VARIANT_DISPLAY="$KERNEL_VARIANT_DISPLAY" \
KERNEL_VARIANT_VERSION="$KERNEL_VARIANT_VERSION" \
SUSFS_VER="$SUSFS_VER" \
ADDONS="${ADDONS:-}" \
ADDON_PROFILE="${ADDON_PROFILE:-}" \
GITHUB_SHA="${GITHUB_SHA:-}" \
GITHUB_SERVER_URL="${GITHUB_SERVER_URL:-https://github.com}" \
GITHUB_REPOSITORY="${GITHUB_REPOSITORY:-}" \
GITHUB_RUN_ID="${GITHUB_RUN_ID:-}" \
python3 "$CAPTION_BUILDER" "$CAPTION_GROUP_FILE" "$CAPTION_CHANNEL_FILE" \
    || error "Telegram: caption builder failed!"

CAPTION="$(cat "$CAPTION_GROUP_FILE")"
rm -f "$CAPTION_GROUP_FILE" "$CAPTION_CHANNEL_FILE"

# ------------------------------------------------------
# Rehearsal mode (briefing D7): while TELEGRAM_CHAT_ID_TEST is set, the
# per-variant zips go to the private test group as a plain message (no
# topic thread — the test group has no topics). The public group/channel
# receive nothing until the variable is unset. Runs AFTER the caption is
# built above — that was the order bug in the first rehearsal
# (CAPTION: unbound variable, run 48863904033).
# ------------------------------------------------------
if [ -n "${TELEGRAM_CHAT_ID_TEST:-}" ]; then
    log "🧪 Rehearsal mode: sending ${ZIP_NAME} to the private test group"
    GROUP_MESSAGE_ID=""
    if telegram_api_call "sendDocument" /tmp/telegram_response.json "Telegram test group send" \
            -F "chat_id=${TELEGRAM_CHAT_ID_TEST}" \
            -F "parse_mode=MarkdownV2" \
            -F "document=@${ZIP_PATH};filename=${ZIP_NAME}" \
            -F "caption=${CAPTION}"; then
        GROUP_MESSAGE_ID=$(echo "$TG_RESPONSE" | python3 -c "import sys,json; print(json.load(sys.stdin)['result']['message_id'])" 2>/dev/null || echo "")
        log "Test group sent ✅ (message_id=${GROUP_MESSAGE_ID})"
    fi
    # Save the variant link so the unified channel post (notify-channel,
    # also in rehearsal mode) can aggregate all variants of this run.
    # Message links in a private supergroup use the same t.me/c/... shape
    # as the production discussion group — usable by whoever is in the group.
    if [ "$RUN_MODE_UPPER" = "RELEASE" ] && [ -n "$GROUP_MESSAGE_ID" ]; then
        VARIANT_KEY="${KERNEL_VARIANT}"
        if [ "${SUSFS_ENABLED:-false}" = "true" ] && [ "$KERNEL_VARIANT" != "VANILLA" ]; then
            VARIANT_KEY="${KERNEL_VARIANT}_SUSFS"
        fi
        CI_GROUP_INTERNAL_ID="${TELEGRAM_CHAT_ID_TEST#-100}"
        GROUP_MSG_LINK="https://t.me/c/${CI_GROUP_INTERNAL_ID}/${GROUP_MESSAGE_ID}"
        LINKS_DIR="${GITHUB_WORKSPACE}/variant-links"
        mkdir -p "$LINKS_DIR"
        ZIP_SIZE_BYTES="$(stat -c%s "${ZIP_PATH:-/nonexistent}" 2>/dev/null || echo 0)"
        ZIP_SHA256="$(sha256sum "${ZIP_PATH:-/nonexistent}" 2>/dev/null | cut -d' ' -f1)"
        echo "{\"variant\":\"${VARIANT_KEY}\",\"link\":\"${GROUP_MSG_LINK}\",\"linux_ver\":\"${LINUX_VER}\",\"kernel_version\":\"${KERNEL_VERSION}\",\"ksu_version\":\"${KERNEL_VARIANT_VERSION}\",\"bore_version\":\"${BORE_VERSION:-}\",\"adios_version\":\"${ADIOS_VERSION:-}\",\"build_system\":\"${BUILD_SYSTEM_DISPLAY:-}\",\"compiler\":\"${COMPILER_STRING:-}\",\"lto\":\"${LTO_MODE:-}\",\"zip_size\":${ZIP_SIZE_BYTES:-0},\"zip_sha256\":\"${ZIP_SHA256:-}\",\"build_seconds\":${BUILD_SECONDS:-0}}" > "${LINKS_DIR}/${VARIANT_KEY}.json"
        log "Variant link saved (rehearsal) → ${LINKS_DIR}/${VARIANT_KEY}.json ✅"
    fi
    rm -f /tmp/telegram_response.json
    return 0
fi

# ------------------------------------------------------
# Send to group topic — capture message_id
# ------------------------------------------------------
log "📤 Sending ${ZIP_NAME} to Telegram (${RUN_MODE_UPPER} topic)..."

GROUP_MESSAGE_ID=""
if telegram_api_call "sendDocument" /tmp/telegram_response.json "Telegram group send" \
        -F "chat_id=${TELEGRAM_CHAT_ID}" \
        -F "message_thread_id=${TARGET_THREAD_ID}" \
        -F "parse_mode=MarkdownV2" \
        -F "document=@${ZIP_PATH};filename=${ZIP_NAME}" \
        -F "caption=${CAPTION}"; then
    GROUP_MESSAGE_ID=$(echo "$TG_RESPONSE" | python3 -c "import sys,json; print(json.load(sys.stdin)['result']['message_id'])" 2>/dev/null || echo "")
    log "Group topic sent ✅ (message_id=${GROUP_MESSAGE_ID})"
fi

# ------------------------------------------------------
# Save variant link for channel post aggregation
# (channel post itself is handled by notify-channel job, Release mode only)
# ------------------------------------------------------
if [ "$RUN_MODE_UPPER" = "RELEASE" ] && [ -n "${TELEGRAM_CHANNEL_ID:-}" ]; then
    if [ -z "$GROUP_MESSAGE_ID" ]; then
        warn "Telegram: could not get group message_id — skipping variant link save"
    else
        VARIANT_KEY="${KERNEL_VARIANT}"
        if [ "${SUSFS_ENABLED:-false}" = "true" ] && [ "$KERNEL_VARIANT" != "VANILLA" ]; then
            VARIANT_KEY="${KERNEL_VARIANT}_SUSFS"
        fi

        CI_GROUP_INTERNAL_ID="${TELEGRAM_CHAT_ID#-100}"
        GROUP_MSG_LINK="https://t.me/c/${CI_GROUP_INTERNAL_ID}/${GROUP_MESSAGE_ID}"
        
        LINKS_DIR="${GITHUB_WORKSPACE}/variant-links"
        mkdir -p "$LINKS_DIR"
        LINK_FILE="${LINKS_DIR}/${VARIANT_KEY}.json"
        # bore_version/adios_version: exported to $GITHUB_ENV by bore.sh/
        # adios.sh in run_addons() earlier in this same job, only present
        # when that addon was actually applied this build. build_system/
        # compiler/lto: same idea as linux_ver/kernel_version below — every
        # build has one, needed by the channel's rich message (see
        # rich_caption.py) since that job only sees these per-variant JSONs,
        # never the per-job env directly.
        # T5 "Reports" data: zip size/sha256 and compile time of THIS variant.
        ZIP_SIZE_BYTES="$(stat -c%s "${ZIP_PATH:-/nonexistent}" 2>/dev/null || echo 0)"
        ZIP_SHA256="$(sha256sum "${ZIP_PATH:-/nonexistent}" 2>/dev/null | cut -d' ' -f1)"
        echo "{\"variant\":\"${VARIANT_KEY}\",\"link\":\"${GROUP_MSG_LINK}\",\"linux_ver\":\"${LINUX_VER}\",\"kernel_version\":\"${KERNEL_VERSION}\",\"ksu_version\":\"${KERNEL_VARIANT_VERSION}\",\"bore_version\":\"${BORE_VERSION:-}\",\"adios_version\":\"${ADIOS_VERSION:-}\",\"build_system\":\"${BUILD_SYSTEM_DISPLAY:-}\",\"compiler\":\"${COMPILER_STRING:-}\",\"lto\":\"${LTO_MODE:-}\",\"zip_size\":${ZIP_SIZE_BYTES:-0},\"zip_sha256\":\"${ZIP_SHA256:-}\",\"build_seconds\":${BUILD_SECONDS:-0}}" > "${LINK_FILE}"
        log "Variant link saved → ${LINK_FILE} ✅"
    fi
fi

rm -f /tmp/telegram_response.json

return 0
