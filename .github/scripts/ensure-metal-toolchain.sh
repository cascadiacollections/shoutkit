#!/usr/bin/env bash
# Install the Metal Toolchain when this Xcode image does not already have it.
#
# Xcode 27 on the `xcode-27` runner can select the compiler and still fail
# `CompileMetalFile` with "cannot execute tool 'metal' due to missing Metal
# Toolchain". SwiftUIShaders compiles a `.metal` source into the app, so every
# job that builds Holmdel needs `metal`. Download only when the tool is absent:
# a warm image should not pay for the component on every run.
set -euo pipefail

if xcrun metal -v >/dev/null 2>&1; then
  echo "Metal Toolchain already available."
  exit 0
fi

echo "Metal Toolchain missing; downloading with xcodebuild -downloadComponent MetalToolchain"
xcodebuild -downloadComponent MetalToolchain

if ! xcrun metal -v >/dev/null 2>&1; then
  echo "::error::Metal Toolchain is still unavailable after xcodebuild -downloadComponent MetalToolchain"
  exit 1
fi

echo "Metal Toolchain installed."
