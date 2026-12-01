#!/usr/bin/env python3
"""Comentarios dos scripts do lab: em portugues, poucos, codigo intacto (spec lab-comentarios).

Usage: script_comments.py hash | portuguese | lean [max]
"""
import ast
import hashlib
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(os.environ.get("SCRIPT_COMMENTS_ROOT") or Path(__file__).resolve().parent.parent)
FILES = [
    "larcerto.sh", "scripts/common.sh", "scripts/kolla/kolla.sh", "scripts/kolla/zorin_facts.py",
    "scripts/lab/cert.sh", "scripts/lab/ciclo.sh", "scripts/lab/clean.sh", "scripts/lab/imagem.sh",
    "scripts/lab/install.sh", "scripts/lab/ovs.sh", "scripts/lab/rede.sh", "scripts/lab/vms.sh",
    "cloud/project.sh", "tests/cloud-checks.sh", "tests/app-checks.sh",
]
HEREDOC = re.compile(r"<<-?\s*['\"]?([A-Za-z_]+)['\"]?")
INLINE = re.compile(r"\s+#\s.*$")
# Palavras que so aparecem em texto em ingles; mensagens de erro entre aspas sao ignoradas.
EN = re.compile(r"\b(the|and|with|that|when|only|never|without|from|which|is|are|not|of)\b", re.IGNORECASE)


def english_hits(text: str) -> bool:
    return bool(EN.search(re.sub(r'"[^"]*("|$)|--[a-z-]+', "", text)))


def functional(s: str) -> bool:
    return s.startswith("#!") or s.startswith("# shellcheck") or s.startswith("# -*-")


def scan(path: Path):
    """Yield (kind, lineno, text): full-line comments and code lines. Heredoc bodies are code."""
    end = None
    for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        s = line.strip()
        if end is not None:
            yield "code", n, line
            if s == end:
                end = None
            continue
        if not s:
            continue
        if s.startswith("#") and not functional(s):
            yield "comment", n, s
            continue
        m = HEREDOC.search(line) if path.suffix == ".sh" else None
        if m:
            end = m.group(1)
        yield "code", n, line


def comments(path: Path):
    for kind, n, text in scan(path):
        if kind == "comment":
            yield n, text
        elif not text.lstrip().startswith("#"):
            m = INLINE.search(text)
            if m and "'" not in text[: m.start()] and '"' not in text[: m.start()]:
                yield n, m.group(0).strip()


def code_text(path: Path) -> str:
    """Code with the comments removed by the interpreter itself: bash prints the file wrapped in a
    function with declare -f (nothing runs, strings and heredocs stay); Python compares the AST."""
    src = path.read_text(encoding="utf-8")
    keep = [l.strip() for l in src.splitlines() if functional(l.strip())]
    if path.suffix == ".py":
        return "\n".join(keep) + "\n" + ast.dump(ast.parse(src)) + "\n"
    # O arquivo sozinho tem de passar no parse: um "}" solto fecharia o envelope e rodaria o que vem depois.
    alone = subprocess.run(["bash", "--noprofile", "--norc", "-n", str(path)], capture_output=True, text=True)
    if alone.returncode != 0:
        raise SystemExit(f"{path}: bash -n: {alone.stderr.strip()}")
    wrapped = "__script_comments() {\n" + src + "\n}\ndeclare -f __script_comments\n"
    out = subprocess.run(["bash", "--noprofile", "--norc", "-n", "-c", wrapped], capture_output=True, text=True)
    if out.returncode != 0:
        raise SystemExit(f"{path}: bash -n: {out.stderr.strip()}")
    out = subprocess.run(["bash", "--noprofile", "--norc", "-c", wrapped], capture_output=True, text=True, env={"PATH": "/usr/bin:/bin"})
    if out.returncode != 0:
        raise SystemExit(f"{path}: {out.stderr.strip()}")
    return "\n".join(keep) + "\n" + out.stdout


def main() -> int:
    mode = sys.argv[1] if len(sys.argv) > 1 else "hash"
    if mode == "hash":
        for f in FILES:
            print(hashlib.sha256(code_text(ROOT / f).encode()).hexdigest(), f)
        return 0
    if mode == "portuguese":
        bad = [(f, n, t) for f in FILES for n, t in comments(ROOT / f) if english_hits(t)]
        for f, n, t in bad:
            print(f"{f}:{n}: {t}")
        return 1 if bad else 0
    if mode == "lean":
        limit = int(sys.argv[2]) if len(sys.argv) > 2 else 80
        total, missing = 0, []
        for f in FILES:
            items = list(scan(ROOT / f))
            total += sum(1 for k, _, _ in items if k == "comment")
            first = next(((k, t) for k, _, t in items if not t.strip().startswith("#!")), None)
            if not first or first[0] != "comment":
                missing.append(f)
        print(f"comment lines: {total} (max {limit})")
        for f in missing:
            print(f"no one-line header comment: {f}")
        return 0 if total <= limit and not missing else 1
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())
