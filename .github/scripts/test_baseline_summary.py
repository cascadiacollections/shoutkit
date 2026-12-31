"""Exercise the baseline reporter with local xcresulttool-shaped JSON."""

import json
from pathlib import Path
import subprocess
import sys
import unittest


class BaselineSummaryTests(unittest.TestCase):
    def summarize(self, payload):
        return subprocess.run(
            [sys.executable, str(Path(__file__).with_name("baseline_summary.py"))],
            input=json.dumps(payload),
            capture_output=True,
            text=True,
            check=True,
        ).stdout

    def test_incomplete_runs_do_not_hide_complete_measurements(self):
        identifier = "XCTMetric_Clock.time.monotonic"
        output = self.summarize([
            {"testIdentifier": "Baselines/testSkipped()", "testRuns": None},
            {
                "testIdentifier": "Baselines/testTap()",
                "testRuns": [
                    {"device": None, "metrics": None},
                    {"device": {"deviceName": "Simulator"}, "metrics": [
                        {"identifier": identifier, "measurements": [None]},
                        {"identifier": identifier, "measurements": [1.0, 2.0]},
                    ]},
                ],
            },
        ])
        self.assertIn("| testTap | Tap to playing (UI) | 1.50 s | 1.00–2.00 | 2 | Simulator |", output)
        self.assertEqual(output.count("| testTap |"), 1)

    def test_unrepresentable_measurements_do_not_corrupt_the_summary(self):
        identifier = "XCTMetric_Clock.time.monotonic"
        for invalid in (float("nan"), float("inf"), 10**400):
            with self.subTest(invalid=invalid):
                output = self.summarize([{
                    "testIdentifier": "Baselines/testTap()",
                    "testRuns": [{"metrics": [
                        {"identifier": identifier, "measurements": [invalid, 1.0]},
                        {"identifier": identifier, "measurements": [1.0, 2.0]},
                    ]}],
                }])
                self.assertIn("| testTap | Tap to playing (UI) | 1.50 s | 1.00–2.00 | 2 | ? |", output)
                self.assertEqual(output.count("| testTap |"), 1)

    def test_no_complete_metrics_prints_fallback(self):
        output = self.summarize([None, {"testRuns": [{"metrics": None}]}])
        self.assertIn("No baseline metrics were recorded", output)


if __name__ == "__main__":
    unittest.main()
