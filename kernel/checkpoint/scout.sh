#!/usr/bin/env bash
# ======================================================
# 🔭 Scout — qual ref (SHA) cada componente usa neste run
# ======================================================
# Decide o ref de cada gerenciador root / SuSFS (ReSukiSU, SukiSU-Ultra,
# KernelSU-Next) a partir do kernel/<android>-<versão>-lts/manifest.json.
#
# Cada componente tem 3 estados no manifest (ver docs/PIN-SCOUT.md):
#   good       ESTÁVEL — promovido por um build completo com o candidato
#              (pin_source=candidate). É o que builds normais e Release usam.
#   candidate  COMPILOU (Pin Scout) mas ainda NÃO foi promovido. Nunca é
#              usado por builds normais.
#   bad        lista de refs que falharam (por culpa do gerenciador) — ignorados.
#
# Modos (por componente):
#  A) ESTÁVEL — padrão. Vale para Release (travado, não dá pra mudar) e para
#     qualquer build manual sem flags: usa `good`. Nunca consulta o upstream.
#  B) TESTE DE BOOT — PIN_SOURCE=candidate (e não Release): usa o candidato
#     pendente (se houver; senão cai no estável). Gera o zip que você flasha;
#     se o build completo passar, o engine.sh PROMOVE o candidato a estável
#     no mesmo run (o estável antigo vai pro history).
#  C) SCOUT — TEST_CANDIDATES=true (só o workflow pin-scout.yml): resolve o
#     ALVO do canal do componente (release estável dos devs ou ponta da
#     branch — ver components.sh) e, se ele for novo (≠ estável, ≠ candidato
#     pendente, ≠ ruim), compila com ele. O engine.sh grava o resultado como
#     `candidate` (nunca como `good`).
#
# Exceção (retry anti-deadlock, modo C): se o `good` foi marcado como ruim
# (correção manual) e o upstream não tem nada mais novo, ou se não existe
# `good` e o alvo está na lista de ruins, o ref é tentado de novo como último
# recurso — senão nunca sairia desse estado.
#
# Exporta (via $GITHUB_ENV) para cada componente:
#   <COMPONENTE>_REF        SHA que será usado no build
#   CANDIDATE_<COMPONENTE>  "true" se o REF é um candidato novo (modo C)
#   PINTEST_<COMPONENTE>    "true" se o REF é um candidato em teste de boot (modo B)
#   CANDLABEL_/CANDCHAN_    rótulo (tag ou branch@sha) e canal do candidato

set -eo pipefail

# Desde a divisão EcoSystem: manifest = clone do EcoSystem (SAGA_PATCH_DIR);
# functions.sh e components.sh moram no motor (SAGA_MOTOR_DIR).
SAGA_MOTOR_DIR="${SAGA_MOTOR_DIR:-$(cd "$(dirname "$0")/../../" && pwd)}"
SAGA_PATCH_DIR="${SAGA_PATCH_DIR:-$ECOSYSTEM_DIR}"
SAGA_PATCH_DIR="${SAGA_PATCH_DIR:-$GITHUB_WORKSPACE}"
source "${SAGA_MOTOR_DIR}/functions.sh"
# shellcheck source=/dev/null
source "${SAGA_MOTOR_DIR}/kernel/checkpoint/components.sh"

[ -n "${KERNEL_VERSION:-}" ] || error "scout: KERNEL_VERSION not set"
MANIFEST="${SAGA_PATCH_DIR}/kernel/$(resolve_android_version)-${KERNEL_VERSION}-lts/manifest.json"

# Kernel sem manifest ainda = nenhum pin foi promovido pra ele; normal, não é
# erro de configuração. Objeto vazio faz os defaults (// "" e // []) valerem.
if [ ! -f "$MANIFEST" ]; then
    warn "scout: no manifest yet for kernel ${KERNEL_VERSION} — treating as no pins/candidates yet"
    MANIFEST="$(mktemp)"
    echo '{}' > "$MANIFEST"
fi

ENVF="${GITHUB_ENV:-/dev/stdout}"
SUMMARY_ROWS=()

# Modo deste run.
if [ "${RUN_MODE^^}" = "RELEASE" ]; then
    SCOUT_MODE="stable"                 # Release é travado no estável
elif [ "${TEST_CANDIDATES:-false}" = "true" ]; then
    SCOUT_MODE="scout"
elif [ "${PIN_SOURCE:-stable}" = "candidate" ]; then
    SCOUT_MODE="candidate"
else
    SCOUT_MODE="stable"
fi

# Resolve um componente.
# Args: <chave no manifest> <prefixo das variáveis de ambiente>
resolve_component() {
    local key="$1" prefix="$2"
    local good bad_list cand_sha is_bad target latest="" label="" chan=""
    local ref="" candidate="false" pintest="false" note=""

    good=$(jq -r ".${key}.good // \"\"" "$MANIFEST")
    bad_list=$(jq -c ".${key}.bad // []" "$MANIFEST")
    cand_sha=$(jq -r ".${key}.candidate.sha // \"\"" "$MANIFEST")

    case "$SCOUT_MODE" in
    stable)
        [ -n "$good" ] || error "scout: não existe pin estável (good) pra ${key} — rode o Pin Scout (grava candidato) e depois um Build com pin_source=candidate para promovê-lo, ou preencha o manifest.json à mão."
        ref="$good"
        note="estável"
        ;;
    candidate)
        # H1: o candidate gravado pode ter sido blisteado depois por um job
        # paralelo (run com 4 variantes escreve o manifest em corrida). Um
        # ref known-bad nunca vai linkar — ignorá-lo e cair no estável.
        if [ -n "$cand_sha" ] && ! echo "$bad_list" | jq --arg sha "$cand_sha" 'any(. == $sha)' | grep -q true; then
            ref="$cand_sha"; pintest="true"
            label=$(jq -r ".${key}.candidate.tag // \"\"" "$MANIFEST")
            note="🧪 candidato pendente de boot"
        else
            [ -n "$cand_sha" ] && warn "${key}: candidato ${cand_sha:0:12} está na lista de ruins — ignorado"
            [ -n "$good" ] || error "scout: sem candidato pendente nem pin estável pra ${key}."
            ref="$good"
            note="sem candidato pendente — usando o estável"
        fi
        ;;
    scout)
        target=$(resolve_target "$key" "$MANIFEST" || true)
        IFS='|' read -r latest label chan <<<"$target"

        if [ -z "$latest" ]; then
            [ -n "$good" ] || error "scout: upstream de ${key} não respondeu e não há pin estável."
            ref="$good"; note="upstream não respondeu — fica no estável"
        elif [ "$latest" = "$good" ]; then
            is_bad=$(echo "$bad_list" | jq --arg sha "$good" 'any(. == $sha)')
            if [ "$is_bad" = "true" ]; then
                # Pin marcado como ruim à mão e o upstream não tem nada mais
                # novo: sem este ramo ele nunca mais seria reexaminado.
                ref="$good"; candidate="true"
                note="estável marcado como ruim e sem versão nova — retestando como último recurso"
            else
                ref="$good"; note="atualizado (alvo = estável)"
            fi
        elif [ -n "$cand_sha" ] && [ "$latest" = "$cand_sha" ]; then
            ref="$good"
            note="alvo ${label} já compilou e aguarda o build de boot (pin_source=candidate)"
            [ -n "$good" ] || error "scout: ${key} tem candidato pendente mas nenhum estável — rode um Build com pin_source=candidate para promovê-lo, ou preencha o good."
        else
            is_bad=$(echo "$bad_list" | jq --arg sha "$latest" 'any(. == $sha)')
            if [ "$is_bad" = "true" ]; then
                if [ -n "$good" ]; then
                    ref="$good"; note="alvo ${label} é conhecido-ruim — fica no estável"
                else
                    ref="$latest"; candidate="true"
                    note="alvo ${label} é conhecido-ruim e não há estável — retestando pra quebrar o deadlock"
                fi
            else
                ref="$latest"; candidate="true"
                note="novo candidato ${label} (canal ${chan})"
            fi
        fi
        ;;
    esac

    if [ "$candidate" = "true" ]; then warn "${prefix}: ${note}"; else log "${prefix}: ${ref:0:12} — ${note}"; fi

    {
        echo "${prefix}_REF=${ref}"
        echo "CANDIDATE_${prefix}=${candidate}"
        echo "PINTEST_${prefix}=${pintest}"
        echo "CANDLABEL_${prefix}=${label}"
        echo "CANDCHAN_${prefix}=${chan}"
    } >> "$ENVF"

    SUMMARY_ROWS+=("| \`${key}\` | \`${good:0:12}\` | \`${ref:0:12}\` | ${note} |")
}

case "$KERNEL_VARIANT" in
    RESUKISU)
        resolve_component "resukisu" "RESUKISU"
        [ "${SUSFS_ENABLED:-false}" = "true" ] && resolve_component "susfs_resukisu" "SUSFS_RESUKISU"
        ;;
    SUKISU)
        if [ "${SUSFS_ENABLED:-false}" = "true" ]; then
            # A branch "builtin" é a linha do SukiSU-Ultra com SuSFS integrado
            # (mantida pelos devs em sincronia com o SuSFS), ao contrário da
            # "main", que migrou pra syscall_hook_manager e não é compatível
            # com os patches do SuSFS. Não tem tags -> canal edge.
            resolve_component "sukisu_builtin" "SUKISU_BUILTIN"
            resolve_component "susfs_sukisu" "SUSFS_SUKISU"
        else
            resolve_component "sukisu" "SUKISU"
        fi
        ;;
    KSUNEXT)
        if [ "${SUSFS_ENABLED:-false}" = "true" ]; then
            # Fork do pershoot (dev-susfs) + susfs4ksu do pershoot. Histórico:
            # em 2026-09-15 tentamos o KernelSU-Next oficial + susfs4ksu
            # oficial e o link falhou com dezenas de `undefined symbol`
            # (ksu_handle_*, susfs_ksu_sid, fake_state...): em
            # kernel/feature/selinux_hide.c o `fake_state` é `static` no
            # `dev` oficial, mas o patch do susfs4ksu espera ele exportado.
            # E o ref "dev_susfs" citado por pipelines da comunidade não
            # existe (nem branch, nem tag). Só o fork do pershoot casa com o
            # patch. O próprio dev avisa que não é production-ready — por
            # isso canal edge + confirmação de boot antes de virar estável.
            resolve_component "ksunext_susfs_fork" "KSUNEXT_SUSFS_FORK"
            resolve_component "susfs_ksunext" "SUSFS_KSUNEXT"
        else
            resolve_component "ksunext" "KSUNEXT"
        fi
        ;;
    VANILLA)
        log "scout: VANILLA — nothing to track"
        ;;
esac

# Resumo do run (aparece na página do run no GitHub)
if [ "${#SUMMARY_ROWS[@]}" -gt 0 ] && [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    {
        echo "### 🔭 Scout — ${KERNEL_VARIANT}$([ "${SUSFS_ENABLED:-false}" = "true" ] && echo "+SUSFS") (modo: ${SCOUT_MODE})"
        echo "| Componente | Estável | Usado neste build | Situação |"
        echo "|---|---|---|---|"
        printf '%s\n' "${SUMMARY_ROWS[@]}"
        echo
    } >> "$GITHUB_STEP_SUMMARY"
fi
