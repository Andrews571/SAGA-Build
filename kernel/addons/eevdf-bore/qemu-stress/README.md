# Teste de estresse do eevdf-bore (DELAY_DEQUEUE) (QEMU arm64, sem aparelho)

Reproduz em ~1 s o bug que derrubava o aparelho ao ligar `kernel.sched_delay_dequeue=1`.

1. Kernel enxuto: `allnoconfig` + SMP, PREEMPT, CGROUPS/CGROUP_SCHED/FAIR_GROUP_SCHED/CFS_BANDWIDTH, PSI,
   DEBUG_KERNEL+SCHED_DEBUG, SWAP, SCHED_BORE, PL011 console, BLK_DEV_INITRD, PROC_FS/SYSCTL, DEVTMPFS.
   Aplique a cadeia de addons e compile `Image` com `LLVM=1`.
2. `clang --target=aarch64-linux-gnu -static -nostdlib -ffreestanding -fno-builtin -O1 -DSYSMODE=N -fuse-ld=lld -o initN init.c`
   (`SYSMODE` 0 = sysctl sempre 0, 1 = sempre 1, 2 = alternando, 3 = não escreve (testa o padrão ligado); `-DNOTHR` sem cpu.max, `-DNOMOVE` sem migrador).
3. `run.sh N log [timeout]` empacota o init em initramfs e sobe `qemu-system-aarch64 -machine virt -smp 4`.
   Passa se terminar com `DD_OK` (90 s) sem Oops/WARN.

O init cria 12 cgroups aninhados (um com `cpu.max`), tarefas que dormem/acordam, spinners e pares de pipe,
e um migrador que move pids entre cgroups. O bug só aparece com throttling E migração juntos.

## Modos extras
- `-DPIFUTEX` / `-DPIBUSY` / `-DPIRT`: stress de PI-futex dentro de cgroups com throttle (caminho `rt_mutex_setprio` com tarefa *delayed*). Não reproduzem o bug upstream de `__block_task` no throttle (o kernel base também passa); servem de regressão. `-DPIRT` liga SCHED_FIFO nos waiters e pode matar de fome o init CFS.
- `-DRCUSYNC` (use com `-DSYSMODE=3 -DNOTHR`): 6 processos em `membarrier(GLOBAL)` (= `synchronize_rcu()` no 6.1) + um bench que alterna `rcutree.rcu_normal_wake_from_gp` 0/1 a cada 4 s e imprime `[rcu] wake_from_gp=N calls/4s=...`. Valida ausência de hang/WARN; a vazão no QEMU/TCG é ruidosa e não prova ganho.
- `-DFAULTIO` (use com `-DSYSMODE=3 -DNOTHR`): precisa de disco virtio-blk com `/big` (>=128 MB, ext2/4) e kernel com `VIRTIO_BLK`/`EXT4_FS`/`PER_VMA_LOCK_STATS`. 4 threads fazem page fault aleatório num mmap MAP_SHARED, 1 thread faz mmap/munmap, 1 processo faz drop_caches; imprime contadores `vma_lock_*` e `pgmajfault` do `/proc/vmstat`. Usar `-drive ...,throttling.iops-total=1500` para as leituras realmente esperarem (ver run_fio.sh no commit message do patch 0003: `qemu ... -drive file=disk.img,if=none,format=raw,id=hd0,readonly=on,throttling.iops-total=1500 -device virtio-blk-device,drive=hd0`).


- `-DFAULTIO -DNOMOVE -DPAGEOUT`: mede a latencia de `madvise(MADV_PAGEOUT)` sobre 4 MB de `/mnt/big` (3 rodadas) e desliga; `-DMMISS=0/1` mede o read-around com `vm.saga_mmap_miss_strict` (patch descartado).
