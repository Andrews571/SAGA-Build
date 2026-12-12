#!/usr/bin/env bash

# ======================================================
# 📢 RELEASE — TELEGRAM CHANNEL POST
# ======================================================
# Aggregates all variant links: rich message → channel only; photo+caption
# (Download + About Kernel link) → discussion group.
# Called from the notify-channel job after all builds have finished.

BANNER_DIR="${GITHUB_WORKSPACE:-.}/release/telegram"

# Run standalone (bash release/telegram/channel_post.sh) from notify-channel,
# unlike telegram.sh which is sourced from build.sh's run_release() — so
# log/warn/error/retry() aren't in scope until sourced explicitly here.
# shellcheck source=functions.sh
source "${GITHUB_WORKSPACE:-.}/functions.sh"
# Source non-sensitive Telegram config
# shellcheck source=release/telegram/config.sh
source "${GITHUB_WORKSPACE:-.}/release/telegram/config.sh"
# shellcheck source=release/telegram/common.sh
source "${GITHUB_WORKSPACE:-.}/release/telegram/common.sh"

TELEGRAM_API_TIMEOUT="${TELEGRAM_API_TIMEOUT:-60}"
TELEGRAM_MAX_RETRIES="${TELEGRAM_MAX_RETRIES:-3}"

# ------------------------------------------------------
# Guard clauses
# ------------------------------------------------------
if [ -z "${TELEGRAM_BOT_TOKEN:-}" ]; then
    warn "Skipping channel post: TELEGRAM_BOT_TOKEN not set"
    exit 0
fi

# ------------------------------------------------------
# Rehearsal mode (briefing D7): when the repository variable
# TELEGRAM_CHAT_ID_TEST is set, posts go to the private test group
# instead of the public channel + discussion group. Nothing lands in the
# public channel unless the variable is unset. Same env also guards the
# guard clauses below — the private group is a plain chat, not a channel,
# so TELEGRAM_CHANNEL_ID/TELEGRAM_DISCUSSION_ID are irrelevant in rehearsal.
# ------------------------------------------------------
if [ -n "${TELEGRAM_CHAT_ID_TEST:-}" ]; then
    log "🧪 Rehearsal mode: TELEGRAM_CHAT_ID_TEST is set — posting to the private test group only"
fi

if [ -z "${TELEGRAM_CHANNEL_ID:-}" ] && [ -z "${TELEGRAM_CHAT_ID_TEST:-}" ]; then
    warn "Skipping channel post: TELEGRAM_CHANNEL_ID not set in config.sh"
    exit 0
fi
if [ -z "${TELEGRAM_DISCUSSION_ID:-}" ] && [ -z "${TELEGRAM_CHAT_ID_TEST:-}" ]; then
    warn "Skipping channel post: TELEGRAM_DISCUSSION_ID not set in config.sh"
    exit 0
fi

# ------------------------------------------------------
# Find banner
# ------------------------------------------------------
BANNER_PATH=""
for ext in jpg jpeg png; do
    candidate="${BANNER_DIR}/banner.${ext}"
    if [ -f "$candidate" ]; then
        BANNER_PATH="$candidate"
        break
    fi
done

if [ -z "$BANNER_PATH" ]; then
    warn "Skipping channel post: no banner found in ${BANNER_DIR}"
    exit 0
fi

# ------------------------------------------------------
# Collect variant links from artifact JSON files
# Expects: LINKS_DIR env var pointing to dir with *.json files
# Each JSON: {"variant": "VANILLA", "link": "https://t.me/c/..."}
# ------------------------------------------------------
LINKS_DIR="${LINKS_DIR:-/tmp/variant-links}"

if [ ! -d "$LINKS_DIR" ]; then
    warn "Skipping channel post: LINKS_DIR not found (${LINKS_DIR})"
    exit 0
fi

# Parse all variant JSON files — extract links, linux_ver, kernel_version,
# and (where present) ksu_version per variant
LINKS_PARSED=$(python3 -c "
import json, glob, sys
links_dir = '${LINKS_DIR}'
result = {}
versions = {}
linux_ver = ''
kernel_version = ''
bore_version = ''
adios_version = ''
build_system = ''
compiler = ''
lto = ''
reports = {}
for f in sorted(glob.glob(links_dir + '/*.json')):
    try:
        data = json.load(open(f))
        v = data.get('variant',''); l = data.get('link','')
        if v and l:
            result[v] = l
        kv = data.get('ksu_version','')
        if v and kv:
            versions[v] = kv
        if not linux_ver: linux_ver = data.get('linux_ver','')
        if not kernel_version: kernel_version = data.get('kernel_version','')
        # bore/adios/build_system/compiler/lto are the same regardless of
        # which KSU variant built it, so any one variant's resolved value
        # is as good as any other's — first non-empty wins, same as
        # linux_ver above.
        if not bore_version: bore_version = data.get('bore_version','')
        if not adios_version: adios_version = data.get('adios_version','')
        if not build_system: build_system = data.get('build_system','')
        if not compiler: compiler = data.get('compiler','')
        if not lto: lto = data.get('lto','')
        if v and l:
            reports[v] = {'size': data.get('zip_size', 0), 'sha256': data.get('zip_sha256', ''), 'seconds': data.get('build_seconds', 0)}
    except Exception as e:
        print('[warn] ' + str(e), file=sys.stderr)
print(json.dumps({'links':result,'versions':versions,'linux_ver':linux_ver,'kernel_version':kernel_version,'bore_version':bore_version,'adios_version':adios_version,'build_system':build_system,'compiler':compiler,'lto':lto,'reports':reports}))
")

VARIANT_LINKS_JSON=$(echo "$LINKS_PARSED" | python3 -c "import json,sys; print(json.dumps(json.load(sys.stdin)['links']))")
# shellcheck disable=SC2034  # only used by the disabled rich-message block below
VARIANT_VERSIONS_JSON=$(echo "$LINKS_PARSED" | python3 -c "import json,sys; print(json.dumps(json.load(sys.stdin)['versions']))")
VARIANT_REPORTS_JSON=$(echo "$LINKS_PARSED" | python3 -c "import json,sys; print(json.dumps(json.load(sys.stdin)['reports']))")
LINUX_VER=$(echo "$LINKS_PARSED" | python3 -c "import json,sys; print(json.load(sys.stdin)['linux_ver'])")
KERNEL_VERSION=$(echo "$LINKS_PARSED" | python3 -c "import json,sys; print(json.load(sys.stdin)['kernel_version'])")
BORE_VERSION=$(echo "$LINKS_PARSED" | python3 -c "import json,sys; print(json.load(sys.stdin)['bore_version'])")
ADIOS_VERSION=$(echo "$LINKS_PARSED" | python3 -c "import json,sys; print(json.load(sys.stdin)['adios_version'])")
BUILD_SYSTEM_DISPLAY=$(echo "$LINKS_PARSED" | python3 -c "import json,sys; print(json.load(sys.stdin)['build_system'])")
COMPILER_STRING=$(echo "$LINKS_PARSED" | python3 -c "import json,sys; print(json.load(sys.stdin)['compiler'])")
LTO_MODE=$(echo "$LINKS_PARSED" | python3 -c "import json,sys; print(json.load(sys.stdin)['lto'])")
export LINUX_VER KERNEL_VERSION BORE_VERSION ADIOS_VERSION BUILD_SYSTEM_DISPLAY COMPILER_STRING LTO_MODE

if [ "$VARIANT_LINKS_JSON" = "{}" ] || [ -z "$VARIANT_LINKS_JSON" ]; then
    warn "Skipping channel post: no valid variant links found"
    exit 0
fi

log "Variant links: $VARIANT_LINKS_JSON"
log "Linux version: $LINUX_VER | Kernel: $KERNEL_VERSION"

# ------------------------------------------------------
# Diff: variants selected for this run vs. variants that actually
# produced a download link. Release mode is only ever triggered after a
# Build run already confirmed every selected variant is fine — so if a
# variant that was selected here doesn't have a link, its matrix job
# failed unexpectedly for *this* run (e.g. a checkpoint pin expired
# between Build and Release, or an upstream regression). That's exactly
# the situation a Release-mode failure should stay loud about instead of
# quietly shipping a partial channel post — so this hard-fails the whole
# job rather than posting whatever succeeded. Skipping the channel post
# on any mismatch also means a stale manual CHANGELOG mention of the
# failed variant never reaches the channel in the first place.
# ------------------------------------------------------
MISSING_VARIANTS_JSON=$(VARIANT_LINKS_JSON="$VARIANT_LINKS_JSON" python3 -c "
import json, os
matrix_json = os.environ.get('EXPECTED_MATRIX_JSON', '')
links = json.loads(os.environ.get('VARIANT_LINKS_JSON', '') or '{}')
missing = []
if matrix_json:
    try:
        matrix = json.loads(matrix_json)
        for entry in matrix.get('include', []):
            variant = entry.get('kernel_variant', '')
            susfs = entry.get('susfs', False)
            key = variant
            if susfs and variant != 'VANILLA':
                key = f'{variant}_SUSFS'
            if key and key not in links:
                missing.append(key)
    except Exception as e:
        print(f'[warn] {e}', file=__import__('sys').stderr)
print(json.dumps(missing))
")

if [ "$MISSING_VARIANTS_JSON" != "[]" ]; then
    error "Aborting channel post: variant(s) selected but missing a download link — ${MISSING_VARIANTS_JSON}. Check the Start-Build job for that variant before re-running Release."
fi

# ------------------------------------------------------
# UNIFIED POST (canal + SAGA CHAT) — one model for both destinations:
# title, Download per variant, expandable "Features" block (build info, flags,
# SAGA features with addon versions), changelog, links, bug report, hashtags.
# Built by unified_caption.py:
#   FULL  (<= 4096 chars, with the expandable Features block) -> sendMessage
#   SHORT (<= 1024 chars, no Features)                        -> fallback photo + caption
# CC_Addons builds are named SAGA_CC and each variant link reads "<Variant> - CC".
# ------------------------------------------------------
UNIFIED_FULL_FILE="/tmp/channel_post_unified_full.txt"
UNIFIED_SHORT_FILE="/tmp/channel_post_unified_short.txt"

LINUX_VER="${LINUX_VER:-N/A}" \
KERNEL_VERSION="${KERNEL_VERSION:-}" \
ADDONS="${ADDONS:-}" \
ADDON_PROFILE="${ADDON_PROFILE:-}" \
BORE_VERSION="${BORE_VERSION:-}" \
ADIOS_VERSION="${ADIOS_VERSION:-}" \
BUILD_SYSTEM_DISPLAY="${BUILD_SYSTEM_DISPLAY:-}" \
COMPILER_STRING="${COMPILER_STRING:-}" \
LTO_MODE="${LTO_MODE:-}" \
TICK_RATE="${TICK_RATE:-}" \
CHANGELOG="${CHANGELOG:-}" \
GITHUB_SHA="${GITHUB_SHA:-}" \
GITHUB_SERVER_URL="${GITHUB_SERVER_URL:-https://github.com}" \
GITHUB_REPOSITORY="${GITHUB_REPOSITORY:-}" \
GITHUB_RUN_ID="${GITHUB_RUN_ID:-}" \
VARIANT_LINKS_JSON="$VARIANT_LINKS_JSON" \
VARIANT_REPORTS_JSON="$VARIANT_REPORTS_JSON" \
GITHUB_RUN_NUMBER="${GITHUB_RUN_NUMBER:-}" \
SAGA_ADDONS_DIR="${SAGA_PATCH_DIR}/kernel/addons" \
python3 "${GITHUB_WORKSPACE:-.}/release/telegram/unified_caption.py" "$UNIFIED_FULL_FILE" "$UNIFIED_SHORT_FILE" \
    || error "Unified post builder failed"

# The banner is shown as a large link preview ABOVE the text (needs a public URL).
# If it can't be fetched Telegram just sends the text without it.
BANNER_URL="${TELEGRAM_BANNER_URL:-https://raw.githubusercontent.com/${GITHUB_REPOSITORY}/main/release/telegram/banner.jpg}"
PREVIEW_JSON="{\"url\":\"${BANNER_URL}\",\"show_above_text\":true,\"prefer_large_media\":true}"

# send_unified_post <chat_id> <label>: full text first; photo + short caption if that fails.
send_unified_post() {
    local chat="$1" label="$2" resp="/tmp/tg_unified_${2}.json"
    if telegram_api_call "sendMessage" "$resp" "${label} post" \
        -F "chat_id=${chat}" \
        -F "parse_mode=MarkdownV2" \
        --form-string "link_preview_options=${PREVIEW_JSON}" \
        -F "text=<${UNIFIED_FULL_FILE}"; then
        log "✅ ${label} post sent (full text)"
        return 0
    fi
    warn "${label}: full post failed — falling back to banner photo + short caption"
    if telegram_api_call "sendPhoto" "$resp" "${label} photo post" \
        -F "chat_id=${chat}" \
        -F "parse_mode=MarkdownV2" \
        -F "photo=@${BANNER_PATH}" \
        -F "caption=<${UNIFIED_SHORT_FILE}"; then
        log "✅ ${label} post sent (photo + short caption)"
        return 0
    fi
    return 1
}

POST_FAILED=""
if [ -n "${TELEGRAM_CHAT_ID_TEST:-}" ]; then
    # Rehearsal: one post to the private test group, nothing public.
    # Photos work in groups just like in channels, so the same
    # send_unified_post flow is reused verbatim.
    send_unified_post "${TELEGRAM_CHAT_ID_TEST}" "test group" || POST_FAILED="${POST_FAILED} test-group"
else
    send_unified_post "${TELEGRAM_CHANNEL_ID}"    "channel" || POST_FAILED="${POST_FAILED} channel"
    send_unified_post "${TELEGRAM_DISCUSSION_ID}" "chat"    || POST_FAILED="${POST_FAILED} chat"
fi

rm -f "$UNIFIED_FULL_FILE" "$UNIFIED_SHORT_FILE" /tmp/tg_unified_channel.json /tmp/tg_unified_chat.json
[ -z "$POST_FAILED" ] || error "Unified post failed for:${POST_FAILED}"

# ======================================================================
# DISABLED — previous "rich message" (tables + collapsible tabs) channel post
# and the separate photo+caption group post. Kept commented on purpose: to
# bring the table style back, remove the leading "# " from the block below and
# delete (or comment) the UNIFIED POST block above.
# ======================================================================
# # ------------------------------------------------------
# # Build rich message (tabelas + duas abas recolhíveis: "What's Inside?" e
# # "Features" — post único, banner embutido). Esse é o ÚNICO formato de post
# # agora; o caption MarkdownV2 + Telegraph antigo foi removido.
# # ------------------------------------------------------
# RICH_MESSAGE_FILE="/tmp/channel_post_rich.json"
#
# LINUX_VER="${LINUX_VER:-N/A}" \
# KERNEL_VERSION="${KERNEL_VERSION:-}" \
# ADDONS="${ADDONS:-}" \
# BORE_VERSION="${BORE_VERSION:-}" \
# ADIOS_VERSION="${ADIOS_VERSION:-}" \
# BUILD_SYSTEM_DISPLAY="${BUILD_SYSTEM_DISPLAY:-}" \
# COMPILER_STRING="${COMPILER_STRING:-}" \
# LTO_MODE="${LTO_MODE:-}" \
# TICK_RATE="${TICK_RATE:-}" \
# CHANGELOG="${CHANGELOG:-}" \
# GITHUB_SHA="${GITHUB_SHA:-}" \
# GITHUB_SERVER_URL="${GITHUB_SERVER_URL:-https://github.com}" \
# GITHUB_REPOSITORY="${GITHUB_REPOSITORY:-}" \
# GITHUB_RUN_ID="${GITHUB_RUN_ID:-}" \
# VARIANT_LINKS_JSON="$VARIANT_LINKS_JSON" \
# VARIANT_VERSIONS_JSON="$VARIANT_VERSIONS_JSON" \
# BANNER_ATTACH_NAME="banner" \
# SAGA_ADDONS_DIR="${SAGA_PATCH_DIR}/kernel/addons" \
# python3 "${SAGA_PATCH_DIR}/release/telegram/rich_caption.py" "$RICH_MESSAGE_FILE" \
#     || error "Rich message builder failed"
#
# # ------------------------------------------------------
# # Send rich message (banner + tabelas + abas) — multipart: "rich_message"
# # vai como campo texto (JSON), "banner" como arquivo, referenciado dentro
# # do JSON via "attach://banner" (mesma convenção de sendMediaGroup).
# # ------------------------------------------------------
# log "📸 Sending channel post (rich message → channel only)..."
#
# if ! telegram_api_call "sendRichMessage" "/tmp/tg_channel_rich_response.json" "Channel rich message" \
#     -F "chat_id=${TELEGRAM_CHANNEL_ID}" \
#     -F "rich_message=<${RICH_MESSAGE_FILE}" \
#     -F "banner=@${BANNER_PATH}"; then
#     error "Channel rich message failed — group post skipped (it links to the channel post)"
# fi
#
# CHANNEL_MESSAGE_ID=$(echo "$TG_RESPONSE" | python3 -c "import sys,json; print(json.load(sys.stdin)['result']['message_id'])" 2>/dev/null || echo "")
# ABOUT_URL=""
# if [ -n "$CHANNEL_MESSAGE_ID" ]; then
#     ABOUT_URL="https://t.me/c/${TELEGRAM_CHANNEL_ID#-100}/${CHANNEL_MESSAGE_ID}"
#     log "Channel post sent ✅ (message_id=${CHANNEL_MESSAGE_ID})"
# else
#     warn "Could not read channel message_id — group caption will omit the About Kernel link"
# fi
#
# # ------------------------------------------------------
# # Group post (discussion group): banner photo + caption with Download
# # links (one per variant) above "About Kernel" → channel rich post.
# # No add-ons text here; that all lives in the channel post.
# # ------------------------------------------------------
# GROUP_CAPTION_FILE="/tmp/channel_post_group_caption.txt"
#
# LINUX_VER="${LINUX_VER:-N/A}" \
# KERNEL_VERSION="${KERNEL_VERSION:-}" \
# CHANGELOG="${CHANGELOG:-}" \
# GITHUB_SHA="${GITHUB_SHA:-}" \
# GITHUB_SERVER_URL="${GITHUB_SERVER_URL:-https://github.com}" \
# GITHUB_REPOSITORY="${GITHUB_REPOSITORY:-}" \
# GITHUB_RUN_ID="${GITHUB_RUN_ID:-}" \
# VARIANT_LINKS_JSON="$VARIANT_LINKS_JSON" \
# VARIANT_VERSIONS_JSON="$VARIANT_VERSIONS_JSON" \
# ABOUT_URL="$ABOUT_URL" \
# python3 "${SAGA_PATCH_DIR}/release/telegram/caption.py" --channel-only "$GROUP_CAPTION_FILE" \
#     || error "Group caption builder failed"
#
# log "📨 Sending group post (photo + caption)..."
# if telegram_api_call "sendPhoto" "/tmp/tg_discussion_photo_response.json" "Group photo post" \
#     -F "chat_id=${TELEGRAM_DISCUSSION_ID}" \
#     -F "parse_mode=MarkdownV2" \
#     -F "photo=@${BANNER_PATH}" \
#     -F "caption=<${GROUP_CAPTION_FILE}"; then
#     log "✅ Channel rich message and group photo post sent"
# else
#     error "Group photo post failed (channel post was already sent)"
# fi
#
# rm -f "$RICH_MESSAGE_FILE" "$GROUP_CAPTION_FILE" /tmp/tg_channel_rich_response.json /tmp/tg_discussion_photo_response.json
