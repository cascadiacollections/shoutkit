#!/usr/bin/env python3
"""Select the newest Xcode 27 whose iOS device SDK is also 27.

Prints `key=value` lines for the caller to apply:

    developer_dir=/Applications/Xcode_27.2.app/Contents/Developer
    xcode_version=27.2
    xcode_build=27B52
    iphoneos_sdk=27.2

The `xcode-27` runner image installs every current Xcode 27 minor, and it
can also install a beta. `sort -V | tail -1` would follow that beta. App
Store uploads have to be built with the iOS 27 SDK (ITMS-90725), so the
choice is the highest 27.x whose `iphoneos` SDK is 27.x, never a different
major.

`--self-test` checks the picker with no Xcode installed. The Ubuntu
`testflight-paths` job runs it. Diagnostics go to stderr.
"""

from __future__ import annotations

import glob
import os
import re
import subprocess
import sys
from dataclasses import dataclass


@dataclass(frozen=True)
class Toolchain:
    version: tuple[int, ...]
    build: str
    iphoneos_sdk: tuple[int, ...]
    developer_dir: str


def log(message: str) -> None:
    print(message, file=sys.stderr)


def parse_version(text: str) -> tuple[int, ...]:
    return tuple(int(part) for part in re.findall(r"\d+", text))


def choose(toolchains: list[Toolchain]) -> Toolchain:
    eligible = [
        toolchain
        for toolchain in toolchains
        if toolchain.version[:1] == (27,) and toolchain.iphoneos_sdk[:1] == (27,)
    ]
    if not eligible:
        raise LookupError("no Xcode 27 with an iOS 27 SDK")
    # Highest marketing version. The path only breaks a tie, so the choice
    # does not flap when two bundles report the same version.
    return max(eligible, key=lambda toolchain: (toolchain.version, toolchain.developer_dir))


def parse_xcodebuild_version(text: str) -> tuple[tuple[int, ...], str]:
    # `xcodebuild -version` prints two lines:
    #   Xcode 27.2
    #   Build version 27B52
    version_match = re.search(r"^Xcode\s+(\d+(?:\.\d+)*)", text, re.MULTILINE)
    build_match = re.search(r"^Build version\s+(\S+)", text, re.MULTILINE)
    if version_match is None:
        raise ValueError(f"could not parse xcodebuild -version: {text!r}")
    build = build_match.group(1) if build_match else ""
    return parse_version(version_match.group(1)), build


def discover(glob_pattern: str) -> list[Toolchain]:
    bundles = sorted(
        {os.path.realpath(path) for path in glob.glob(glob_pattern)}
    )
    found: list[Toolchain] = []
    for bundle in bundles:
        developer_dir = os.path.join(bundle, "Contents", "Developer")
        env = {**os.environ, "DEVELOPER_DIR": developer_dir}
        try:
            version_run = subprocess.run(
                ["xcodebuild", "-version"],
                env=env,
                capture_output=True,
                text=True,
                check=True,
            )
            sdk_run = subprocess.run(
                ["xcrun", "--sdk", "iphoneos", "--show-sdk-version"],
                env=env,
                capture_output=True,
                text=True,
                check=True,
            )
        except (OSError, subprocess.CalledProcessError) as error:
            log(f"  {bundle}: skipped ({error})")
            continue
        try:
            marketing, build = parse_xcodebuild_version(version_run.stdout)
        except ValueError as error:
            log(f"  {bundle}: skipped ({error})")
            continue
        sdk = parse_version(sdk_run.stdout.strip())
        log(
            f"  {bundle}: Xcode {'.'.join(map(str, marketing))} "
            f"({build}), iphoneos SDK {'.'.join(map(str, sdk)) or '?'}"
        )
        if not sdk:
            continue
        found.append(
            Toolchain(
                version=marketing,
                build=build,
                iphoneos_sdk=sdk,
                developer_dir=developer_dir,
            )
        )
    return found


def emit(toolchain: Toolchain) -> None:
    print(f"developer_dir={toolchain.developer_dir}")
    print(f"xcode_version={'.'.join(map(str, toolchain.version))}")
    print(f"xcode_build={toolchain.build}")
    print(f"iphoneos_sdk={'.'.join(map(str, toolchain.iphoneos_sdk))}")


def self_test() -> int:
    failures = 0

    def check(condition: bool, message: str) -> None:
        nonlocal failures
        if not condition:
            print(f"FAIL: {message}", file=sys.stderr)
            failures += 1

    newer = Toolchain((27, 2), "27B52", (27, 2), "/Applications/Xcode_27.2.app/Contents/Developer")
    older = Toolchain((27, 0), "27A266a", (27, 0), "/Applications/Xcode_27.app/Contents/Developer")
    previous_major = Toolchain(
        (26, 5), "17F42", (26, 5), "/Applications/Xcode_26.5.app/Contents/Developer"
    )
    next_major = Toolchain((28, 0), "28A1", (28, 0), "/Applications/Xcode_28.app/Contents/Developer")
    mismatched_sdk = Toolchain(
        (27, 1), "27A9275", (26, 5), "/Applications/Xcode_27.1.app/Contents/Developer"
    )

    chosen = choose([previous_major, older, newer, next_major, mismatched_sdk])
    check(chosen == newer, f"expected Xcode 27.2, got {chosen}")

    try:
        choose([previous_major, next_major])
        check(False, "a set with no Xcode 27 should be refused")
    except LookupError:
        pass

    try:
        choose([mismatched_sdk])
        check(False, "Xcode 27 with an iOS 26 SDK should be refused")
    except LookupError:
        pass

    marketing, build = parse_xcodebuild_version("Xcode 27.2\nBuild version 27B52\n")
    check(marketing == (27, 2) and build == "27B52", f"parser got {marketing} {build}")

    if failures:
        return 1
    print("select_xcode_27.py --self-test passed")
    return 0


def main(argv: list[str]) -> int:
    if "--self-test" in argv:
        return self_test()
    pattern = os.environ.get("XCODE_GLOB", "/Applications/Xcode*.app")
    try:
        chosen = choose(discover(pattern))
    except LookupError as error:
        log(f"::error::{error}. This build needs the iOS 27 SDK (ITMS-90725).")
        return 1
    log(
        f"Selected Xcode {'.'.join(map(str, chosen.version))} "
        f"({chosen.build}) at {chosen.developer_dir}, "
        f"iphoneos SDK {'.'.join(map(str, chosen.iphoneos_sdk))}"
    )
    emit(chosen)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
