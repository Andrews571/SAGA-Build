# mega_port_test

Preset do `build.yml` (`addon_profile = mega_port_test`) = cadeia Malachite (eevdf-bore + adios + mglru + ...) **+** addon `mega_port_test`, aplicado por último na cadeia de código (depois de mglru/le9uo/kcompressd). uname: `...-Malachite-SAGA-MPT`; zip: `Malachite-Kernel-<ver>-<variante>+MPT-R<run>.zip`; canal de release: `mpt`.

## Estado

| # | Patch | Estado |
|---|-------|--------|
| 0001 | DELAY_DEQUEUE: retorno no throttle sem `__block_task` + lag nunca positivo/regressivo ao requeue | aplicado, compila, QEMU (3 modos, 90 s) OK. Cenário do bug 1 NÃO reproduzido (baseline também passa): mantido por invariante lógico. |
| 0002 | RCU: `synchronize_rcu()` acorda no fim do GP (série do Uladzislau Rezki, 6.9; backport do v6.12), default LIGADO | compila (device + QEMU), QEMU: 2 execuções com 6 loopers `membarrier(GLOBAL)` + alternância do parâmetro, sem hang/stall/WARN; DELAY_DEQUEUE 90 s DD_OK. Ganho NÃO medível no QEMU (+25% numa execução, empate na outra = ruído). KMI-safe (`struct rcu_state` é privado). Desliga com `rcutree.rcu_normal_wake_from_gp=0`. Sem teste no aparelho. |
| 0003 | mm: retry de page fault **sob o per-VMA lock** depois de esperar I/O (Barry Song/Xiaomi, abr/2026, ainda não mergeado; partes 1-2 da série; bit via `#define`, sem tocar o enum) | compila (device + QEMU). QEMU com ext4 em virtio-blk limitado + mmap de arquivo + thread mmap/munmap: `vma_lock_success` 734→5294, throughput do writer do mmap_lock +57%, sem hang/oops/WARN. Ganho em apps reais não medido (o -96% de espera de read lock é número do autor). Modo de teste `-DFAULTIO`. |

## Descartado / não feito (e por quê)
- `wake_affine_idle` com nr_running de delayed: contador por-CPU desvia com migração/SAVE/RESTORE; heurística só no root raramente acerta sob cgroups.
- Segunda versão "sem EEVDF": nenhum escalonador do mainline até 7.x é melhor que EEVDF; não há variante a gerar.

- **Governor padrão schedutil:** já é o default do 6.1 em ARM64 (`drivers/cpufreq/Kconfig`: `default CPU_FREQ_DEFAULT_GOV_SCHEDUTIL if ARM64`). Nada a portar; quem troca o governor em runtime é o userspace/HAL do ColorOS.
- **TLB batching arm64 (ARCH_WANT_BATCHED_UNMAP_TLB_FLUSH):** habilitar faz `task_struct.tlb_ubc` (e `mm_struct.tlb_flush_batched`) crescerem, alterando o layout vistos pelos módulos MediaTek => quebra de KMI/CRC. Só viável com reaproveitamento de slot ANDROID_KABI, o que não existe nesses pontos. Descartado nesta fase.
- **binder alloc mutex->spinlock:** `struct binder_alloc` consta em `android/abi_gki_aarch64.stg` (KMI); trocar `struct mutex` por `spinlock_t` muda o layout e o hook `android_vh_binder_alloc_new_buf_locked` roda sob esse lock. Descartado.
- **rwsem por threadgroup (cgroup):** `cgroup_threadgroup_rwsem` e os inlines `cgroup_threadgroup_change_begin/end` (cgroup-defs.h) são usados por módulos de vendor; trocar para lock por `signal_struct` deixaria esses chamadores travando um lock que ninguém mais segura, além de exigir um campo novo em `signal_struct` (só há slots KABI 2-4 livres, e um rwsem + alocação dinâmica no fork não cabe com segurança). Descartado.
- **Baolin Wang, promover executáveis (MGLRU):** no upstream (`folio_update_gen`) uma folio só é promovida na primeira passada se `referenced`/`workingset` OU for exec file; o exec entra como exceção a essa regra. No nosso 6.1 `folio_update_gen()` promove SEMPRE a folio acessada via page table (sem o requisito de `referenced`), logo exec files já são promovidos na primeira passada. Port seria no-op: nada a aplicar.
- **zs_free / pid lock:** o ACK 6.1 usa `pool->lock` único (zsmalloc) e o upstream 6.12 voltou a lock por classe + `migrate_lock`, ou seja, não é evolução direta; o `pidmap_lock` do 6.1 é idêntico em estrutura ao 6.12. Sem ganho claro e sem verificação possível, descartados.

- **pipe_write sem spinlock (6.5+):** o 6.1 ainda pega `rd_wait.lock` para avançar `head`; o upstream tirou isso junto com mudanças em `pipe_read`/`pipe_poll` (acquire/release). Mexe em semântica de sincronização sutil e o ganho é para workloads de pipe (shell, build), não para binder; baixo valor no Android vs. risco. Não aplicado.
- **Série MGLRU do Kairui (7.2):** não portada. (1) `struct lru_gen_folio` (dentro de `pglist_data`, KMI) já difere do upstream atual (`protected[...][MAX_NR_TIERS-1]` vs `[MAX_NR_TIERS]`, KABI_RESERVE); (2) o 6.1 está em MGLRU "estilo 6.1" (ex.: `folio_update_gen` sem as regras de referenced/workingset), então a série depende de ~1 ano de refatorações intermediárias (6.2-7.1) que não estão aqui; (3) não consigo obter os diffs da série neste sandbox (patch URLs do GitHub bloqueados, só arquivos em tags), e reescrever o reclaim loop a partir de descrição sem o diff e sem teste em aparelho seria chute. Fica como item de pesquisa separado, não neste addon.

- **filemap map_pages em lote (`set_pte_range`, 6.6):** faltam os pré-requisitos (`folio_add_file_rmap_range`, `set_ptes`, `update_mmu_cache_range`), que são uma refatoração de rmap/page-table; e o ganho só aparece com folios grandes de arquivo, que o f2fs do 6.1 não cria (páginas order-0). Sem ganho esperado, descartado.
- **Fixes pós-6.12 de DELAY_DEQUEUE (`switched_from_fair`, util_est, cfs_bandwidth, wakeup-preempt):** conferidos contra o desenho do nosso port: `core.c` já tira tarefas delayed da fila em mudança de classe/PI (`DEQUEUE_DELAYED`), `dequeue_task_fair` já pula `util_est_update` para tarefa que já dormiu (`was_delayed`), o throttle é tratado no patch 0001. `switched_from_fair` do v6.12 é idêntico ao nosso. Sem patch adicional.

- **mmap_miss estrito (fujunjie, 7.2) + bypass VM_EXEC (Usama Arif):** implementado e medido no QEMU (modo `-DFAULTIO -DMMISS=0/1`, arquivo de 200 MB, 4 threads lendo páginas aleatórias via mmap, disco limitado a 1500 IOPS, 90 s). Resultado: **piorou**. Sem o patch: 2152 faltas maiores, 10,3 M leituras concluídas, cache cheio (204825 KB lidos). Com o patch: 43344 faltas maiores, 0,15 M leituras (~67x menos), ~4,5 KB lidos por falta, ou seja, o read-around deixa de existir assim que `mmap_miss` passa de 100. Em acesso esparso a arquivo frio (parecido com início a frio de app: dex/oat/apk) isso gera muito mais I/O pequeno. O ganho do upstream (menos desperdício de banda/RAM em acesso aleatório) não aparece em UFS rápido, então **descartado**. Diff guardado só como referência; o modo `MMISS` do harness continua disponível.

## Pendente
- Micro-otimizações isoladas do sched: sem candidato concreto verificado além dos acima; nenhuma adicionada.
- Verificação da cadeia completa no tree 6.1.190 foi feita (chain + mega aplicam, idempotente). **Não verificado no upgrade-193** (não consigo baixar esse source aqui); os dois patches só tocam `kernel/sched/fair.c` e `kernel/rcu/tree.{c,h}`, então o risco é de contexto, e o addon falha o build com erro claro se algum hunk não aplicar.
- MGLRU Kairui: pesquisa separada (ver acima).

Cada patch: `patch --fuzz=0`, idempotente, compilado, checado contra KMI/CRC.

## Spectre-BHB desligado (só no preset mega_port_test)
`kernel/config/defconfig.sh` acrescenta `nospectre_bhb` ao `CONFIG_CMDLINE` quando `ADDON_PROFILE=mega_port_test`. Efeito: os Cortex-A78 deixam de rodar o loop de 32 branches (limpeza do histórico de branches) a cada entrada EL0→EL1 (syscall, binder, faltas). Os A55 não são afetados. Custo: um atacante local passa a poder tentar branch-history injection. Ganho não medido (precisa de A/B no aparelho). Para conferir: `cat /sys/devices/system/cpu/vulnerabilities/spectre_v2` deve mostrar "Vulnerable" nos A78 em vez de "BHB". Ganho/risco são decisão do usuário.
