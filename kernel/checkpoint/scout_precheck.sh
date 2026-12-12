#!/usr/bin/env bash
# ======================================================
# 🔭 Scout pre-check — "tem algo novo pra testar?"
# ======================================================
# Roda ANTES do pin-scout.yml disparar o Warm Run (caro). Resolve o alvo de
# cada componente no canal dele (release estável dos devs ou ponta da branch —
# ver components.sh) e compara com o manifest usando as MESMAS regras do
# scout.sh (modo SCOUT). Define
#   needs_build=true|false   (em $GITHUB_OUTPUT)
# pra que a build de 3 variantes só seja disparada quando o scout.sh de fato
# escolheria um candidato. Usa só `git ls-remote` (sem token e sem rate limit).
#
# Alvo que NÃO dispara build:
#   = estável (good)            já está atualizado
#   = candidato pendente        já compilou, falta você confirmar o boot
#   = lista de ruins            já se sabe que quebra
#   = suspeito (suspect)        falhou sem culpa atribuída (kernel/indeterminado);
#                               só retesta quando o upstream mudar ou com FORCE
#
# Fail-open: qualquer erro aqui => needs_build=true (nunca parar o scout em silêncio).
#
# MANTER EM SINTONIA com o scout.sh (modo SCOUT / resolve_component). Os
# componentes vistos aqui são os das variantes SUSFS que o pin-scout.yml dispara.
#
# Env in : KERNEL_VERSION (padrão 6.1)   SAGA_PATCH_DIR (padrão: raiz do repo;
# aponte para o clone do EcoSystem — é onde o manifest mora)
#          FORCE=true  -> pula a checagem, needs_build=true sempre

set -uo pipefail

_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
source "${_HERE}/components.sh"

# Componentes verificados (variantes SUSFS que o pin-scout.yml dispara)
SCOUT_KEYS=(resukisu susfs_resukisu sukisu_builtin susfs_sukisu ksunext_susfs_fork susfs_ksunext)

# Mesmas regras do scout.sh (precisa de candidato?).
# Args: good bad_json candidate_sha suspect_sha latest  ->  "yes <motivo>" / "no <motivo>"
decide() {
  local good="$1" bad_json="$2" cand="$3" suspect="$4" latest="$5" is_bad good_bad
  if [ -z "$latest" ]; then echo "no upstream não respondeu (fica no estável)"; return; fi
  if [ "$latest" = "$good" ]; then
    good_bad=$(jq --arg s "$good" 'any(. == $s)' <<<"$bad_json")
    if [ "$good_bad" = "true" ]; then echo "yes estável marcado como ruim (reverificar)"; else echo "no atualizado"; fi
    return
  fi
  if [ -n "$cand" ] && [ "$latest" = "$cand" ]; then echo "no já compilou — aguardando confirmação de boot"; return; fi
  is_bad=$(jq --arg s "$latest" 'any(. == $s)' <<<"$bad_json")
  if [ "$is_bad" = "true" ]; then
    if [ -z "$good" ]; then echo "yes conhecido-ruim mas sem estável (retry anti-deadlock)"; else echo "no alvo é conhecido-ruim"; fi
    return
  fi
  if [ -n "$suspect" ] && [ "$latest" = "$suspect" ]; then echo "no suspeito sem culpa atribuída — espera upstream mudar (ou use force)"; return; fi
  echo "yes novo candidato"
}

main() {
  local root="${SAGA_PATCH_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
  local kv="${KERNEL_VERSION:-6.1}" out="${GITHUB_OUTPUT:-/dev/stdout}"
  local sum="${GITHUB_STEP_SUMMARY:-/dev/null}"

  if [ "${FORCE:-false}" = "true" ]; then
    echo "needs_build=true" >> "$out"; echo "Run forçado — pulando o pré-check."
    echo "### 🔭 Pin Scout: run forçado (pré-check pulado)" >> "$sum"; return 0
  fi

  local manifest; manifest=$(find "$root/kernel" -maxdepth 2 -path "*android*-${kv}-lts/manifest.json" | head -1)
  if [ -z "$manifest" ]; then
    echo "::warning::sem manifest pro kernel ${kv} — disparando (fail-open)"
    echo "needs_build=true" >> "$out"; return 0
  fi

  local needs=false key good bad cand suspect target latest label chan verdict
  {
    echo "### 🔭 Pin Scout pré-check (kernel ${kv})"
    echo "| Componente | Estável | Candidato | Alvo (canal) | Veredito |"
    echo "|---|---|---|---|---|"
  } >> "$sum"
  for key in "${SCOUT_KEYS[@]}"; do
    good=$(jq -r ".${key}.good // \"\"" "$manifest")
    bad=$(jq -c ".${key}.bad // []" "$manifest")
    cand=$(jq -r ".${key}.candidate.sha // \"\"" "$manifest")
    suspect=$(jq -r ".${key}.suspect.sha // \"\"" "$manifest")
    target=$(resolve_target "$key" "$manifest" || true)
    IFS='|' read -r latest label chan <<<"$target"
    [ -n "$latest" ] || echo "::warning::scout-precheck: não consegui ler o upstream de ${key}"
    verdict=$(decide "$good" "$bad" "$cand" "$suspect" "$latest")
    case "$verdict" in yes*) needs=true ;; esac
    echo "scout-precheck: ${key}: estável=${good:0:12} candidato=${cand:0:12} alvo=${latest:0:12} (${label:-?}, ${chan:-?}) -> ${verdict}"
    echo "| ${key} | \`${good:0:12}\` | \`${cand:0:12}\` | \`${latest:0:12}\` ${label:+(${label}, ${chan})} | ${verdict} |" >> "$sum"
  done

  echo "needs_build=${needs}" >> "$out"
  if [ "$needs" = "true" ]; then echo "➡️ Há algo novo pra testar — disparando o Warm Run."
  else echo "💤 Nada novo no upstream — pulando o Warm Run (economiza ~3 jobs de runner)."; fi
  echo "" >> "$sum"; echo "**Resultado:** needs_build=\`${needs}\`" >> "$sum"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main || { echo "::warning::pré-check quebrou — disparando mesmo assim (fail-open)"; echo "needs_build=true" >> "${GITHUB_OUTPUT:-/dev/stdout}"; }
fi
