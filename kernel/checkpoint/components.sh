#!/usr/bin/env bash
# ======================================================
# 🧩 Components — tabela única dos componentes rastreados
# ======================================================
# Fonte única usada por scout.sh, scout_precheck.sh e pins_doc.sh (antes cada
# um tinha a sua lista e viviam fora de sincronia).
# Só define dados e funções: não executa nada ao ser "source"-ado.
#
# Linha: chave | repo git | branch (usada no canal edge) | canal padrão
#
# CANAIS — o que o Pin Scout escolhe como "próximo candidato":
#   release      maior tag ESTÁVEL publicada pelos devs do próprio gerenciador
#                (vX.Y.Z; ignora -rc/-beta/-legacy/-ci e tags que não são versão)
#   release-pre  igual, mas aceita -rcN (pra quem só publica RC; um X.Y.Z final
#                sempre vence o RC da mesma versão)
#   edge         ponta da branch — só para quem NÃO publica release (forks
#                WIP e o susfs4ksu). Mais arriscado: só vira estável depois
#                de um build completo com pin_source=candidate.
#
# O canal pode ser trocado por componente, sem commitar código, editando
# `.<chave>.channel` no manifest.json (ex.: "resukisu": {"channel": "edge"}).
#
# Por que cada padrão:
#  - resukisu: v4.2.0-rc* é a linha que o dev publica hoje (a última final,
#    v4.1.0, é de 2025-12) -> release-pre.
#  - sukisu (sem SuSFS): v3.0.0 é a release do dev -> release.
#  - sukisu_builtin: a linha com SuSFS integrado só existe como branch
#    "builtin" (sem tags) -> edge.
#  - ksunext (sem SuSFS): tags vX.Y.Z do KernelSU-Next -> release.
#  - ksunext_susfs_fork / susfs_ksunext: fork WIP do pershoot (o próprio dev
#    avisa que não é production-ready), sem releases -> edge.
#  - susfs_*: o susfs4ksu não publica release e a branch gki-android14-6.1 é
#    reescrita (rebase) de vez em quando -> edge.

SAGA_COMPONENTS=(
  "resukisu|https://github.com/ReSukiSU/ReSukiSU.git|main|release-pre"
  "susfs_resukisu|https://gitlab.com/simonpunk/susfs4ksu.git|gki-android14-6.1|edge"
  "sukisu|https://github.com/SukiSU-Ultra/SukiSU-Ultra.git|main|release"
  "sukisu_builtin|https://github.com/SukiSU-Ultra/SukiSU-Ultra.git|builtin|edge"
  "susfs_sukisu|https://gitlab.com/simonpunk/susfs4ksu.git|gki-android14-6.1|edge"
  "ksunext|https://github.com/KernelSU-Next/KernelSU-Next.git|dev|release"
  "ksunext_susfs_fork|https://github.com/pershoot/KernelSU-Next.git|dev-susfs|edge"
  "susfs_ksunext|https://gitlab.com/pershoot/susfs4ksu.git|gki-android14-6.1-dev|edge"
)

# Grupos que são testados/promovidos juntos (um build usa o par inteiro).
# alvo (build com pin_source=candidate) | chaves do manifest
SAGA_GROUPS=(
  "resukisu|resukisu susfs_resukisu"
  "sukisu_builtin|sukisu_builtin susfs_sukisu"
  "sukisu|sukisu"
  "ksunext_susfs_fork|ksunext_susfs_fork susfs_ksunext"
  "ksunext|ksunext"
)

# Imprime a linha da tabela da chave ($1), ou retorna 1 se não existir.
comp_row() {
  local row
  for row in "${SAGA_COMPONENTS[@]}"; do
    [ "${row%%|*}" = "$1" ] && { echo "$row"; return 0; }
  done
  return 1
}

# Imprime as chaves do grupo ($1 = nome do alvo), ou retorna 1.
group_keys() {
  local row
  for row in "${SAGA_GROUPS[@]}"; do
    [ "${row%%|*}" = "$1" ] && { echo "${row#*|}"; return 0; }
  done
  return 1
}

# Lê nomes de tag (um por linha ou separados por espaço) no stdin e imprime a
# MELHOR segundo o canal ($1 = release | release-pre). Vazio se nenhuma serve.
pick_tag() {
  python3 -c '
import re, sys
mode = sys.argv[1]
if mode == "release":
    pat = re.compile(r"^v?(\d+(?:\.\d+){1,3})$")
else:
    pat = re.compile(r"^v?(\d+(?:\.\d+){1,3})(?:-rc(\d+))?$")
best = None
for t in sys.stdin.read().split():
    m = pat.match(t)
    if not m:
        continue
    ver = tuple(int(x) for x in m.group(1).split("."))
    ver += (0,) * (4 - len(ver))
    rc = m.group(2) if m.lastindex and m.lastindex >= 2 else None
    # versão final (1) vence RC (0) da mesma versão; RC maior vence RC menor
    key = (ver, 0, int(rc)) if rc is not None else (ver, 1, 0)
    if best is None or key > best[0]:
        best = (key, t)
print(best[1] if best else "")
' "$1"
}

# Resolve o alvo do componente ($1) lendo o canal do manifest ($2, opcional).
# Imprime "sha|rótulo|canal" ou NADA se o upstream não respondeu (fail-open:
# quem chama trata vazio como "sem candidato, fica no pin").
# Usa só `git ls-remote` (sem token de API e sem rate limit).
resolve_target() {
  local key="$1" manifest="${2:-}" row url branch dchan chan tags tag sha
  row=$(comp_row "$key") || return 1
  IFS='|' read -r _ url branch dchan <<<"$row"

  chan="$dchan"
  if [ -n "$manifest" ] && [ -f "$manifest" ]; then
    chan=$(jq -r --arg d "$dchan" ".${key}.channel // \$d" "$manifest" 2>/dev/null || echo "$dchan")
  fi

  case "$chan" in
    release|release-pre)
      tags=$(timeout 40 git ls-remote --tags --refs "$url" 2>/dev/null | awk '{sub("refs/tags/","",$2); print $2}')
      tag=$(printf '%s\n' "$tags" | pick_tag "$chan")
      if [ -n "$tag" ]; then
        # tag anotada: o commit é a entrada "^{}"; tag leve: a própria tag
        sha=$(timeout 40 git ls-remote "$url" "refs/tags/${tag}^{}" 2>/dev/null | awk 'NR==1{print $1}')
        [ -n "$sha" ] || sha=$(timeout 40 git ls-remote "$url" "refs/tags/${tag}" 2>/dev/null | awk 'NR==1{print $1}')
        [ -n "$sha" ] && { echo "${sha}|${tag}|${chan}"; return 0; }
      fi
      # sem tag estável aproveitável: cai pra ponta da branch, avisando no rótulo
      sha=$(timeout 40 git ls-remote "$url" "refs/heads/${branch}" 2>/dev/null | awk 'NR==1{print $1}')
      [ -n "$sha" ] && { echo "${sha}|${branch}@${sha:0:7} (sem release estável)|edge"; return 0; }
      return 0
      ;;
    *)
      sha=$(timeout 40 git ls-remote "$url" "refs/heads/${branch}" 2>/dev/null | awk 'NR==1{print $1}')
      [ -n "$sha" ] && echo "${sha}|${branch}@${sha:0:7}|edge"
      return 0
      ;;
  esac
}
