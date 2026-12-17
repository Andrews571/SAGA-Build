# Pesquisa de otimizações — Dimensity 7300 (Poco X7 5G), kernel 6.1

Data: 2026-12-01. Escopo: o que dá para ganhar no nosso 6.1 olhando para o hardware (4× Cortex-A78 + 4× Cortex-A55), para o upstream Linux/ACK e para o que a comunidade faz.
Legenda de confiança: **[V]** verificado agora (fonte ou código da nossa árvore), **[M]** conhecimento meu, não reconfirmado agora, **[?]** não consegui verificar.

## 1. Hardware (para saber o que otimizar)
- CPU: 4× Cortex-A78 @ 2.5 GHz + 4× Cortex-A55 @ 2.0 GHz, L2 2.5 MiB, L3 2 MiB, 4 nm [V — Notebookcheck].
- GPU Mali-G615 MC2; RAM LPDDR4X; **armazenamento UFS 2.2**; 5110 mAh [V — mi.com/global POCO X7 specs].
- Consequência: A78 e A55 são ARMv8.2 (sem E0PD, sem PAC, sem MTE). O gargalo de I/O é UFS 2.2, não o SoC.

## 2. Achados com potencial real (ordem de interesse)

### 2.1 KPTI possivelmente ligado só por causa do KASLR — **REFUTADO no aparelho**
> Resultado medido no Poco X7: `/sys/devices/system/cpu/vulnerabilities/meltdown` = "Not affected" → o KPTI **não** está ligado. Nada a ganhar aqui (hipótese errada). `dmesg` não devolveu nada para kpti.

- Na nossa árvore, `kaslr_requires_kpti()` (arch/arm64/kernel/cpufeature.c) liga KPTI quando `RANDOMIZE_BASE=y` e a CPU **não** tem E0PD [V, lido no código]. O `gki_defconfig` tem `CONFIG_RANDOMIZE_BASE=y` [V]. A55/A78 são ARMv8.2, logo sem E0PD [M].
- Pelo que sei, A55 e A78 não são vulneráveis a Meltdown [M, não reconfirmei na lista da Arm]. Se for isso, o KPTI estaria pago (troca de TTBR em cada entrada/saída do kernel, mais pressão de TLB) sem necessidade — pesa em carga de syscall/binder.
- Teste (no aparelho, root): `cat /sys/devices/system/cpu/vulnerabilities/meltdown` e `dmesg | grep -i -E "kpti|page table isolation"`. Se aparecer "Mitigation: PTI" e "forced ON by KASLR", o ganho existe.
- Como desligar: `nokaslr` na cmdline (perde a randomização de endereço do kernel) ou build sem `RANDOMIZE_BASE`. **Decisão de segurança sua**; o ganho não está quantificado (precisa de A/B no aparelho).

### 2.2 Spectre-BHB no Cortex-A78 (loop de 32 branches a cada entrada do userspace)
- Nossa árvore: Cortex-A78 está em `spectre_bhb_k32_list` e o parâmetro `nospectre_bhb` existe [V, proton-pack.c]. O Android common documenta o mitigador (commit UPSTREAM 558c303c, branch-history overwrite em exceções de EL0) [V — android.googlesource.com].
- O 6.1 upstream ganhou `CONFIG_MITIGATE_SPECTRE_BRANCH_HISTORY` (existe no nosso Kconfig, `default y`, prompt só com EXPERT) justamente por causa do custo [V Kconfig; notícia da Phoronix só pelo título, a página não abriu → número de custo **[?]**].
- Afeta só as A78 (A55 não está na lista). Desligar (`nospectre_bhb`) reduz o custo de syscall/binder nos núcleos grandes, em troca de aceitar o ataque BHB local. **Decisão de segurança sua**; ganho não quantificado.

### 2.3 Tuning de compilador para os núcleos (hoje o build não passa nenhum `-mcpu`)
- `grep` no workflow e em `kernel/*.sh`: nenhuma flag `-mcpu/-mtune/-march/KCFLAGS` [V]. O build usa o alvo genérico.
- Evidências de prática: o próprio AOSP (soong `arm64_device.go`) usa `-mcpu=cortex-a55` também para A75/A76 com o comentário "similar to the little core and is sensitive to ordering" [V]; o kernel `proton_zf6` (kdrag0n) fez `-mcpu=cortex-a55 -mtune=cortex-a55` no Clang para um SoC big.LITTLE, **sem benchmark** [V].
- Para o 7300: `-mcpu=cortex-a55` roda nos dois clusters (A78 ⊇ ARMv8.2 do A55) e escalona para o cluster em ordem (A55). Candidato razoável, mas **ganho esperado pequeno e sem número** — precisa de A/B no aparelho. Só muda codegen; não muda layout/CRC. É flag de build (workflow), não patch.

### 2.4 AutoFDO/PGO do kernel (maior potencial, maior esforço)
- Google (blog Android, mar/2026): o kernel responde por ~40% do tempo de CPU no Android; perfis medidos em 6.1/6.6/6.12 mas **entregues só para android15-6.6 e android16-6.12**, só `vmlinux` (não módulos), coleta com simpleperf + ETE/TRBE em Pixel; os 4% de lançamento a frio citados são do **userspace**, os números do kernel só estão em gráfico [V].
- Nossa árvore **não** tem `CONFIG_PGO_CLANG` nem Kconfig de AutoFDO [V, grep]. Teríamos que portar o suporte, coletar perfil no próprio aparelho e manter o perfil a cada mudança de código; sem ETE/TRBE exposto no MediaTek [?] a qualidade do perfil seria pior. **Projeto à parte**, não cabe no addon.

### 2.5 Config/cmdline de hardening do GKI (custo baixo; opcional)
- `INIT_ON_ALLOC_DEFAULT_ON=y`: Kees Cook mediu `init_on_alloc` ≈ custo nulo (0,25% mais rápido, dentro do ruído) contra `init_on_free` ≈ 4,6% mais lento [V — lore.kernel.org]. Ou seja, **não há ganho em tirar `init_on_alloc`**; só confirmar que `init_on_free` está desligado (não está ligado no defconfig que li [V]).
- `HARDENED_USERCOPY=y`, `KFENCE=y` (intervalo 500 ms), `SLAB_FREELIST_HARDENED=y`: custo plausível pequeno; **não achei medição confiável** [?]. Não recomendo mexer sem A/B.
- `CFI_CLANG` e `SHADOW_CALL_STACK`: **não desligar** — módulos de vendor pré-compilados dependem dos hashes de tipo/convenção x18 do vmlinux [M]; quebra o carregamento.

## 3. Pesquisado e descartado
| Item | Por quê |
|---|---|
| contpte / mTHP no arm64 (série Ryan Roberts, 6.9) | Depende de folios grandes + batching de `set_ptes` e mTHP; o 6.1 não tem. Ganhos medidos eram em Ampere Altra, sem número para A78/A55 [V — LWN 955575] |
| sched_ext / scx_lavd | O ACK só tem sched_ext nas branches novas (commit BACKPORT em ext.c no android common) [V]; o 6.1 não tem sched_ext (BPF struct_ops, ~15 mil linhas), inviável e KMI-hostil |
| Governor schedutil | Já é o padrão ARM64 no 6.1 [V, feito antes] |
| HPB / WriteBooster do UFS | Poco X7 é UFS 2.2 [V]; HPB é opcional/raro em 2.2 e o suporte é do vendor [?]. Nada acionável |
| Mainline MT6878 (postmarketOS) | Existe um fork "mainline para MT6878" (7.2) no postmarketOS, mas sem informação de cpufreq/UFS/GPU e sem fonte linkada [V parcial]; não aproveitável num GKI + módulos de vendor |

## 4. O que NÃO consegui pesquisar bem (honesto)
- Fóruns/XDA/Telegram: a busca devolveu só listas de links, nada específico do Dimensity 7300 / Poco X7 com kernel. Não encontrei dado de comunidade para citar.
- Pilha MediaTek (EAS do vendor, DVFSRC, thermal, power HAL): são módulos proprietários e o ColorOS/PowerHAL sobrescreve sysfs; sem fonte pública para portar.
- Nenhum número de desempenho deste relatório foi medido no seu aparelho.

## 5. Proposta (nada aplicado ainda)
1. ~~Checar KPTI~~ feito: não está ligado.
2. `nospectre_bhb` (item 2.2) via `CONFIG_CMDLINE`, A/B com benchmark de syscall/binder — a decidir.
3. **Aplicado no preset `Malachite_Addons`**: `KCFLAGS += -mcpu=cortex-a55` (`setup/00_paths.sh`). Compila o kernel inteiro e boota no QEMU (`-cpu max`, modo DELAY_DEQUEUE 90 s, DD_OK). Ganho não medido.

## Fontes
- [Notebookcheck — Dimensity 7300](https://www.notebookcheck.net/MediaTek-Dimensity-7300-Processor-Benchmarks-and-Specs.860331.0.html)
- [Xiaomi — POCO X7 specs](https://www.mi.com/global/product/poco-x7/specs/)
- [Android Developers — AutoFDO for the kernel](https://developer.android.com/blog/posts/boosting-android-performance-introducing-autofdo-for-the-kernel)
- [LWN — arm64 contpte series](https://lwn.net/Articles/955575/)
- [Kees Cook — init_on_alloc/init_on_free](https://lore.kernel.org/linux-mm/201905170900.BFA80ED@keescook/)
- [Android common — Spectre-BHB mitigation commit](https://android.googlesource.com/kernel/common/+/a1736e3ccd78ceb797c3bc1b99b9114c2c00f450)
- [Android common — sched_ext backport](https://android.googlesource.com/kernel/common/+/c13babfee861816cc102d48ecde35b38c73e75d1)
- [AOSP soong arm64_device.go](https://android.googlesource.com/platform/build/soong/+/d01da0586/cc/config/arm64_device.go)
- [kdrag0n/proton_zf6 — big.LITTLE -mcpu commit](https://github.com/kdrag0n/proton_zf6/commit/f45e4ffbecd1c059aa49d8a119b50ee84d7f9d0f)
