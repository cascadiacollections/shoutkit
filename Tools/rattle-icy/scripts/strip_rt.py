#!/usr/bin/env python3
"""Turn the proved Rattle dialect source into rustc-compatible Rust.

Rattle contracts (`requires` / `ensures`), `prove!`, and crate attributes that
rustc does not know are removed. The remaining code is the same framing logic.
"""

from __future__ import annotations

import pathlib
import sys

DROP_PREFIXES = (
    "#![targets",
    "#![dialect",
    "#![never_panics]",
    "#[unconfined]",
)


def strip(text: str) -> str:
    out: list[str] = []
    skipping_clause = False
    for line in text.splitlines(keepends=True):
        stripped = line.lstrip()
        if any(stripped.startswith(p) for p in DROP_PREFIXES):
            continue
        if skipping_clause:
            if "{" in line and "}" in line:
                skipping_clause = False
            elif line.strip().endswith("}"):
                skipping_clause = False
            continue
        if stripped.startswith("ensures ") or stripped.startswith("requires "):
            if "{" in line and "}" not in line.split("{", 1)[1]:
                skipping_clause = True
            continue
        if stripped.startswith("prove!"):
            continue
        if stripped.startswith("//!"):
            out.append(line.replace("//!", "//", 1))
            continue
        out.append(line)
    return "".join(out)


def drop_main(text: str) -> str:
    marker = "fn main()"
    idx = text.find(marker)
    if idx == -1:
        return text
    # Drop the unconfined main and the comment immediately above it.
    head = text[:idx]
    comment = head.rfind("/// Built-in vectors")
    if comment != -1:
        head = head[:comment]
    return head.rstrip() + "\n"


def main() -> int:
    if len(sys.argv) not in (3, 4):
        print("usage: strip_rt.py INPUT.rt OUTPUT.rs [--lib|--cabi]", file=sys.stderr)
        return 2
    src = strip(pathlib.Path(sys.argv[1]).read_text())
    if len(sys.argv) == 4 and sys.argv[3] == "--lib":
        src = drop_main(src)
    if len(sys.argv) == 4 and sys.argv[3] == "--cabi":
        src = drop_main(src)
        src = "\n".join(
            line for line in src.splitlines() if not line.startswith("#![")
        ) + "\n"
    out = pathlib.Path(sys.argv[2])
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(src)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
