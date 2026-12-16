# Arquitetura do SAGA-Build

Este repo **não tem código-fonte do kernel**: só os scripts e workflows que baixam o fonte, aplicam patches/addons, compilam e publicam.

## Divisão motor × EcoSystem
O conteúdo de patches/addons/pins mora no repo **privado `Andrews571/SAGA-EcoSystem`** — o motor (este repo, público) clona-o a cada job (`ecosystem/`, via `.github/actions/fetch-ecosystem`, autenticação por header HTTP de uma única invocation do git, sem token na URL). A branch do EcoSystem clonada depende de onde o run foi disparado: build pela `main` (ou qualquer outra branch) clona a `main` do EcoSystem; build disparado pela branch `test-addons-profile-v2` do motor clona a `test-addons-profile-v2` do EcoSystem (env `ECOSYSTEM_REF`, definido no `build.yml` a partir de `github.ref_name`; usado também pelo clone do changelog e pelo `manifest_io.sh` no fetch/push dos pins). `build.sh` separa `SAGA_MOTOR_DIR` (este repo: functions, checkpoint, release, setup) de `SAGA_PATCH_DIR` (o clone do EcoSystem: addons, core, config, branding, ksu, manifest de pins).

## Fluxo de uma build (`build.yml`)
1. **prepare-matrix**: monta a matriz de variantes (VANILLA, RESUKISU, SUKISU, KSUNEXT), a lista de addons e valida a versão do kernel e os addons.
2. **Start-Build** (uma por variante): prepara o runner (`setup/runner_prep.sh`), restaura caches (clang, arsenal, ccache, LTO), roda `kernel/checkpoint/scout.sh` e então `build.sh`.
3. **build.sh**: branding → variante (KSU/SuSFS) → core → `run_addons` → `build/make.sh` (compila) → `run_postbuild` → empacota (`run_release`, AnyKernel3). Warm Run para depois do postbuild, sem empacotar.
4. **Checkpoint** (`kernel/checkpoint/engine.sh`): promove ou marca como ruim o commit candidato testado.
5. **Release/Telegram**: `release/telegram/*` publica o post; `build.yml` envia o zip ao SAGA-Releases.
   - **Changelog:** o job `Build Changelog` (`release/changelog.py`) monta o changelog do post e do `saga-release.json` comparando com o release anterior do canal (ver [CHANGELOG-RELEASE.md](CHANGELOG-RELEASE.md)).
   - **Antes de publicar:** `release/zip_check.sh` valida cada zip (íntegro, `anykernel.sh`, imagem do kernel com tamanho plausível, versão do banner = versão da build); zip ruim derruba a build antes de subir o artefato.
   - **Falha:** se um job de Build/Release falhar, `release/telegram/failure_alert.sh` avisa no tópico Test/Release com o link do log de cada job que falhou.
   - **`saga-release.json`** (SAGA-Releases) traz também `toolchain` (Clang, LTO, build system) e `previous` (tag, versão, build e `manifest` do release anterior do canal, para rollback). Campos novos são só acréscimos: o app existente continua lendo o mesmo contrato.

## Modos (`run_mode`)
- **Dry Run**: não compila; valida o fluxo.
- **Warm Run**: compila para aquecer ccache/LTO e testar candidatos (usa `make -k`).
- **Build / Release**: compilação real; falha rápido (sem `-k`).

## Pastas
| Pasta | Conteúdo |
|---|---|
| `.github/workflows/` | `build`, `pin-scout`, `notify`, `lint`, `keep-alive` (kernel-source e mirror-reference moram no SAGA-EcoSystem) |
| `.github/actions/` | ações compostas (restore/save de caches, setup-arsenal, setup-build-env, fetch-ecosystem) |
| `.github/dependabot.yml` | atualização semanal das actions (PR agrupado) |
| `setup/` | caminhos, dependências, ccache, clang, `runner_prep.sh` |
| `build/` | `make.sh` (compilação), `ccache_report.sh` (relatório do ccache) |
| `kernel/checkpoint/` | pin-scout: `scout_precheck.sh`, `scout.sh`, `engine.sh` (ver `PIN-SCOUT.md`) |
| `kernel/addons/`, `kernel/core/`, `kernel/config/`, `kernel/android14-6.1-lts/`, `kernel/branding.sh` | ⚠️ **espelho velho** — conteúdo real mora no repo privado **SAGA-EcoSystem** (ver `ECOSYSTEM.md` lá), clonado por job via `.github/actions/fetch-ecosystem` para `ecosystem/` (o build lê de lá via `SAGA_PATCH_DIR`); a cópia aqui só existe até a Fase de corte |
| `release/telegram/` | posts do Telegram |

## Segurança dos workflows
- **Actions de terceiros fixadas por SHA** (`uses: actions/checkout@<sha> # v7.0.1`). O Lint barra `@v7` solto; o Dependabot abre um PR semanal agrupado (`.github/dependabot.yml`, com 14 dias de carência) e o comentário `# vX.Y.Z` é o que ele atualiza.
- Nunca use `${{ ... }}` dentro de `run:`: passe o valor por `env:` e use `"${VAR}"`.
- `permissions: contents: read` por padrão; eleve só no job que precisa.
- O workflow **Lint** barra erros de sintaxe/expressão; avisos só aparecem no log.

## Convenção de commits
`tipo(escopo): descrição` (`feat`, `fix`, `chore`, `perf`, `docs`, `refactor`, `ci`, `build`, `test`, `revert`). O prefixo define o ícone no Telegram. Use `chore: bump`/`chore: mark` **só** para commits automáticos (chegam sem som).

## Histórico de manutenção
Cada patch de infraestrutura é registrado em [`CHANGELOG-MANUTENCAO.md`](CHANGELOG-MANUTENCAO.md).
