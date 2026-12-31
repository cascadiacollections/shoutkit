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
    ".target",
    ".executableTarget",
    ".macro",
    ".plugin",
)

TARGET_NAMES = (
    *[(name, "library") for name in PRODUCTION_TARGETS],
    (".testTarget", "test"),
)


def _skip_comment(text: str, start: int) -> int | None:
    """Return the index just past a // or nested /* */ Swift comment starting at start."""
    length = len(text)
    if start + 1 >= length or text[start] != "/":
        return None
    nxt = text[start + 1]
    if nxt == "/":
        i = start + 2
        while i < length and text[i] != "\n":
            i += 1
        return i
    if nxt == "*":
        depth = 1
        i = start + 2
        while i < length and depth > 0:
            if i + 1 < length and text[i] == "/" and text[i + 1] == "*":
                depth += 1
                i += 2
            elif i + 1 < length and text[i] == "*" and text[i + 1] == "/":
                depth -= 1
                i += 2
            else:
                i += 1
        return i
    return None


def _skip_interpolation(text: str, open_paren: int) -> int:
    """Return the index just past the ')' matching '(' at open_paren."""
    depth = 1
    i = open_paren + 1
    length = len(text)
    while i < length:
        string_end = _skip_string_literal(text, i)
        if string_end is not None:
            i = string_end
            continue
        comment_end = _skip_comment(text, i)
        if comment_end is not None:
            i = comment_end
            continue
        ch = text[i]
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    return length


def _skip_string_literal(text: str, start: int) -> int | None:
    """Return the index just past a Swift string literal starting at start."""
    length = len(text)
    if start >= length:
        return None
    i = start
    while i < length and text[i] == "#":
        i += 1
    if i >= length or text[i] != '"':
        return None
    close_hashes = "#" * (i - start)
    escape_prefix = "\\" + close_hashes
    if text.startswith('"""', i):
        closing = '"""' + close_hashes
        i += 3
    else:
        closing = '"' + close_hashes
        i += 1
    while i < length:
        if text.startswith(escape_prefix, i):
            i += len(escape_prefix)
            if i < length:
                if text[i] == "(":
                    i = _skip_interpolation(text, i)
                    continue
                i += 1
            continue
        if text.startswith(closing, i):
            return i + len(closing)
        i += 1
    return length


def strip_swift_comments(text: str) -> str:
    """Replace // and nested /* */ Swift comments with spaces, preserving strings."""
    out: list[str] = []
    i = 0
    length = len(text)
    while i < length:
        string_end = _skip_string_literal(text, i)
        if string_end is not None:
            out.append(text[i:string_end])
            i = string_end
            continue
        ch = text[i]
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
        string_end = _skip_string_literal(text, i)
        if string_end is not None:
            i = string_end
            continue
        ch = text[i]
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
        string_end = _skip_string_literal(text, i)
        if string_end is not None:
            i = string_end
            continue
        if text[i] == ".":
            for name, kind in TARGET_NAMES:
                if text.startswith(name, i):
                    after = i + len(name)
                    while after < length and text[after].isspace():
                        after += 1
                    if after < length and text[after] == "(":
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

    # 4b. Whitespace or comments before '(' must not bypass the production target check.
    ws_manifest = """
    let package = Package(
        targets: [
            .target /* spaced */ (
                name: "Leaky",
                dependencies: ["SnapshotTesting"]
            ),
        ]
    )
    """
    ws_blocks = target_blocks(ws_manifest)
    check(
        len(ws_blocks) == 1
        and ws_blocks[0][0] == "library"
        and "SnapshotTesting" in ws_blocks[0][1],
        "whitespace or comment before '(' must not hide .target(",
    )

    # 4c. Extended (raw) string literals with trailing backslashes or inner quotes must parse cleanly.
    raw_string_manifest = r'''
    let package = Package(
        targets: [
            .target(
                name: #"Foo\"#,
                dependencies: ["SnapshotTesting"]
            ),
            .target(
                name: #"Bar) "Baz" // .target("#,
                dependencies: ["CustomDump"]
            ),
        ]
    )
    '''
    raw_blocks = target_blocks(raw_string_manifest)
    check(
        len(raw_blocks) == 2
        and "SnapshotTesting" in raw_blocks[0][1]
        and "CustomDump" in raw_blocks[1][1],
        "extended string literals must not break target scanning",
    )

    # 4d. String interpolation containing nested strings, parens, or comments must not close early.
    interp_manifest = r'''
    let package = Package(
        targets: [
            .target(
                name: "pkg-\(")")",
                dependencies: ["SnapshotTesting"]
            ),
            .target(
                name: "pkg-\(foo("a)b"))",
                dependencies: ["CustomDump"]
            ),
            .target(
                name: #"\#("a\"#)")"#,
                dependencies: ["SnapshotTesting"]
            ),
            .target(
                name: "cmt-\(/* ) */ "x)y")",
                dependencies: ["InlineSnapshotTesting"]
            ),
            .target(
                name: """
                ml-\(")")
                """,
                dependencies: ["SnapshotTesting"]
            ),
            .target(
                name: #"\(")")"#,
                dependencies: ["CustomDump"]
            ),
        ]
    )
    '''
    interp_blocks = target_blocks(interp_manifest)
    check(
        len(interp_blocks) == 6
        and "SnapshotTesting" in interp_blocks[0][1]
        and "CustomDump" in interp_blocks[1][1]
        and "SnapshotTesting" in interp_blocks[2][1]
        and "InlineSnapshotTesting" in interp_blocks[3][1]
        and "SnapshotTesting" in interp_blocks[4][1]
        and "CustomDump" in interp_blocks[5][1],
        "string interpolation must not truncate .target( before banned dependencies",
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
