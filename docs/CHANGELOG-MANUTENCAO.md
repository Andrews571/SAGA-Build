# Changelog de manutenção — SAGA-Build

Registro de cada mudança de infraestrutura (workflows, scripts, docs): **o quê**, **por quê** e **como**.
Mais recente primeiro. Atualizado a cada patch aplicado. Plano completo: 30 tarefas (T1–T30).

---

## M25 — `mega_port_test` fundido ao preset `Malachite_Addons` (fim do preset separado)
**Arquivos:** `.github/workflows/build.yml`, `setup/00_paths.sh`, `release/anykernel.sh`, `release/changelog.py`, `release/github/github_release.sh`, `release/telegram/{caption.py,failure_alert.sh,unified_caption.py}`, `docs/{MEGA-PORT-TEST,PESQUISA-OTIMIZACOES-DIMENSITY-7300,PGO}.md`

| O quê | Por quê | Como |
|---|---|---|
| Preset `mega_port_test` removido; o `Malachite_Addons` inclui o addon `mega_port_test` | Os backports/fixes do addon foram usados por tempo suficiente para serem tratados como estáveis; fica um único preset (3 no total: Default, CC, Malachite) | `build.yml`: a opção saiu de `addon_profile`; no `elif Malachite_Addons` o `PROFILE_MEGA="mega_port_test,"` é fixo e o addon continua sendo o último da cadeia de código (depois de mglru/le9uo/kcompressd) |
| Identidade do Malachite unificada | O Malachite deixa de ter duas identidades | Sem `+MPT` no zip, sem `Malachite-SAGA-MPT` no uname, sem canal `mpt`: zip `Malachite-Kernel-<ver>-<variante>-R<run>.zip`, uname `Malachite-SAGA`, canal `malachite` (`anykernel.sh`, `changelog.py`, `github_release.sh`, `caption.py`, `failure_alert.sh`, `unified_caption.py`) |
| `-mcpu=cortex-a55` vale para o `Malachite_Addons` | Antes só no preset `mega_port_test` | `setup/00_paths.sh`: condição `ADDON_PROFILE=Malachite_Addons` |
| Branch `test-addons-profile-v2` mergeada na `main` | Trazer PGO (`pgo_mode`/`pgo_profile`, addon `pgo`), docs `MEGA-PORT-TEST.md`, `PESQUISA-OTIMIZACOES-DIMENSITY-7300.md`, `PGO.md` e `ECOSYSTEM_REF` | Merge `--no-ff`; conflito em `docs/ARQUITETURA.md` resolvido mantendo a versão da `main` |

Nota: a entrada M22 (fase 1 do preset `mega_port_test`) fica no histórico como registro do preset separado, superseded por esta.

## M24 — Modo ensaio de release (D6/D7) e ensaio completo verde
**Arquivos:** `.github/workflows/build.yml`, `release/telegram/telegram.sh`, `release/telegram/channel_post.sh`, variáveis de repo `RELEASES_REPO` + `TELEGRAM_CHAT_ID_TEST`

| O quê | Por quê | Como |
|---|---|---|
| `RELEASES_REPO` como variável de repo | O ensaio de release precisa publicar no SAGA-Releases-Test (privado) sem editar o yaml de produção | `RELEASES_REPO: ${{ vars.RELEASES_REPO \|\| 'Andrews571/SAGA-Releases' }}` nos jobs changelog e publish; ensaio = setar a variável, produção = unset |
| `TELEGRAM_CHAT_ID_TEST` (modo ensaio do Telegram) | Posts de ensaio vão ao grupo privado SAGA-TESTs; canal público e grupo de discussão só recebem release real | `telegram.sh`: envia o zip ao grupo de teste e grava o variant link (formato idêntico ao de produção); `channel_post.sh`: um único post unificado no grupo de teste, nada público |
| Correção de ordem no bloco de ensaio | Primeiro ensaio: `CAPTION: unbound variable` derrubou as 4 variantes pós-empacotamento (run 48863904033) | Bloco movido para depois do caption builder |
| Correção do variant link no ensaio | Segundo ensaio: post unificado sem links (`LINKS_DIR not found`) porque o bloco retornava antes de gravá-los (run 48870914041) | Bloco de ensaio grava o JSON do link com o message_id do grupo de teste |

**Ensaio completo (run 48907325331, 2026-12-12): 11/11 jobs verdes.** 4 variantes compiladas (THIN, pins estáveis recém-promovidos), 4 zips no grupo privado, post unificado (1163 chars), release `kernel-malachite-6.1.187-R566` no SAGA-Releases-Test com 4 zips + saga-release.json (channel malachite, 15 addons, recommended RESUKISU+SUSFS) + BUILD-INFO.md, ponteiro `ptr-malachite` atualizado. Token `SAGA_RELEASES_TOKEN` fine-grained ganhou acesso Contents R/W ao SAGA-Releases-Test (404 antes, ok depois).

---

## M23 — Testes da migração na branch `feat/ecosystem-consumer` (Dry Run → Warm Run → Build)
**Arquivos:** `release/zip_check.sh`, repos `SAGA-Cache`/`SAGA-Releases-Test` (init), variável `TELEGRAM_CHAT_ID_TEST`

| O quê | Por quê | Como |
|---|---|---|
| `zip_check.sh` pula tamanho/banner no Dry Run | O Dry Run agora chega ao empacotamento (upload de ccache/checkpoint ficaram downstream), e o placeholder de ~50 bytes do `write_dry_run_image` era barrado pelo mínimo de 5 MiB do T16 — mas o zip de Dry Run nunca é publicado | Quando `DRY_RUN=true`: valida só estrutura (integro, `anykernel.sh`, imagem presente); builds reais mantêm o check completo. Achado no Dry Run da migração (run 48797531260) |
| Init dos repos privados `SAGA-Cache` e `SAGA-Releases-Test` | GitHub recusa criar a primeira release em repo sem commits ("Repository is empty", HTTP 422) — o upload de ccache do Dry Run #1 falhou nisso | README de 1 commit via API `PUT /contents` em cada repo |
| Variável de repo `TELEGRAM_CHAT_ID_TEST` | Posts de ensaio vão ao grupo privado SAGA-TESTs (briefing D7); canal público só com confirmação explícita | Passo one-off no lint (revertido no commit seguinte) leu `getUpdates`, casou o grupo pelo título e gravou a variável — o id nunca apareceu em log (repo público) |

**Resultados dos testes (2026-12-11):** Dry Run com `pin_source=candidate` 4/4 variantes ✅ (clone do EcoSystem, pins, ccache no SAGA-Cache, checkpoint OK). Warm Run: VANILLA ✅, RESUKISU ✅ na segunda tentativa (1 runner caiu — intermitência do GitHub), SUKISU ✅. KSUNEXT: `good` morto upstream (pershoot reescreveu a branch) — build com candidato em andamento para promover. Sem nenhum erro causado pela migração em si.

---

## M22 — Fase 2 do briefing: motor consome o repo privado SAGA-EcoSystem
**Arquivos:** `.github/actions/fetch-ecosystem/action.yml` (novo), `.github/workflows/build.yml`, `.github/workflows/pin-scout.yml`, `.github/workflows/lint.yml`, `build.sh`, `arsenal.sh`, `functions.sh`, `setup/00_paths.sh`, `setup/03_clang.sh`, `kernel/checkpoint/{engine,scout,manifest_io,pins_doc,scout_precheck,patch_issue}.sh`, `kernel/android14-6.1-lts/ksu/*/*.sh`, `release/{anykernel.sh,changelog.py,telegram/{telegram,channel_post,failure_alert}.sh}`, `docs/{ARQUITETURA,PIN-SCOUT}.md`, `.gitignore`

| O quê | Por quê | Como |
|---|---|---|
| Action **fetch-ecosystem** (clone autenticado do repo privado) | Addons, core, config, branding, ksu e manifest de pins agora moram no `Andrews571/SAGA-EcoSystem` (privado) — o motor precisa clonar por job | `git -c http.<url>.extraheader=...` com o token num header de UMA invocation — nunca na URL nem no `.git/config`; clone `--depth=1` para `ecosystem/` (gitignored) |
| `SAGA_PATCH_DIR` = EcoSystem, `SAGA_MOTOR_DIR` = motor | Os pontos de consumo de conteúdo (addons/ksu/branding/config/manifest) passam a ler do clone; o código do motor (functions, checkpoint, release, setup) fica onde está | `build.sh`/`arsenal.sh` bootstram ambos; fallback a `ROOT_DIR` quando `ECOSYSTEM_DIR` não existe (runs locais de um checkout completo continuam) |
| Scripts ksu sourceiam `ksu_fetch.sh` do `SAGA_MOTOR_DIR` | Eles moram no EcoSystem mas o checkpoint (motor) fornece o helper — o source não pode cruzar o `SAGA_PATCH_DIR` | `source "${SAGA_MOTOR_DIR:?...}/kernel/checkpoint/ksu_fetch.sh"` nos 3 |
| **Escrita de pins vai ao EcoSystem** | `manifest.json` + `PINS.md` são dados do EcoSystem | `manifest_io.sh`: push com header por invocation para `ECOSYSTEM_REPO` (default `Andrews571/SAGA-EcoSystem`), git opera no clone; `pins_doc.sh` gera o `PINS.md` lá, lendo components.sh do motor |
| Jobs com passo **Fetch EcoSystem** | prepare-matrix (valida versão/addons), Start-Build (build inteiro), notify-channel (caption lê addon.meta), pin-scout (precheck + addon-watch), lint (validate de addon.meta), changelog (diff de pins — clone com histórico) | Passo novo + env `ECOSYSTEM_DIR`/`SAGA_PATCH_DIR` onde o script não deriva sozinho |
| `changelog.py`: diff de pins pelo `built_at` no EcoSystem | O `commit` gravado no saga-release.json é SHA do MOTOR; os pins mudam no ECOSYSTEM — comparar SHAs entre repos é sem sentido | `git rev-list --before=<built_at>` no clone do EcoSystem + compara os `good` com o atual |

O conteúdo `kernel/` do motor (exceto `checkpoint/`) fica no lugar até o **corte final** (Fase 7 do briefing) — as branches de teste ainda se baseiam nele, e o EcoSystem precisa passar por Dry Run/Warm Run antes.

---

## M21 — fonte `upgrade-193`, sem `ramabondanp`, Greenforce e ZeroMount como padrão
**Arquivos:** `.github/workflows/build.yml`, `functions.sh`, `README.md`, `docs/CHANGELOG-MANUTENCAO.md`

| O quê | Por quê | Como |
|---|---|---|
| Nova opção de **Kernel Source** `upgrade-193` | Poder buildar o 6.1.193 (stable 6.1.191-193 + ajustes de compatibilidade do SAGA) sem mexer no `live`, que fica no 6.1.190 verificado | `resolve_kernel_source()` ganhou o caso: repo `SAGA-Kernel-6.1`, branch `upgrade-193` (o nome não segue o padrão `<android>-<ver>-...`). O `live` continua padrão |
| Removida a opção `ramabondanp` | Pedido | Saiu do dropdown e do `resolve_kernel_source()`. A branch `android14-6.1-ramabondanp` e o workflow `mirror-reference.yml` ficam como estão |
| `build_system` padrão **Make - Greenforce** | Pedido | default do input |
| `mountless_engine` padrão **zeromount** | Pedido | default do input |

**Verificação do `upgrade-193`:** os objetos do scheduler (`build_policy`, `build_utility`, `core`, `bore`) e do mm (`vmscan`, `rmap`, `page_io`) compilam na 6.1.193 com a config do aparelho. A cadeia de addons do perfil Malachite (`eevdf-bore`, `adios`, `util-avg-fix`, `unicode-fix`, `pm-wakelock-blocker`, `lz4zstd`, `lz4kd`, `mglru`, `le9uo`, `kcompressd`, `zram-ir`) aplica na árvore 6.1.193 sem rejeições (só deslocamentos de linha; o `.rej` do `lz4accel.c` é o já esperado do `lz4zstd`). `bbrv3`, `bbg` e `ntsync` baixam patches externos e não deu para testar na sandbox.

---

## M20 — nome Malachite-SAGA no uname, toggles enxutos, HZ 500 e LTO FULL por padrão
**Arquivos:** `.github/workflows/build.yml`, `kernel/branding.sh`, `kernel/core/tickrate_choice/tickrate_choice.sh`, `kernel/addons/mglru/mglru.sh` (comentário), `README.md`, `docs/ADDONS-LISTA.md`

| O quê | Por quê | Como |
|---|---|---|
| `uname -r` / Informações do sistema mostram `...-android14-<gen>-Malachite-SAGA` no perfil Malachite (os outros continuam `-SAGA`) | Identidade do kernel | `branding.sh` troca `KERNEL_NAME` quando `ADDON_PROFILE=Malachite_Addons`; o `LOCALVERSION` é derivado dele |
| Removidos os toggles `mglru`, `le9uo` e `kcompressd` do `build.yml`; `le9uo` e `kcompressd` ficam **sempre ligados** em todos os perfis | O MGLRU agora só existe dentro do `Malachite_Addons`; le9uo e kcompressd deixam de ser opção e entram fixos na lista | Inputs e variáveis `ADDON_*` removidos; a lista `ADDONS` leva `...mglru,le9uo,kcompressd,zram-ir`. Opcionais que sobram: `zram-ir`, `rekernel`, `kasumi` (+ o motor mountless) |
| `tick_rate` padrão **500** | Pedido | default do input e do `tickrate_choice.sh` |
| `lto_mode` padrão **FULL** | Pedido | default do input; o job tem `timeout-minutes: 90`, atenção ao tempo/memória do LTO FULL |

---

## M19 — perfil `Malachite_Addons`, addons consolidados e opção `publish_posts`
**Arquivos:** `.github/workflows/build.yml`, `kernel/addons/eevdf-bore/` (patch único + `qemu-stress/`), `kernel/addons/mglru/` (patch único), `release/anykernel.sh`, `release/github/github_release.sh`, `release/changelog.py`, `release/telegram/{telegram.sh,caption.py,unified_caption.py,failure_alert.sh}`, `docs/POST-TELEGRAM.md`, `docs/ADDONS-LISTA.md`

| O quê | Por quê | Como |
|---|---|---|
| `eevdf-bore` + `eevdf-delay-dequeue` viram **um addon, um patch** (`0001-eevdf-bore-7.0-delay-dequeue.patch`, 17 arquivos) | Simplificar: os dois sempre andam juntos | Patch gerado de `git diff` da base 6.1.190 com a série antiga + delay; o addon `eevdf-delay-dequeue` foi removido e o harness QEMU foi para `eevdf-bore/qemu-stress/` |
| **DELAY_DEQUEUE ligado por padrão** (`kernel.sched_delay_dequeue=1`) | Já validado em aparelho | `sysctl_sched_delay_dequeue = 1` em `fair.c`; `=0` desliga em runtime |
| `mglru` + `mm-backports` viram **um addon, um patch** (`0001-mglru-v2.1-psi-rmap.patch`: vmscan.c, rmap.c, psi.c) | Idem | Patch gerado aplicando os dois `patch.py` à base; `mm-backports` foi removido. O toggle MGLRU de Default/CC passa a trazer os backports junto |
| Perfil `Optimized_Addons` → **`Malachite_Addons`** (padrão do workflow); zips, posts e alerta de falha se chamam **Malachite-Kernel** | Identidade própria do kernel | Cadeia: `eevdf-bore`, `adios`, `mglru` + o resto comum. O bloqueio "não pode Release" foi removido |
| Release do Malachite vai para o canal **`malachite`** (`ptr-malachite`) no SAGA-Releases | Sem isto cairia no canal `stable` e sobrescreveria o que o app de OTA oferece | `github_release.sh` e `changelog.py` com o novo canal; o glob e a regex aceitam o prefixo `Malachite-Kernel`; assets continuam `SAGA-...` |
| Nova opção **`publish_posts`** (boolean, padrão desmarcada) | Poder buildar sem postar em nenhum canal | Desmarcada: `telegram.sh` pula, e os jobs `changelog`, `notify-channel`, `publish-kernel-release` e `notify-failure` não rodam. O upload do zip para os *Artifacts* do GitHub continua |

**Verificação:** cadeia nova aplicada em árvore limpa; a árvore resultante é **idêntica** à da cadeia antiga já testada (única diferença: o padrão `= 1` e o comentário). Detalhes de teste no QEMU no commit.

---

## M18 — fix definitivo do `eevdf-delay-dequeue` (causa raiz achada em QEMU)
**Arquivos:** `kernel/addons/eevdf-delay-dequeue/patches/0001-*.patch`, `kernel/addons/eevdf-delay-dequeue/qemu-stress/`, `docs/CHANGELOG-MANUTENCAO.md`

| O quê | Por quê | Como |
|---|---|---|
| Caminho `simple:` de `pick_next_task_fair()` escolhe a cadeia inteira e só depois faz `set_next_entity` (de baixo para cima) | O fix do M17 não bastou: o aparelho (build #518) ainda dava NULL em `pick_next_entity`. Reproduzido no QEMU: ao achar uma entidade atrasada num nível inferior, o código recomeçava da raiz sem devolver as entidades que já tinham saído da árvore por `set_next_entity`; a seguinte sobrescrevia `cfs_rq->curr`, a anterior ficava órfã (contada, `on_rq=1`, fora da árvore) e `pick_eevdf()` devolvia NULL ou girava para sempre | Pick sem efeito colateral, `set_next` após escolher; mesma ordem do upstream |
| Só tarefas podem ser atrasadas (`entity_is_task(se)`) | Entidade de grupo atrasada com cfs_rq vazio é estado desnecessário e arriscado | Condição extra no `dequeue_entity()` |

**Verificação:** QEMU arm64 4 CPUs, 12 cgroups aninhados com throttling + migração de pids + sysctl alternando: antes quebrava em <1 s; agora 90 s limpos (sysctl 0, 1 e alternando, duas sementes), sem WARN. Objetos do scheduler compilam com a config do aparelho. Harness em `qemu-stress/`.

---

## M17 — fix do `eevdf-delay-dequeue`: oops em `pick_next_entity` ao ligar o sysctl
**Arquivos:** `kernel/addons/eevdf-delay-dequeue/patches/0001-sched-fair-delay-dequeue.patch`, `docs/CHANGELOG-MANUTENCAO.md`

| O quê | Por quê | Como |
|---|---|---|
| `pick_next_task_fair()` zera `cfs_rq = &rq->cfs` depois do label `again:` | No aparelho, `sysctl -w kernel.sched_delay_dequeue=1` dava NULL deref (`pick_next_entity+0x48`, via `pick_next_task_fair`/`__schedule`/`binder_thread_read`) e reiniciava. Uma entidade atrasada dentro de cgroup era desenfileirada de verdade, o grupo esvaziava, e o `goto again` reusava o `cfs_rq` do grupo vazio, onde `pick_eevdf()` devolve NULL | Uma linha após `again:`; `pick_task_fair()` já fazia isso. Compilado na cadeia completa; sem mudança de struct nem de símbolo exportado, CRCs inalterados |

---

## M16 — addon `eevdf-delay-dequeue` (DELAY_DEQUEUE do 6.12), desligado por padrão
**Arquivos:** `kernel/addons/eevdf-delay-dequeue/{eevdf-delay-dequeue.sh,addon.meta,patches/0001-*.patch}`, `.github/workflows/build.yml`, `kernel/addons/eevdf-bore/eevdf-bore.sh` (comentário), `docs/ADDONS-LISTA.md`, `docs/CHANGELOG-MANUTENCAO.md`

| O quê | Por quê | Como |
|---|---|---|
| Série de delayed dequeue do mainline (`863ccdbb918`..`f5aaff7bfa1`) portada à mão para o EEVDF+BORE do 6.1 | Tarefa que dorme sem estar elegível fica na fila até ficar, queimando o lag em vez de esquecê-lo | `dequeue_entity()` pode atrasar; `dequeue_entities()`, `requeue_delayed_entity()`, `pick_next_entity()` devolve NULL ao desenfileirar de verdade; throttle/unthrottle, `task_dead_fair`, `unregister_fair_sched_group`; no core: `block_task()`/`__block_task()`, `ttwu_runnable()` com `ENQUEUE_DELAYED`, finalização antes de mudar de classe |
| Liga/desliga em runtime: `sysctl -w kernel.sched_delay_dequeue=1` (padrão 0) | O debugfs não é montado no aparelho, então não pode ser `SCHED_FEAT`; com 0 nenhuma entidade é atrasada | Entrada na tabela sysctl do `bore.c` (com sentinela) |

**KMI-neutro, conferido:** CRCs exportados de `core.o`, `build_policy.o`, `build_utility.o` e `bore.o` com 0 diferenças contra a base. `sched_class->dequeue_task` continua `void` (o core lê `se.sched_delayed`, não o retorno); `sched_delayed` mora no slot KABI de `slice`/`rel_deadline` (`u16`+`u16`); `DELAY_ZERO` é constante local porque um novo `SCHED_FEAT` mudaria `sched_feat_keys`/`sched_feat_names`.
**Compatibilidade com o Android:** `deactivate_task()` exportado nunca atrasa (`DEQUEUE_SPECIAL` quando `DEQUEUE_SLEEP`). PSI, `sched_info` e os hooks vendor do core não veem a migração de tarefa atrasada (só veem o sono e o despertar), para manter os contadores balanceados.
**Mudanças de comportamento que valem mesmo com o sysctl em 0** (iguais ao 6.12): `on_rq` só é zerado depois do dequeue, `uclamp_rq_inc` depois do `enqueue_task` da classe, `nr_uninterruptible` e `nr_iowait` movidos para `__block_task()`.
**Não portado:** `switched_from_fair` (a finalização antes da troca de classe cobre os dois caminhos), contabilidade `h_nr_delayed` (é do 6.13). Tarefa atrasada conta em `nr_running`/`h_nr_running`, como no 6.12.
**Verificação:** cadeia completa aplicada em árvore limpa sem aviso, sem fuzz nem offset no patch novo; `core.o`, `build_policy.o`, `build_utility.o`, `bore.o`, `vmscan.o`, `rmap.o` compilam sem warnings. **Teste em aparelho pendente.** `Optimized_Addons` segue sem Release.

---

## M15 — buffer de log do kernel de 128 KB para 2 MB
**Arquivos:** `kernel/config/saga.fragment`, `docs/CHANGELOG-MANUTENCAO.md`

| O quê | Por quê | Como |
|---|---|---|
| `CONFIG_LOG_BUF_SHIFT=21` (era 17) | No Poco X7 o `dmesg` guardava só ~16 s: o ruído de troca de modo da tela e do KernelSU empurrava o boot para fora. Um WARN de boot (`tainted` bit 512) e os logs `saga-mglru` não podiam ser lidos depois | Uma linha no fragmento mesclado depois do `gki_defconfig` |

**Sem impacto de KMI** (buffer estático). Não é opção de debug. Vale para todos os perfis; só entra no build seguinte e precisa de teste em aparelho.

---

## M14 — addon `mm-backports` (PSI ×2 + rmap) no perfil Optimized_Addons
**Arquivos:** `kernel/addons/mm-backports/{patch.py,mm-backports.sh,addon.meta}`, `.github/workflows/build.yml`, `docs/ADDONS-LISTA.md`, `docs/CHANGELOG-MANUTENCAO.md`

| O quê | Por quê | Como |
|---|---|---|
| `psi-states`: `test_state()` em loop vira `test_states()` com máscara (mainline `0ec208ce98`, 6.11) | `psi_group_change` roda em toda troca de contexto; o loop de 7 estados com `switch` era custo fixo por chamada | `patch.py` troca a função e o `for (s...)`, remove a variável `s` |
| `psi-irq`: sai cedo de `psi_account_irqtime` com PSI desligado (`0c2924079f`, 6.7) | Evita trabalho por tick quando `psi_disabled` | 1 `static_branch_likely(&psi_disabled)` |
| `rmap-exiting`: pula folio anon não compartilhado de processo saindo/OOM-reaped (`c495b97624`, 6.11) | O reclaim fazia swap-out de página que seria liberada logo em seguida | `folio_referenced_one()` devolve -1 (`FOLIOREF_KEEP`); adaptado ao 6.1 com `folio_estimated_sharers() <= 1` |

**Já presente (não portado):** `3840cbe24c` (picos falsos de PSI) já está no 6.1.190 do SAGA.
**Não portado:** `bc2ff4cbc3` (liberar folios em lote) depende de `free_unref_folios()` e `mem_cgroup_uncharge_folios()` (série 6.8 em `page_alloc.c`/`memcontrol.c`), que o 6.1 não tem. Decidido **não portar**: a série troca `free_unref_page_list()` por `free_unref_folios()` e descartaria o hook vendor `android_vh_free_unref_page_list_bypass(list, ...)`, que é baseado em lista; o ganho (menos lock no pcp) é pequeno porque o 6.1 já libera em lista com `mem_cgroup_uncharge_list()`.
**Triagem dos demais candidatos de memória (sem código):** memcg stats/rstat 6.5–6.8 descartado (campos novos em `struct mem_cgroup`, sem leitor pesado de `memory.stat` que justifique); recompressão do zram já coberta pelo addon `zram-ir` (backport do multi-comp do 6.2 + ZRAM-IR), a recompressão ociosa em background ficou de fora de propósito.
**Sem mudança de struct/KMI.** Idempotente; se a forma do código diferir, avisa e pula.
**Verificação:** cadeia completa aplicada em árvore limpa sem aviso; `build_utility.o` (inclui `psi.c`) e `rmap.o` compilam sem warnings. Teste em aparelho pendente. `Optimized_Addons` segue sem Release.

---

## M13 — mglru v2.1: ajuste de memcg offline (e um ajuste descartado)
**Arquivos:** `kernel/addons/mglru/{patch.py,mglru.sh,addon.meta}`, `docs/ADDONS-LISTA.md`, `docs/CHANGELOG-MANUTENCAO.md`

| O quê | Por quê | Como |
|---|---|---|
| Memcg deletado é esvaziado com mais força (mainline `4376807bf2`, 6.7) | Memcgs de apps mortos ficavam com páginas frias presas | `get_nr_to_scan()`: depois do `should_run_aging`, `if (nr_to_scan && !mem_cgroup_online(memcg)) return nr_to_scan;` |
| **Descartado:** "sem `__GFP_IO`, tenta arquivo antes de anon" (mainline 6.12) | Ao verificar a cadeia com o `le9uo`, o ramo novo em `isolate_folios()` contorna o override de proteção do working set que o `le9uo` põe em `get_type_to_scan()`, e fazia o hunk do `le9uo` aplicar com fuzz 2 | Removido do `patch.py`. A cadeia (`mglru` antes do `le9uo`) volta a aplicar sem fuzz |

**Escopo:** a comparação função a função com 6.6/6.12 mostrou que o resto da diferença é refatoração (`mm_state`, `should_walk_mmu`, `flush_reclaim_state`) sem efeito no aparelho e com risco de KMI. Nenhuma estrutura mudou. O extra é idempotente e só avisa (não falha) se o formato do `vmscan.c` mudar.
**Verificação:** cadeia completa (`eevdf-bore`, `adios`, `util-avg-fix`, `pm-wakelock-blocker`, `mglru`, `le9uo`, `kcompressd`) aplicada em árvore limpa e `vmscan.o`/`fair.o` compilados. Nada foi medido em aparelho ainda; sem garantia de ganho.

---

## M12 — Perfil Optimized_Addons (EEVDF + BORE 7.0 + MGLRU v2) como padrão
**Arquivos:** `.github/workflows/build.yml`, `.github/workflows/pin-scout.yml`, `kernel/addons/mglru/{mglru.sh,patch.py,addon.meta}`, `kernel/addons/eevdf-bore/{addon.meta,README.md}`, `release/anykernel.sh`, `release/telegram/{caption.py,unified_caption.py,failure_alert.sh}`, `docs/ADDONS-LISTA.md`, `docs/CHANGELOG-RELEASE.md`, `docs/POST-TELEGRAM.md`, `docs/CHANGELOG-MANUTENCAO.md`

| O quê | Por quê | Como |
|---|---|---|
| Perfil `Test_Addons` virou **`Optimized_Addons`** e é o padrão do `addon_profile` (`Optimized_Addons`, `Default_Addons`, `CC_Addons`) | O EEVDF + BORE 7.0 já passou em aparelho (boot, uso diário, sem avisos do escalonador) e deixou de ser só teste | `Optimized_Addons` = `Default_Addons` com `eevdf-bore` no lugar do `bore` e o addon `mglru` incluído. `Default_Addons` e `CC_Addons` não mudam. O token `mglru` entra uma vez só: o toggle manual `mglru` é ignorado quando o perfil já o traz. Zips e posts do perfil usam o nome `SAGA_OPT` (antes `SAGA_TEST`) |
| `Optimized_Addons` **não publica Release** (por enquanto) | MGLRU v2 ainda não passou um dia inteiro de uso no aparelho; o canal estável/experimental só aceita os perfis `Default_Addons`/`CC_Addons` | `Build Variant Matrix` falha cedo com a mensagem do erro se `run_mode=Release` com este perfil. `Build`, `Warm Run` e `Dry Run` funcionam. Para liberar depois: tirar o bloqueio e mapear o perfil a um canal em `github_release.sh` |
| `pin-scout.yml` passa `addon_profile=Default_Addons` | O padrão do workflow mudou; sem isso os pins candidatos seriam validados com o escalonador novo e um erro do EEVDF marcaria um pin bom como ruim | `-f addon_profile="Default_Addons"` no disparo do Warm Run |
| `mglru` **v2** (reescrito) | A v1 forçava o CORE em toda escrita em `lru_gen/enabled`, inclusive no `echo 0` que a ColorOS faz em `post-fs-data` (~11 s), no meio do init: bootloop. Diagnóstico no aparelho: o MGLRU do kernel funciona (`0x0003` = CORE + MM_WALK; 10 min com pressão de memória sem travar, sem direct reclaim nem stalls, swap-out de ~10 mil/s para ~50/s) | O kernel liga o MGLRU completo 90 s depois do `late_initcall` (delayed work, equivale a escrever `y`). Escrita numérica `0` do userspace é ignorada e logada (`saga-mglru: ignored userspace write ...`); `n` ainda desliga e cancela a ativação tardia; toda escrita em `enabled` vai para o dmesg com processo e pid. Falha alto (aviso, build segue sem o patch) se `store_enabled()`/`init_lru_gen()` mudarem de forma |
| `eevdf-bore` entra na `main` com a série 0001–0005 e aparece em `ADDONS-LISTA.md` | A `main` ainda tinha a série antiga (sem as correções de boot: sentinela do sysctl, CRC do `cfs_rq`, heap `min_deadline`, KABI) | Merge de `test-addons-profile`; `addon.meta` atualizado (5 patches, validado em aparelho). `docs/ADDONS-LISTA.md` regenerado por `addon_watch.sh doc` |

**Verificação:** `patch.py` do `mglru` aplicado duas vezes (segunda = pula, idempotente) e `mm/vmscan.c` compilado com clang (arm64, config 6.1 do aparelho) sem avisos; cadeia do perfil (`eevdf-bore`, `adios`, `util-avg-fix`, `pm-wakelock-blocker`, `mglru`, `le9uo`, `kcompressd`) aplicada em ordem sobre o kernel base e `vmscan.o`, `fair.o`, `core.o` compilados; Lint/actionlint local. **Não testado no GitHub nem em boot:** o boot com `mglru` v2 e o uso de um dia completo no aparelho ainda faltam. Se der problema, `echo n > /sys/kernel/mm/lru_gen/enabled` desliga sem recompilar e o dmesg (`saga-mglru:`) mostra quem escreveu e quando.

---

## M11 — Actions fixadas por SHA, semeadura de cache e decisões sobre T17/T25 (T10, T24)
**Arquivos:** `.github/workflows/*.yml` e `.github/actions/*/action.yml` (24 `uses:`), `.github/dependabot.yml` (novo), `.github/workflows/lint.yml`, `.github/actions/restore-caches/action.yml`, `.github/actions/restore-lto-cache/action.yml`, `.github/actions/setup-build-env/action.yml`, `.github/workflows/build.yml`, `docs/CACHES.md` (novo), `docs/ARQUITETURA.md`, `docs/CHANGELOG-MANUTENCAO.md`

| Tarefa | O quê | Por quê | Como |
|---|---|---|---|
| T10 | Actions de terceiros fixadas por SHA + Dependabot | `@v7` é uma etiqueta que o autor pode mover; o SHA é imutável | As 5 formas usadas (`checkout`, `download-artifact`, `upload-artifact`, `cache`, `cache/restore`) foram resolvidas pelo `git ls-remote` para o commit que a etiqueta aponta hoje e o comentário guarda a versão exata: checkout v7.0.1, download-artifact v8.0.2, upload-artifact v7.0.2, cache v6.1.0 (todas existem; os commits têm 40+ dias). O código executado não muda. `dependabot.yml`: PR semanal agrupado, `directories: / e /.github/actions/*`, `cooldown 14 dias`, prefixo `chore(deps)` (chega silencioso no Telegram). **Lint** novo passo barra qualquer action externa sem SHA de 40 caracteres |
| T24 | Semeadura de cache entre irmãos | Branch ou variante sem cache próprio começava do zero (~22 min) | Ver `docs/CACHES.md`. `restore-caches` e `restore-lto-cache` aceitam uma lista de assets de reserva; `setup-build-env` monta a lista (mesma variante em `main` → VANILLA da branch → VANILLA de `main`) com a nova entrada `default-ref`. Não muda nada quando o cache próprio existe |
| T25 | **Não implementada (decisão)** | Um job-base em série deixaria o tempo total maior que o atual (variantes já em paralelo, ccache já reaproveita o igual) e só economizaria minutos de runner, gratuitos em repo público | Justificativa em `docs/CACHES.md`; revisar se o tempo com cache quente passar de ~15 min |
| T17 | **Dispensada (decisão do usuário)** | Os perfis `Default_Addons` e `CC_Addons` já separam estável de experimental | `Minimal`/`Custom` serviriam só para bissecção de regressões; retomar se aparecer essa necessidade |

**Verificação:** guarda do Lint testado (passa no repo; falha com `@v7`); nomes de fallback para 4 combinações de variante/branch; os scripts reais de restore (extraídos dos YAML) com `gh` simulado: cache próprio, semeado, só o da branch padrão, nada, próprio corrompido caindo para o próximo, sem release de cache, e o equivalente do LTO. Lint local sem erros. Usei um `zstd` de teste no lugar do real. **Não rodei no GitHub.**

---

## M10 — Changelog automático e bloco Reports (T4, T5)
**Arquivos:** `release/changelog.py` (novo), `release/telegram/unified_caption.py`, `release/telegram/channel_post.sh`, `release/telegram/telegram.sh`, `release/telegram/failure_alert.sh`, `.github/workflows/build.yml`, `docs/CHANGELOG-RELEASE.md` (novo), `docs/POST-TELEGRAM.md`, `docs/ARQUITETURA.md`, `README.md`, `docs/CHANGELOG-MANUTENCAO.md`

| Tarefa | O quê | Por quê | Como |
|---|---|---|---|
| T4 | Changelog automático por release | O changelog era digitado à mão e usar os commits direto seria ruído (commits longos e técnicos, de CI e docs) | Novo job `Build Changelog` (`changelog.py`) compara com o release anterior **do mesmo canal** (`ptr-stable`/`ptr-experimental`) e gera linhas curtas: texto manual, trailers `Changelog:` dos commits, `Updated Linux a → b`, `Updated <pin> (a → b)` (diff do `manifest.json` no commit anterior), `Added/Removed <addon>` e `Updated toolchain`. Commits **sem** o trailer são ignorados. Máximo de 10 linhas. `notify-channel` e `publish-kernel-release` usam o texto do job (`needs.changelog.outputs.text`) e, se vazio ou se o job falhar, o campo manual como antes |
| T5 | Bloco expansível **Reports** no post | Tempo, commit, run e arquivos não apareciam; o rodapé repetia informação | `telegram.sh` grava por variante `zip_size`, `zip_sha256` e `build_seconds` no JSON do link; `channel_post.sh` repassa como `VARIANT_REPORTS_JSON` e `GITHUB_RUN_NUMBER`; `unified_caption.py` monta Reports (Built in, Date UTC, Commit com link, Run com link, Profile e tamanho + 8 primeiros caracteres do sha256 por zip). `Commits | Workflows` saiu do post completo (continua na versão curta de foto + legenda) |
| T12 (ajuste) | Alerta de falha sem `step "?"` | No primeiro uso o alerta mostrou `step "?"`: o job falhou sem nenhuma etapa marcada como falha | O filtro agora considera etapas `failure`, `timed_out` e `cancelled`; sem nenhuma, a mensagem diz "no failed step recorded (cancelled, timed out or runner problem)" |

**Verificação:** `changelog.py` em um repositório git temporário (commit com trailer, commit sem trailer ignorado, trailer em minúsculas, bump de pin, addons adicionados e removidos, troca de Linux e Clang, sem nada novo, primeiro release, limite de linhas); `unified_caption.py` nos dois perfis; `channel_post.sh` ponta a ponta com `curl` simulado e os campos novos; filtro `jq` do alerta com um JSON no formato da API (etapa falhada, cancelada, sem etapa). Lint local sem erros. **Não testado no GitHub/Telegram real.**

---

## M9 — Release: teste do zip, alerta de falha, rollback e toolchain (T12, T16, T18, T21)
**Arquivos:** `release/zip_check.sh`, `release/telegram/failure_alert.sh` (novos), `release/anykernel.sh`, `release/github/github_release.sh`, `release/telegram/channel_post.sh`, `.github/workflows/build.yml`, `docs/ARQUITETURA.md`, `docs/CHANGELOG-MANUTENCAO.md`

| Tarefa | O quê | Por quê | Como |
|---|---|---|---|
| T16 | Teste do zip antes de publicar | Um zip quebrado chegava ao Telegram e ao SAGA-Releases | `zip_check.sh` roda no `anykernel.sh` logo após o `zip`, **antes** de `ZIP_PATH` ir para o `$GITHUB_ENV` (zip ruim nunca vira artefato nem post). Falha se: zip corrompido (`unzip -t`), sem `anykernel.sh`, sem imagem (`Image`, `Image.gz`, `Image.gz-dtb`, `Image-dtb`), imagem menor que 5 MiB (`ZIP_MIN_IMAGE_MB`) ou banner `Linux version X.Y.Z` diferente da build. Se o banner não puder ser lido, só avisa. Custo medido: ~0,2 s para uma imagem de 36 MiB |
| T12 | Alerta de falha no Telegram | Só o Checkpoint avisava (issue de candidato ruim); falhas de Build/Release passavam em silêncio | Job `notify-failure` (só Build e Release, quando algum job falha). `failure_alert.sh` lista os jobs que falharam (API do Actions, `actions: read`) com a etapa e o link do log, e posta no tópico Release ou Test. Melhor esforço: nunca falha o workflow. Warm Run não alerta (candidato ruim é esperado e já abre issue) |
| T18 | Rollback no `saga-release.json` | O ponteiro do canal era sobrescrito e o release anterior se perdia | Antes de atualizar o ponteiro, lê o `saga-release.json` atual e grava `previous: {tag, version, run, built_at, commit, manifest}` (o `manifest` é o JSON do release anterior, que mostra variantes e sha256). Republicar a mesma tag preserva o `previous` dela. Campo novo, só acréscimo |
| T21 | Toolchain no `saga-release.json` | Não constava qual Clang gerou o release | O job de publicação baixa os `variant-link-*` e grava `toolchain: {compiler, lto, build_system}`. Campo novo, só acréscimo |

**Correção de M8:** `channel_post.sh` passou a enviar `link_preview_options` com `--form-string` (valor literal, sem interpretar `;` do curl).

**Verificação:** `zip_check.sh` com 8 zips sintéticos (íntegro Image e Image.gz, versão errada, sem banner, minúsculo, sem imagem, sem `anykernel.sh`, corrompido); `failure_alert.sh` com `gh` simulado (com e sem lista de jobs); `github_release.sh` ponta a ponta com `gh` simulado (release anterior, primeiro release, mesma tag, `SAGA_ASSET_KEEP_PREFIX`). Lint local sem erros. Não rodei no GitHub: o `notify-failure` e o `zip_check` só se provam numa run real.

---

## M8 — Post unificado do Telegram e identidade CC
**Arquivos:** `release/telegram/unified_caption.py` (novo, do outro chat), `release/telegram/channel_post.sh`, `release/telegram/caption.py`, `release/telegram/telegram.sh`, `release/anykernel.sh`, `release/github/github_release.sh`, `.github/workflows/build.yml`, `docs/POST-TELEGRAM.md` (novo), `docs/CHANGELOG-MANUTENCAO.md`

| O quê | Por quê | Como |
|---|---|---|
| Um post só para canal e SAGA CHAT | Havia dois formatos (rich message com tabelas no canal e foto+legenda no chat) e nenhum era refinado | `channel_post.sh` gera o texto com `unified_caption.py` (título, Download por variante, bloco **Features** expansível com versão dos addons, changelog, links, bug report, hashtags) e envia o mesmo post ao canal e ao chat: `sendMessage` com prévia do banner acima do texto; se falhar, `sendPhoto` com a versão curta (≤1024). Se qualquer destino falhar, o job falha. O estilo com tabelas (rich message) ficou **comentado** no mesmo arquivo, com instruções para reativar |
| Identidade dos builds CC | Distinguir os dois perfis de addons | `ADDON_PROFILE=CC_Addons` → zip `SAGA_CC-<ver>-<variante>-R<n>.zip`, título `SAGA_CC`, variantes `<Variante> - CC` e `#CCKernel` no post; o post por build (tópico de CI) também mostra `SAGA_CC`. `ADDON_PROFILE` passou a existir no env do `Start-Build` e do `Notify Channel` |
| Publicação no SAGA-Releases aceita `SAGA_CC-` | O glob e o regex só reconheciam `SAGA-*.zip`, então um zip CC seria ignorado e a publicação ficaria vazia; o download de artefatos (`pattern`) também | Glob `SAGA*.zip`, regex `^(SAGA(_CC)?)-...`, `pattern: SAGA*.zip`. Os **assets** continuam `SAGA-...` por padrão (contrato do app de OTA); `SAGA_ASSET_KEEP_PREFIX=true` publica `SAGA_CC-...` |

**Verificação:** `unified_caption.py` gerado para os dois perfis com versões de BORE/ADIOS/addons. `channel_post.sh` rodado ponta a ponta com um `curl` simulado: sucesso (canal e chat), falha do `sendMessage` com queda para `sendPhoto`, falha total com erro. Regex dos zips testada com `SAGA-`, `SAGA_CC-` e nomes inválidos. Lint local sem erros. **Não testado contra o Telegram de verdade**: a prévia do banner e o bloco expansível dependem do cliente do Telegram.

---

## M7 — Vigilância de addons, nível de disco `none` e README (T20, T28)
**Arquivos:** `kernel/addons/*/addon.meta` (25 novos), `kernel/checkpoint/addon_watch.sh` (novo), `.github/workflows/pin-scout.yml`, `.github/workflows/lint.yml`, `.github/workflows/build.yml`, `setup/runner_prep.sh`, `README.md`, `docs/ADDONS.md`, `docs/ADDONS-LISTA.md` (novo, gerado), `docs/PIN-SCOUT.md`, `docs/CHANGELOG-MANUTENCAO.md`

| Tarefa | O quê | Por quê | Como |
|---|---|---|---|
| T20 | `addon.meta` em cada addon + vigilância do upstream | Não dava para saber de onde vinha cada addon, qual licença, nem quando o upstream mudava (vários baixam a `main` a cada build, sem fixar versão) | 25 `addon.meta` com `mode`, `upstream`, `license`, `track`, `seen`. Preenchidos só com evidência: URL e forma de download lidas dos scripts, licença lida do arquivo LICENSE do upstream (ou SPDX do patch); sem prova fica `?`. `addon_watch.sh check` compara o upstream com `seen` (topo da branch, ou último commit que toca o caminho baixado) e mantém **uma** issue `📦 Addon upstream updates` (rótulo `addon-upstream`), que fecha sozinha quando tudo está em dia. Roda a cada 6 h como job **Watch addon upstreams** no `pin-scout.yml` (`continue-on-error`, só informa). `accept` marca como revisado; `validate` roda no **Lint** (barra addon sem `addon.meta` ou inválido); `doc` gera `docs/ADDONS-LISTA.md`. Cobre BORE, ADIOS, BBG, ntsync, BBRv3, kasumi, nomount, rekernel, le9uo, kcompressd, zram-ir, lz4kd, lz4zstd, unicode-fix e zeromount |
| FREE_DISK `none` | Nível de limpeza `none` e variáveis de repositório | Os logs mostraram 86 GB livres antes de qualquer limpeza (disco de 145 GB) | `FREE_DISK_LEVEL=none` não apaga nada e escala para `full` se sobrar menos de `DISK_NEED_GB`. `FREE_DISK_LEVEL` e `DISK_NEED_GB` agora vêm de `vars.*` (Settings → Variables), sem commit; padrões `lean` e `30`. Novo passo **Disk Report** mostra o espaço livre no fim do job, perto do pico, para decidir com dados |
| T28 | README completo | Faltavam variantes, kernels, addons e como disparar uma build | Seções Download (canais stable/experimental), Variantes e kernels suportados, Addons (link para a lista), Como rodar uma build (entradas e modos) |

**Observações:**
- `seen` é o commit do upstream **na data da revisão** (2026-11-12), não o commit de onde veio um patch `vendored-patch`; na primeira revisão de cada addon isso é só um ponto de partida.
- Repos de origem sem arquivo LICENSE (WildKernels/kernel_patches, SukiSU_patch, mrcxlinux/kernel_patches, Super-Builders) ficam com licença `?`.
- Não foi possível incluir captura do post do Telegram no README (sem acesso ao canal) e o link `t.me/c/...` do badge continua só para membros.

**Verificação:** `addon_watch.sh` rodado contra o GitHub real (15 addons vigiados, todos "em dia", ~4 s); mudança simulada em branch e em caminho (clone parcial); criar, editar e fechar a issue com `gh` simulado; `accept`; `validate` com os três erros típicos; `doc`. `runner_prep.sh` com `none` (sem espaço sobrando e com espaço) e `report`. Lint local sem erros. Não rodei no GitHub.

---

## M6 — Pins, issues de patch, paralelismo, disco, licença e badges (T19, T22, T23, T26, T30)
**Arquivos:** `kernel/checkpoint/pins_doc.sh`, `kernel/checkpoint/patch_issue.sh` (novos), `kernel/checkpoint/engine.sh`, `functions.sh`, `build/make.sh`, `setup/runner_prep.sh`, `docs/PINS.md` (novo, gerado), `docs/PIN-SCOUT.md`, `LICENSE` (novo), `README.md`, `docs/CHANGELOG-MANUTENCAO.md`

| Tarefa | O quê | Por quê | Como |
|---|---|---|---|
| T19 | `docs/PINS.md` com a tabela de pins | Ninguém via o estado do mecanismo de pins | `pins_doc.sh` lê todos os `manifest.json` e gera: componente, pin com link para o commit, nº de commits ruins, data e run. O `engine.sh` regenera o arquivo **no mesmo commit** de cada bump/mark e, ao promover, grava `verified: {run, at}` no manifest (campo extra, ignorado por `scout.sh` e pelo pré-check). Pins antigos mostram "—" até a próxima promoção |
| T22 | Issue automática quando um patch deixa de aplicar | Cada falha exigia caçar o trecho no log | `error()` (`functions.sh`) grava a última mensagem. `patch_issue.sh`, chamado pelo `engine.sh` após build com falha, reconhece falha de patch (mensagem "apply failed"/"patch file not found" ou arquivos `.rej`) e abre ou comenta a issue `🧩 Patch failed to apply: <etapa> (<kernel>)` com etapa, variante, link da run e os trechos rejeitados (limitados). Rótulo `patch-broken`. **Não fecha sozinha** (o mesmo patch pode passar numa variante e falhar em outra) |
| T23 | `make -j` = `nproc + 2` | Manter a CPU ocupada enquanto jobs esperam o disco | `MAKE_JOBS` (valor absoluto) ou `MAKE_JOBS_EXTRA` (padrão 2; `0` volta ao antigo). ThinLTO continua `nproc/2` por padrão, agora ajustável com `THINLTO_JOBS`. O log mostra "Parallelism: make -jN…" |
| T26 | Limpeza de disco enxuta com escalonamento | Apagar tudo custa I/O que disputa com a restauração de caches | `FREE_DISK_LEVEL=lean` (padrão) apaga só dotnet e android. Se, ao fim da limpeza, houver menos de `DISK_NEED_GB` (30) livres, o `wait-disk` escala sozinho para a limpeza completa (ghc, jvm, swift, powershell, docker, snapd, linuxbrew) e emite `::notice`. `FREE_DISK_LEVEL=full` restaura o comportamento anterior |
| T30 | `LICENSE` GLWTS e badges dinâmicos | Licença do projeto de origem; mostrar o release atual sem editar o README | `LICENSE` copiado do repo original (GLWTS). Badges kernel/stable/experimental leem `saga-release.json` dos ponteiros `ptr-stable` e `ptr-experimental` do SAGA-Releases (`$.kernel.version` e `$.kernel.run`) via shields.io; badge de licença |

**Verificação:** `engine.sh` testado de ponta a ponta contra um repositório git local (promoção cria o commit com `manifest.json` + `PINS.md` + `verified`); `patch_issue.sh` com `gh` simulado (falha de patch com e sem `.rej`, erro não relacionado, issue já aberta, sem token, `.rej` enorme truncado); `runner_prep.sh` com os três cenários de limpeza (espaço sobrando, escalonamento, `full`); aritmética de `-j`. Os dois JSON dos ponteiros foram baixados do GitHub e têm `kernel.version` e `kernel.run`. **Não verificado:** a renderização dos badges (shields.io inacessível no ambiente de teste) e nenhuma run real no GitHub.

**Como ajustar (T26):** veja a linha `💾 … free` e o aviso de escalonamento no passo *Wait for Disk Cleanup*: se o aviso aparecer em **toda** run, use `FREE_DISK_LEVEL=full`; se nunca aparecer e sobrar muito espaço no passo *Disk Usage*, `lean` basta (e `DISK_NEED_GB` pode baixar).

---

## M5 — Runner, `make -k`, docs e badges (T11, T27, T29, T30 parcial)
**Arquivos:** `setup/runner_prep.sh` (novo), `.github/workflows/build.yml`, `build/make.sh`, `docs/ARQUITETURA.md`, `docs/ADDONS.md`, `docs/PIN-SCOUT.md` (novos), `docs/placebo.txt` (removido), `README.md`, `docs/CHANGELOG-MANUTENCAO.md`

| Tarefa | O quê | Por quê | Como |
|---|---|---|---|
| T11 | Swap com retry; limpeza de disco com PID; espera condicional | Uma falha passageira no swap matava o job, e o `rm -rf` em segundo plano podia ainda estar apagando quando o build precisava de espaço | `runner_prep.sh free-disk`: mesmos `mv` e `rm` de antes, gravando o PID em `/tmp/free_disk.pid`. `swap`: até 3 tentativas (`SWAP_ATTEMPTS`) com espera crescente; falha de vez = erro claro. `wait-disk` (passo novo antes de *Setup Build Environment*): só espera se houver menos de `DISK_NEED_GB` (30) livres **e** a limpeza ainda rodar, no máximo 240 s; com espaço de sobra não atrasa nada. Os 30 GB são uma estimativa: ajuste olhando o passo *Disk Usage* |
| T27 | `make -k` só no Warm Run | `-k` continua compilando após um erro; no Build/Release só gasta runner num build já perdido | `make.sh` monta `-k` apenas quando `RUN_MODE` é `WARM RUN`; Build/Release param no primeiro erro |
| T29 | Docs reais no lugar de `docs/placebo.txt` | Era só um arquivo de enfeite | `ARQUITETURA.md` (fluxo, pastas, convenções), `ADDONS.md` (como criar um addon) e `PIN-SCOUT.md` (fluxo e regras de decisão). README ganhou links |
| T30 (parcial) | Badges Lint, Kernel e Download no README | Mostrar estado do lint, o kernel suportado e onde baixar | Lint = status do `lint.yml`; Kernel = badge estático `android14-6.1 GKI`; Download = link para o SAGA-Releases. **Falta o `LICENSE`** (aguarda decisão) |

**Verificação:** `runner_prep.sh` testado com comandos simulados (swap ok na 1ª, ok na 3ª, falha total; espera com espaço sobrando, limpeza já terminada, limpeza ativa com timeout, espaço que aparece); `free-disk` testado só com `mv`/`rm` simulados (nada foi apagado). A lógica do `-k` testada para `Warm Run`, `Build`, `Release` e vazio. Lint local sem erros. Não rodei no GitHub: confira numa run real.

---

## M4 — Pré-check do pin-scout e relatório do ccache (T8, T9)
**Arquivos:** `.github/workflows/pin-scout.yml`, `kernel/checkpoint/scout_precheck.sh` (novo), `.github/workflows/build.yml`, `build/ccache_report.sh` (novo), `build/make.sh`, `docs/CHANGELOG-MANUTENCAO.md`

| Tarefa | O quê | Por quê | Como |
|---|---|---|---|
| T8 | O Pin Scout só dispara o Warm Run quando há algo novo para testar | A cada 6h ele subia 3 variantes (runner pago em minutos) mesmo sem commit novo no upstream | `scout_precheck.sh` compara o topo da branch de cada componente (`git ls-remote`, sem token) com o `manifest.json`, com as **mesmas regras do `scout.sh`** (candidato novo, pin marcado ruim, retry de deadlock). Resultado em `needs_build`; tabela no resumo da run. **Fail-open:** se o pré-check falhar, o build é disparado. Nova entrada manual `force` ignora o pré-check. Menu `kernel_version` do pin-scout só com `6.1` (mesma regra do T6) |
| T9 | Relatório de hit rate do ccache por variante | O limite de 900 MB era um palpite; sem medir não dá para saber se o cache é pequeno | `make.sh` zera os contadores (`--zero-stats`) antes de compilar, para medir só **este** build. O passo "Ccache Stats" roda `ccache_report.sh`: taxa de acertos, misses, `cleanups` e tamanho, e dá um veredito: ✅ ≥ 90%; ⚠️ abaixo de 90% **e** cache cheio/descartando arquivos (subir `CCACHE_MAXSIZE`); ℹ️ abaixo de 90% com cache folgado (cache frio ou muito código novo). Tabela no resumo da run e `::warning` no caso ⚠️ |

**Manutenção:** a lista `COMPONENTS` do `scout_precheck.sh` espelha o `scout.sh`; se um componente for adicionado ou trocado lá, atualize aqui também.

**Verificação:** `scout_precheck.sh` testado com upstream simulado (tudo igual→não dispara; candidato novo→dispara; último commit ruim→não dispara; falha de lookup→não dispara; `force`→dispara; sem manifest→dispara) e contra o GitHub real (ReSukiSU e KSU-Next iguais ao pin; SukiSU `builtin` já marcado ruim). `ccache_report.sh` testado com 6 saídas simuladas (`--print-stats`, texto 4.4+, texto antigo, taxa alta, cache cheio, zero chamadas). Não havia `ccache` real no ambiente de teste: confira a primeira run real.

---

## M3 — Versões de kernel e lint (T6, T7)
**Arquivos:** `.github/workflows/build.yml`, `.github/workflows/lint.yml` (novo), `docs/CHANGELOG-MANUTENCAO.md`

| Tarefa | O quê | Por quê | Como |
|---|---|---|---|
| T6 | Menu `kernel_version` só oferece `6.1`; novo passo **Validate Kernel Version** no `prepare-matrix` | O menu listava 5.10/5.15/6.6/6.12, que não existem no repo: o build gastava minutos e morria com "not yet supported" | Remove as opções inexistentes. O passo procura `kernel/android*-<versão>-lts` e falha em segundos com `::error` listando as versões suportadas. Kernel novo = criar a pasta **e** acrescentar a opção no menu |
| T7 | Workflow **🔎 Lint** (push/PR em `.github/**`, `*.sh`, `*.py`, e manual) | Nada validava os workflows e scripts antes de rodarem em produção | **Bloqueiam:** `actionlint -shellcheck=` (estrutura/expressões), `bash -n`, `shellcheck -S error`, `py_compile`. **Não bloqueiam:** `shellcheck -S warning` e `actionlint` com shellcheck embutido (aparecem no log, `continue-on-error`). Ferramentas fixadas: actionlint-py 1.7.12.25, shellcheck-py 0.11.0.1 |

**Verificação:** os 4 passos bloqueantes passam no repo atual (0 erros). Teste negativo: um `length()` inválido num workflow gera a anotação de erro e falha o passo; `bash -n` falha em script quebrado. Commits de pin (só `manifest.json`) não disparam o lint.

---

## M2 — Notificação de push do Telegram (T3, T13, T14, T15)
**Arquivos:** `.github/workflows/notify.yml`, `release/telegram/push_notify.sh` (novo), `docs/CHANGELOG-MANUTENCAO.md` (novo)

| Tarefa | O quê | Por quê | Como |
|---|---|---|---|
| T3 | Commits `chore: bump …` / `chore: mark …` chegam **sem som** | O bot comita pins várias vezes ao dia e cada um notificava o celular | `disable_notification=true` quando o título casa `^chore(escopo)?: (bump\|mark) ` |
| T13 | Corpo do commit truncado | Telegram rejeita mensagens > 4096 caracteres e o aviso se perdia | Corpo cortado em 2500 chars antes do escape; se ainda passar de 4096, reduz pela metade até caber; marca `… (truncated, see commit)` |
| T14 | Post mostra nº de commits do push e `N files +x/−y` | Só aparecia o último commit, sem noção do tamanho da mudança | `git diff --shortstat BEFORE COMMIT` (fallback `git show --shortstat` em branch nova/force-push); nº de commits via `git rev-list --count BEFORE..COMMIT`; checkout com `fetch-depth: 0` |
| T15 | Ícone conforme prefixo Conventional Commit | Ícone era sempre 📌 | `feat`✨ `fix`🐛 `chore`🧹 `perf`⚡ `docs`📝 `refactor`♻️ `ci/build`⚙️ `test`🧪 `revert`⏪; sem prefixo 📌 |

**Detalhes:** a lógica saiu do YAML para `push_notify.sh`, que roda em modo teste com `TG_DRY_RUN=1` (imprime em vez de enviar). Passa em `shellcheck`.

---

## M1 — Segurança dos workflows (T1, T2) — commit `a2a7f8a`
**Arquivos:** `build.yml`, `kernel-source.yml`, `mirror-reference.yml`, 7 ações em `.github/actions/`, `keep-alive.yml`, `notify.yml`, `pin-scout.yml`

| Tarefa | O quê | Por quê | Como |
|---|---|---|---|
| T1 | Todo `${{ … }}` dentro de `run:` virou variável de ambiente | A expressão era colada no script antes da execução; um `input` de texto livre poderia injetar comandos | Valor movido para `env:` (`IN_*` inputs, `MX_*` matrix, `ST_*` outputs de steps, `SEC_*` secrets) e usado como `"${VAR}"`. Booleanos: `[ "${IN_X}" = "true" ]` |
| T2 | `permissions: contents: read` em todos os workflows | O `GITHUB_TOKEN` tinha permissões padrão amplas | Bloco `permissions` no topo; `keep-alive` usa `{}` no topo e `actions: read` só no job `list-caches`. Pushes/releases já usavam PAT |

**Verificação:** `git apply --check` em clone limpo, YAML válido, `actionlint` sem novos avisos (44 antes e depois, todos infos antigos de shellcheck), Dry Run do `build.yml` OK.

## M22 — preset `mega_port_test` + addon `mega_port_test` (fase 1)
- build.yml: nova opção `mega_port_test` (cadeia Malachite + addon, último na cadeia de código); branding `Malachite-SAGA-MPT`, zip `+MPT`, canal `mpt` (release/telegram/changelog ajustados).
- Patch 0001: fixes de DELAY_DEQUEUE (throttle/__block_task, lag). Detalhes e limites em docs/MEGA-PORT-TEST.md.
- Patch 0002: `synchronize_rcu()` wake-from-GP (backport 6.9/6.12, default ligado, toggle `rcutree.rcu_normal_wake_from_gp`). Triagem de TLB batching, binder alloc, rwsem, exec-promote, zs_free, pid, pipe e série MGLRU do Kairui: descartados/não portados (motivos em docs/MEGA-PORT-TEST.md).
- Patch 0003: retry de page fault sob per-VMA lock após esperar I/O (Barry Song/Xiaomi), modo QEMU `-DFAULTIO`. `-mcpu=cortex-a55` só no preset mega_port_test (`setup/00_paths.sh`). Pesquisa em docs/PESQUISA-OTIMIZACOES-DIMENSITY-7300.md.

