#!/usr/bin/env bash
# ======================================================
# 🧭 run_diagnosis — "o erro é do addon/kernel ou do gerenciador?"
# ======================================================
# Roda no fim do build.yml (job `diagnose`, sempre). Usa a variante VANILLA como
# CONTROLE: ela leva o mesmo kernel + os mesmos addons, só sem gerenciador root.
#
#   VANILLA falhou           -> o problema é do kernel/addons (afeta todo mundo)
#   VANILLA ok, X falhou     -> o suspeito é o gerenciador X
#   sem VANILLA neste run    -> sem controle; marque `vanilla` pra isolar
#
# Escreve o veredito e uma tabela em $GITHUB_STEP_SUMMARY (aba do run).
# O detalhe de CADA falha (classe + 1º erro do log) está no resumo do job da
# variante, escrito pelo engine.sh.
#
# Env: GITHUB_REPOSITORY, GITHUB_RUN_ID, GH_TOKEN (token do próprio run: actions: read)
#      JOBS_FILE=<arquivo .json>  (testes: usa isto no lugar da API)
#      GITHUB_STEP_SUMMARY

set -uo pipefail

SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/stdout}"

if [ -n "${JOBS_FILE:-}" ]; then
  raw=$(cat "$JOBS_FILE")
else
  raw=$(gh api "repos/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}/jobs?per_page=100" 2>/dev/null || true)
fi

# "Build Kernel (RESUKISU+SUSFS)" -> "RESUKISU+SUSFS" <TAB> conclusion
rows=$(jq -r '.jobs[]? | select(.name | startswith("Build Kernel (")) | [(.name | sub("^Build Kernel \\(";"") | sub("\\)$";"")), (.conclusion // "em andamento")] | @tsv' <<<"$raw" 2>/dev/null || true)

if [ -z "$rows" ]; then
  echo "run_diagnosis: nenhum job de build encontrado — nada a diagnosticar"
  exit 0
fi

icon() { case "$1" in success) echo "✅";; failure) echo "❌";; cancelled) echo "🚫";; skipped) echo "⏭️";; *) echo "⏳";; esac; }

vanilla=$(awk -F'\t' '$1 ~ /^VANILLA/ {print $2; exit}' <<<"$rows")
failed_managers=$(awk -F'\t' '$1 !~ /^VANILLA/ && $2=="failure" {print $1}' <<<"$rows" | paste -sd, - | sed 's/,/, /g')

{
  echo "## 🧭 Diagnóstico do run (controle VANILLA)"
  echo "| Variante | Resultado |"
  echo "|---|---|"
  while IFS=$'\t' read -r v c; do echo "| \`${v}\` | $(icon "$c") ${c} |"; done <<<"$rows"
  echo
  if [ "$vanilla" = "failure" ]; then
    echo "**🟠 O controle VANILLA falhou → há um problema do KERNEL/ADDONS (afeta todas as variantes).** Corrija isso primeiro. Uma variante que falhou ANTES do compile (integração/download do gerenciador) tem outro motivo, independente do VANILLA — a classe e o 1º erro de cada uma estão no resumo do job dela."
  elif [ "$vanilla" = "success" ] && [ -n "$failed_managers" ]; then
    echo "**🔴 VANILLA compilou e falhou: ${failed_managers} → o suspeito é o gerenciador (ou o SuSFS dele), não os addons.** A classe e o 1º erro estão no resumo do job de cada variante."
  elif [ "$vanilla" = "success" ]; then
    echo "**✅ Tudo certo neste run** (VANILLA e gerenciadores compilaram)."
  elif [ -z "$vanilla" ]; then
    if [ -n "$failed_managers" ]; then
      echo "**ℹ️ Sem controle VANILLA neste run** — falhou: ${failed_managers}. Marque \`vanilla\` no próximo run pra saber se o erro é do kernel/addons ou do gerenciador."
    else
      echo "**ℹ️ Sem controle VANILLA neste run**, mas nenhuma variante falhou."
    fi
  else
    echo "**ℹ️ VANILLA: ${vanilla}** — sem veredito conclusivo."
  fi
  echo
} >> "$SUMMARY"
