# Pin Scout e pins dos gerenciadores root

Mantém ReSukiSU, SukiSU, KernelSU-Next e SuSFS atualizados **sem que uma versão que só compila vire "estável"**.

> O workflow manual `confirm-pin.yml` foi removido (D9): nenhuma ação manual
> para "registrar" um pin. A promoção acontece sozinha no build completo
> (abaixo). Se o boot falhar no aparelho, o rollback é editar o `good` do
> manifest de volta (o `history` guarda os anteriores).

## Onde o manifest mora
Desde a divisão EcoSystem, o `manifest.json` (e o `PINS.md` gerado dele) vive no
**repo privado `Andrews571/SAGA-EcoSystem`** — o motor clona-o a cada job e
toda escrita de pin (scout, engine) faz push lá. O motor só guarda o código
que lê/escreve (`kernel/checkpoint/`), não os dados.

## Os 3 estados (`kernel/android14-6.1-lts/manifest.json`)
Cada componente tem:

| Campo | Significado | Quem usa |
|---|---|---|
| **`good`** (estável) | promovido por um **build completo** com `pin_source=candidate` que passou até o empacotamento | builds normais e Release |
| **`candidate`** | compilou no Pin Scout, **aguarda o build de boot** | só o build com `pin_source=candidate` |
| **`bad`** | refs que falharam por culpa do gerenciador | ignorados pelo scout |

Extras: `history` (estáveis anteriores, pro rollback), `verified` (`{run, at, boot, tag, canal}`), `suspect` (falhou sem culpa atribuída; ver abaixo) e `channel` (opcional, troca o canal do componente).

**Compilar (Warm Run) nunca promove nada.** O único caminho pra virar estável é você rodar o `build.yml` com `run_mode=Build` e `pin_source=candidate`: o scout usa o candidato pendente, o build completo roda (com empacotamento — o mesmo caminho que gera o zip que você flasha) e, se passar até o fim, o `engine.sh` **promove no mesmo run** — o estável antigo vai pro `history`. Se o boot falhar no aparelho depois: `good` volta à mão para o anterior do `history` (uma edição no manifest.json; o próprio dev do fork avisa quando um ref é WIP).

## De onde vem a versão testada (canais — `kernel/checkpoint/components.sh`)
| Canal | O que o scout escolhe | Padrão de |
|---|---|---|
| `release` | maior tag **estável** publicada pelos devs (`vX.Y.Z`; ignora `-rc`, `-legacy`, `-ci`) | `sukisu` (v3.0.0), `ksunext` (v3.4.2) |
| `release-pre` | igual, mas aceita `-rcN` (um X.Y.Z final sempre vence o RC) | `resukisu` (v4.2.0-rc3) |
| `edge` | ponta da branch — só pra quem **não publica release** | `sukisu_builtin`, `ksunext_susfs_fork` (fork WIP do pershoot) e os `susfs_*` |

Para mudar o canal de um componente sem mexer em código: `"resukisu": { "channel": "edge", ... }` no manifest.json. Atenção: `release-pre` pode apontar pra uma versão **mais antiga** que o `good` atual (ex.: ReSukiSU rc3 vs. um commit recente da `main`) — por isso ela só vira estável depois do build completo com o candidato.

## Fluxo completo
1. **Pin Scout** (`pin-scout.yml`, a cada 6 h): o pré-check (`scout_precheck.sh`, só `git ls-remote`) compara o alvo de cada canal com o manifest. Nada novo → para e não gasta runner. `force` ignora o pré-check.
2. Se há alvo novo, dispara o `build.yml` em **Warm Run** com `test_candidates=true` **usando a mesma config de referência que um "Run workflow" manual** (os defaults do `build.yml`, lidos do próprio YAML — build system, kernel source, perfil de addons, LTO, tick). O `scout.sh` compila com o alvo.
3. **`engine.sh`** (sempre, mesmo em falha) dá o veredito do **build**:
   - sucesso → grava `candidate` (**o `good` não muda**);
   - falha → classifica antes de culpar (tabela abaixo).
4. **Você roda o build de boot:** `build.yml` com `run_mode=Build` e `pin_source=candidate`. O build usa o candidato pendente, gera o zip e, se **passar completo**, o `engine.sh` **promove a estável** (o antigo vai pro `history`). Flashe o zip; se o boot falhar, rollback = `good` volta ao `history`.

   O par gerenciador+SuSFS (ex.: `resukisu` + `susfs_resukisu`) é promovido junto (mesma run).

## Quem leva a culpa quando o build falha (`engine.sh`)
| Classe | Quando | Efeito |
|---|---|---|
| 🔴 `manager` | falhou na integração do gerenciador, ou o 1º erro de compile/link é em área dele/SuSFS (`drivers/kernelsu`, `susfs`, `ksu_*`, `fake_state`…) | ref vai pra `bad` + issue `upstream-broken` |
| 🟠 `kernel` | falhou no core/addons ou o 1º erro é em arquivo do kernel fora da área do gerenciador (ex.: `drivers/firmware/arm_scmi`) | **ninguém é bloqueado**; `suspect` (o cron não retesta o mesmo ref em loop) |
| 🟡 `infra` | **setup do runner** (clang/apt/swap — antes de `CHECKPOINT_SETUP_OK`), clone/rede/ref inexistente ao baixar o gerenciador | nada é gravado; o cron tenta de novo |
| ⚪ `unknown` | sem erro identificável, ou erro em arquivo que os hooks KSU/SuSFS modificam (`fs/namespace.c`…) | `suspect`, sem culpa automática — compare com o VANILLA |

Run **cancelado** à mão não dá veredito nenhum. Em **toda** falha o diagnóstico aparece no resumo do run (classe + 1º erro do log), e o job **Diagnóstico (controle VANILLA)** diz se o problema é do kernel/addons (VANILLA também falhou) ou do gerenciador (VANILLA compilou).

## Checkout exato dos gerenciadores (`ksu_fetch.sh`)
Os `setup.sh` do SukiSU, ReSukiSU e KernelSU-Next **engolem** falha de checkout (`|| echo "Checkout default branch"`) e seguem na branch padrão; o do SukiSU ainda clona de um espelho de terceiros. Resultado antigo: a build rodava com código diferente do pin, ou quebrava no branding (`VERSION_FULL line not found`). Agora o ref é clonado direto do GitHub, o SHA é conferido antes e depois do `setup.sh`, e a falha vira erro claro de **infra**.

## Como testar um addon sem ruído de gerenciador
1. `run_mode: Build`, `pin_source: stable`, `test_candidates` desligado (padrão): os gerenciadores ficam **fixos** no último estável.
2. Marque `vanilla` + **um** gerenciador (o que você já sabe que boota). O VANILLA é o controle.
3. Se falhar: veja o job **Diagnóstico** — VANILLA falhou = é do kernel/addon; VANILLA ok e só o gerenciador falhou = é o gerenciador.

## Regras de decisão (iguais em `scout.sh` e `scout_precheck.sh`, modo scout)
| Situação | Testa? |
|---|---|
| alvo == `good` e `good` não está em `bad` | não (em dia) |
| alvo == `good` e `good` está em `bad` | sim (revalida) |
| alvo == `candidate` | não (já compilou, falta o build de boot) |
| alvo está em `bad` e existe `good` | não |
| alvo está em `bad` e **não** existe `good` | sim (evita deadlock) |
| alvo == `suspect` | não no cron (sim com `force`) |
| alvo novo | sim |
| falha ao consultar o upstream | não (mantém o pin) |

## Manutenção
- A tabela de componentes é **uma só**: `kernel/checkpoint/components.sh` (usada por scout, pré-check e `pins_doc.sh`).
- O estado atual de todos os pins está em [`PINS.md`](PINS.md) (gerado sozinho). `Confirmação = build` quer dizer pin antigo, só verificado por compilação — vale rodar um build de boot e promover.
- Mexer à mão: edite `good`/`bad`/`candidate` no `manifest.json` **do SAGA-EcoSystem** e comite lá.

## Vigilância dos addons
No mesmo workflow, o job **Watch addon upstreams** compara o upstream de cada addon (`addon.meta`) com o último estado revisado e mantém uma issue `📦 Addon upstream updates`. É só informativo (não dispara build nem altera pins). Veja [`ADDONS.md`](ADDONS.md).

## Disco do runner (variáveis, sem commit)
`Settings → Secrets and variables → Actions → Variables`: `FREE_DISK_LEVEL` (`none` | `lean` | `full`, padrão `lean`) e `DISK_NEED_GB` (padrão `30`). O passo **Disk Report** mostra o espaço livre no fim do job (perto do pico); se sobrar muito, use `none`. Os níveis `none` e `lean` escalam sozinhos para `full` se faltar espaço.
