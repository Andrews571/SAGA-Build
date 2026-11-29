# Pins verificados

> Gerado automaticamente por `kernel/checkpoint/engine.sh` a cada promoção ou bloqueio de pin. **Não edite à mão.**
> Para regenerar: `bash kernel/checkpoint/pins_doc.sh > docs/PINS.md`.

- **Pin (good):** último commit que compilou e é usado nas builds normais.
- **Ruins:** quantos commits do upstream já falharam e são ignorados.
- **Verificado:** data (UTC) e run da build que promoveu o pin.

## android14-6.1-lts

| Componente | Pin (good) | Ruins | Verificado | Run |
|---|---|---|---|---|
| `resukisu` | [`6a9851e06e`](https://github.com/ReSukiSU/ReSukiSU/commit/6a9851e06ef5173af3f9b4c22231817bec5bb828) | 25 | 2026-11-29 | [46232497085](https://github.com/Andrews571/SAGA-Build/actions/runs/46232497085) |
| `susfs_resukisu` | [`795ea7abd1`](https://gitlab.com/simonpunk/susfs4ksu/-/commit/795ea7abd1049927665d36935b546a13a9d04a4f) | 10 | 2026-11-28 | [46182396373](https://github.com/Andrews571/SAGA-Build/actions/runs/46182396373) |
| `sukisu` | [`0ca744a888`](https://github.com/SukiSU-Ultra/SukiSU-Ultra/commit/0ca744a88835144c58d8256ebb32c279edabfcde) | 0 | — | — |
| `sukisu_builtin` | [`4bec532dd4`](https://github.com/SukiSU-Ultra/SukiSU-Ultra/commit/4bec532dd447e2852aa8932afa768255350c103a) | 20 | 2026-11-15 | [43770130885](https://github.com/Andrews571/SAGA-Build/actions/runs/43770130885) |
| `susfs_sukisu` | [`f76b81f2a6`](https://gitlab.com/simonpunk/susfs4ksu/-/commit/f76b81f2a6bf98e4029cc0c823c054edbec29803) | 23 | 2026-11-15 | [43681048288](https://github.com/Andrews571/SAGA-Build/actions/runs/43681048288) |
| `ksunext_susfs_fork` | [`038d337d07`](https://github.com/pershoot/KernelSU-Next/commit/038d337d07a856891758ad72b246374d89dccccd) | 3 | 2026-11-29 | [46253708701](https://github.com/Andrews571/SAGA-Build/actions/runs/46253708701) |
| `susfs_ksunext` | [`7c96c5b18c`](https://gitlab.com/pershoot/susfs4ksu/-/commit/7c96c5b18c66f6a8f74dc4679ec6bc0a5f3188ef) | 6 | 2026-11-29 | [46204360692](https://github.com/Andrews571/SAGA-Build/actions/runs/46204360692) |
