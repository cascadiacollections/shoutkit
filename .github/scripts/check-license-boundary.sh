#!/usr/bin/env bash
#
# Fails if an MIT-licensed package depends on a GPL-3.0 one.
#
# The convention this enforces is stated in README.md's Licensing section: a
# per-package `LICENSE` file makes that package MIT; everything else inherits
# GPL-3.0 from the root `LICENSE`. Linking a GPL-3.0 package from an MIT one
# makes the MIT label undistributable, and the root `LICENSE` carries no linking
# exception.
#
# This existed because the boundary was documented and then quietly broken:
# `Playback` and `DesignSystem` both linked `Packages/ImageIODownsample` while
# it was GPL-3.0, and the API docs site listed it as excluded-because-GPL at the
# same time. Prefer a check that can fail over a claim in a comment.
#
# Only local path dependencies are checked. Remote packages are covered by
# THIRD_PARTY_LICENSES.md.
#
# Usage: .github/scripts/check-license-boundary.sh [packages-dir]

set -euo pipefail

packages_dir="${1:-Packages}"

if [ ! -d "$packages_dir" ]; then
    echo "error: no such directory: $packages_dir" >&2
    exit 2
fi

# A package is MIT if and only if it ships its own LICENSE file.
is_mit() {
    [ -f "$1/LICENSE" ]
}

violations=0
checked=0

scan_swift_manifest() {
    python3 - "$1" "$2" <<'PY'
import pathlib
import re
import sys

mode = sys.argv[1]
text = pathlib.Path(sys.argv[2]).read_text(encoding="utf-8")


def skip_comment(src: str, start: int) -> int | None:
    n = len(src)
    if src.startswith("//", start):
        i = start + 2
        while i < n and src[i] != "\n":
            i += 1
        return i
    if src.startswith("/*", start):
        depth = 1
        i = start + 2
        while i < n and depth > 0:
            if src.startswith("/*", i):
                depth += 1
                i += 2
            elif src.startswith("*/", i):
                depth -= 1
                i += 2
            else:
                i += 1
        return i
    return None


def skip_string(src: str, start: int) -> int | None:
    n = len(src)
    i = start
    while i < n and src[i] == "#":
        i += 1
    if i >= n or src[i] != '"':
        return None
    hashes = "#" * (i - start)
    esc = "\\" + hashes
    if src.startswith('"""', i):
        close = '"""' + hashes
        i += 3
    else:
        close = '"' + hashes
        i += 1
    while i < n:
        if src.startswith(esc, i):
            i += len(esc)
            if i < n:
                if src[i] == "(":
                    depth = 1
                    i += 1
                    while i < n and depth > 0:
                        nested = skip_string(src, i)
                        if nested is not None:
                            i = nested
                            continue
                        comment = skip_comment(src, i)
                        if comment is not None:
                            i = comment
                            continue
                        if src[i] == "(":
                            depth += 1
                        elif src[i] == ")":
                            depth -= 1
                        i += 1
                    continue
                i += 1
            continue
        if src.startswith(close, i):
            return i + len(close)
        i += 1
    return n


# Strip // and nested /* */ comments while preserving string literals.
out = []
i = 0
n = len(text)
while i < n:
    end = skip_string(text, i)
    if end is not None:
        out.append(text[i:end])
        i = end
        continue
    if text.startswith("//", i):
        while i < n and text[i] != "\n":
            out.append(" ")
            i += 1
        continue
    if text.startswith("/*", i):
        depth = 1
        out.append("  ")
        i += 2
        while i < n and depth > 0:
            if text.startswith("/*", i):
                depth += 1
                out.append("  ")
                i += 2
            elif text.startswith("*/", i):
                depth -= 1
                out.append("  ")
                i += 2
            else:
                out.append("\n" if text[i] == "\n" else " ")
                i += 1
        continue
    out.append(text[i])
    i += 1

cleaned = "".join(out)
if mode == "strip":
    sys.stdout.write(cleaned)
    sys.exit(0)

i = 0
n = len(cleaned)
token = ".package"
while i < n:
    end = skip_string(cleaned, i)
    if end is not None:
        i = end
        continue
    if cleaned.startswith(token, i):
        j = i + len(token)
        while j < n and cleaned[j].isspace():
            j += 1
        if j < n and cleaned[j] == "(":
            depth = 1
            k = j + 1
            arg_start = k
            args = []
            while k < n and depth > 0:
                str_end = skip_string(cleaned, k)
                if str_end is not None:
                    k = str_end
                    continue
                ch = cleaned[k]
                if ch == "(":
                    depth += 1
                elif ch == ")":
                    depth -= 1
                    if depth == 0:
                        args.append(cleaned[arg_start:k])
                elif ch == "," and depth == 1:
                    args.append(cleaned[arg_start:k])
                    arg_start = k + 1
                k += 1
            for arg in args:
                match = re.match(r'^\s*path\s*:\s*(#*)"([^"\r\n]+)"\1\s*$', arg)
                if match:
                    print(match.group(2))
            i = k
            continue
    i += 1
PY
}

# Package.swift lives at <pkg>/Package.swift; packages nest one level deep
# (Packages/Foo) or two (Packages/Features/BrowseFeature).
while IFS= read -r manifest; do
    pkg_dir=$(dirname "$manifest")
    pkg_name=$(basename "$pkg_dir")

    is_mit "$pkg_dir" || continue
    checked=$((checked + 1))

    # Extract each local `.package(..., path: "../Foo", ...)` dependency path.
    while IFS= read -r rel_path; do
        [ -n "$rel_path" ] || continue
        dep_name=$(basename "$rel_path")
        if ! parent_dir=$(cd "$pkg_dir" && cd "$(dirname "$rel_path")" 2>/dev/null && pwd); then
            echo "error: $pkg_name declares .package(path: \"$rel_path\") but its parent directory does not exist" >&2
            violations=$((violations + 1))
            continue
        fi
        dep_dir="$parent_dir/$dep_name"

        if [ ! -d "$dep_dir" ]; then
            echo "error: $pkg_name declares .package(path: \"$rel_path\") but $dep_dir does not exist" >&2
            violations=$((violations + 1))
            continue
        fi

        if ! is_mit "$dep_dir"; then
            echo "error: MIT package '$pkg_name' depends on GPL-3.0 package '$dep_name'" >&2
            echo "       $manifest declares .package(path: \"$rel_path\")" >&2
            echo "       Fix by relicensing '$dep_name' MIT (add $dep_dir/LICENSE)," >&2
            echo "       or by removing the dependency." >&2
            violations=$((violations + 1))
        fi
    done < <(scan_swift_manifest paths "$manifest")
done < <(find "$packages_dir" -name Package.swift -not -path '*/.build/*')

if [ "$checked" -eq 0 ]; then
    echo "error: found no MIT packages under $packages_dir — is the layout right?" >&2
    exit 2
fi

if [ "$violations" -gt 0 ]; then
    echo "" >&2
    echo "$violations license-boundary violation(s). See the Licensing section of README.md." >&2
    exit 1
fi

echo "License boundary OK: $checked MIT package(s), no GPL-3.0 dependencies."

# Pow is an MIT animation library, so the GPL/MIT path check above cannot see
# it. DesignSystem and the other reusable packages must still not declare it
# (DECISIONS.md, 2026-12-21). Reads manifests and lockfiles rather than
# building, since DesignSystem does not build on Linux.
pow_violations=0
while IFS= read -r manifest; do
    pkg_dir=$(dirname "$manifest")
    pkg_name=$(basename "$pkg_dir")
    is_mit "$pkg_dir" || continue
    if scan_swift_manifest strip "$manifest" | grep -qi 'EmergeTools/Pow' \
        || { [ -f "$pkg_dir/Package.resolved" ] && grep -qi '"pow"' "$pkg_dir/Package.resolved"; }; then
        echo "error: MIT package '$pkg_name' depends on Pow. Pow belongs in the GPL-3.0 feature packages." >&2
        pow_violations=$((pow_violations + 1))
    fi
done < <(find "$packages_dir" -name Package.swift -not -path '*/.build/*')

if [ "$pow_violations" -gt 0 ]; then
    echo "" >&2
    echo "$pow_violations Pow license-boundary violation(s). See DECISIONS.md (2026-12-21)." >&2
    exit 1
fi

echo "License boundary OK: MIT packages declare and resolve no Pow."

# SwiftUIShaders, Vortex, and PopupView are MIT UI libraries, so the GPL/MIT
# path check above cannot see them. DesignSystem, AudioLevels, and the other
# reusable packages must still not declare them (DECISIONS.md, 2026-12-21).
# Reads manifests and lockfiles rather than building, since DesignSystem does
# not build on Linux.
ui_dependency_violations=0
while IFS= read -r manifest; do
    pkg_dir=$(dirname "$manifest")
    pkg_name=$(basename "$pkg_dir")
    is_mit "$pkg_dir" || continue
    resolved="$pkg_dir/Package.resolved"
    if scan_swift_manifest strip "$manifest" | grep -qiE 'krispuckett/SwiftUIShaders|twostraws/Vortex|exyte/PopupView' \
        || { [ -f "$resolved" ] && grep -qiE '"swiftuishaders"|"vortex"|"popupview"' "$resolved"; }; then
        echo "error: MIT package '$pkg_name' depends on SwiftUIShaders, Vortex, or PopupView." >&2
        echo "       Those libraries belong in the GPL-3.0 feature packages." >&2
        ui_dependency_violations=$((ui_dependency_violations + 1))
    fi
done < <(find "$packages_dir" -name Package.swift -not -path '*/.build/*')

if [ "$ui_dependency_violations" -gt 0 ]; then
    echo "" >&2
    echo "$ui_dependency_violations SwiftUIShaders/Vortex/PopupView license-boundary violation(s). See DECISIONS.md (2026-12-21)." >&2
    exit 1
fi

echo "License boundary OK: MIT packages declare and resolve no SwiftUIShaders, Vortex, or PopupView."
