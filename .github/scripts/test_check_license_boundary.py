#!/usr/bin/env python3
"""Regression tests for check-license-boundary.sh manifest and path handling."""

from __future__ import annotations

import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "check-license-boundary.sh"


def run_check(packages_dir: Path) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["bash", str(SCRIPT), str(packages_dir)],
        capture_output=True,
        text=True,
        check=False,
    )


class CheckLicenseBoundaryTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="license-boundary-"))
        self.packages = self.tmp / "Packages"
        self.mit = self.packages / "MitPkg"
        self.gpl = self.packages / "GplPkg"
        self.mit.mkdir(parents=True)
        self.gpl.mkdir(parents=True)
        (self.mit / "LICENSE").write_text("MIT\n", encoding="utf-8")

    def tearDown(self) -> None:
        shutil.rmtree(self.tmp)

    def write_manifest(self, body: str) -> None:
        (self.mit / "Package.swift").write_text(body, encoding="utf-8")

    def test_multiline_local_package_path_is_caught(self) -> None:
        self.write_manifest(
            """
            let package = Package(
                dependencies: [
                    .package(
                        path: "../GplPkg"
                    ),
                ]
            )
            """
        )
        result = run_check(self.packages)
        self.assertEqual(result.returncode, 1)
        self.assertIn("MIT package 'MitPkg' depends on GPL-3.0 package 'GplPkg'", result.stderr)

    def test_named_local_package_path_is_caught(self) -> None:
        self.write_manifest(
            """
            let package = Package(
                dependencies: [
                    .package(name: "GplPkg", path: "../GplPkg"),
                ]
            )
            """
        )
        result = run_check(self.packages)
        self.assertEqual(result.returncode, 1)
        self.assertIn("MIT package 'MitPkg' depends on GPL-3.0 package 'GplPkg'", result.stderr)

    def test_commented_out_and_string_literal_packages_are_ignored(self) -> None:
        self.write_manifest(
            """
            // .package(path: "../GplPkg")
            /* .package(name: "GplPkg", path: "../GplPkg") */
            let package = Package(
                name: "MitPkg",
                dependencies: [
                    .package(name: "path: \\"../GplPkg\\"", url: "https://example.com/a.git", from: "1.0.0"),
                ]
            )
            """
        )
        result = run_check(self.packages)
        self.assertEqual(result.returncode, 0, msg=result.stderr)

    def test_missing_parent_directory_reports_parent_error_without_root_path(self) -> None:
        self.write_manifest(
            """
            let package = Package(
                dependencies: [
                    .package(path: "../missing-parent/Foo"),
                ]
            )
            """
        )
        result = run_check(self.packages)
        self.assertEqual(result.returncode, 1)
        self.assertIn("parent directory does not exist", result.stderr)
        self.assertNotIn("but /Foo does not exist", result.stderr)

    def test_mit_dependency_with_license_passes(self) -> None:
        (self.gpl / "LICENSE").write_text("MIT\n", encoding="utf-8")
        self.write_manifest(
            """
            let package = Package(
                dependencies: [
                    .package(
                        name: "MitDep",
                        path: "../GplPkg"
                    ),
                ]
            )
            """
        )
        result = run_check(self.packages)
        self.assertEqual(result.returncode, 0, msg=result.stderr)

    def test_extended_string_local_package_path_is_caught(self) -> None:
        for literal in ('#"../GplPkg"#', '##"../GplPkg"##'):
            with self.subTest(literal=literal):
                self.write_manifest(
                    f"""
                    let package = Package(
                        dependencies: [
                            .package(name: "GplPkg", path: {literal}),
                        ]
                    )
                    """
                )
                result = run_check(self.packages)
                self.assertEqual(result.returncode, 1, msg=result.stdout)
                self.assertIn(
                    "MIT package 'MitPkg' depends on GPL-3.0 package 'GplPkg'",
                    result.stderr,
                )

    def test_commented_extended_string_local_package_path_is_ignored(self) -> None:
        self.write_manifest(
            """
            // .package(path: #"../GplPkg"#)
            /* .package(name: "GplPkg", path: ##"../GplPkg"##) */
            let package = Package(
                name: "MitPkg",
                dependencies: []
            )
            """
        )
        result = run_check(self.packages)
        self.assertEqual(result.returncode, 0, msg=result.stderr)

    def test_commented_banned_ui_dependencies_are_ignored(self) -> None:
        cases = (
            ("tab line comment pow", '\t// EmergeTools/Pow belongs in feature packages.\n'),
            ("inline comment pow", "dependencies: [], // do not add EmergeTools/Pow\n"),
            ("block comment pow", "/* EmergeTools/Pow is GPL-only here. */\n"),
            ("tab line comment ui", "\t// krispuckett/SwiftUIShaders is excluded.\n"),
            ("inline comment ui", "dependencies: [], // no twostraws/Vortex here\n"),
            ("block comment ui", "/* outer /* nested */ exyte/PopupView is excluded */\n"),
        )
        for label, snippet in cases:
            with self.subTest(case=label):
                self.write_manifest(
                    f"""
                    let package = Package(
                        name: "MitPkg",
                        {snippet}
                    )
                    """
                )
                result = run_check(self.packages)
                self.assertEqual(result.returncode, 0, msg=result.stderr)

    def test_active_banned_ui_dependencies_are_still_caught(self) -> None:
        for url in (
            "https://github.com/EmergeTools/Pow.git",
            "https://github.com/krispuckett/SwiftUIShaders.git",
            "https://github.com/twostraws/Vortex.git",
            "https://github.com/exyte/PopupView.git",
        ):
            with self.subTest(url=url):
                self.write_manifest(
                    f"""
                    /* comment */
                    let package = Package(
                        name: "MitPkg",
                        dependencies: [
                            .package(url: "{url}", from: "1.0.0"),
                        ]
                    )
                    """
                )
                result = run_check(self.packages)
                self.assertEqual(result.returncode, 1, msg=result.stdout)

    def test_comments_in_string_interpolation_do_not_hide_violations(self) -> None:
        cases = (
            (
                "block comment with paren and quote before local dep",
                r'''name: "x-\(/* ) " */ "y")",''',
                '.package(path: "../GplPkg"),',
                "MIT package 'MitPkg' depends on GPL-3.0 package 'GplPkg'",
            ),
            (
                "nested block comment with paren and quote before local dep",
                r'''name: "x-\(/* outer /* ) */ " */ "y")",''',
                '.package(path: "../GplPkg"),',
                "MIT package 'MitPkg' depends on GPL-3.0 package 'GplPkg'",
            ),
            (
                "line comment with paren and quote before local dep",
                'name: """\n        x-\\( // ) """\n            "y"\n        )\n        """,',
                '.package(path: "../GplPkg"),',
                "MIT package 'MitPkg' depends on GPL-3.0 package 'GplPkg'",
            ),
            (
                "block comment with paren and quote before Pow",
                r'''name: "x-\(/* ) " */ "y")",''',
                '.package(url: "https://github.com/EmergeTools/Pow.git", from: "1.0.0"),',
                "depends on Pow",
            ),
        )
        for label, name_line, dep_line, expected in cases:
            with self.subTest(case=label):
                self.write_manifest(
                    f"""
                    let package = Package(
                        {name_line}
                        dependencies: [
                            {dep_line}
                        ]
                    )
                    """
                )
                result = run_check(self.packages)
                self.assertEqual(result.returncode, 1, msg=result.stdout)
                self.assertIn(expected, result.stderr)


if __name__ == "__main__":
    unittest.main()
