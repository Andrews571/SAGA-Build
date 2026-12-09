# PGO / AutoFDO (addon `pgo`)

Input do workflow: `pgo_mode` = `off` (padrão) | `generate` | `use` | `autofdo_use` | `autofdo_collect`.
Só muda geração de código (e, em `generate`, adiciona contadores): nenhum layout público, CRC ou KMI muda.

## PGO instrumentado (o que foi portado)
`kernel/pgo/{fs.c,instrument.c,pgo.h,Kconfig,Makefile}` (Tolvanen/Wendling, vindo de árvores ACK/openEuler 6.6),
adaptado ao 6.1 e ao formato de perfil do clang em uso: o Makefile sonda `__llvm_profile_raw_version` do compilador
e o código suporta raw v8, v9 (clang 18, bitmap MC/DC) e v10 (clang 19/20, cabeçalho com vtables).
Versão fora de 8..10 → `#error` (melhor falhar que gerar arquivo lido errado).

Fluxo:
1. Rodar o workflow com `pgo_mode=generate` (LTO forçado off (CFI mantido); uname `...-PGOGEN`; zip `+PGOGEN`). O kernel é maior e mais lento — só para coletar. Confira se a Image cabe na partição boot.
2. No aparelho (root): `mount -t debugfs none /sys/kernel/debug` (se não montado);
   `echo 1 > /sys/kernel/debug/pgo/reset`; usar normalmente (apps do dia a dia, jogos, câmera, ligações, carga, idle);
   `cat /sys/kernel/debug/pgo/vmlinux.profraw > /sdcard/vmlinux.profraw`.
3. Colocar os perfis em `kernel/pgo-profiles/`. Pode adicionar vários: o `vmlinux.profdata` que já está lá e todo `*.profraw[.gz]` novo são fundidos juntos (se só houver o `.profdata`, ele é usado direto). Se o toolchain não tiver `llvm-profdata` que leia o formato, o CI compila um da revisão do LLVM do clang (~10 min extras).
4. Workflow com `pgo_mode=use`: funde com o `llvm-profdata` do toolchain do CI e compila com `-fprofile-use`.
   Se a versão do clang do CI for mais antiga que o raw gerado, o merge falha alto.

O perfil precisa vir de **mesma fonte + mesma config** do build de uso (funções sem match são ignoradas, sem erro).
Como o perfil é no nível do IR antes do LTO, uma coleta sem LTO vale para o build com LTO.

## Validação feita (QEMU arm64, sem aparelho)
Kernel 6.1.190 com CONFIG_PGO_CLANG compilado com clang 18 (raw v9), boot, `vmlinux.profraw` (2,3 MB) lido com
`llvm-profdata merge` sem erro (3632 funções, contagens plausíveis), e `-fprofile-use` num objeto real
(mm/page_alloc.o) sem warnings de perfil desatualizado e com seções `.text.hot/.text.unlikely`.
**Não testado:** raw v10, kernel instrumentado em hardware real (tamanho da Image, boot), ganho de desempenho.

## AutoFDO (só flags, sem suporte de kernel)
`autofdo_collect`: build normal + `-fdebug-info-for-profiling` + discriminators FS, para amostrar com perf/simpleperf.
`autofdo_use`: `-fprofile-sample-use=kernel/pgo-profiles/vmlinux.afdo` (LLVM sample profile).
Limitação: este SoC (MT6878) não expõe ETE/TRBE/BRBE nem SPE, então não há amostragem com branch records; só IP
sampling por PMU, que dá perfil fraco. Gerar o `.afdo` (llvm-profgen / create_llvm_prof) é feito fora do CI e não foi
validado aqui. Recomendação: PGO instrumentado primeiro; AutoFDO só se medir ganho.
