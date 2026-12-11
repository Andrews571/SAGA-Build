#!/usr/bin/env bash
# ======================================================
# 📥 ksu_fetch — checkout EXATO do gerenciador root
# ======================================================
# Usado por resukisu.sh / sukisu.sh / ksunext.sh (via `source`) ANTES de rodar
# o setup.sh do próprio gerenciador. Resolve dois problemas reais:
#
# 1) O setup.sh do SukiSU-Ultra clona de um ESPELHO de terceiros
#    (git.zako.shirkneko.top), não do GitHub. Se o espelho não tem o commit
#    pinado, o `git checkout` falha com "unable to read tree"...
# 2) ...e os três setup.sh (SukiSU, ReSukiSU, KernelSU-Next) ENGOLEM essa
#    falha com `|| echo "[-] Checkout default branch"` e seguem com a branch
#    padrão. Resultado: a build roda com OUTRO código do que o manifest.json
#    diz ("pin" que não pina) — falha estranha (ex.: "VERSION_FULL line not
#    found" no branding) ou, pior, sucesso gravado como "verificado" pra um
#    commit que nem foi compilado.
#
# Aqui: clona direto do GitHub, faz checkout do ref, CONFERE o SHA e aborta
# com mensagem clara se não bater. A falha é marcada como classe "infra"
# (KSU_FAIL_CLASS) pra o engine.sh NÃO culpar/blacklistar o ref por um
# problema de rede/ref inexistente.
#
# Depois que o setup.sh roda (ele pula o clone porque a pasta já existe e só
# faz symlink + Makefile + Kconfig), chame ksu_verify_head pra garantir que
# nada mexeu no checkout.
#
# Requer log/warn/error (functions.sh) já carregadas.

# Marca a falha como "infra" pro checkpoint e aborta.
ksu_fail_infra() {
    local msg="$1"
    if [ -n "${GITHUB_ENV:-}" ]; then
        {
            echo "KSU_FAIL_CLASS=infra"
            echo "KSU_FAIL_MSG=${msg}"
        } >> "$GITHUB_ENV"
    fi
    error "$msg"
}

# ksu_fetch_exact <rótulo> <url git> <pasta destino> <ref (SHA de 40 hex, tag ou branch)>
ksu_fetch_exact() {
    local label="$1" url="$2" dest="$3" ref="$4"
    local n=1 max=3 got

    [ -n "$ref" ] || ksu_fail_infra "${label}: ref vazio — nada pra fazer checkout"

    rm -rf "$dest"
    while [ "$n" -le "$max" ]; do
        if timeout 900 git clone -q "$url" "$dest" 2>/dev/null; then
            break
        fi
        rm -rf "$dest"
        warn "${label}: clone de ${url} falhou (tentativa ${n}/${max})"
        n=$((n + 1))
        [ "$n" -le "$max" ] && sleep $((n * 5))
    done
    [ -d "${dest}/.git" ] || ksu_fail_infra "${label}: não consegui clonar ${url} após ${max} tentativas"

    # SHA/tag: checkout direto. Branch: só existe como origin/<branch> no clone.
    if ! git -C "$dest" checkout -q --detach "$ref" 2>/dev/null \
        && ! git -C "$dest" checkout -q --detach "origin/${ref}" 2>/dev/null; then
        ksu_fail_infra "${label}: o ref ${ref} não existe em ${url} (branch reescrita/rebase, tag removida ou espelho desatualizado). Rode o Pin Scout pra gravar um candidato novo, ou restaure o good pelo history do manifest.json."
    fi

    got=$(git -C "$dest" rev-parse HEAD)
    if [[ "$ref" =~ ^[0-9a-f]{40}$ ]] && [ "$got" != "$ref" ]; then
        ksu_fail_infra "${label}: checkout resultou em ${got:0:12}, esperado ${ref:0:12}"
    fi
    log "${label}: checkout exato ✅ ${got:0:12}"
}

# ksu_verify_head <rótulo> <pasta> <ref> — roda DEPOIS do setup.sh do gerenciador.
ksu_verify_head() {
    local label="$1" dest="$2" ref="$3" got
    got=$(git -C "$dest" rev-parse HEAD 2>/dev/null || echo "")
    if [[ "$ref" =~ ^[0-9a-f]{40}$ ]] && [ "$got" != "$ref" ]; then
        ksu_fail_infra "${label}: após o setup.sh o HEAD é ${got:0:12} mas o pin é ${ref:0:12} — o setup.sh trocou de branch em silêncio"
    fi
    log "${label}: HEAD confere com o pin ✅"
}
