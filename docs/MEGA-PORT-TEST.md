# mega_port_test

Preset do `build.yml` (`addon_profile = mega_port_test`) = cadeia Malachite (eevdf-bore + adios + mglru + ...) **+** addon `mega_port_test`, aplicado por último na cadeia de código (depois de mglru/le9uo/kcompressd). uname: `...-Malachite-SAGA-MPT`; zip: `Malachite-Kernel-<ver>-<variante>+MPT-R<run>.zip`; canal de release: `mpt`.

## Estado

| # | Patch | Estado |
|---|-------|--------|
| 0001 | DELAY_DEQUEUE: retorno no throttle sem `__block_task` + lag nunca positivo/regressivo ao requeue | aplicado, compila, QEMU (3 modos, 90 s) OK. Cenário do bug 1 NÃO reproduzido (baseline também passa): mantido por invariante lógico. |

## Descartado / não feito (e por quê)
- `wake_affine_idle` com nr_running de delayed: contador por-CPU desvia com migração/SAVE/RESTORE; heurística só no root raramente acerta sob cgroups.
- Segunda versão "sem EEVDF": nenhum escalonador do mainline até 7.x é melhor que EEVDF; não há variante a gerar.

## Pendente (fases seguintes)
TLB batching arm64 (slots KABI), binder alloc spinlock, synchronize_rcu, micro-otimizações do sched, governor default, rwsem por threadgroup (cgroup), pipe prealloc, pid lock, zs_free, filemap batching; MGLRU (série Kairui 7.2 + Baolin exec-promote) com resolução de conflito com le9uo/mglru atual.

Cada patch: `patch --fuzz=0`, idempotente, compilado, checado contra KMI/CRC, e só entra se aplicar em 6.1.190 e upgrade-193.
