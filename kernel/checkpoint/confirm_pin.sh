#!/usr/bin/env bash
# ======================================================
# ✅ confirm_pin — o veredito do BOOT (única porta pra virar estável)
# ======================================================
# O Pin Scout só prova que o candidato COMPILA (grava `.<chave>.candidate`).
# Este script é o que você roda (workflow "Confirmar pin") DEPOIS de flashar o
# zip gerado com pin_source=candidate e ver o aparelho bootar (ou não):
#
#   boot-ok    promove o candidato a estável: `good` = candidato, o `good`
#              antigo vai pra `history` (pro rollback), `verified.boot=true`.
#   boot-fail  manda o candidato pra lista `bad` (nunca mais é oferecido).
#   rollback   o estável ATUAL se mostrou ruim no device: ele vai pra `bad` e
#              `good` volta pro anterior (`history`).
#
# Atua no GRUPO inteiro testado junto (ex.: resukisu + susfs_resukisu). Chaves do
# grupo sem candidato pendente são ignoradas (já estavam atualizadas).
#
# Env: CONFIRM_TARGET (resukisu | sukisu_builtin | sukisu | ksunext_susfs_fork | ksunext)
#      CONFIRM_RESULT (boot-ok | boot-fail | rollback)
#      CONFIRM_NOTE   (texto livre, opcional)
#      KERNEL_VERSION, PERSONAL_TOKEN (push), CHECKPOINT_LOCAL_ONLY=true (testes)

set -eo pipefail

SAGA_PATCH_DIR="${SAGA_PATCH_DIR:-$GITHUB_WORKSPACE}"
source "${SAGA_PATCH_DIR}/functions.sh"
# shellcheck source=/dev/null
source "${SAGA_PATCH_DIR}/kernel/checkpoint/components.sh"
cd "$SAGA_PATCH_DIR"

TARGET="${CONFIRM_TARGET:?CONFIRM_TARGET não definido}"
RESULT="${CONFIRM_RESULT:?CONFIRM_RESULT não definido}"
NOTE="${CONFIRM_NOTE:-}"
[ -n "${KERNEL_VERSION:-}" ] || error "confirm-pin: KERNEL_VERSION não definido"

MANIFEST_REL="kernel/$(resolve_android_version)-${KERNEL_VERSION}-lts/manifest.json"
MANIFEST="${SAGA_PATCH_DIR}/${MANIFEST_REL}"
# shellcheck disable=SC2034  # lido por manifest_io.sh (source)
LOCAL_ONLY="${CHECKPOINT_LOCAL_ONLY:-false}"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
TODAY=$(date -u +%Y-%m-%d)

[ -f "$MANIFEST" ] || error "confirm-pin: manifest não encontrado: ${MANIFEST_REL}"
# shellcheck source=/dev/null
source "${SAGA_PATCH_DIR}/kernel/checkpoint/manifest_io.sh"
manifest_git_setup

KEYS=$(group_keys "$TARGET") || error "confirm-pin: alvo desconhecido '${TARGET}' (use: resukisu, sukisu_builtin, sukisu, ksunext_susfs_fork, ksunext)"

# Estado atual do grupo (pra decidir e pra mensagem)
HAS_CAND=()
HAS_HIST=()
for key in $KEYS; do
    [ -n "$(jq -r ".${key}.candidate.sha // \"\"" "$MANIFEST")" ] && HAS_CAND+=("$key")
    [ -n "$(jq -r ".${key}.history[0] // \"\"" "$MANIFEST")" ]    && HAS_HIST+=("$key")
done

{
    echo "### ✅ Confirmar pin — ${TARGET} → \`${RESULT}\`"
    [ -n "$NOTE" ] && echo "> ${NOTE}"
} >> "$SUMMARY"

case "$RESULT" in
boot-ok)
    [ "${#HAS_CAND[@]}" -gt 0 ] || error "confirm-pin: '${TARGET}' não tem candidato pendente. Rode o Pin Scout (ou builde com test_candidates) e, quando compilar, teste o boot; ou use 'rollback'."
    for key in "${HAS_CAND[@]}"; do
        sha=$(jq -r ".${key}.candidate.sha" "$MANIFEST")
        old=$(jq -r ".${key}.good // \"\"" "$MANIFEST")
        apply_and_push \
            '.[$k] |= (
                .history = ((([.good] + (.history // [])) | map(select(. != null and . != "")) | .[:5]))
                | .bad = ((.bad // []) - [.candidate.sha])
                | .verified = {run: (.candidate.run // ""), at: $at, boot: true, tag: (.candidate.tag // ""), channel: (.candidate.channel // ""), note: $note}
                | .good = .candidate.sha
                | del(.candidate) | del(.suspect)
            )' \
            "chore: ${key} ${sha:0:12} confirmed by boot test, promoted to stable (kernel ${KERNEL_VERSION})" \
            --arg k "$key" --arg at "$TODAY" --arg note "$NOTE"
        echo "- ✅ \`${key}\`: \`${old:0:12}\` → **\`${sha:0:12}\`** agora é ESTÁVEL (build + boot confirmados)." >> "$SUMMARY"
        log "confirm-pin: ${key} ${old:0:12} -> ${sha:0:12} (estável)"
    done
    ;;
boot-fail)
    [ "${#HAS_CAND[@]}" -gt 0 ] || error "confirm-pin: '${TARGET}' não tem candidato pendente pra rejeitar."
    for key in "${HAS_CAND[@]}"; do
        sha=$(jq -r ".${key}.candidate.sha" "$MANIFEST")
        apply_and_push \
            '.[$k].bad = (((.[$k].bad // []) + [.[$k].candidate.sha]) | unique) | del(.[$k].candidate)' \
            "chore: ${key} candidate ${sha:0:12} failed boot test, marked known-bad (kernel ${KERNEL_VERSION})" \
            --arg k "$key"
        echo "- 🚫 \`${key}\`: candidato \`${sha:0:12}\` não bootou → lista de ruins. O estável continua o mesmo." >> "$SUMMARY"
        log "confirm-pin: ${key} candidato ${sha:0:12} -> bad"
    done
    ;;
rollback)
    [ "${#HAS_HIST[@]}" -gt 0 ] || error "confirm-pin: '${TARGET}' não tem histórico pra voltar (só existe depois da 1ª promoção por boot). Edite o manifest.json à mão."
    for key in "${HAS_HIST[@]}"; do
        cur=$(jq -r ".${key}.good // \"\"" "$MANIFEST")
        prev=$(jq -r ".${key}.history[0]" "$MANIFEST")
        apply_and_push \
            '.[$k] |= (
                .bad = (((.bad // []) + [.good]) | unique)
                | .good = .history[0]
                | .history = (.history[1:])
                | .verified = {at: $at, boot: "rollback", note: $note}
            )' \
            "chore: rollback ${key} ${cur:0:12} -> ${prev:0:12}, former stable marked known-bad (kernel ${KERNEL_VERSION})" \
            --arg k "$key" --arg at "$TODAY" --arg note "$NOTE"
        echo "- ↩️ \`${key}\`: estável \`${cur:0:12}\` falhou no device → ruim; voltou pro \`${prev:0:12}\`." >> "$SUMMARY"
        log "confirm-pin: ${key} rollback ${cur:0:12} -> ${prev:0:12}"
    done
    ;;
*)
    error "confirm-pin: resultado desconhecido '${RESULT}' (boot-ok | boot-fail | rollback)"
    ;;
esac
