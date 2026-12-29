#!/usr/bin/env python3
"""Offline tests for choosing an Xcode and simulator pair."""

import io
import unittest
from contextlib import redirect_stderr, redirect_stdout
from unittest.mock import patch

import select_xcode_and_simulator as selector


class SelectXcodeAndSimulatorTests(unittest.TestCase):
    def test_prefers_newest_matching_xcode_with_a_27_device_sdk(self):
        older = "/Applications/Xcode_27.0.app"
        newer = "/Applications/Xcode_27.1.app"
        older_dir = f"{older}/Contents/Developer"
        newer_dir = f"{newer}/Contents/Developer"
        iphones = {
            (27, 0): [("iPhone", "older-runtime")],
            (27, 1): [("iPhone", "newer-runtime")],
        }

        for device_sdk, expected_dir, expected_udid in (
            (None, older_dir, "older-runtime"),
            ((28, 0), older_dir, "older-runtime"),
            ((27, 1), newer_dir, "newer-runtime"),
        ):
            with self.subTest(device_sdk=device_sdk):
                sdks = {
                    (older_dir, "iphonesimulator"): (27, 0),
                    (older_dir, "iphoneos"): (27, 0),
                    (newer_dir, "iphonesimulator"): (27, 1),
                    (newer_dir, "iphoneos"): device_sdk,
                }
                stdout = io.StringIO()
                stderr = io.StringIO()
                with (
                    patch.object(selector, "iphones_by_runtime", return_value=iphones),
                    patch.object(selector.glob, "glob", return_value=[older, newer]),
                    patch.object(selector.os.path, "realpath", side_effect=lambda path: path),
                    patch.object(selector, "sdk_version", side_effect=lambda *key: sdks[key]),
                    redirect_stdout(stdout),
                    redirect_stderr(stderr),
                ):
                    self.assertEqual(selector.main(), 0, stderr.getvalue())
                self.assertEqual(stdout.getvalue(), f"developer_dir={expected_dir}\nudid={expected_udid}\n")


if __name__ == "__main__":
    unittest.main()
