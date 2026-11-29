# eevdf-bore — EEVDF + BORE 7.0 para android14-6.1

**Status: EEVDF + BORE 7.0 validados em aparelho (Poco X7); DELAY_DEQUEUE validado com o sysctl em 1.** Usado pelo
perfil `Malachite_Addons` (padrão do workflow: este addon no lugar do `bore`, mais `mglru`). Os perfis `Default_Addons`/`CC_Addons` continuam com o `bore`.
Um patch só: `patches/0001-eevdf-bore-7.0-delay-dequeue.patch`.

## O que muda no kernel
| Parte do patch | Conteúdo |
|---|---|
| infra | EEVDF (`avg_vruntime`), remove buddies `last/skip` |
| EEVDF 6.6 | `pick_eevdf`, rbtree aumentada (`min_deadline`), `place_entity` + PLACE_LAG, deadline/slice, yield, preempção no wakeup |
| 6.12 | `protect_slice`, `PREEMPT_SHORT`, `PLACE_REL_DEADLINE` |
| BORE | BORE 7.0.0 + `sched_bore_topapp_discount` / `_smooth_boost` |
| DELAY_DEQUEUE | série 863ccdbb918..f5aaff7bfa1 do 6.12, **ligado por padrão**; `sysctl -w kernel.sched_delay_dequeue=0` desliga sem reboot. Só tarefas são atrasadas |

Fora do escopo: custom slice, árvore ordenada por deadline do 6.12. Teste de estresse sem aparelho: `qemu-stress/`.

## KMI
Estado novo usa o padding `ANDROID_KABI_RESERVE` (sched_entity 1-4, sched_rt_entity 1-4, signal_struct 1; task_struct fica livre p/ o patch sysvipc) e
troca de lugar `last/skip` ↔ `avg_vruntime/avg_load` no `cfs_rq`. Conferido com
`-fdump-record-layouts`: tamanhos e offsets de `sched_entity`(320), `cfs_rq`(384),
`rq`(3840), `task_struct`(4800) iguais à base.

## Conflitos
`bore` e `bore-warp` (o build aborta). Fora do perfil `Malachite_Addons` ele não é usado. Testado em dry-run junto com: util-avg-fix, cc-governor,
clutch-signals, reflex, kcompressd, le9uo.

## Hooks vendor
`android_rvh_check_preempt_tick` deixa de disparar (função removida pelo EEVDF).
Os demais (enqueue/dequeue_entity, place_entity, pick_next_entity, entity_tick,
check_preempt_wakeup, reweight_entity, ...) continuam.

## Teste no aparelho (antes de confiar)
1. Mantenha o zip anterior para flash de volta.
2. `adb shell dmesg | grep -i "BORE CPU"` → "BORE CPU Scheduler modification 7.0.0".
3. `adb shell su -c 'ls /proc/sys/kernel | grep sched_'` e `cat /sys/kernel/debug/sched/base_slice_ns`.
4. `sched_bore=0` desliga o BORE em runtime (fica EEVDF puro) — útil para A/B.
5. Estresse: `hackbench`, rolagem/abertura de apps, jogo; olhe `dmesg` por "EEVDF scheduling fail" e WARNs de sched.
