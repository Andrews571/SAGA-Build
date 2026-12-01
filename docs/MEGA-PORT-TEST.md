# mega_port_test

Preset do `build.yml` (`addon_profile = mega_port_test`) = cadeia Malachite (eevdf-bore + adios + mglru + ...) **+** addon `mega_port_test`, aplicado por último na cadeia de código (depois de mglru/le9uo/kcompressd). uname: `...-Malachite-SAGA-MPT`; zip: `Malachite-Kernel-<ver>-<variante>+MPT-R<run>.zip`; canal de release: `mpt`.

## Estado

| # | Patch | Estado |
|---|-------|--------|
| 0001 | DELAY_DEQUEUE: retorno no throttle sem `__block_task` + lag nunca positivo/regressivo ao requeue | aplicado, compila, QEMU (3 modos, 90 s) OK. Cenário do bug 1 NÃO reproduzido (baseline também passa): mantido por invariante lógico. |

## Descartado / não feito (e por quê)
- `wake_affine_idle` com nr_running de delayed: contador por-CPU desvia com migração/SAVE/RESTORE; heurística só no root raramente acerta sob cgroups.
- Segunda versão "sem EEVDF": nenhum escalonador do mainline até 7.x é melhor que EEVDF; não há variante a gerar.

- **Governor padrão schedutil:** já é o default do 6.1 em ARM64 (`drivers/cpufreq/Kconfig`: `default CPU_FREQ_DEFAULT_GOV_SCHEDUTIL if ARM64`). Nada a portar; quem troca o governor em runtime é o userspace/HAL do ColorOS.
- **TLB batching arm64 (ARCH_WANT_BATCHED_UNMAP_TLB_FLUSH):** habilitar faz `task_struct.tlb_ubc` (e `mm_struct.tlb_flush_batched`) crescerem, alterando o layout vistos pelos módulos MediaTek => quebra de KMI/CRC. Só viável com reaproveitamento de slot ANDROID_KABI, o que não existe nesses pontos. Descartado nesta fase.
- **binder alloc mutex->spinlock:** `struct binder_alloc` consta em `android/abi_gki_aarch64.stg` (KMI); trocar `struct mutex` por `spinlock_t` muda o layout e o hook `android_vh_binder_alloc_new_buf_locked` roda sob esse lock. Descartado.

## Pendente (fases seguintes)
synchronize_rcu, micro-otimizações do sched, governor default, rwsem por threadgroup (cgroup), pipe prealloc, pid lock, zs_free, filemap batching; MGLRU (série Kairui 7.2 + Baolin exec-promote) com resolução de conflito com le9uo/mglru atual.

Cada patch: `patch --fuzz=0`, idempotente, compilado, checado contra KMI/CRC, e só entra se aplicar em 6.1.190 e upgrade-193.
