# SAGA-Build — Guia de Contexto (para assistentes IA e mantenedores)

Leia isto antes de mexer em qualquer coisa. Ele resume como o projeto funciona, onde está cada coisa e o que NUNCA fazer.

## O que é

SAGA-Build é o **motor público** que builda kernels Android GKI customizados (suíte "SAGA"/Malachite) no GitHub Actions. Todo o conteúdo proprietário (patches, addons, scripts de integração, manifest de pins) mora no **SAGA-EcoSystem**, repo **privado** que este motor clona em runtime.

| Repo | Visibilidade | Conteúdo |
|---|---|---|
| `Andrews571/SAGA-Build` (este) | público | workflows, `build/`, `release/`, `kernel/checkpoint/`, `setup/`, `docs/` |
| `Andrews571/SAGA-EcoSystem` | **privado** | `kernel/addons/` (addons), `kernel/core/` (integração KSU/susfs), `kernel/config/` (defconfig), `kernel/android14-6.1-lts/manifest.json` (pins), `kernel/branding.sh`, `kernel/pgo-profiles/` |
| `Andrews571/SAGA-Cache` | privado | release `cache` (ccache/LTO) e release `build-logs` (cooking.log de falhas) |
| `Andrews571/SAGA-Releases` | público | zips finais + `saga-release.json` (OTA do SAGA App) |
| `Andrews571/SAGA-Releases-Test` | privado | alvo de ensaios de release (via variable `RELEASES_REPO`) |

**Branch do EcoSystem por branch do motor:** run disparado pela branch `test-addons-profile-v2` do motor clona a branch `test-addons-profile-v2` do EcoSystem; qualquer outra branch (a `main`) clona a `main` do EcoSystem. A regra mora em `env.ECOSYSTEM_REF` no topo do `build.yml` (expressão sobre `github.ref_name`) e é consumida pelos `Fetch EcoSystem`, pelo clone do job changelog e pelo `kernel/checkpoint/manifest_io.sh` (fetch/push de pins na branch clonada).

## Fluxo do build (build.yml, workflow_dispatch)

1. **Prepare Arsenal**: valida versão, monta a matrix de variantes (VANILLA, RESUKISU, SUKISU, KSUNEXT × susfs), valida addons contra o EcoSystem, restaura clang/kernel/AnyKernel3.
2. **Build Kernel (matrix, max-parallel 3)**: cada job clona o EcoSystem, restaura ccache/LTO do SAGA-Cache, o `scout.sh` decide qual ref usar (estável/candidato), `build.sh` compila (`cooking.log`), publica o zip como Artifact e o `engine.sh` classifica o resultado no manifest (promove/blistakeia).
3. **Pós-build**: diagnóstico (VANILLA como controle), changelog, post no Telegram, release no SAGA-Releases (só em run_mode=Release com publish_posts).

### LTO e memória — LEIA ANTES DE MEXER

O default é **THIN**. O FULL LTO **estourou a RAM do runner hospedado (15 GB)** repetidamente no link das variantes KSU (erro "hosted runner lost communication"). Mudanças que reduzem memória já aplicadas:

- `build/make.sh`: wrapper `ld.lld` com `--thinlto-jobs=2` em FULL; THIN usa cache em RAM disk (`/dev/shm/ldcache`).
- EcoSystem `kernel/config/defconfig.sh`: `CONFIG_DEBUG_INFO`/`BTF`/`GDB_SCRIPTS` desligados (inchariam o IR do LTO; não chegam ao Image).
- `max-parallel: 3` na matrix.

**Não "otimize" isso de volta pra FULL sem rodar um run completo de teste.** FULL só à mão, sabendo do risco.

## Sistema de pins (o coração da automação)

`kernel/android14-6.1-lts/manifest.json` no EcoSystem guarda, por componente (`ksunext_susfs_fork`, `susfs_ksunext`, `susfs_sukisu`, `resukisu`, `susfs_resukisu`, `sukisu_builtin`):

- `good` — ref estável em uso (o build normal SEMPRE usa este)
- `candidate` — ref upstream novo que compilou no scout, aguardando promoção
- `bad` — refs que falharam por culpa do gerenciador (nunca retestar)
- `suspect` — falhou sem culpa atribuída (cron não retesta até o upstream mudar)
- `history` — estáveis antigos (rollback manual editando `good`)

Fluxo automático: **Pin Scout** (`pin-scout.yml`, cron 6h) → precheck barato (ls-remote) → se há candidato novo, Warm Run testa → se compila, grava `candidate` → um **build completo** com `pin_source=candidate` (run_mode=Build) promove a `good`. Falha classificada "manager" blistakeia sozinha.

Detalhes: `docs/PIN-SCOUT.md`, `docs/PINS.md`.

## Modos de run

| Modo | O que faz |
|---|---|
| Dry Run | testes de pipeline sem compilar (imagem placeholder) |
| Warm Run | compila pra povoar ccache/testar candidatos; não empacota |
| Build | compila e empacota; com `pin_source=candidate` promove pins |
| Release | Build + changelog + Telegram + release no SAGA-Releases (com `publish_posts`) |

## Segurança — NUNCA fazer

1. **Nunca imprimir, colar ou commitar tokens.** Só usar os nomes de secrets: `PERSONAL_TOKEN` (fine-grained, escopo nos 4 repos), `SAGA_RELEASES_TOKEN`, `TELEGRAM_BOT_TOKEN`, `TELEGRAPH_TOKEN`.
2. Nunca commitar conteúdo do EcoSystem no motor (é a fronteira público/privado — o motor é público, o que protege os patches é a separação de repos).
3. Ações destrutivas (apagar release/repo, force push, mudar visibilidade, rotacionar secrets): só com confirmação explícita do dono.
4. Tokens de git: usar header de uma invocation (`git -c http.https://github.com/.extraheader=...`), nunca URL ou `.git/config`.
5. Logs de build (cooking.log) podem conter trecho de código do EcoSystem → falhas vão ao release privado `build-logs` do SAGA-Cache, não a issues públicas (Quiet Mode).

## Convenções

- Commits: inglês, `tipo: resumo` (fix/perf/docs/chore). Branch de trabalho: só `main`.
- Textos de UI/repo pro usuário: português.
- Antes de mexer: `git pull --rebase`.
- Workflows usam actions pinadas por SHA.
- Variáveis de repo (Settings > Variables) ajustam comportamento sem commit: `FREE_DISK_LEVEL`, `DISK_NEED_GB`, `RELEASES_REPO` (ensaio), `TELEGRAM_CHAT_ID_TEST` (ensaio de posts).

## Diagnóstico rápido de falha de build

1. Annotations do job no Actions (se o log do runner ainda existe).
2. `cooking.log` no SAGA-Cache → release `build-logs` (asset `<VARIANTE>-run<id>.log` ou `cooking.log`).
3. `engine.sh` classificou? Ver o `GITHUB_STEP_SUMMARY` do run e commits `chore:` no EcoSystem (suspect/bad/promote).
4. "hosted runner lost communication" = OOM/quase-certamente link LTO — ver seção LTO acima.

## Docs detalhadas

`docs/ARQUITETURA.md` (visão geral), `docs/ADDONS.md` + `docs/ADDONS-LISTA.md` (addons), `docs/CACHES.md` (ccache/LTO), `docs/PINS.md` + `docs/PIN-SCOUT.md` (pins), `docs/CHANGELOG-MANUTENCAO.md` (histórico de manutenção), `docs/CHANGELOG-RELEASE.md`, `docs/POST-TELEGRAM.md`.
