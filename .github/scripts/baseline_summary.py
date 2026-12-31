#!/usr/bin/env python3
"""Summarize launch and memory baselines from `xcresulttool get test-results metrics`.

Reads the JSON on stdin and prints a Markdown table to stdout, one row per
measurement the Baselines test plan takes (#148). Companion to the coverage
summaries: baseline reporter, no threshold, never fails the build.

Reports the median and the range rather than the average alone, because
simulator timings on a shared runner are noisy and a single figure hides that.
Only peak memory is reported: XCTMemoryMetric's "Memory Physical" is a delta over
the measured block, and its "Absolute" figure tracks the peak to within a few
kilobytes, so neither adds anything.
"""

from __future__ import annotations

import json
import math
import statistics
import sys

# metric identifier suffix -> (label, unit conversion, display unit)
WANTED = {
    "ApplicationFirstFramePresentationResponsive.duration": ("Launch until responsive", 1.0, "s"),
    ".physical_peak": ("Peak memory", 1 / 1024, "MB"),
    # TapToAudioBaselineUITests: tap until "Pause" shows. Includes XCTest's
    # polling for the button, so it reads about a second high; compare runs
    # on the same runner, not across machines.
    "XCTMetric_Clock.time.monotonic": ("Tap to playing (UI)", 1.0, "s"),
}


def describe(identifier: object):
    if not isinstance(identifier, str):
        return None
    for suffix, spec in WANTED.items():
        if identifier.endswith(suffix):
            return spec
    return None


def records(value: object):
    if isinstance(value, list):
        yield from (entry for entry in value if isinstance(entry, dict))


def main() -> int:
    try:
        tests = json.load(sys.stdin)
    except ValueError as error:
        print(f"Baseline metrics could not be parsed: {error}")
        return 0

    rows = []
    for test in records(tests):
        identifier = test.get("testIdentifier")
        name = identifier.split("/")[-1].removesuffix("()") if isinstance(identifier, str) else "?"
        for run in records(test.get("testRuns")):
            device_info = run.get("device")
            device = (device_info.get("deviceName") or "?") if isinstance(device_info, dict) else "?"
            for metric in records(run.get("metrics")):
                spec = describe(metric.get("identifier"))
                values = metric.get("measurements")
                if spec is None or not isinstance(values, list) or not values:
                    continue
                if any(type(value) not in (int, float) for value in values):
                    continue
                label, scale, unit = spec
                try:
                    scaled = [value * scale for value in values]
                except OverflowError:
                    continue
                if not all(math.isfinite(value) for value in scaled):
                    continue
                rows.append(
                    f"| {name} | {label} | {statistics.median(scaled):.2f} {unit} "
                    f"| {min(scaled):.2f}–{max(scaled):.2f} | {len(scaled)} | {device} |"
                )

    if not rows:
        print("No baseline metrics were recorded (the Baselines plan did not run, or every test skipped).")
        return 0

    print("### Launch and memory baselines (#148)")
    print()
    print("Measured on the CI simulator; compare across runs, not against a device.")
    print()
    print("| Test | Metric | Median | Range | Runs | Device |")
    print("|---|---|---|---|---|---|")
    for row in rows:
        print(row)
    return 0


if __name__ == "__main__":
    sys.exit(main())
