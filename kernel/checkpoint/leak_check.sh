#!/usr/bin/env bash
# ======================================================
# 🔎 leak_check — nada sensível no repo público do motor
# ======================================================
# Briefing F5: o SAGA-Build é público; este script barra (no lint) qualquer
# conteúdo que não devia estar nele. Roda a partir da raiz do repo.
#
# Checa:
#  1. Tokens/segredos literais (ghp_, github_pat_, xoxb, AKIA..., BEGIN RSA)
#  2. O clone do EcoSystem não foi commitado (ecosystem/ é gitignored, mas
#     um git add -f acidental passaria) — só .gitkeep seria permitido
#  3. O manifest de pins (kernel/android*-*-lts/manifest.json) — os pins
#     agora moram no EcoSystem; um commit novo no motor é leak de layout
#     (a cópia velha ainda existe até o corte final, então só AVISA)
# Exit: 1 se achar algo bloqueante.

set -uo pipefail
cd "$(dirname "$0")/../../"   # repo root

rc=0
fail() { echo "::error::leak_check: $*"; rc=1; }
warn() { echo "::warning::leak_check: $*"; }

# 1. Padrões de segredo em texto rastreado (exclui o próprio script e docs
#    que citam os NOMES dos secrets, que é permitido).
PATTERNS=(
    'ghp_[A-Za-z0-9]{36}'
    'github_pat_[A-Za-z0-9_]{22,}'
    'xox[baprs]-[A-Za-z0-9-]{10,}'
    'AKIA[0-9A-Z]{16}'
    '-----BEGIN (RSA|OPENSSH|EC|PGP) PRIVATE KEY-----'
)
TRACKED=$(git ls-files)
for pat in "${PATTERNS[@]}"; do
    while IFS= read -r -d '' f; do
        [ "$f" = "kernel/checkpoint/leak_check.sh" ] && continue
        if grep -qE "$pat" "$f" 2>/dev/null; then
            fail "possible secret literal (${pat:0:20}...) in ${f}"
        fi
    done < <(echo "$TRACKED" | grep -zE '\.(sh|py|yml|yaml|md|json|txt|kt)$' || true)
done

# 2. Clone do EcoSystem commitado no motor.
if echo "$TRACKED" | grep -qE '^ecosystem/.+'; then
    fail "ecosystem/ tracked in git — the EcoSystem clone must never be committed (it's private content)"
fi

# 3. Manifest de pins: cópia velha ainda legítima até o corte final — mas
#    commits NOVOS nesse caminho são suspeitos (pins moram no EcoSystem).
if [ -n "$(git log --oneline -1 --since="2026-12-10" -- kernel/android14-6.1-lts/manifest.json 2>/dev/null)" ] \
   && [ -z "$(git log --oneline -1 --since="2026-12-10" --author="SAGA-bot" -- kernel/android14-6.1-lts/manifest.json 2>/dev/null)" ]; then
    warn "manifest.json do motor mudou recentemente sem ser pelo bot — pins agora moram no SAGA-EcoSystem (isso é legítimo só até o corte final)"
fi

exit "$rc"
