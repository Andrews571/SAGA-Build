#!/usr/bin/env bash

# ======================================================
# 🧬 ADDON — EEVDF + BORE 7.0 (SAGA)
# ======================================================
# Alternativa ao addon 'bore' (BORE sobre CFS). Traz para o
# android14-6.1 o núcleo EEVDF (nível mainline 6.6 + protect_slice /
# PREEMPT_SHORT / PLACE_REL_DEADLINE do 6.12) e, por cima, o BORE 7.0.0
# do firelzrd (que só existe para kernels com EEVDF).
#
# KMI-neutro: todo estado novo mora no padding ANDROID_KABI_RESERVE
#   sched_entity : slots 1-4 (deadline, min_deadline, vlag, slice+rel_deadline)
#   sched_rt_entity: slots 1-4 (estado por task do BORE); signal_struct: slot 1 (cache do grupo)
#   task_struct  : intocado (slots 6-8 pertencem ao patch sysvipc do SAGA)
#   cfs_rq       : avg_vruntime/avg_load trocam de lugar com last/skip
# sizeof/offsets de sched_entity, cfs_rq, rq e task_struct ficam idênticos
# (conferido com -fdump-record-layouts contra a base 6.1.190).
#
# Patch único: patches/0001-eevdf-bore-7.0-delay-dequeue.patch (17 arquivos), contendo
#   - infra EEVDF (avg_vruntime) + remoção dos buddies last/skip
#   - EEVDF nível 6.6 (pick_eevdf, place_entity/PLACE_LAG, rbtree aumentada)
#   - protect_slice, PREEMPT_SHORT, PLACE_REL_DEADLINE (6.12)
#   - BORE 7.0.0 (+ sched_bore_topapp_discount / _smooth_boost do SAGA)
#   - DELAY_DEQUEUE do 6.12 (série 863ccdbb918..f5aaff7bfa1), LIGADO por padrão:
#       sysctl -w kernel.sched_delay_dequeue=0   desliga em runtime (sem reboot)
#     (o debugfs não é montado no aparelho, por isso não é um SCHED_FEAT)
#     KMI-neutro, CRCs conferidos: sched_delayed mora no slot KABI de slice/rel_deadline;
#     sched_class->dequeue_task continua void; DELAY_ZERO é constante local;
#     deactivate_task() exportado nunca atrasa. Só tarefas são atrasadas (não grupos).
# NÃO incluído: custom slice (sched_setattr).
#
# INCOMPATÍVEL com os addons 'bore' e 'bore-warp' (campos antigos do
# BORE sobre CFS). O build falha cedo se vierem juntos.
#
# Hooks vendor (android_rvh_*): rvh_check_preempt_tick deixa de ser
# chamado (a função não existe mais no EEVDF). Os demais continuam.
#
# Sysctls (kernel.*): sched_bore, sched_burst_inherit_type,
# sched_burst_smoothness, sched_burst_penalty_offset,
# sched_burst_penalty_scale, sched_burst_cache_lifetime,
# sched_burst_protect_slice_lv, sched_credit_cap_us,
# sched_bore_topapp_discount, sched_bore_topapp_smooth_boost.
# debugfs: sched/min_base_slice_ns (base_slice = múltiplo do tick).
#
# STATUS: EEVDF + BORE 7.0 validados em aparelho; delay_dequeue validado com o sysctl em 1.
# Teste de estresse sem aparelho: qemu-stress/ (VM arm64, cgroups + throttling + migração).

EEVDF_DIR="${SAGA_PATCH_DIR}/kernel/addons/eevdf-bore/patches"

if [[ ",${ADDONS:-}," == *,bore,* || ",${ADDONS:-}," == *,bore-warp,* ]]; then
    error "EEVDF-BORE: incompatível com os addons 'bore'/'bore-warp' — escolha um escalonador só."
fi

log "🧬 Applying EEVDF + BORE 7.0 + DELAY_DEQUEUE..."
cd "${KERNEL_SRC}"

shopt -s nullglob
PATCHES=("${EEVDF_DIR}"/[0-9][0-9][0-9][0-9]-*.patch)
shopt -u nullglob
[ "${#PATCHES[@]}" -gt 0 ] || error "EEVDF-BORE: nenhum patch encontrado em ${EEVDF_DIR}!"

# Idempotência: se o patch reverte limpo, já está aplicado.
LAST_PATCH="${PATCHES[${#PATCHES[@]}-1]}"
if patch -p1 --dry-run --reverse < "$LAST_PATCH" > /dev/null 2>&1; then
    log "EEVDF-BORE: já aplicado, pulando."
else
    for p in "${PATCHES[@]}"; do
        name="$(basename "$p")"
        patch -p1 --dry-run --forward < "$p" > /dev/null 2>&1 \
            || error "EEVDF-BORE: ${name} não aplica limpo — árvore diferente da android14-6.1.190 verificada, ou patch parcialmente aplicado!"
        patch -p1 --forward < "$p" > /dev/null || error "EEVDF-BORE: falha ao aplicar ${name}!"
        log "EEVDF-BORE: ${name} aplicado ✅"
    done
fi

find "${KERNEL_SRC}" -name "*.orig" -delete -o -name "*.rej" -print | head -5

DEFCONFIG_FILE="${KERNEL_SRC}/arch/arm64/configs/gki_defconfig"
if ! grep -q "^CONFIG_SCHED_BORE=y" "$DEFCONFIG_FILE"; then
    cat >> "$DEFCONFIG_FILE" << 'EOT'
# EEVDF + BORE 7.0 (SAGA)
CONFIG_SCHED_BORE=y
EOT
    log "EEVDF-BORE: CONFIG_SCHED_BORE enabled ✅"
fi

cd "${ROOT_DIR}"
log "EEVDF + BORE 7.0 + DELAY_DEQUEUE (on by default) integrated ✅"

if [ -n "${GITHUB_ENV:-}" ]; then
    echo "BORE_VERSION=v7.0.0" >> "$GITHUB_ENV"
fi
