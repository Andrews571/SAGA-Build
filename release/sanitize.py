#!/usr/bin/env python3
"""Sanitizador de mensagens de commit para saída pública (briefing 5.2).

O que sai em lugar público (Telegram, Telegraph, changelog do post,
saga-release.json, BUILD-INFO.md) nunca pode conter: hashes, links,
trailers de Gerrit/e-mail, referências a issues. Este módulo recebe o
texto de UMA mensagem de commit (ou um bloco com várias) e devolve só o
conteúdo.

Uso como script:
    echo "$commit_msg" | python3 release/sanitize.py
    python3 release/sanitize.py arquivo.txt

Uso como módulo:
    from sanitize import sanitize_commit_text, sanitize_block
"""

import re
import sys

# Linhas inteiras a descartar (trailers de Gerrit + assinaturas)
_DROP_LINES = (
    r"^\(?cherry picked from commit .*\)?$",
    r"^commit [0-9a-f]{7,40}$",
    r"^Link:.*$",
    r"^Change-Id:.*$",
    r"^Bug:.*$",
    r"^Reported-by:.*$",
    r"^Tested-by:.*$",
    r"^Reviewed-by:.*$",
    r"^Acked-by:.*$",
    r"^Suggested-by:.*$",
    r"^Co-developed-by:.*$",
    r"^Signed-off-by:.*$",
)
_DROP_LINES_RE = re.compile("|".join(_DROP_LINES), re.IGNORECASE)

# Padrões a limpar DENTRO de linhas que ficam
_URL_RE = re.compile(r"https?://\S+|www\.\S+")
_HASH_RE = re.compile(r"\b[0-9a-f]{7,40}\b")
_EMAIL_RE = re.compile(r"[\w.+-]+@[\w-]+\.[\w.]+")
_REF_RE = re.compile(r"\(#\d+\)")          # referência a PR/issue do GitHub
_FIXES_RE = re.compile(r"(?i)\bfixes:?\s*[0-9a-f]{7,40}\b")


def sanitize_line(line: str) -> str:
    if _DROP_LINES_RE.match(line.strip()):
        return ""
    out = _URL_RE.sub("", line)
    out = _FIXES_RE.sub("", out)
    out = _HASH_RE.sub("", out)
    out = _EMAIL_RE.sub("", out)
    out = _REF_RE.sub("", out)
    # colapsa espaços duplos criados pelas remoções
    out = re.sub(r"  +", " ", out).strip()
    return out


def sanitize_commit_text(text: str) -> str:
    """Sanitiza UMA mensagem de commit (ou bloco pequeno): mantém o corpo,
    remove hashes/links/trailers/e-mails/refs. Linhas vazias em excesso são
    colapsadas."""
    lines = [sanitize_line(ln) for ln in text.splitlines()]
    out = "\n".join(lines)
    out = re.sub(r"\n{3,}", "\n\n", out).strip()
    return out


def sanitize_block(block: str) -> str:
    """Igual a sanitize_commit_text — existe para legibilidade nos callers."""
    return sanitize_commit_text(block)


def main() -> int:
    if len(sys.argv) > 1:
        with open(sys.argv[1], encoding="utf-8") as f:
            print(sanitize_commit_text(f.read()))
    else:
        print(sanitize_commit_text(sys.stdin.read()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
