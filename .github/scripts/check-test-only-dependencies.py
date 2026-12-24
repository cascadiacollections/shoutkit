#!/usr/bin/env python3
"""Fail if a production target links a test-only package.

swift-custom-dump and swift-snapshot-testing are MIT and pinned exact, but
they must stay on test targets. A production target that links either of them
ships it in the app, and the in-app Licenses screen does not list test-only
notices. See DECISIONS.md (2026-12-21).

Usage:
    .github/scripts/check-test-only-dependencies.py [packages-dir]
    .github/scripts/check-test-only-dependencies.py --self-test
"""

from __future__ import annotations

import shutil
import sys
import tempfile
from pathlib import Path

BANNED = (
    "swift-snapshot-testing",
    "swift-custom-dump",
    "SnapshotTesting",
    "CustomDump",
    "InlineSnapshotTesting",
)

PRODUCTION_TARGETS = (
    ".target(",
    ".executableTarget(",
    ".macro(",
    ".plugin(",
)

TARGET_PREFIXES = (
    *[(prefix, "library") for prefix in PRODUCTION_TARGETS],
    (".testTarget(", "test"),
)


def strip_swift_comments(text: str) -> str:
    """Replace // and nested /* */ Swift comments with spaces, preserving strings."""
    out: list[str] = []
    i = 0
    length = len(text)
    while i < length:
        ch = text[i]
        if text.startswith('"""', i):
            out.append('"""')
            i += 3
            while i < length:
                if text[i] == "\\" and i + 1 < length:
                    out.append(text[i : i + 2])
                    i += 2
                    continue
                if text.startswith('"""', i):
                    out.append('"""')
                    i += 3
                    break
                out.append(text[i])
                i += 1
            continue
        if ch == '"':
            out.append(ch)
            i += 1
            while i < length:
                c = text[i]
                out.append(c)
                i += 1
                if c == "\\" and i < length:
                    out.append(text[i])
                    i += 1
                elif c == '"':
                    break
            continue
        if ch == "/" and i + 1 < length and text[i + 1] == "/":
            while i < length and text[i] != "\n":
                out.append(" ")
                i += 1
            continue
        if ch == "/" and i + 1 < length and text[i + 1] == "*":
            depth = 1
            out.append("  ")
            i += 2
            while i < length and depth > 0:
                if text[i] == "/" and i + 1 < length and text[i + 1] == "*":
                    depth += 1
                    out.append("  ")
                    i += 2
                elif text[i] == "*" and i + 1 < length and text[i + 1] == "/":
                    depth -= 1
                    out.append("  ")
                    i += 2
                else:
                    out.append("\n" if text[i] == "\n" else " ")
                    i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def _find_matching_paren(text: str, open_at: int) -> int | None:
    """Find the ')' matching the '(' at open_at, ignoring parens in string literals."""
    depth = 0
    i = open_at
    length = len(text)
    while i < length:
        if text.startswith('"""', i):
            i += 3
            while i < length:
                if text[i] == "\\" and i + 1 < length:
                    i += 2
                    continue
                if text.startswith('"""', i):
                    i += 3
                    break
                i += 1
            continue
        ch = text[i]
        if ch == '"':
            i += 1
            while i < length:
                c = text[i]
                i += 1
                if c == "\\" and i < length:
                    i += 1
                elif c == '"':
                    break
            continue
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return None


def _find_next_target(text: str, start: int) -> tuple[int, str] | None:
    """Find the next target constructor starting at or after start, skipping strings."""
    i = start
    length = len(text)
    while i < length:
        if text.startswith('"""', i):
            i += 3
            while i < length:
                if text[i] == "\\" and i + 1 < length:
                    i += 2
                    continue
                if text.startswith('"""', i):
                    i += 3
                    break
                i += 1
            continue
        if text[i] == '"':
            i += 1
            while i < length:
                c = text[i]
                i += 1
                if c == "\\" and i < length:
                    i += 1
                elif c == '"':
                    break
            continue
        if text[i] == ".":
            for prefix, kind in TARGET_PREFIXES:
                if text.startswith(prefix, i):
                    return i, kind
        i += 1
    return None


def target_blocks(text: str) -> list[tuple[str, str]]:
    """Return (kind, block) for each production target and `.testTarget(` in a manifest."""
    cleaned = strip_swift_comments(text)
    blocks: list[tuple[str, str]] = []
    index = 0
    while True:
        found = _find_next_target(cleaned, index)
        if found is None:
            return blocks
        best_pos, best_kind = found
        open_at = cleaned.find("(", best_pos)
        end = _find_matching_paren(cleaned, open_at)
        if end is None:
            raise SystemExit(f"unbalanced parentheses in a target starting at {best_pos}")
        blocks.append((best_kind, cleaned[best_pos : end + 1]))
        index = end + 1


def check_packages(packages_dir: Path) -> list[str]:
    """Return violation messages for manifests under packages_dir and sibling project."""
    errors: list[str] = []
    for manifest in sorted(packages_dir.rglob("Package.swift")):
        if ".build" in manifest.parts:
            continue
        text = manifest.read_text()
        for kind, block in target_blocks(text):
            if kind != "library":
                continue
            found = [name for name in BANNED if name in block]
            if found:
                errors.append(
                    f"error: {manifest} links test-only {', '.join(found)} from a library target"
                )

    # The app target links package products from the project file. A test-only
    # product named there would ship even if every Package.swift stayed clean.
    project = packages_dir.resolve().parent / "HolmdelApp/Holmdel.xcodeproj/project.pbxproj"
    if project.is_file():
        project_text = project.read_text()
        found = [name for name in BANNED if name in project_text]
        if found:
            errors.append(f"error: {project} names test-only {', '.join(found)}")

    return errors


def self_test() -> int:
    failures = 0

    def check(condition: bool, label: str) -> None:
        nonlocal failures
        if not condition:
            print(f"FAIL: {label}", file=sys.stderr)
            failures += 1

    # 1. Comment with unmatched ')' before a banned dependency must not truncate the target.
    comment_paren_manifest = """
    let package = Package(
        targets: [
            .target(
                name: "Leaky",
                // 1) see DECISIONS.md
                dependencies: ["SnapshotTesting"]
            ),
        ]
    )
    """
    blocks = target_blocks(comment_paren_manifest)
    check(
        len(blocks) == 1 and blocks[0][0] == "library" and "SnapshotTesting" in blocks[0][1],
        "unmatched ')' in a line comment must not truncate .target(",
    )

    # 2. Block comments (including nested) mentioning a banned name or .target( are ignored.
    comment_clean_manifest = """
    // Mentioning .target( in a comment must not fail parsing.
    let package = Package(
        targets: [
            .target(
                name: "Clean",
                /* outer /* nested ) */ SnapshotTesting belongs on testTarget */
                dependencies: []
            ),
            .testTarget(
                name: "CleanTests",
                dependencies: ["Clean", "SnapshotTesting", "CustomDump"]
            ),
        ]
    )
    """
    clean_blocks = target_blocks(comment_clean_manifest)
    check(
        len(clean_blocks) == 2
        and clean_blocks[0][0] == "library"
        and "SnapshotTesting" not in clean_blocks[0][1]
        and clean_blocks[1][0] == "test",
        "comments naming banned packages or .target( must not cause false positives",
    )

    # 3. String literal containing ')' must not truncate the target before a banned dependency.
    string_paren_manifest = """
    let package = Package(
        targets: [
            .target(
                name: "Has)Paren",
                dependencies: ["CustomDump"]
            ),
        ]
    )
    """
    string_blocks = target_blocks(string_paren_manifest)
    check(
        len(string_blocks) == 1 and "CustomDump" in string_blocks[0][1],
        "string literal containing ')' must not truncate .target(",
    )

    # 4. Non-test production target kinds (.executableTarget, .macro, .plugin) are checked.
    for ctor in (".executableTarget(", ".macro(", ".plugin("):
        manifest = f"""
        let package = Package(
            targets: [
                {ctor}
                    name: "Tool",
                    dependencies: ["InlineSnapshotTesting"]
                ),
            ]
        )
        """
        ctor_blocks = target_blocks(manifest)
        check(
            len(ctor_blocks) == 1
            and ctor_blocks[0][0] == "library"
            and "InlineSnapshotTesting" in ctor_blocks[0][1],
            f"{ctor} must be checked as a production target",
        )

    # 5. Custom packages_dir checks its sibling HolmdelApp project, not CWD.
    tmp = Path(tempfile.mkdtemp(prefix="test-only-deps-"))
    try:
        pkg_dir = tmp / "Packages" / "Sample"
        pkg_dir.mkdir(parents=True)
        (pkg_dir / "Package.swift").write_text(comment_paren_manifest, encoding="utf-8")
        check(bool(check_packages(tmp / "Packages")), "leaky temp package fails check_packages")

        (pkg_dir / "Package.swift").write_text(comment_clean_manifest, encoding="utf-8")
        check(not check_packages(tmp / "Packages"), "clean temp package passes check_packages")

        pbx = tmp / "HolmdelApp" / "Holmdel.xcodeproj" / "project.pbxproj"
        pbx.parent.mkdir(parents=True)
        pbx.write_text('name = "SnapshotTesting";\n', encoding="utf-8")
        check(
            bool(check_packages(tmp / "Packages")),
            "sibling project.pbxproj naming a banned package fails check_packages",
        )
    finally:
        shutil.rmtree(tmp)

    # 6. Live repository tree stays clean.
    repo_root = Path(__file__).resolve().parents[2]
    check(not check_packages(repo_root / "Packages"), "live repository Packages stay clean")

    if failures:
        print(f"{failures} self-test failure(s).", file=sys.stderr)
        return 1
    print("check-test-only-dependencies.py --self-test passed.")
    return 0


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    if args == ["--self-test"]:
        return self_test()
    packages_dir = Path(args[0] if args else "Packages")
    if not packages_dir.is_dir():
        print(f"error: no such directory: {packages_dir}", file=sys.stderr)
        return 2

    errors = check_packages(packages_dir)
    if errors:
        for message in errors:
            print(message, file=sys.stderr)
        print(f"{len(errors)} test-only dependency violation(s).", file=sys.stderr)
        return 1

    print("Test-only dependencies stay on test targets.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
