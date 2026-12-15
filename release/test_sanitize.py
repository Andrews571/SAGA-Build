#!/usr/bin/env python3
"""Testes do sanitizador (briefing 5.2: 'cubra com testes — entradas reais
de commits de kernel'). Roda com: python3 release/test_sanitize.py"""

import sys
import os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from sanitize import sanitize_commit_text

CASES = [
    # (nome, entrada, o que NÃO pode aparecer na saída)
    ("hash solto no subject", "f2f1c4d arm: fix scheduling", ["f2f1c4d"]),
    ("hash longo no corpo", "backport of 1a2b3c4d5e6f7a8b9c0d", ["1a2b3c4d5e6f"]),
    ("cherry picked", "mm: thp: fix\n\n(cherry picked from commit 1234567890abcdef1234567890abcdef12345678)", ["1234567890abcdef"]),
    ("link", "see https://github.com/torvalds/linux/commit/abcdef1234567 for details", ["https://", "abcdef1234567"]),
    ("link www", "doc at www.kernel.org/doc", ["www.kernel.org"]),
    ("signed-off", "net: patch\n\nSigned-off-by: John Doe <john@doe.org>\nSigned-off-by: Jane <jane@kernel.org>", ["Signed-off-by", "john@doe.org", "jane@kernel.org"]),
    ("link: gerrit", "arm64: mm\n\nLink: https://git.kernel.org/xyz\nChange-Id: Iabc123def456", ["Link:", "Change-Id:", "git.kernel.org"]),
    ("bug trailer", "fix null ptr\n\nBug: 1234567", ["Bug:", "1234567"]),
    ("ref pr", "sched: fix util_avg (#123)", ["(#123)"]),
    ("fixes sha", "mm: fix\n\nFixes: abc1234def5678", ["Fixes:", "abc1234"]),
    ("email inline", "reported by foo@bar.com, fixed here", ["foo@bar.com"]),
]

KEEP_CASES = [
    ("conteúdo mantido", "sched/fair: fix imbalance computation\n\nThe calculation was wrong when the CPU was idle.",
     ["sched/fair: fix imbalance computation", "The calculation was wrong when the CPU was idle."]),
    ("texto sem hash intocado", "net: tcp: bump default congestion window\n\nSimple constant change, no behavior surprises expected.",
     ["bump default congestion window", "Simple constant change"]),
]

fails = 0
for name, text, must_not in CASES:
    out = sanitize_commit_text(text)
    for needle in must_not:
        if needle in out:
            print(f"FAIL [{name}]: '{needle}' ainda presente em: {out!r}")
            fails += 1

for name, text, must_have in KEEP_CASES:
    out = sanitize_commit_text(text)
    for needle in must_have:
        if needle not in out:
            print(f"FAIL [{name}]: '{needle}' foi removido — deveria permanecer em: {out!r}")
            fails += 1

if fails:
    print(f"\n{fails} falha(s)")
    sys.exit(1)
print(f"OK: {len(CASES)} casos passaram")
