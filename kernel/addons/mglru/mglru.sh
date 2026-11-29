#!/usr/bin/env bash

# ======================================================
# 🧠 ADDON — MGLRU v2.1 + backports PSI/rmap (SAGA)
# ======================================================
# O kernel android14-6.1 já traz CONFIG_LRU_GEN, mas ROMs Oplus/ColorOS
# fazem `echo 0 > /sys/kernel/mm/lru_gen/enabled` em post-fs-data
# (init.oplus.nandswap.sh, ~11 s de boot) e o MGLRU fica desligado.
# A v1 forçava o CORE em toda escrita, inclusive nesse `echo 0`, no meio
# do init → bootloop. A v2 muda o QUANDO:
#   1) liga o MGLRU completo ('y' = CORE + o que o hardware aceitar;
#      no Dimensity 7300: 0x0003) 90 s depois do late_initcall;
#   2) ignora escrita numérica 0 do userspace (loga processo e pid);
#   3) 'n' continua desligando (e cancela a ativação tardia);
#   4) toda escrita em `enabled` vai para o dmesg ("saga-mglru: ...").
#   v2.1: 1 ajuste pequeno do mainline: memcg deletado é esvaziado com mais
#   força (get_nr_to_scan). Não muda estruturas nem KMI. (O ajuste "sem
#   __GFP_IO tenta arquivo primeiro" foi descartado: contorna o override de
#   proteção do le9uo em get_type_to_scan; o le9uo não é mais compilado pelo build.yml.)
# Validado em aparelho (Poco X7, ColorOS): MGLRU ligado em runtime com
# pressão de memória sem travar; ver docs/CHANGELOG-MANUTENCAO.md.
# Patch único: patches/0001-mglru-v2.1-psi-rmap.patch (mm/vmscan.c, mm/rmap.c, kernel/sched/psi.c)
#   - MGLRU v2.1 (acima) + memcg deletado esvaziado com mais força (mainline 4376807bf2, 6.7)
#   - PSI: test_states() (0ec208ce98) e atalho de psi_account_irqtime com PSI desligado (0c2924079f)
#   - rmap: folio_referenced_one() pula processo em saída (c495b97624), só anon+swapbacked com <=1 compartilhador
# Validado em aparelho (Poco X7, ColorOS): MGLRU ligado, boot e uso diário sem problemas.
# Nenhuma estrutura mudou (sem impacto de KMI).
# Se o addon for ligado fora do perfil Malachite (toggle MGLRU em Default/CC), traz os backports juntos.

PATCH_FILE="${SAGA_PATCH_DIR}/kernel/addons/mglru/patches/0001-mglru-v2.1-psi-rmap.patch"
VMSCAN_C="${KERNEL_SRC}/mm/vmscan.c"
[ -f "$PATCH_FILE" ] || error "mglru: patch não encontrado em ${PATCH_FILE}!"
[ -f "$VMSCAN_C" ] || { warn "mm/vmscan.c not found, skipping mglru"; return 0; }
grep -q "^static ssize_t store_enabled(struct kobject \*kobj," "$VMSCAN_C" \
    || { warn "store_enabled() not found in this kernel's shape — MGLRU doesn't exist here or its shape changed, skipping"; return 0; }

cd "${KERNEL_SRC}"
if patch -p1 --dry-run --reverse < "$PATCH_FILE" > /dev/null 2>&1; then
    log "mglru: já aplicado, pulando."
else
    patch -p1 --dry-run --forward < "$PATCH_FILE" > /dev/null 2>&1 \
        || error "mglru: patch não aplica limpo — árvore diferente da android14-6.1.190 verificada!"
    patch -p1 --forward < "$PATCH_FILE" > /dev/null || error "mglru: falha ao aplicar o patch!"
fi
find "${KERNEL_SRC}" -name "*.orig" -delete -o -name "*.rej" -print | head -5
cd "${ROOT_DIR}"
log "mglru v2.1 (delayed enable + ignore userspace 0 + offline memcg) + PSI/rmap backports applied ✅"
