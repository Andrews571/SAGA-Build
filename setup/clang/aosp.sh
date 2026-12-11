#!/usr/bin/env bash

# ======================================================
# 🧰 CLANG VARIANT — AOSP (mirrored by bachnxuan/aosp_clang_mirror)
# ======================================================
# C2 (fix): the old flow queried api.github.com/releases/latest without a
# token — with several matrix jobs in parallel this hit the 60 req/h
# unauthenticated limit and died with `curl: (22) ... 403`, killing the
# build in Setup (and, pre-D10, getting the manager blamed for it).
#
# New flow, in order:
#   1. github.com/<repo>/releases/latest -> redirect (no API, no rate limit)
#   2. redirect + expanded_assets page (scrape the .tar.gz link)
#   3. API WITH token if SAGA_API_TOKEN is set, with retry (reserve path)
# API queries only authenticate when SAGA_API_TOKEN exists — deliberate:
# several scripts enable extra behavior when GH_TOKEN is present, so a
# generic GH_TOKEN here would have side effects elsewhere.

resolve_aosp_url() {
    local repo="bachnxuan/aosp_clang_mirror" url=""

    # 1) Release page redirect — resolves to /tag/<tag>, no API involved.
    local tag=""
    tag=$(curl -fsSI -o /dev/null -w '%{url_effective}' \
        "https://github.com/${repo}/releases/latest" 2>/dev/null \
        | sed -n 's#.*/tag/\([^?]*\)$#\1#p' | head -1) || true
    [ -n "$tag" ] || true  # curl -f may exit non-zero; keep going

    if [ -n "$tag" ]; then
        # 2) Expanded-assets page of that tag — asset links without the API.
        #    hrefs there are repo-relative (/owner/repo/releases/download/...).
        url=$(curl -fsSL "https://github.com/${repo}/releases/expanded_assets/${tag}" 2>/dev/null \
            | grep -oE 'href="[^"]*\.tar\.gz"' | head -1 \
            | sed -E 's/^href="//; s/"$//') || true
        case "$url" in
            https://*) ;;
            /*)  url="https://github.com${url}" ;;
            '')  ;;
            *)   url="https://github.com/${url}" ;;
        esac
    fi

    # 3) Reserve: API with token + retry (only if the scrape failed).
    if [ -z "$url" ]; then
        warn "AOSP: redirect/scrape unavailable — falling back to the releases API"
        local api="https://api.github.com/repos/${repo}/releases/latest"
        local hdr=()
        [ -n "${SAGA_API_TOKEN:-}" ] && hdr=(-H "Authorization: Bearer ${SAGA_API_TOKEN}")
        local n=1
        while [ "$n" -le 3 ]; do
            if url=$(curl -fsSL ${hdr[@]+"${hdr[@]}"} "$api" 2>/dev/null \
                | python3 -c "import json,sys; d=json.load(sys.stdin); print(next((x['browser_download_url'] for x in d.get('assets',[]) if x['name'].endswith('.tar.gz')), ''))") \
                && [ -n "$url" ]; then
                break
            fi
            warn "AOSP: API attempt ${n}/3 failed — retrying"
            n=$((n + 1))
            sleep $((n * 3))
        done
    fi

    echo "$url"
}

log "Downloading AOSP Clang..."

AOSP_URL=$(resolve_aosp_url)
[ -n "$AOSP_URL" ] || error "AOSP: could not resolve a download URL (redirect, expanded-assets and API all failed — check SAGA_API_TOKEN if the API is rate-limited)!"

retry 3 run_quiet curl -fL "$AOSP_URL" -o /tmp/clang.tar.gz \
    || error "AOSP: download failed!"

# Unlike the other variants, this mirror's tarball has no wrapping top-level
# directory — bin/, lib64/, etc. already sit at archive root (it's a direct
# repack of the AOSP prebuilt tree), so no --strip-components here.
tar -xf /tmp/clang.tar.gz -C "$TOOL_CLANG_DIR"
rm -f /tmp/clang.tar.gz
log "AOSP Clang downloaded ✅"
