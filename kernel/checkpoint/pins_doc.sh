#!/usr/bin/env bash
# ======================================================
# 📌 PINS.md generator (T19)
# ======================================================
# Imprime docs/PINS.md (Markdown) a partir de todo kernel/android*-*-lts/manifest.json.
# O engine.sh e o confirm_pin.sh regeneram dentro de cada commit de pin; à mão:
#   bash kernel/checkpoint/pins_doc.sh > docs/PINS.md
#
# Colunas:
#  - Estável: `.<comp>.good`  (build + boot confirmados; pins antigos, de antes do
#    confirm-pin, mostram "build" em vez de "boot ✅" na coluna Confirmação)
#  - Candidato: `.<comp>.candidate` (compilou, aguarda teste de boot)
#  - Confirmação: `.<comp>.verified` ({run, at, boot, tag, channel})

set -uo pipefail
ROOT="${SAGA_PATCH_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"

# Tabela única de componentes (kernel/checkpoint/components.sh)
# shellcheck source=/dev/null
source "${ROOT}/kernel/checkpoint/components.sh"
declare -A WEB
for row in "${SAGA_COMPONENTS[@]}"; do
  IFS='|' read -r k url _ <<<"$row"; WEB[$k]="${url%.git}"
done

commit_link() {  # key sha
  local web="${WEB[$1]:-}" short="${2:0:10}"
  [ -n "$2" ] || { printf -- '—'; return; }
  case "$web" in
    '')                printf '`%s`' "$short" ;;
    *gitlab.com*)      printf '[`%s`](%s/-/commit/%s)' "$short" "$web" "$2" ;;
    *)                 printf '[`%s`](%s/commit/%s)' "$short" "$web" "$2" ;;
  esac
}

echo "# Pins verificados"
echo
echo "> Gerado automaticamente por \`engine.sh\` (build) e \`confirm_pin.sh\` (boot) a cada mudança de pin. **Não edite à mão.**"
echo "> Para regenerar: \`bash kernel/checkpoint/pins_doc.sh > docs/PINS.md\`."
echo
echo "- **Estável (good):** o que as builds normais e o Release usam. Só muda depois de build **e boot** confirmados."
echo "- **Candidato:** versão nova que já compilou e espera você flashar e rodar o workflow *Confirmar pin*."
echo "- **Ruins:** quantos refs já falharam por culpa do gerenciador e são ignorados."
echo "- **Confirmação:** \`boot ✅\` = promovido por teste de boot; \`build\` = pin antigo, só foi verificado por compilação."

for manifest in "${ROOT}"/kernel/android*-*-lts/manifest.json; do
  [ -f "$manifest" ] || continue
  dir=$(basename "$(dirname "$manifest")")
  echo; echo "## ${dir}"; echo
  echo "| Componente | Estável (good) | Candidato | Ruins | Confirmação | Data | Run |"
  echo "|---|---|---|---|---|---|---|"
  while IFS=$'\t' read -r key good cand nbad boot at run; do
    # "-" = campo vazio (o read com tab colapsaria campos vazios e deslocaria as colunas)
    [ "$good" = "-" ] && good=""
    [ "$cand" = "-" ] && cand=""
    link=$(commit_link "$key" "$good")
    candlink=$(commit_link "$key" "$cand")
    runcell="—"
    if [ -n "$run" ] && [ "$run" != "null" ] && [ -n "${GITHUB_REPOSITORY:-}" ]; then
      runcell="[${run}](${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY}/actions/runs/${run})"
    elif [ -n "$run" ] && [ "$run" != "null" ]; then runcell="$run"; fi
    [ "$at" = "null" ] && at="—"
    case "$boot" in
      true)     bootcell="boot ✅" ;;
      rollback) bootcell="↩️ rollback" ;;
      *)        if [ "$at" = "—" ]; then bootcell="—"; else bootcell="build"; fi ;;
    esac
    echo "| \`${key}\` | ${link} | ${candlink} | ${nbad} | ${bootcell} | ${at} | ${runcell} |"
  done < <(jq -r 'to_entries[] | select(.value | type == "object") | [.key, (.value.good // "-"), (.value.candidate.sha // "-"), ((.value.bad // []) | length), ((.value.verified.boot // "null") | tostring), (.value.verified.at // "null"), (.value.verified.run // "null")] | @tsv' "$manifest")
done
