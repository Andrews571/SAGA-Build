#!/usr/bin/env bash
# ======================================================
# 🛡️ Engine — veredito do build (candidato / ruim / sem culpa)
# ======================================================
# Roda depois do build (sempre, mesmo em falha). Regras novas:
#
#  - Build OK de um candidato  -> grava `.<chave>.candidate` ({sha, tag, canal,
#    run, data}). NUNCA mexe em `good`: compilar não prova que dá boot. A
#    promoção a estável acontece no build completo de boot (abaixo).
#  - Build OK de um candidato em TESTE DE BOOT (PIN_SOURCE=candidate,
#    run_mode=Build/Release) -> PROMOVE a estável: você escolheu o candidato
#    num build que gera zip flasheável e ele compilou até o fim. O estável
#    antigo vai pro `history` (rollback à mão se o boot falhar no aparelho).
#    Não há mais workflow manual de "confirmar boot" (confirm-pin.yml, D9):
#    compilar não prova boot, mas o zip que você vai flashar é gerado por
#    ESTE build — se o boot falhar, `rollback` = editar `good` de volta no
#    manifest.json (o `history` guarda os anteriores).
#  - Build com falha           -> classifica ANTES de culpar alguém:
#        manager  erro na integração do gerenciador ou em arquivo dele/SuSFS
#                 -> `bad` + issue (o único caso que bloqueia o ref)
#        kernel   erro no core/addons ou em arquivo do kernel fora da área do
#                 gerenciador (ex.: drivers/firmware/arm_scmi) -> NÃO culpa o
#                 gerenciador; marca `suspect` pra o cron não retestar em loop
#        infra    setup/rede/ref inexistente ao preparar o ambiente ou baixar o
#                 gerenciador -> não culpa ninguém, sem `suspect` (tenta de novo)
#        unknown  sem evidência (ou arquivo tocado pelos hooks KSU/SuSFS, onde
#                 só o controle VANILLA desempata) -> `suspect`, sem `bad`
#  - Run cancelado             -> nenhum veredito.
#
# Em TODA falha (com ou sem candidato) o diagnóstico vai pro resumo do run
# ($GITHUB_STEP_SUMMARY) — é a resposta pra "o erro é do addon ou do gerenciador?".
#
# Jobs da matriz rodam em paralelo e podem escrever o manifest.json ao mesmo
# tempo, então toda escrita passa por um loop fetch-rebase-push com retry.
#
# Args: <resultado do build: success | failure | cancelled> <chaves dos componentes, ex.: "resukisu susfs_resukisu">
# Env : COOKING_LOG (log do build.sh, gravado pelo tee do build.yml),
#       CHECKPOINT_LOCAL_ONLY=true (testes locais: só aplica o jq no manifest, sem git)

set -eo pipefail

# Since the EcoSystem split: SAGA_PATCH_DIR is the EcoSystem clone (manifest,
# pins), SAGA_MOTOR_DIR is this repo (functions.sh, checkpoint/). engine.sh
# itself runs FROM the motor — its own location — not from the EcoSystem.
SAGA_MOTOR_DIR="${SAGA_MOTOR_DIR:-$(cd "$(dirname "$0")/../../" && pwd)}"
SAGA_PATCH_DIR="${SAGA_PATCH_DIR:-$ECOSYSTEM_DIR}"
SAGA_PATCH_DIR="${SAGA_PATCH_DIR:-$GITHUB_WORKSPACE}"
source "${SAGA_MOTOR_DIR}/functions.sh"
cd "$SAGA_MOTOR_DIR"

BUILD_OUTCOME="$1"
shift
COMPONENTS=("$@")

[ -n "${KERNEL_VERSION:-}" ] || error "checkpoint: KERNEL_VERSION not set"
MANIFEST_REL="kernel/$(resolve_android_version)-${KERNEL_VERSION}-lts/manifest.json"
# shellcheck disable=SC2034  # MANIFEST/MANIFEST_REL/LOCAL_ONLY são lidos por manifest_io.sh (source)
MANIFEST="${SAGA_PATCH_DIR}/${MANIFEST_REL}"

LOCAL_ONLY="${CHECKPOINT_LOCAL_ONLY:-false}"
COOK_LOG="${COOKING_LOG:-}"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
VARIANT_LABEL="${MX_KERNEL_VARIANT:-?}"
# if (e não `[ ] && echo` dentro de $(...)): com `set -e`, o status 1 do teste
# derrubaria o script numa atribuição quando a variante não tem SuSFS.
if [ "${MX_SUSFS:-false}" = "true" ]; then VARIANT_LABEL+="+SUSFS"; fi

# ------------------------------------------------------
# Run cancelado: sem veredito (antes o cancelamento contava como falha e
# podia blacklistar um candidato que nem terminou de compilar).
# ------------------------------------------------------
case "$BUILD_OUTCOME" in
    cancelled|skipped)
        log "checkpoint: run ${BUILD_OUTCOME} — nenhum veredito, manifest intocado"
        echo "### 🧭 Checkpoint — ${VARIANT_LABEL}: run ${BUILD_OUTCOME}, nenhum veredito" >> "$SUMMARY"
        exit 0
        ;;
esac

# T22: build que falhou porque um patch não aplica vira issue própria
# (o que falhou + hunks rejeitados), com ou sem ref candidato.
# shellcheck source=/dev/null
source "${SAGA_MOTOR_DIR}/kernel/checkpoint/patch_issue.sh"
[ "$BUILD_OUTCOME" = "failure" ] && { report_patch_failure || true; }

# Componentes deste job em cada situação
CAND_KEYS=()
PINTEST_KEYS=()
for key in "${COMPONENTS[@]}"; do
    prefix="${key^^}"
    c="CANDIDATE_${prefix}"; p="PINTEST_${prefix}"
    [ "${!c:-false}" = "true" ] && CAND_KEYS+=("$key")
    [ "${!p:-false}" = "true" ] && PINTEST_KEYS+=("$key")
done

# ------------------------------------------------------
# Classificação da falha  ->  "classe|evidência"
# ------------------------------------------------------
# Falhas de rede/clone que NÃO são culpa do ref
INFRA_RE='unable to read tree|Could not resolve host|Failed to connect to|RPC failed|early EOF|remote end hung up|Connection timed out|Connection reset by peer|GnuTLS recv error|The requested URL returned error: (429|5[0-9][0-9])|fatal: unable to access'
# Erro de compile/link em área que é do gerenciador/SuSFS (evidência forte)
MANAGER_RE='drivers/kernelsu|/KernelSU|KernelSU-Next|SukiSU|ReSukiSU|susfs|ksu_|fake_(state|status)'
# Arquivos do kernel que os hooks do KSU/SuSFS modificam: um erro aqui PODE ser
# do patch ou do próprio kernel — só o controle VANILLA desempata
HOOKFILES_RE='fs/(namespace|stat|open|exec|readdir|statfs|d_path|devpts/inode)\.c|fs/proc/|kernel/(sys|reboot|seccomp)\.c|security/selinux/'

# Primeira linha do log que casa com o regex, sem ANSI/timestamp, cortada
first_match() {
    [ -n "$COOK_LOG" ] && [ -f "$COOK_LOG" ] || return 0
    grep -a -m1 -E "$1" "$COOK_LOG" 2>/dev/null \
        | sed -E 's/\x1b\[[0-9;]*m//g; s/^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+Z //' | cut -c1-230 || true
}

classify_failure() {
    local ev

    if [ "${KSU_FAIL_CLASS:-}" = "infra" ]; then
        echo "infra|${KSU_FAIL_MSG:-falha ao obter o gerenciador}"; return
    fi
    ev=$(first_match "$INFRA_RE")
    if [ -n "$ev" ]; then echo "infra|${ev}"; return; fi

    # Estágio (marcadores de build.sh via mark_stage_ok): falha ANTES de
    # CHECKPOINT_SETUP_OK = no run_setup/dependências — infra pura (403 do
    # clang, apt, swap), nunca culpa do gerenciador. Falha antes de
    # CHECKPOINT_VARIANT_OK = no run_variant, onde o ref é aplicado.
    if [ "${CHECKPOINT_SETUP_OK:-false}" != "true" ]; then
        ev=$(first_match '\[ERROR\]')
        echo "infra|falhou no setup do ambiente (run_setup): ${ev:-sem detalhe no log}"; return
    fi
    if [ "${CHECKPOINT_VARIANT_OK:-false}" != "true" ]; then
        ev=$(first_match '\[ERROR\]')
        echo "manager|falhou na integração do gerenciador (run_variant): ${ev:-sem detalhe no log}"; return
    fi
    if [ "${CHECKPOINT_ADDONS_OK:-false}" != "true" ]; then
        ev=$(first_match '\[ERROR\]')
        echo "kernel|falhou no core/addons, antes do compile: ${ev:-sem detalhe no log}"; return
    fi
    if [ "${CHECKPOINT_BUILD_OK:-false}" = "true" ]; then
        ev=$(first_match '\[ERROR\]')
        echo "kernel|o compile passou; falhou depois (pós-build/empacotamento): ${ev:-sem detalhe no log}"; return
    fi

    # Estágio de compile/link: onde está o PRIMEIRO erro?
    ev=$(first_match ': error:|ld\.lld: error')
    if [ -z "$ev" ]; then
        echo "unknown|o compile falhou sem um erro identificável no log"; return
    fi
    if echo "$ev" | grep -qE "$MANAGER_RE"; then
        echo "manager|erro de compile/link em área do gerenciador/SuSFS: ${ev}"; return
    fi
    if echo "$ev" | grep -qE "$HOOKFILES_RE"; then
        echo "unknown|erro em arquivo que os hooks KSU/SuSFS modificam (compare com o VANILLA): ${ev}"; return
    fi
    echo "kernel|erro de compile fora da área do gerenciador: ${ev}"
}

class_label() {
    case "$1" in
        manager) echo "🔴 gerenciador/SuSFS (o ref é o suspeito)" ;;
        kernel)  echo "🟠 kernel/addons — NÃO é do gerenciador" ;;
        infra)   echo "🟡 infra (rede/ref inexistente) — o ref não é culpado" ;;
        *)       echo "⚪ indeterminado — ninguém é culpado automaticamente" ;;
    esac
}

# ------------------------------------------------------
# Escrita no manifest (fetch-rebase-push com retry) — kernel/checkpoint/manifest_io.sh
# ------------------------------------------------------
# shellcheck source=/dev/null
source "${SAGA_MOTOR_DIR}/kernel/checkpoint/manifest_io.sh"
manifest_git_setup

# Abre (ou comenta) uma issue pra componente quebrado, deduplicada por título.
# Quiet Mode (briefing F5): suprimida — o log completo foi para o release
# build-logs do SAGA-Cache (privado).
file_issue() {
    local key="$1" ref="$2" evidence="$3"
    [ "$LOCAL_ONLY" = "true" ] && return 0
    [ "${QUIET_MODE:-false}" = "true" ] && { log "file_issue: quiet mode — issue de ${key} suprimida"; return 0; }
    command -v gh >/dev/null 2>&1 || return 0
    local title="🔴 Upstream build failure: ${key} (${KERNEL_VERSION})"
    local existing
    existing=$(gh issue list --repo "$GITHUB_REPOSITORY" --state open --search "in:title \"${title}\"" --json number --jq '.[0].number' 2>/dev/null || true)

    local body="O ref \`${ref}\` de **${key}** falhou por culpa provável do gerenciador/SuSFS (run: ${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}).

Evidência: \`${evidence}\`

O estável continua o último confirmado em boot — nada a fazer a menos que queira investigar o upstream. Esta issue fecha sozinha quando um novo candidato de ${key} compilar."

    if [ -n "$existing" ] && [ "$existing" != "null" ]; then
        gh issue comment "$existing" --repo "$GITHUB_REPOSITORY" --body "$body" || warn "file_issue: couldn't comment on existing issue #${existing}"
    else
        # gh issue create falha sem a label existir — cria antes, idempotente.
        gh label create "upstream-broken" --repo "$GITHUB_REPOSITORY" \
            --color "d73a4a" --description "Auto-filed: an upstream pin candidate failed to build" \
            2>/dev/null || true
        gh issue create --repo "$GITHUB_REPOSITORY" --title "$title" --body "$body" --label "upstream-broken" || warn "file_issue: couldn't create issue for ${key}"
    fi
}

close_issue_if_open() {
    local key="$1"
    [ "$LOCAL_ONLY" = "true" ] && return 0
    command -v gh >/dev/null 2>&1 || return 0
    local title="🔴 Upstream build failure: ${key} (${KERNEL_VERSION})"
    local existing
    existing=$(gh issue list --repo "$GITHUB_REPOSITORY" --state open --search "in:title \"${title}\"" --json number --jq '.[0].number' 2>/dev/null || true)
    [ -n "$existing" ] && [ "$existing" != "null" ] && \
        gh issue close "$existing" --repo "$GITHUB_REPOSITORY" --comment "✅ Um novo candidato de ${key} passou no build (a promoção a estável acontece no build de boot com \`pin_source=candidate\`)." 2>/dev/null || true
}

TODAY=$(date -u +%Y-%m-%d)
RUN_ID="${GITHUB_RUN_ID:-local}"

# ------------------------------------------------------
# SUCESSO
# ------------------------------------------------------
if [ "$BUILD_OUTCOME" = "success" ]; then
    {
        echo "### 🧭 Checkpoint — ${VARIANT_LABEL}: build OK"
        for key in "${PINTEST_KEYS[@]}"; do
            ref_var="${key^^}_REF"
            echo "- 🧪 \`${key}\` (candidato \`${!ref_var:0:12}\`) — build completo passou."
        done
    } >> "$SUMMARY"

    # Promoção: build de boot com candidato + sucesso completo -> estável.
    # O Warm Run (TEST_CANDIDATES) sai do build.sh ANTES do empacotamento e
    # nunca chega aqui com PINTEST_*, então o scout não promove nada sozinho.
    if [ "${#PINTEST_KEYS[@]}" -gt 0 ] && [ "${RUN_MODE^^}" != "WARM RUN" ] && [ "${RUN_MODE^^}" != "DRY RUN" ]; then
        for key in "${PINTEST_KEYS[@]}"; do
            prefix="${key^^}"
            ref_var="${prefix}_REF"; ref="${!ref_var}"
            lab_var="CANDLABEL_${prefix}"; chan_var="CANDCHAN_${prefix}"
            log "checkpoint: ${key} candidato ${ref:0:12} passou no build completo — PROMOVENDO a estável"
            apply_and_push \
                '.[$k].history = (((.[$k].history // []) + [.[$k].good]) | map(select(. != null and . != "")) | unique)
                 | .[$k].good = $sha
                 | .[$k].verified = {run: $run, at: $at, boot: "true", tag: $tag, channel: $chan}
                 | .[$k].bad = ((.[$k].bad // []) - [$sha])
                 | if ((.[$k].candidate.sha // "") == $sha) then del(.[$k].candidate) else . end
                 | del(.[$k].suspect)' \
                "chore: promote ${key} ${ref:0:12} to stable for kernel ${KERNEL_VERSION} — full build passed (run ${RUN_ID})" \
                --arg k "$key" --arg sha "$ref" --arg tag "${!lab_var:-}" --arg chan "${!chan_var:-}" --arg run "$RUN_ID" --arg at "$TODAY"
            close_issue_if_open "$key"
            echo "- ✅ \`${key}\`: candidato \`${ref:0:12}\` **promovido a estável** — o build completo passou; flashe o zip e, se o boot falhar, faça rollback (o anterior está no \`history\` do manifest)." >> "$SUMMARY"
        done
    fi

    for key in "${CAND_KEYS[@]}"; do
        prefix="${key^^}"
        ref_var="${prefix}_REF";     ref="${!ref_var}"
        lab_var="CANDLABEL_${prefix}"; chan_var="CANDCHAN_${prefix}"
        log "checkpoint: ${key} candidato ${ref:0:12} compilou — gravado como CANDIDATO (estável só depois do build completo de boot passar)"
        apply_and_push \
            '.[$k].candidate = {sha: $sha, tag: $tag, channel: $chan, run: $run, at: $at} | .[$k].bad = ((.[$k].bad // []) - [$sha]) | del(.[$k].suspect)' \
            "chore: candidate ${key} ${ref:0:12} built OK for kernel ${KERNEL_VERSION}, awaiting boot confirmation (run ${RUN_ID})" \
            --arg k "$key" --arg sha "$ref" --arg tag "${!lab_var:-}" --arg chan "${!chan_var:-}" --arg run "$RUN_ID" --arg at "$TODAY"
        close_issue_if_open "$key"
        echo "- ✅ \`${key}\`: candidato \`${ref:0:12}\` ${!lab_var:+(${!lab_var}) }compilou → **aguardando build de boot** (rode build.yml com \`pin_source=candidate\`, run_mode=Build)." >> "$SUMMARY"
    done
    exit 0
fi

# ------------------------------------------------------
# FALHA
# ------------------------------------------------------
IFS='|' read -r FAIL_CLASS FAIL_EVIDENCE <<<"$(classify_failure)"
log "checkpoint: falha classificada como '${FAIL_CLASS}' — ${FAIL_EVIDENCE}"

{
    echo "### 🧭 Diagnóstico — ${VARIANT_LABEL}"
    echo "| Resultado | Classe | Evidência |"
    echo "|---|---|---|"
    echo "| ❌ build falhou | $(class_label "$FAIL_CLASS") | \`${FAIL_EVIDENCE//|/\\|}\` |"
    echo
} >> "$SUMMARY"

if [ "${#CAND_KEYS[@]}" -eq 0 ]; then
    log "checkpoint: nenhum ref candidato neste run — só diagnóstico, manifest intocado"
    exit 0
fi

for key in "${CAND_KEYS[@]}"; do
    prefix="${key^^}"
    ref_var="${prefix}_REF"; ref="${!ref_var}"

    case "$FAIL_CLASS" in
        manager)
            warn "checkpoint: bloqueando ${key} ${ref:0:12} (falha do gerenciador, kernel ${KERNEL_VERSION})"
            apply_and_push \
                '.[$k].bad = (((.[$k].bad // []) + [$sha]) | unique) | if ((.[$k].candidate.sha // "") == $sha) then del(.[$k].candidate) else . end' \
                "chore: mark ${key} candidate ${ref:0:12} as known-bad for kernel ${KERNEL_VERSION} (run ${RUN_ID})" \
                --arg k "$key" --arg sha "$ref"
            file_issue "$key" "$ref" "$FAIL_EVIDENCE"
            echo "- 🚫 \`${key}\` \`${ref:0:12}\` → lista de ruins." >> "$SUMMARY"
            ;;
        infra)
            log "checkpoint: ${key} ${ref:0:12} intocado — falha de infra, o cron tenta de novo"
            echo "- ⏭️ \`${key}\` \`${ref:0:12}\` intocado (infra; será retestado)." >> "$SUMMARY"
            ;;
        *)
            # kernel / unknown: ninguém é bloqueado, mas marca `suspect` pra o
            # cron não rebuildar o mesmo ref de 6 em 6 horas enquanto o motivo
            # não for resolvido. O scout.sh ignora `suspect` (um run manual ou
            # forçado testa mesmo assim); só o pré-check do cron respeita.
            log "checkpoint: ${key} ${ref:0:12} NÃO bloqueado (${FAIL_CLASS}) — marcado como suspeito sem culpa"
            apply_and_push \
                '.[$k].suspect = {sha: $sha, class: $class, run: $run, at: $at}' \
                "chore: flag ${key} candidate ${ref:0:12} as suspect (${FAIL_CLASS}, not blamed) for kernel ${KERNEL_VERSION} (run ${RUN_ID})" \
                --arg k "$key" --arg sha "$ref" --arg class "$FAIL_CLASS" --arg run "$RUN_ID" --arg at "$TODAY"
            echo "- ⏸️ \`${key}\` \`${ref:0:12}\` não bloqueado; o cron só retesta quando o upstream mudar (ou com \`force\`)." >> "$SUMMARY"
            ;;
    esac
done
