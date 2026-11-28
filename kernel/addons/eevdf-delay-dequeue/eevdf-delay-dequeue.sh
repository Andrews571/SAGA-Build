#!/usr/bin/env bash

# ======================================================
# ⏳ ADDON — DELAY_DEQUEUE (mainline 6.12) para EEVDF+BORE (SAGA)
# ======================================================
# Requer o addon 'eevdf-bore' ANTES na cadeia (o perfil Optimized já garante).
# Uma tarefa que dorme sem estar elegível fica na fila até ficar, queimando o
# lag em vez de esquecê-lo (série 863ccdbb918..f5aaff7bfa1 do 6.12).
#
# DESLIGADO POR PADRÃO: o código entra, mas nenhuma entidade é atrasada até
#   sysctl -w kernel.sched_delay_dequeue=1     (volta com =0, sem reboot)
# (o debugfs não é montado no aparelho, por isso não é um SCHED_FEAT).
#
# KMI-neutro, conferido pelos CRCs exportados (core/policy/utility/bore: 0 diferenças):
#   - sched_class->dequeue_task continua void (o core lê se.sched_delayed);
#   - sched_delayed mora no slot KABI de slice/rel_deadline (u16+u16);
#   - DELAY_ZERO é constante local (um SCHED_FEAT mudaria sched_feat_keys/names).
# deactivate_task() exportado nunca atrasa (DEQUEUE_SPECIAL em DEQUEUE_SLEEP).
# PSI, sched_info e hooks vendor de core NÃO veem a migração de tarefa atrasada.
#
# STATUS: compilado — NÃO testado em boot. Teste em aparelho obrigatório.

DD_DIR="${SAGA_PATCH_DIR}/kernel/addons/eevdf-delay-dequeue/patches"

[ -f "${KERNEL_SRC}/kernel/sched/bore.c" ] \
    || error "DELAY_DEQUEUE: requer o addon 'eevdf-bore' antes dele na cadeia!"

log "⏳ Applying DELAY_DEQUEUE..."
cd "${KERNEL_SRC}"

shopt -s nullglob
PATCHES=("${DD_DIR}"/[0-9][0-9][0-9][0-9]-*.patch)
shopt -u nullglob
[ "${#PATCHES[@]}" -gt 0 ] || error "DELAY_DEQUEUE: nenhum patch encontrado em ${DD_DIR}!"

LAST_PATCH="${PATCHES[${#PATCHES[@]}-1]}"
if patch -p1 --dry-run --reverse < "$LAST_PATCH" > /dev/null 2>&1; then
    log "DELAY_DEQUEUE: já aplicado, pulando."
else
    for p in "${PATCHES[@]}"; do
        name="$(basename "$p")"
        patch -p1 --dry-run --forward < "$p" > /dev/null 2>&1 \
            || error "DELAY_DEQUEUE: ${name} não aplica limpo — falta o eevdf-bore antes, ou há outro addon mexendo em kernel/sched!"
        patch -p1 --forward < "$p" > /dev/null || error "DELAY_DEQUEUE: falha ao aplicar ${name}!"
        log "DELAY_DEQUEUE: ${name} aplicado ✅"
    done
fi

find "${KERNEL_SRC}" -name "*.orig" -delete -o -name "*.rej" -print | head -5
log "DELAY_DEQUEUE: pronto (kernel.sched_delay_dequeue=0 por padrão) ✅"
