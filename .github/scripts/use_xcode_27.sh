#!/usr/bin/env bash
# Point this job at the newest Xcode 27 and show the device SDK.
#
# `xcodebuild -version` and `xcrun --sdk iphoneos --show-sdk-version` are the
# check App Store Connect's ITMS-90725 warning is about: the SDK that an
# upload is built with, not the deployment target. The job fails unless both
# are 27.x. Selection itself is select_xcode_27.py, which refuses any other
# major even when the image's "latest" bundle is a newer beta.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
selection="$(mktemp)"
python3 "$root/.github/scripts/select_xcode_27.py" > "$selection"

developer_dir=""
reported_sdk=""
while IFS= read -r line; do
  case "$line" in
    developer_dir=*) developer_dir="${line#developer_dir=}" ;;
    iphoneos_sdk=*) reported_sdk="${line#iphoneos_sdk=}" ;;
  esac
done < "$selection"
rm -f "$selection"

if [ -z "$developer_dir" ]; then
  echo "::error::select_xcode_27.py did not print a developer_dir"
  exit 1
fi

sudo xcode-select -s "$developer_dir"
echo "DEVELOPER_DIR=${developer_dir}"
# One shot, no pipe: `head` under `pipefail` can turn SIGPIPE into a failed step.
version_text="$(xcodebuild -version)"
printf '%s\n' "$version_text"
sdk="$(xcrun --sdk iphoneos --show-sdk-version)"
echo "iphoneos SDK ${sdk}"

first_line="${version_text%%$'\n'*}"
case "$first_line" in
  "Xcode 27."*) ;;
  *)
    echo "::error::expected Xcode 27, got ${first_line}"
    exit 1
    ;;
esac
case "$sdk" in
  27.*) ;;
  *)
    echo "::error::iphoneos SDK is ${sdk}; expected 27.x"
    exit 1
    ;;
esac
if [ -n "$reported_sdk" ] && [ "$reported_sdk" != "$sdk" ]; then
  echo "::error::selector reported iphoneos ${reported_sdk} but xcrun reports ${sdk}"
  exit 1
fi

# SwiftUIShaders compiles Metal into the app. The Xcode 27 image can select
# this toolchain and still lack `metal` until the component is downloaded.
"$root/.github/scripts/ensure-metal-toolchain.sh"
