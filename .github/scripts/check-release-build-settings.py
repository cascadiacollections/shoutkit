#!/usr/bin/env python3
"""Fail when a shipping Xcode config would inflate the Release binary.

ENABLE_TESTABILITY = YES passes -enable-testing to swiftc. Debug turns it on
so tests can reach internal symbols. The same value on Release, Beta, or any
other configuration keeps those symbols and blocks optimizations, and the
build still succeeds. STRIP_INSTALLED_PRODUCT defaults to YES, which strips
the symbol table from the installed product. NO leaves that table in place.
Debug may set NO (the old Xcode Debug template does). Any other configuration
must not, and omitting the setting is fine.

Reads HolmdelApp/Holmdel.xcodeproj/project.pbxproj and HolmdelApp/Config/*.xcconfig.
An assignment is Debug-only when it sits in a configuration named Debug, in
Debug.xcconfig, or under a [config=Debug] / [config=Debug*] condition and no
other config condition. Runs on Linux; it only reads text.

    python3 .github/scripts/check-release-build-settings.py
    python3 .github/scripts/check-release-build-settings.py --self-test
"""

from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

PBX_REL = Path("HolmdelApp/Holmdel.xcodeproj/project.pbxproj")
CONFIG_DIR = Path("HolmdelApp/Config")
REPO_ROOT = Path(__file__).resolve().parents[2]

TESTABILITY = "ENABLE_TESTABILITY"
STRIP = "STRIP_INSTALLED_PRODUCT"


@dataclass(frozen=True)
class Assignment:
    path: str
    line: int
    key: str
    value: str
    debug_only: bool
    detail: str


@dataclass(frozen=True)
class Finding:
    path: str
    line: int
    message: str


@dataclass(frozen=True)
class Scan:
    assignments: tuple[Assignment, ...]
    findings: tuple[Finding, ...]
    configurations: int
    xcconfigs: int


def strip_comments(text: str) -> str:
    """Replace // and /* */ comments with spaces. Newlines stay put."""
    out: list[str] = []
    i = 0
    length = len(text)
    in_string = False
    escape = False
    while i < length:
        ch = text[i]
        if in_string:
            out.append(ch)
            if escape:
                escape = False
            elif ch == "\\":
                escape = True
            elif ch == '"':
                in_string = False
            i += 1
            continue
        if ch == '"':
            in_string = True
            out.append(ch)
            i += 1
            continue
        if ch == "/" and i + 1 < length and text[i + 1] == "/":
            while i < length and text[i] != "\n":
                out.append(" ")
                i += 1
            continue
        if ch == "/" and i + 1 < length and text[i + 1] == "*":
            out.append(" ")
            out.append(" ")
            i += 2
            while i < length and not (text[i] == "*" and i + 1 < length and text[i + 1] == "/"):
                out.append("\n" if text[i] == "\n" else " ")
                i += 1
            if i < length:
                out.append(" ")
                out.append(" ")
                i += 2
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def _matching_brace(text: str, open_index: int) -> int:
    if text[open_index] != "{":
        raise ValueError("expected '{' while reading the Xcode project")
    depth = 0
    in_string = False
    escape = False
    for index in range(open_index, len(text)):
        ch = text[index]
        if in_string:
            if escape:
                escape = False
            elif ch == "\\":
                escape = True
            elif ch == '"':
                in_string = False
            continue
        if ch == '"':
            in_string = True
            continue
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return index
    raise ValueError("unbalanced '{' in the Xcode project")


def _object_open_brace(text: str, isa_index: int) -> int:
    search_end = isa_index
    while True:
        brace = text.rfind("{", 0, search_end)
        if brace < 0:
            raise ValueError("XCBuildConfiguration has no opening '{'")
        between = text[brace + 1 : isa_index]
        if "{" not in between and "}" not in between and '"' not in between:
            return brace
        search_end = brace


def _line_at(text: str, index: int) -> int:
    return text.count("\n", 0, index) + 1


def _unquote(value: str) -> str:
    text = value.strip()
    if len(text) >= 2 and text[0] == '"' and text[-1] == '"':
        return text[1:-1].strip()
    return text


def _split_assignment(statement: str) -> tuple[str, str] | None:
    """Split on the assignment '=', ignoring '=' inside brackets or strings."""
    depth = 0
    in_string = False
    escape = False
    for index, ch in enumerate(statement):
        if in_string:
            if escape:
                escape = False
            elif ch == "\\":
                escape = True
            elif ch == '"':
                in_string = False
            continue
        if ch == '"':
            in_string = True
            continue
        if ch == "[":
            depth += 1
            continue
        if ch == "]":
            depth = max(0, depth - 1)
            continue
        if ch == "=" and depth == 0:
            return statement[:index], statement[index + 1 :]
    return None


def _parse_key(left: str) -> tuple[str, tuple[tuple[str, str], ...]] | None:
    text = left.strip()
    if text.startswith('"') and text.endswith('"') and len(text) >= 2:
        text = text[1:-1].strip()
    if not text or not (text[0].isalpha() or text[0] == "_"):
        return None
    name_end = 1
    while name_end < len(text) and (text[name_end].isalnum() or text[name_end] == "_"):
        name_end += 1
    name = text[:name_end]
    rest = text[name_end:].strip()
    if not rest:
        return name, ()
    conditions: list[tuple[str, str]] = []
    cursor = 0
    while cursor < len(rest):
        while cursor < len(rest) and rest[cursor].isspace():
            cursor += 1
        if cursor >= len(rest):
            break
        if rest[cursor] != "[":
            return None
        close = rest.find("]", cursor + 1)
        if close < 0:
            return None
        group = rest[cursor + 1 : close]
        if "[" in group:
            return None
        for raw in group.split(","):
            if "=" not in raw:
                continue
            key, value = raw.split("=", 1)
            conditions.append((key.strip(), value.strip()))
        cursor = close + 1
    return name, tuple(conditions)


def _normalize_value(raw: str) -> str:
    value = raw.strip()
    if value.endswith(";"):
        value = value[:-1].strip()
    return _unquote(value)


def is_debug_config_pattern(pattern: str) -> bool:
    """True for the Debug configuration and the xcconfig wildcard that names it."""
    return pattern == "Debug" or pattern == "Debug*"


def is_debug_only(implicit_debug: bool, conditions: tuple[tuple[str, str], ...]) -> bool:
    patterns = [value for key, value in conditions if key == "config"]
    if patterns:
        return all(is_debug_config_pattern(pattern) for pattern in patterns)
    return implicit_debug


def _split_statements(text: str) -> list[tuple[int, str]]:
    """Split on ';' at parenthesis depth 0. Line numbers are 1-based in text."""
    statements: list[tuple[int, str]] = []
    buf: list[str] = []
    start_line: int | None = None
    line = 1
    paren = 0
    in_string = False
    escape = False

    def flush() -> None:
        nonlocal buf, start_line
        statement = "".join(buf).strip()
        if statement and start_line is not None:
            statements.append((start_line, statement))
        buf = []
        start_line = None

    for ch in text:
        if in_string:
            if start_line is None:
                start_line = line
            buf.append(ch)
            if escape:
                escape = False
            elif ch == "\\":
                escape = True
            elif ch == '"':
                in_string = False
            if ch == "\n":
                line += 1
            continue
        if ch == '"':
            if start_line is None:
                start_line = line
            in_string = True
            buf.append(ch)
            continue
        if ch == "(":
            if start_line is None:
                start_line = line
            paren += 1
            buf.append(ch)
            continue
        if ch == ")":
            if start_line is None:
                start_line = line
            paren = max(0, paren - 1)
            buf.append(ch)
            continue
        if ch == ";" and paren == 0:
            flush()
            continue
        if ch == "\n":
            if buf:
                buf.append(ch)
            line += 1
            continue
        if ch in " \t" and not buf:
            continue
        if start_line is None:
            start_line = line
        buf.append(ch)
    return statements


def _logical_lines(text: str) -> list[tuple[int, str]]:
    """Join xcconfig lines continued with a trailing backslash."""
    result: list[tuple[int, str]] = []
    buf: list[str] = []
    start_line = 1
    for number, line in enumerate(text.split("\n"), start=1):
        piece = line.rstrip()
        continued = piece.endswith("\\")
        if continued:
            piece = piece[:-1].rstrip()
        if not buf:
            start_line = number
        buf.append(piece.strip())
        if continued:
            continue
        joined = " ".join(part for part in buf if part).strip()
        buf = []
        if joined:
            result.append((start_line, joined))
    if buf:
        joined = " ".join(part for part in buf if part).strip()
        if joined:
            result.append((start_line, joined))
    return result


def _consider(
    assignments: list[Assignment],
    *,
    path: str,
    line: int,
    key: str,
    value: str,
    conditions: tuple[tuple[str, str], ...],
    implicit_debug: bool,
    config_name: str | None,
    kind: str,
) -> None:
    if key not in (TESTABILITY, STRIP):
        return
    if value.startswith("("):
        return
    debug_only = is_debug_only(implicit_debug, conditions)
    configs = [item for name, item in conditions if name == "config"]
    if configs:
        where = "for " + ", ".join(f"config={item}" for item in configs)
    elif kind == "pbxproj":
        where = f"in the {config_name or 'unnamed'} configuration"
    else:
        where = f"in {Path(path).name}, with no configuration condition"
    detail = f"{path}:{line} ({where})"
    assignments.append(
        Assignment(
            path=path,
            line=line,
            key=key,
            value=value,
            debug_only=debug_only,
            detail=detail,
        )
    )


def _assignment_from_statement(
    statement: str,
    *,
    path: str,
    line: int,
    implicit_debug: bool,
    config_name: str | None,
    kind: str,
    assignments: list[Assignment],
) -> None:
    split = _split_assignment(statement)
    if split is None:
        return
    parsed = _parse_key(split[0])
    if parsed is None:
        return
    key, conditions = parsed
    _consider(
        assignments,
        path=path,
        line=line,
        key=key,
        value=_normalize_value(split[1]),
        conditions=conditions,
        implicit_debug=implicit_debug,
        config_name=config_name,
        kind=kind,
    )


def _configuration_name(body: str, settings_span: tuple[int, int] | None) -> str | None:
    if settings_span is None:
        region = body
    else:
        region = body[: settings_span[0]] + body[settings_span[1] :]
    prefix = "name"
    for line in region.split("\n"):
        stripped = line.strip()
        if not stripped.startswith(prefix):
            continue
        rest = stripped[len(prefix) :].lstrip()
        if not rest.startswith("="):
            continue
        raw = rest[1:].strip()
        if raw.endswith(";"):
            raw = raw[:-1].strip()
        if raw:
            return _unquote(raw)
    return None


def scan_pbxproj(path: str, text: str) -> tuple[tuple[str, ...], tuple[Assignment, ...]]:
    """Return configuration names and the two settings this check cares about."""
    raw = text.replace("\r\n", "\n").replace("\r", "\n")
    stripped = strip_comments(raw)
    names: list[str] = []
    assignments: list[Assignment] = []
    needle = "isa = XCBuildConfiguration;"
    search = 0
    while True:
        index = stripped.find(needle, search)
        if index < 0:
            break
        brace = _object_open_brace(stripped, index)
        end = _matching_brace(stripped, brace)
        body = stripped[brace + 1 : end]
        marker = "buildSettings"
        settings_at = body.find(marker)
        settings_span: tuple[int, int] | None = None
        settings = ""
        settings_line = 1
        if settings_at >= 0:
            equals = body.find("=", settings_at + len(marker))
            open_rel = body.find("{", equals if equals >= 0 else settings_at)
            if open_rel < 0:
                raise ValueError(f"buildSettings in {path} has no '{{'")
            open_abs = brace + 1 + open_rel
            close_abs = _matching_brace(stripped, open_abs)
            settings = stripped[open_abs + 1 : close_abs]
            settings_line = _line_at(stripped, open_abs + 1)
            settings_span = (open_rel, close_abs - (brace + 1))
        name = _configuration_name(body, settings_span)
        names.append(name or "")
        implicit_debug = name == "Debug"
        for local_line, statement in _split_statements(settings):
            _assignment_from_statement(
                statement,
                path=path,
                line=settings_line + local_line - 1,
                implicit_debug=implicit_debug,
                config_name=name,
                kind="pbxproj",
                assignments=assignments,
            )
        search = end + 1
    if needle in raw and not names:
        raise ValueError(f"found XCBuildConfiguration entries in {path} but parsed none")
    return tuple(names), tuple(assignments)


def scan_xcconfig(path: str, text: str) -> tuple[Assignment, ...]:
    raw = text.replace("\r\n", "\n").replace("\r", "\n")
    implicit_debug = Path(path).name == "Debug.xcconfig"
    assignments: list[Assignment] = []
    for line_number, line in _logical_lines(strip_comments(raw)):
        if line.startswith("#"):
            continue
        _assignment_from_statement(
            line,
            path=path,
            line=line_number,
            implicit_debug=implicit_debug,
            config_name="Debug" if implicit_debug else None,
            kind="xcconfig",
            assignments=assignments,
        )
    return tuple(assignments)


def _finding(assignment: Assignment) -> Finding | None:
    value = assignment.value.upper()
    if assignment.debug_only:
        return None
    if assignment.key == TESTABILITY and value == "YES":
        message = (
            f"ENABLE_TESTABILITY = {assignment.value} at {assignment.detail}. "
            "Debug is the only configuration that may enable testability. "
            "A shipping build passes -enable-testing to swiftc, which keeps "
            "internal symbols and blocks optimizations that shrink the binary."
        )
    elif assignment.key == STRIP and value == "NO":
        message = (
            f"STRIP_INSTALLED_PRODUCT = {assignment.value} at {assignment.detail}. "
            "Xcode defaults to YES, which strips the symbol table from the installed "
            "product. NO belongs only on Debug; leave the setting unset everywhere else."
        )
    else:
        return None
    return Finding(path=assignment.path, line=assignment.line, message=message)


def scan_root(root: Path) -> Scan:
    pbx_path = root / PBX_REL
    if not pbx_path.is_file():
        raise FileNotFoundError(
            f"missing {PBX_REL.as_posix()}. The release build-settings check has nothing to read."
        )
    config_dir = root / CONFIG_DIR
    if not config_dir.is_dir():
        raise FileNotFoundError(f"missing {CONFIG_DIR.as_posix()}.")
    xcconfig_paths = sorted(path for path in config_dir.glob("*.xcconfig") if path.is_file())
    if not xcconfig_paths:
        raise FileNotFoundError(
            f"no *.xcconfig files in {CONFIG_DIR.as_posix()}. "
            "Refusing to pass without the shipping configs."
        )
    names, assignments = scan_pbxproj(PBX_REL.as_posix(), pbx_path.read_text(encoding="utf-8"))
    collected = list(assignments)
    for path in xcconfig_paths:
        relative = path.relative_to(root).as_posix()
        collected.extend(scan_xcconfig(relative, path.read_text(encoding="utf-8")))
    findings = tuple(finding for item in collected if (finding := _finding(item)) is not None)
    return Scan(
        assignments=tuple(collected),
        findings=findings,
        configurations=len(names),
        xcconfigs=len(xcconfig_paths),
    )


def _report(scan: Scan) -> int:
    if scan.findings:
        for finding in scan.findings:
            print(f"::error file={finding.path},line={finding.line}::{finding.message}")
        print(f"{len(scan.findings)} shipping build-setting violation(s).")
        return 1
    debug_flags = sum(
        1
        for item in scan.assignments
        if item.key == TESTABILITY and item.value.upper() == "YES" and item.debug_only
    )
    print(
        "Release build settings OK: "
        f"{scan.configurations} build configurations, {scan.xcconfigs} xcconfig files, "
        f"{debug_flags} Debug ENABLE_TESTABILITY = YES."
    )
    return 0


def main(argv: list[str]) -> int:
    if argv == ["--self-test"]:
        return self_test()
    if argv:
        print(
            f"usage: {Path(sys.argv[0]).name} [--self-test]",
            file=sys.stderr,
        )
        return 2
    try:
        scan = scan_root(Path.cwd())
    except (OSError, ValueError) as exc:
        print(f"::error::{exc}")
        return 2
    return _report(scan)


def _minimal_project(settings_by_config: dict[str, str]) -> str:
    blocks = []
    for index, (name, settings) in enumerate(settings_by_config.items()):
        blocks.append(
            f"\t\tID{index} /* {name} */ = {{\n"
            f"\t\t\tisa = XCBuildConfiguration;\n"
            f"\t\t\tbuildSettings = {{\n"
            f"{settings}"
            f"\t\t\t}};\n"
            f"\t\t\tname = {name};\n"
            f"\t\t}};\n"
        )
    return "/* Begin XCBuildConfiguration section */\n" + "".join(blocks)


class _Check:
    def __init__(self) -> None:
        self.failures: list[str] = []

    def that(self, condition: bool, message: str) -> None:
        if condition:
            print(f"ok   {message}")
            return
        self.failures.append(message)
        print(f"FAIL {message}")


def _scan_case(pbx: str, configs: dict[str, str]) -> Scan:
    root = Path(tempfile.mkdtemp(prefix="release-settings-"))
    try:
        pbx_path = root / PBX_REL
        pbx_path.parent.mkdir(parents=True)
        pbx_path.write_text(pbx, encoding="utf-8")
        config_dir = root / CONFIG_DIR
        config_dir.mkdir(parents=True)
        if not configs:
            configs = {"Debug.xcconfig": "// debug\n"}
        for name, body in configs.items():
            (config_dir / name).write_text(body, encoding="utf-8")
        return scan_root(root)
    finally:
        shutil.rmtree(root)


def _keys(scan: Scan) -> list[str]:
    return [finding.message.split(" ", 1)[0] for finding in scan.findings]


def self_test() -> int:
    """Negative cases and the live tree. Exits 1 when a case does not hold."""
    check = _Check()
    _test_live_tree(check)
    _test_synthetic_cases(check)
    _test_comments_strings_and_lines(check)
    _test_real_file_mutations(check)
    _test_cli(check)
    _test_workflow_job(check)
    if check.failures:
        print(f"{len(check.failures)} self-test failure(s).")
        return 1
    print("Release build-settings self-test passed.")
    return 0


def _test_live_tree(check: _Check) -> None:
    pbx = (REPO_ROOT / PBX_REL).read_text(encoding="utf-8")
    check.that(
        "ENABLE_TESTABILITY = YES" in pbx,
        "the project still sets ENABLE_TESTABILITY = YES on Debug",
    )
    scan = scan_root(REPO_ROOT)
    enabled = [
        item
        for item in scan.assignments
        if item.key == TESTABILITY and item.value.upper() == "YES"
    ]
    check.that(bool(enabled), "parser sees ENABLE_TESTABILITY = YES")
    check.that(
        all(item.debug_only for item in enabled),
        "every ENABLE_TESTABILITY = YES on the live tree is Debug-only",
    )
    check.that(not scan.findings, "the live tree has no shipping build-setting violations")
    check.that("Debug" in _config_names(REPO_ROOT), "parser sees the Debug configuration")
    check.that("Release" in _config_names(REPO_ROOT), "parser sees the Release configuration")
    check.that(scan.configurations >= 2, "parser reads more than one build configuration")
    names = {path.name for path in (REPO_ROOT / CONFIG_DIR).glob("*.xcconfig")}
    check.that("Debug.xcconfig" in names and "Release.xcconfig" in names, "Debug and Release xcconfigs are in scope")
    check.that(
        "Secrets.xcconfig.template" not in names,
        "Secrets.xcconfig.template is not an xcconfig the check scans",
    )
    result = _run_cli(REPO_ROOT)
    check.that(result.returncode == 0, "CLI exits 0 on the live tree")
    check.that("Release build settings OK" in result.stdout, "CLI reports a clean tree")
    check.that("::error" not in result.stdout, "CLI prints no error annotation on the live tree")


def _config_names(root: Path) -> tuple[str, ...]:
    names, _ = scan_pbxproj(PBX_REL.as_posix(), (root / PBX_REL).read_text(encoding="utf-8"))
    return names


def _test_synthetic_cases(check: _Check) -> None:
    cases: list[tuple[str, str, dict[str, str], set[str]]] = [
        (
            "Debug ENABLE_TESTABILITY = YES is allowed",
            _minimal_project({"Debug": "\t\t\t\tENABLE_TESTABILITY = YES;\n"}),
            {},
            set(),
        ),
        (
            "Release ENABLE_TESTABILITY = YES fails",
            _minimal_project({"Release": "\t\t\t\tENABLE_TESTABILITY = YES;\n"}),
            {},
            {TESTABILITY},
        ),
        (
            "Beta ENABLE_TESTABILITY = YES fails",
            _minimal_project({"Beta": "\t\t\t\tENABLE_TESTABILITY = YES;\n"}),
            {},
            {TESTABILITY},
        ),
        (
            "a configuration named Debugging is not Debug",
            _minimal_project({"Debugging": "\t\t\t\tENABLE_TESTABILITY = YES;\n"}),
            {},
            {TESTABILITY},
        ),
        (
            "Release ENABLE_TESTABILITY = NO is allowed",
            _minimal_project({"Release": "\t\t\t\tENABLE_TESTABILITY = NO;\n"}),
            {},
            set(),
        ),
        (
            "Release STRIP_INSTALLED_PRODUCT = NO fails",
            _minimal_project({"Release": "\t\t\t\tSTRIP_INSTALLED_PRODUCT = NO;\n"}),
            {},
            {STRIP},
        ),
        (
            "Debug STRIP_INSTALLED_PRODUCT = NO is allowed",
            _minimal_project({"Debug": "\t\t\t\tSTRIP_INSTALLED_PRODUCT = NO;\n"}),
            {},
            set(),
        ),
        (
            "Release STRIP_INSTALLED_PRODUCT = YES is allowed",
            _minimal_project({"Release": "\t\t\t\tSTRIP_INSTALLED_PRODUCT = YES;\n"}),
            {},
            set(),
        ),
        (
            "COPY_PHASE_STRIP and ENABLE_TESTING_SEARCH_PATHS are different settings",
            _minimal_project(
                {
                    "Release": (
                        "\t\t\t\tCOPY_PHASE_STRIP = NO;\n"
                        "\t\t\t\tENABLE_TESTING_SEARCH_PATHS = YES;\n"
                    )
                }
            ),
            {},
            set(),
        ),
        (
            "lowercase yes and no still fail outside Debug",
            _minimal_project(
                {
                    "Release": (
                        "\t\t\t\tENABLE_TESTABILITY = yes;\n"
                        '\t\t\t\tSTRIP_INSTALLED_PRODUCT = "No";\n'
                    )
                }
            ),
            {},
            {TESTABILITY, STRIP},
        ),
        (
            "a lowercase setting name is not the Xcode key",
            _minimal_project({"Release": "\t\t\t\tenable_testability = YES;\n"}),
            {},
            set(),
        ),
        (
            "quoted SDK-conditioned strip in Release fails",
            _minimal_project(
                {"Release": '\t\t\t\t"STRIP_INSTALLED_PRODUCT[sdk=iphoneos*]" = NO;\n'}
            ),
            {},
            {STRIP},
        ),
        (
            "quoted SDK-conditioned strip in Debug is allowed",
            _minimal_project(
                {"Debug": '\t\t\t\t"STRIP_INSTALLED_PRODUCT[sdk=iphoneos*]" = NO;\n'}
            ),
            {},
            set(),
        ),
        (
            "name before buildSettings still associates the configuration",
            (
                "\t\tID = {\n"
                "\t\t\tisa = XCBuildConfiguration;\n"
                "\t\t\tname = Beta;\n"
                "\t\t\tbuildSettings = {\n"
                "\t\t\t\tENABLE_TESTABILITY = YES;\n"
                "\t\t\t};\n"
                "\t\t};\n"
            ),
            {},
            {TESTABILITY},
        ),
        (
            "a list value with an embedded semicolon does not hide the next setting",
            _minimal_project(
                {
                    "Release": (
                        "\t\t\t\tGCC_PREPROCESSOR_DEFINITIONS = (\n"
                        '\t\t\t\t\t"A;B",\n'
                        '\t\t\t\t\t"$(inherited)",\n'
                        "\t\t\t\t);\n"
                        "\t\t\t\tENABLE_TESTABILITY = YES;\n"
                    )
                }
            ),
            {},
            {TESTABILITY},
        ),
        (
            "Release.xcconfig unconditional testability fails",
            "// empty\n",
            {"Release.xcconfig": "ENABLE_TESTABILITY = YES\n"},
            {TESTABILITY},
        ),
        (
            "Debug.xcconfig unconditional testability is allowed",
            "// empty\n",
            {"Debug.xcconfig": "ENABLE_TESTABILITY = YES\nSTRIP_INSTALLED_PRODUCT = NO\n"},
            set(),
        ),
        (
            "Beta.xcconfig unconditional strip fails",
            "// empty\n",
            {"Beta.xcconfig": "STRIP_INSTALLED_PRODUCT = NO\n"},
            {STRIP},
        ),
        (
            "Shipping.xcconfig unconditional strip fails",
            "// empty\n",
            {"Shipping.xcconfig": "STRIP_INSTALLED_PRODUCT = NO\n"},
            {STRIP},
        ),
        (
            "Shipping.xcconfig config=Debug is allowed",
            "// empty\n",
            {
                "Shipping.xcconfig": (
                    "ENABLE_TESTABILITY[config=Debug] = YES\n"
                    "STRIP_INSTALLED_PRODUCT[config=Debug][sdk=iphoneos*] = NO\n"
                )
            },
            set(),
        ),
        (
            "Shipping.xcconfig config=Release and config=Beta fail",
            "// empty\n",
            {
                "Shipping.xcconfig": (
                    "ENABLE_TESTABILITY[config=Release] = YES\n"
                    "STRIP_INSTALLED_PRODUCT[config=Beta] = NO\n"
                )
            },
            {TESTABILITY, STRIP},
        ),
        (
            "config=Debug* is Debug-only and config=* is not",
            "// empty\n",
            {
                "Shipping.xcconfig": (
                    "ENABLE_TESTABILITY[config=Debug*] = YES\n"
                    "STRIP_INSTALLED_PRODUCT[config=*] = NO\n"
                )
            },
            {STRIP},
        ),
        (
            "Debug.xcconfig with a Release condition fails",
            "// empty\n",
            {"Debug.xcconfig": "ENABLE_TESTABILITY[config=Release] = YES\n"},
            {TESTABILITY},
        ),
        (
            "Release.xcconfig with a Debug condition is allowed",
            "// empty\n",
            {"Release.xcconfig": "STRIP_INSTALLED_PRODUCT[config=Debug] = NO\n"},
            set(),
        ),
        (
            "an SDK condition without a config condition follows the file",
            "// empty\n",
            {"Release.xcconfig": "ENABLE_TESTABILITY[sdk=iphoneos*] = YES\n"},
            {TESTABILITY},
        ),
        (
            "whitespace around the equals sign still matches",
            "// empty\n",
            {"Release.xcconfig": "ENABLE_TESTABILITY=YES\n"},
            {TESTABILITY},
        ),
        (
            "a trailing comment does not hide the value",
            "// empty\n",
            {"Release.xcconfig": "ENABLE_TESTABILITY = YES // do not ship\n"},
            {TESTABILITY},
        ),
        (
            "a line conditioned on both Debug and Release fails",
            "// empty\n",
            {"Shipping.xcconfig": "ENABLE_TESTABILITY[config=Debug][config=Release] = YES\n"},
            {TESTABILITY},
        ),
        (
            "comma-separated conditions with Release in Debug.xcconfig fail",
            "// empty\n",
            {"Debug.xcconfig": "ENABLE_TESTABILITY[sdk=iphoneos*, config=Release] = YES\n"},
            {TESTABILITY},
        ),
        (
            "space-separated bracket conditions with Release in Debug.xcconfig fail",
            "// empty\n",
            {"Debug.xcconfig": "STRIP_INSTALLED_PRODUCT[sdk=iphoneos*] [config=Release] = NO\n"},
            {STRIP},
        ),
        (
            "comma-separated conditions with Debug in Release.xcconfig are allowed",
            "// empty\n",
            {"Release.xcconfig": "ENABLE_TESTABILITY[sdk=iphoneos*, config=Debug] = YES\n"},
            set(),
        ),
        (
            "comma-separated conditions with Debug and SDK in Shipping.xcconfig are allowed",
            "// empty\n",
            {"Shipping.xcconfig": "ENABLE_TESTABILITY[config=Debug, sdk=iphoneos*] = YES\n"},
            set(),
        ),
        (
            "comma-separated Debug and Release conditions in Shipping.xcconfig fail",
            "// empty\n",
            {"Shipping.xcconfig": "ENABLE_TESTABILITY[config=Debug, config=Release] = YES\n"},
            {TESTABILITY},
        ),
        (
            "braces inside a block comment do not move the configuration",
            (
                "/* { isa = XCBuildConfiguration; name = Release; ENABLE_TESTABILITY = YES; } */\n"
                + _minimal_project({"Debug": "\t\t\t\tENABLE_TESTABILITY = YES;\n"})
            ),
            {},
            set(),
        ),
    ]
    for label, pbx, configs, expected in cases:
        scan = _scan_case(pbx, configs)
        check.that(set(_keys(scan)) == expected, label)


def _test_comments_strings_and_lines(check: _Check) -> None:
    commented = _scan_case(
        _minimal_project(
            {
                "Release": (
                    "\t\t\t\t// ENABLE_TESTABILITY = YES;\n"
                    "\t\t\t\t/* STRIP_INSTALLED_PRODUCT = NO; */\n"
                    '\t\t\t\tCODE_SIGN_IDENTITY = "Apple // Development";\n'
                    "\t\t\t\tENABLE_TESTABILITY = YES;\n"
                )
            }
        ),
        {
            "Release.xcconfig": (
                "// ENABLE_TESTABILITY = YES\n"
                "/*\n"
                "STRIP_INSTALLED_PRODUCT = NO\n"
                "*/\n"
                "OTHER = 1\n"
            )
        },
    )
    check.that(
        _keys(commented) == [TESTABILITY],
        "comments and quoted // do not count, and a real Release assignment still does",
    )
    check.that(
        len(commented.findings) == 1 and commented.findings[0].line == 8,
        "the Release finding points at the assignment, not the comment",
    )

    continued = _scan_case(
        "// empty\n",
        {"Shipping.xcconfig": "ENABLE_TESTABILITY[config=Beta] = \\\n    YES\n"},
    )
    check.that(_keys(continued) == [TESTABILITY], "a continued xcconfig value is visible")
    check.that(continued.findings[0].line == 1, "a continued assignment is reported on its first line")

    both = _scan_case(
        _minimal_project(
            {
                "Debug": "\t\t\t\tENABLE_TESTABILITY = YES;\n",
                "Release": (
                    "\t\t\t\tENABLE_TESTABILITY = YES;\n"
                    "\t\t\t\tSTRIP_INSTALLED_PRODUCT = NO;\n"
                ),
            }
        ),
        {},
    )
    check.that(
        _keys(both) == [TESTABILITY, STRIP],
        "Debug stays clean while both Release settings are reported",
    )
    check.that(
        all("Release" in finding.message for finding in both.findings),
        "Release findings name the Release configuration",
    )
    check.that(
        all(finding.message.count("\n") == 0 for finding in both.findings),
        "annotations stay on one line",
    )


def _test_real_file_mutations(check: _Check) -> None:
    """Edit copies of the real project so a parser that skips Release cannot pass."""
    original = (REPO_ROOT / PBX_REL).read_text(encoding="utf-8")
    anchor = "\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;\n"
    check.that(original.count(anchor) == 1, "the project Release config has one wholemodule anchor")

    def run(pbx: str, updates: dict[str, str]) -> Scan:
        root = Path(tempfile.mkdtemp(prefix="release-settings-real-"))
        try:
            dest = root / PBX_REL
            dest.parent.mkdir(parents=True)
            dest.write_text(pbx, encoding="utf-8")
            config_dir = root / CONFIG_DIR
            config_dir.mkdir(parents=True)
            for path in (REPO_ROOT / CONFIG_DIR).glob("*.xcconfig"):
                text = path.read_text(encoding="utf-8")
                if path.name in updates:
                    text += updates[path.name]
                (config_dir / path.name).write_text(text, encoding="utf-8")
            template = REPO_ROOT / CONFIG_DIR / "Secrets.xcconfig.template"
            (config_dir / template.name).write_text(
                template.read_text(encoding="utf-8") + "\nENABLE_TESTABILITY = YES\n",
                encoding="utf-8",
            )
            return scan_root(root)
        finally:
            shutil.rmtree(root)

    clean = run(original, {})
    check.that(
        not clean.findings,
        "a copy of the project stays clean, including a bad line in the secrets template",
    )

    release_testability = run(original.replace(anchor, anchor + "\t\t\t\tENABLE_TESTABILITY = YES;\n", 1), {})
    check.that(
        _keys(release_testability) == [TESTABILITY],
        "inserting ENABLE_TESTABILITY = YES into the real Release config fails",
    )
    check.that(
        "in the Release configuration" in release_testability.findings[0].message,
        "the inserted Release flag is attributed to Release",
    )

    release_strip = run(
        original.replace(anchor, anchor + "\t\t\t\tSTRIP_INSTALLED_PRODUCT = NO;\n", 1),
        {},
    )
    check.that(
        _keys(release_strip) == [STRIP],
        "inserting STRIP_INSTALLED_PRODUCT = NO into the real Release config fails",
    )

    debug_anchor = "\t\t\t\tENABLE_TESTABILITY = YES;\n"
    debug_strip = run(
        original.replace(debug_anchor, debug_anchor + "\t\t\t\tSTRIP_INSTALLED_PRODUCT = NO;\n", 1),
        {},
    )
    check.that(
        not debug_strip.findings,
        "STRIP_INSTALLED_PRODUCT = NO beside the real Debug flag is allowed",
    )

    check.that(
        not run(original, {"Release.xcconfig": "\n// ENABLE_TESTABILITY = YES\n// STRIP_INSTALLED_PRODUCT = NO\n"}).findings,
        "commented assignments in the real Release.xcconfig do not fail",
    )
    commented_release = run(
        original,
        {"Release.xcconfig": "\nENABLE_TESTABILITY = YES\n"},
    )
    check.that(
        _keys(commented_release) == [TESTABILITY],
        "an unconditional line in the real Release.xcconfig fails",
    )
    check.that(
        not run(original, {"Debug.xcconfig": "\nENABLE_TESTABILITY = YES\nSTRIP_INSTALLED_PRODUCT = NO\n"}).findings,
        "the same lines in the real Debug.xcconfig are allowed",
    )
    check.that(
        _keys(run(original, {"Shipping.xcconfig": "\nENABLE_TESTABILITY[config=Beta] = YES\n"})) == [TESTABILITY],
        "config=Beta in the real Shipping.xcconfig fails",
    )
    check.that(
        not run(original, {"Shipping.xcconfig": "\nENABLE_TESTABILITY[config=Debug] = YES\n"}).findings,
        "config=Debug in the real Shipping.xcconfig is allowed",
    )
    check.that(
        _keys(run(original, {"Beta.xcconfig": "\nSTRIP_INSTALLED_PRODUCT = NO\n"})) == [STRIP],
        "an unconditional line in the real Beta.xcconfig fails",
    )


def _run_cli(root: Path, *args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, str(Path(__file__).resolve()), *args],
        cwd=root,
        capture_output=True,
        text=True,
        check=False,
    )


def _test_cli(check: _Check) -> None:
    bad = Path(tempfile.mkdtemp(prefix="release-settings-cli-"))
    try:
        pbx_path = bad / PBX_REL
        pbx_path.parent.mkdir(parents=True)
        pbx_path.write_text(
            _minimal_project({"Release": "\t\t\t\tENABLE_TESTABILITY = YES;\n"}),
            encoding="utf-8",
        )
        config_dir = bad / CONFIG_DIR
        config_dir.mkdir(parents=True)
        (config_dir / "Release.xcconfig").write_text(
            "STRIP_INSTALLED_PRODUCT = NO\n",
            encoding="utf-8",
        )
        result = _run_cli(bad)
        check.that(result.returncode == 1, "CLI exits 1 when shipping settings are present")
        check.that(
            result.stdout.count("::error file=") == 2,
            "CLI emits one annotation per violation",
        )
        check.that(TESTABILITY in result.stdout and STRIP in result.stdout, "CLI names both settings")
    finally:
        shutil.rmtree(bad)

    missing = Path(tempfile.mkdtemp(prefix="release-settings-missing-"))
    try:
        (missing / CONFIG_DIR).mkdir(parents=True)
        (missing / CONFIG_DIR / "Debug.xcconfig").write_text("// debug\n", encoding="utf-8")
        result = _run_cli(missing)
        check.that(result.returncode == 2, "CLI exits 2 when the project file is missing")
        check.that("::error::" in result.stdout, "a missing project is an error annotation")
    finally:
        shutil.rmtree(missing)

    usage = _run_cli(REPO_ROOT, "--not-a-flag")
    check.that(usage.returncode == 2, "CLI exits 2 on an unknown argument")


def _job_block(text: str, job_id: str) -> str:
    lines = text.splitlines()
    header = f"  {job_id}:"
    start = next((index for index, line in enumerate(lines) if line.startswith(header)), None)
    if start is None:
        raise ValueError(f"job {job_id} not found")
    end = len(lines)
    for index in range(start + 1, len(lines)):
        line = lines[index]
        if len(line) > 2 and not line.startswith("   ") and line.endswith(":"):
            end = index
            break
    return "\n".join(lines[start:end])


def _test_workflow_job(check: _Check) -> None:
    workflow = (REPO_ROOT / ".github/workflows/ci.yml").read_text(encoding="utf-8")
    try:
        block = _job_block(workflow, "release-build-settings")
    except ValueError as exc:
        check.that(False, str(exc))
        return
    check.that("runs-on: ubuntu-latest" in block, "release-build-settings runs on ubuntu-latest")
    check.that("xcode-27" not in block, "release-build-settings does not use the billed runner")
    check.that(
        "check-release-build-settings.py" in block,
        "the workflow runs check-release-build-settings.py",
    )
    check.that("--self-test" in block, "the workflow runs the self-test")
    check.that("macos" not in block.lower(), "the job does not run on a macOS runner")


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
