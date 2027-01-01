"""Exercise the iOS coverage reporter without an Xcode result bundle."""

import json
from pathlib import Path
import subprocess
import sys
import unittest


class XccovSummaryTests(unittest.TestCase):
    def summarize(self, targets):
        return subprocess.run(
            [sys.executable, str(Path(__file__).with_name("xccov_summary.py"))],
            input=json.dumps({"targets": targets}),
            capture_output=True,
            text=True,
            check=True,
        ).stdout

    def test_no_executable_lines_are_not_uncovered_lines(self):
        output = self.summarize([
            {"name": "Empty", "executableLines": 0, "lineCoverage": 0},
            {"name": "Uncovered", "executableLines": 5, "lineCoverage": 0},
            {"name": "Covered", "executableLines": 4, "lineCoverage": 0.75},
            {"name": "AppTests.xctest", "executableLines": 5, "lineCoverage": 1},
        ])
        self.assertIn("| Empty | no data |", output)
        self.assertIn("| Uncovered | 0.0% |", output)
        self.assertIn("| Covered | 75.0% |", output)
        self.assertNotIn("AppTests.xctest", output)

    def test_missing_coverage_does_not_hide_measured_targets(self):
        output = self.summarize([
            {"name": "Missing"},
            {"name": "Unavailable", "lineCoverage": None},
            {"name": "Measured", "lineCoverage": 0.5},
        ])
        self.assertIn("| Missing | no data |", output)
        self.assertIn("| Unavailable | no data |", output)
        self.assertIn("| Measured | 50.0% |", output)


if __name__ == "__main__":
    unittest.main()
