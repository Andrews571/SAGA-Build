# Pins verificados

> Gerado automaticamente por `engine.sh` (build) e `confirm_pin.sh` (boot) a cada mudança de pin. **Não edite à mão.**
> Para regenerar: `bash kernel/checkpoint/pins_doc.sh > docs/PINS.md`.

- **Estável (good):** o que as builds normais e o Release usam. Só muda depois de build **e boot** confirmados.
- **Candidato:** versão nova que já compilou e espera você flashar e rodar o workflow *Confirmar pin*.
- **Ruins:** quantos refs já falharam por culpa do gerenciador e são ignorados.
- **Confirmação:** `boot ✅` = promovido por teste de boot; `build` = pin antigo, só foi verificado por compilação.

## android14-6.1-lts

| Componente | Estável (good) | Candidato | Ruins | Confirmação | Data | Run |
|---|---|---|---|---|---|---|
| `resukisu` | [`6a9851e06e`](https://github.com/ReSukiSU/ReSukiSU/commit/6a9851e06ef5173af3f9b4c22231817bec5bb828) | — | 26 | build | 2026-11-29 | [46232497085](https://github.com/Andrews571/SAGA-Build/actions/runs/46232497085) |
| `susfs_resukisu` | [`795ea7abd1`](https://gitlab.com/simonpunk/susfs4ksu/-/commit/795ea7abd1049927665d36935b546a13a9d04a4f) | [`8bd87bb255`](https://gitlab.com/simonpunk/susfs4ksu/-/commit/8bd87bb255a16577271e22ac14fa78828fdd07e0) | 10 | build | 2026-11-28 | [46182396373](https://github.com/Andrews571/SAGA-Build/actions/runs/46182396373) |
| `sukisu` | [`0ca744a888`](https://github.com/SukiSU-Ultra/SukiSU-Ultra/commit/0ca744a88835144c58d8256ebb32c279edabfcde) | — | 0 | — | — | — |
| `sukisu_builtin` | [`4bec532dd4`](https://github.com/SukiSU-Ultra/SukiSU-Ultra/commit/4bec532dd447e2852aa8932afa768255350c103a) | — | 20 | build | 2026-11-15 | [43770130885](https://github.com/Andrews571/SAGA-Build/actions/runs/43770130885) |
| `susfs_sukisu` | [`f76b81f2a6`](https://gitlab.com/simonpunk/susfs4ksu/-/commit/f76b81f2a6bf98e4029cc0c823c054edbec29803) | [`8bd87bb255`](https://gitlab.com/simonpunk/susfs4ksu/-/commit/8bd87bb255a16577271e22ac14fa78828fdd07e0) | 23 | build | 2026-11-15 | [43681048288](https://github.com/Andrews571/SAGA-Build/actions/runs/43681048288) |
| `ksunext_susfs_fork` | [`8da1b1a825`](https://github.com/pershoot/KernelSU-Next/commit/8da1b1a82557713259cf3db221618b00d12fa1f5) | [`d0c3b883b9`](https://github.com/pershoot/KernelSU-Next/commit/d0c3b883b9436b9c6eb18ef67a0453bdb26d066e) | 3 | build | 2026-11-30 | [46369685612](https://github.com/Andrews571/SAGA-Build/actions/runs/46369685612) |
| `susfs_ksunext` | [`7c96c5b18c`](https://gitlab.com/pershoot/susfs4ksu/-/commit/7c96c5b18c66f6a8f74dc4679ec6bc0a5f3188ef) | [`467a796682`](https://gitlab.com/pershoot/susfs4ksu/-/commit/467a796682d4bd992b68485683b8ac62a7d84535) | 6 | build | 2026-11-29 | [46204360692](https://github.com/Andrews571/SAGA-Build/actions/runs/46204360692) |
