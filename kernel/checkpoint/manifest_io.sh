#!/usr/bin/env bash
# ======================================================
# 📝 manifest_io — escrita segura do manifest.json
# ======================================================
# Usado por engine.sh (veredito do build) e confirm_pin.sh (veredito do boot).
# Jobs da matriz e workflows diferentes podem escrever o manifest.json ao mesmo
# tempo, então toda escrita passa por um loop fetch-rebase-push com retry.
#
# Quem faz `source` precisa ter definido: SAGA_PATCH_DIR, MANIFEST (caminho
# absoluto), MANIFEST_REL (relativo à raiz do repo) e LOCAL_ONLY (true = teste
# local: só aplica o jq no arquivo, sem git). Requer functions.sh carregado.

REMOTE=""

# Configura o git e o remoto autenticado (no-op em LOCAL_ONLY).
manifest_git_setup() {
    [ "${LOCAL_ONLY:-false}" = "true" ] && return 0
    git config --global user.name  "SAGA-bot"
    git config --global user.email "saga-bot@users.noreply.github.com"
    # O 403 github-actions[bot] é resolvido no checkout do build.yml
    # (persist-credentials: false), não aqui. Ver changelog do actions/checkout v6.
    REMOTE="https://x-access-token:${PERSONAL_TOKEN:-}@github.com/${GITHUB_REPOSITORY:-}.git"
}

# Aplica UM patch jq no manifest sobre a main mais recente e dá push.
# Args: <filtro jq> <mensagem de commit> [args extras do jq: --arg k v ...]
apply_and_push() {
    local jq_patch="$1" commit_msg="$2"; shift 2
    local jq_args=("$@") attempt=1 max_attempts=5

    if [ "${LOCAL_ONLY:-false}" = "true" ]; then
        jq "${jq_args[@]}" "$jq_patch" "$MANIFEST" > "${MANIFEST}.tmp" && mv "${MANIFEST}.tmp" "$MANIFEST"
        log "manifest(local): ${commit_msg}"
        return 0
    fi

    [ -n "${PERSONAL_TOKEN:-}" ] || error "manifest: PERSONAL_TOKEN not set — cannot push manifest update"

    while [ "$attempt" -le "$max_attempts" ]; do
        run_quiet git fetch "$REMOTE" main
        # É preciso mover o HEAD local pro FETCH_HEAD antes de commitar — só o
        # fetch não move. Sem isso todo retry recommita sobre o mesmo pai velho
        # e um conflito real (push concorrente de outro job da matriz) falha
        # igual em todas as tentativas. workspace/ é gitignored.
        git reset -q --hard FETCH_HEAD

        # Primeiro checkpoint desse kernel: o arquivo ainda não existe.
        mkdir -p "$(dirname "$MANIFEST")"
        [ -f "$MANIFEST" ] || echo '{}' > "$MANIFEST"

        jq "${jq_args[@]}" "$jq_patch" "$MANIFEST" > "${MANIFEST}.tmp" && mv "${MANIFEST}.tmp" "$MANIFEST"

        # T19: mantém docs/PINS.md sincronizado, no mesmo commit (best effort).
        if bash "${SAGA_PATCH_DIR}/kernel/checkpoint/pins_doc.sh" > "${SAGA_PATCH_DIR}/docs/PINS.md.tmp" 2>/dev/null; then
            mv "${SAGA_PATCH_DIR}/docs/PINS.md.tmp" "${SAGA_PATCH_DIR}/docs/PINS.md"
        else
            rm -f "${SAGA_PATCH_DIR}/docs/PINS.md.tmp"
        fi

        (
            git add "$MANIFEST_REL" docs/PINS.md 2>/dev/null || git add "$MANIFEST_REL"
            git commit -q -m "$commit_msg" 2>/dev/null || { echo "nothing to commit"; exit 0; }
            git push "$REMOTE" "HEAD:main"
        ) && return 0

        warn "manifest: push conflict (attempt ${attempt}/${max_attempts}) — retrying..."
        attempt=$(( attempt + 1 ))
        sleep $(( RANDOM % 5 + 2 ))
    done

    error "manifest: failed to push manifest update after ${max_attempts} attempts"
}
