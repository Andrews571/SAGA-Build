#!/usr/bin/env bash
# ======================================================
# 📝 manifest_io — escrita segura do manifest.json
# ======================================================
# Usado por engine.sh (vereditos do build: candidato, promoção, ruim).
# Jobs da matriz e workflows diferentes podem escrever o manifest.json ao mesmo
# tempo, então toda escrita passa por um loop fetch-rebase-push com retry.
#
# Desde a divisão EcoSystem (SAGA-ECOSYSTEM-BRIEFING): o manifest.json e o
# docs/PINS.md moram no repo PRIVADO Andrews571/SAGA-EcoSystem — o push vai
# pra lá, não para o repo do motor. O git opera sobre o clone do EcoSystem
# (ECOSYSTEM_DIR/SAGA_PATCH_DIR), que o job clonou via
# .github/actions/fetch-ecosystem antes do build.
#
# Quem faz `source` precisa ter definido: SAGA_PATCH_DIR (clone do EcoSystem),
# SAGA_MOTOR_DIR (repo do motor — pins_doc.sh mora aqui), MANIFEST (caminho
# absoluto), MANIFEST_REL (relativo à raiz do repo) e LOCAL_ONLY (true = teste
# local: só aplica o jq no arquivo, sem git). Requer functions.sh carregado.

# Repo do EcoSystem (repo do manifest e do PINS.md).
ECOSYSTEM_REPO="${ECOSYSTEM_REPO:-Andrews571/SAGA-EcoSystem}"
REMOTE=""

# Configura o git e o remoto autenticado (no-op em LOCAL_ONLY).
manifest_git_setup() {
    [ "${LOCAL_ONLY:-false}" = "true" ] && return 0
    git config --global user.name  "SAGA-bot"
    git config --global user.email "saga-bot@users.noreply.github.com"
    # Token no header de UM git invocation — nunca na URL nem no .git/config
    # (o mesmo padrão da action fetch-ecosystem).
    REMOTE="https://github.com/${ECOSYSTEM_REPO}.git"
    GIT_AUTH_ARGS=(-c "http.https://github.com/.extraheader=Authorization: Basic $(printf 'x-access-token:%s' "${PERSONAL_TOKEN:-}" | base64)")
}

# Aplica UM patch jq no manifest sobre o topo mais recente da branch do
# EcoSystem que o job clonou (ECOSYSTEM_REF; se não setada, a branch atual do
# clone) e dá push de volta pra ela.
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
    [ -d "${SAGA_PATCH_DIR}/.git" ] || error "manifest: ${SAGA_PATCH_DIR} is not a git clone of the EcoSystem — cannot push manifest update"

    local eco_branch="${ECOSYSTEM_REF:-}"
    if [ -z "$eco_branch" ]; then
        eco_branch="$(git -C "$SAGA_PATCH_DIR" rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
        [ -n "$eco_branch" ] && [ "$eco_branch" != "HEAD" ] || eco_branch="main"
    fi
    echo "manifest: target EcoSystem branch = ${eco_branch}"

    cd "$SAGA_PATCH_DIR"
    while [ "$attempt" -le "$max_attempts" ]; do
        run_quiet git "${GIT_AUTH_ARGS[@]}" fetch "$REMOTE" "$eco_branch"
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
        # pins_doc.sh mora no MOTOR (checkpoint é do motor) mas escreve o
        # PINS.md no EcoSystem, ao lado do manifest que ele documenta.
        if bash "${SAGA_MOTOR_DIR}/kernel/checkpoint/pins_doc.sh" > docs/PINS.md.tmp 2>/dev/null; then
            mv docs/PINS.md.tmp docs/PINS.md
        else
            rm -f docs/PINS.md.tmp
        fi

        (
            git add "$MANIFEST_REL" docs/PINS.md 2>/dev/null || git add "$MANIFEST_REL"
            git commit -q -m "$commit_msg" 2>/dev/null || { echo "nothing to commit"; exit 0; }
            git "${GIT_AUTH_ARGS[@]}" push "$REMOTE" "HEAD:${eco_branch}"
        ) && { cd "$SAGA_MOTOR_DIR"; return 0; }

        warn "manifest: push conflict (attempt ${attempt}/${max_attempts}) — retrying..."
        attempt=$(( attempt + 1 ))
        sleep $(( RANDOM % 5 + 2 ))
    done

    cd "$SAGA_MOTOR_DIR"
    error "manifest: failed to push manifest update after ${max_attempts} attempts"
}
