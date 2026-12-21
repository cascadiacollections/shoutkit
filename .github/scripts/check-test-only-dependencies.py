#!/usr/bin/env python3
"""Fail if a production target links a test-only package.

swift-custom-dump and swift-snapshot-testing are MIT and pinned exact, but
they must stay on test targets. A library target that links either of them
ships it in the app, and the in-app Licenses screen does not list test-only
notices. See DECISIONS.md (2026-12-21).

Usage: .github/scripts/check-test-only-dependencies.py [packages-dir]
"""

from __future__ import annotations

import sys
from pathlib import Path

BANNED = (
    "swift-snapshot-testing",
    "swift-custom-dump",
    "SnapshotTesting",
    "CustomDump",
    "InlineSnapshotTesting",
)


def target_blocks(text: str) -> list[tuple[str, str]]:
    """Return (kind, block) for each `.target(` and `.testTarget(` in a manifest."""
    blocks: list[tuple[str, str]] = []
    index = 0
    while True:
        library = text.find(".target(", index)
        test = text.find(".testTarget(", index)
        if library == -1 and test == -1:
            return blocks
        if test != -1 and (library == -1 or test < library):
            kind = "test"
            start = test
        else:
            kind = "library"
            start = library
        open_at = text.find("(", start)
        depth = 0
        end = None
        for cursor in range(open_at, len(text)):
            if text[cursor] == "(":
                depth += 1
            elif text[cursor] == ")":
                depth -= 1
                if depth == 0:
                    end = cursor
                    break
        if end is None:
            raise SystemExit(f"unbalanced parentheses in a target starting at {start}")
        blocks.append((kind, text[start : end + 1]))
        index = end + 1


def main() -> int:
    packages_dir = Path(sys.argv[1] if len(sys.argv) > 1 else "Packages")
    if not packages_dir.is_dir():
        print(f"error: no such directory: {packages_dir}", file=sys.stderr)
        return 2

    violations = 0
    for manifest in sorted(packages_dir.rglob("Package.swift")):
        if ".build" in manifest.parts:
            continue
        text = manifest.read_text()
        for kind, block in target_blocks(text):
            if kind != "library":
                continue
            found = [name for name in BANNED if name in block]
            if found:
                print(
                    f"error: {manifest} links test-only {', '.join(found)} from a library target",
                    file=sys.stderr,
                )
                violations += 1

    # The app target links package products from the project file. A test-only
    # product named there would ship even if every Package.swift stayed clean.
    project = Path("HolmdelApp/Holmdel.xcodeproj/project.pbxproj")
    if project.is_file():
        project_text = project.read_text()
        found = [name for name in BANNED if name in project_text]
        if found:
            print(
                f"error: {project} names test-only {', '.join(found)}",
                file=sys.stderr,
            )
            violations += 1

    if violations:
        print(f"{violations} test-only dependency violation(s).", file=sys.stderr)
        return 1

    print("Test-only dependencies stay on test targets.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
