#!/usr/bin/env bash
# ======================================================
# 📋 Build Report — super-print da build pra debug/análise
# ======================================================
# Gera build-report-<VARIANTE>-run<id>.md com: inputs, sources (refs de
# pins, clang, kernel, EcoSystem), ccache, resultado + evidência.
# Enviado ao release "build-logs" do SAGA-Cache (privado) em TODO build,
# sucesso ou falha. Nunca bloqueia o job.
#
# Env in : as variáveis do job Start-Build (KERNEL_VARIANT, LTO_MODE, ...),
#          MX_LABEL, BUILD_OUTCOME (steps.build.outcome), COOKING_LOG,
#          CLANG_INFO (opcional: versão do clang setup-build-env)
# Env out: REPORT_PATH (pro upload)

set -uo pipefail

VARIANT="${MX_LABEL:-${KERNEL_VARIANT:-?}}"
RUN_ID="${GITHUB_RUN_ID:-local}"
OUT="${RUNNER_TEMP:-/tmp}/build-report-${VARIANT}-run${RUN_ID}.md"
OUTCOME="${BUILD_OUTCOME:-unknown}"
EVIDENCE=""

# Evidência de falha: mesma linha que o engine.sh usa pra classificar
if [ "$OUTCOME" = "failure" ] && [ -n "${COOKING_LOG:-}" ] && [ -f "$COOKING_LOG" ]; then
    EVIDENCE=$(grep -a -m1 -E ': error:|ld\.lld: error|\[ERROR\]|lost communication|No space' "$COOKING_LOG" \
        | sed -E 's/\x1b\[[0-9;]*m//g; s/^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+Z //' | cut -c1-230 || true)
fi

# ccache (best-effort)
CCACHE_LINE=""
if [ -n "${CCACHE_DIR:-}" ] && command -v ccache >/dev/null 2>&1; then
    CCACHE_LINE=$(ccache --print-stats 2>/dev/null | awk '/^hits/{h=$2} /^misses/{m=$2} /^cache_size/{s=$2" "$3} END{printf "hits=%s misses=%s size=%s", h+0, m+0, s}' || true)
    [ -z "$CCACHE_LINE" ] && CCACHE_LINE="ccache indisponível"
fi

# Refs de pins usados (exportados pelo scout.sh como <COMP>_REF)
PINS_SECTION=""
COMP_KEYS="${PIN_KEYS:-}"
if [ -n "$COMP_KEYS" ]; then
    PINS_SECTION="| Componente | Ref usado |"
    PINS_SECTION+=$'\n|---|---|'
    for k in $COMP_KEYS; do
        ref_var="${k}_REF"
        PINS_SECTION+=$'\n'"| ${k} | \`${!ref_var:-?}\` |"
    done
fi

VERSIONS=$( { clang --version 2>/dev/null | head -1; git -C "${SAGA_PATCH_DIR:-.}" log --oneline -1 2>/dev/null; } || true )

cat > "$OUT" <<EOF
# 📋 Build Report — ${VARIANT}

| Campo | Valor |
|---|---|
| Run | ${GITHUB_SERVER_URL:-}/${GITHUB_REPOSITORY:-}/actions/runs/${RUN_ID} |
| Run ID | ${RUN_ID} |
| Resultado | **${OUTCOME}** |
| Workflow | ${GITHUB_WORKFLOW_REF:-build.yml} @ ${GITHUB_SHA:-?} (branch ${GITHUB_REF_NAME:-?}) |
| Modo | ${RUN_MODE:-?} (pin_source=${PIN_SOURCE:-stable}, test_candidates=${TEST_CANDIDATES:-false}) |
| Variante | ${VARIANT} |
| Kernel | ${KERNEL_VERSION:-?} (source: ${KERNEL_SOURCE:-live}) |
| Build system | ${BUILD_SYSTEM:-?} |
| LTO | ${LTO_MODE:-?} |
| Tick rate | ${TICK_RATE:-?} |
| Addon profile | ${ADDON_PROFILE:-?} |
| SuSFS | ${SUSFS_ENABLED:-?} |
| Addons | ${ADDONS:-?} |
| PGO | ${PGO_MODE:-off} ${PGO_PROFILE_FILE:+(${PGO_PROFILE_FILE})} |
| Dur | ${BUILD_SECONDS:-?}s (compile) |
| Clang | ${CLANG_INFO:-(não capturado)} |
| EcoSystem | ${SAGA_PATCH_DIR:+$(git -C "$SAGA_PATCH_DIR" log --oneline -1 2>/dev/null || echo '?')} |
EOF

[ -n "$PINS_SECTION" ] && printf '\n## Pins usados\n\n%s\n' "$PINS_SECTION" >> "$OUT"
[ -n "$CCACHE_LINE" ] && printf '\n## ccache\n\n`%s`\n' "$CCACHE_LINE" >> "$OUT"
[ -n "$EVIDENCE" ] && printf '\n## Evidência da falha\n\n```\n%s\n```\n' "$EVIDENCE" >> "$OUT"

# Tail do cooking.log (últimas 120 linhas) — o máximo de contexto de debug
if [ -n "${COOKING_LOG:-}" ] && [ -f "$COOKING_LOG" ]; then
    printf '\n## Cooking.log (tail)\n\n```\n' >> "$OUT"
    sed -E 's/\x1b\[[0-9;]*m//g' "$COOKING_LOG" | tail -120 >> "$OUT"
    printf '```\n' >> "$OUT"
fi

echo "REPORT_PATH=$OUT" >> "${GITHUB_ENV:-/dev/null}"
log() { echo "[report] $*"; }
log "report gerado: $OUT"
