#!/usr/bin/env bash
# Install the Metal Toolchain when this Xcode image does not already have it.
#
# Xcode 27 on the `xcode-27` runner can select the compiler and still fail
# `CompileMetalFile` with "cannot execute tool 'metal' due to missing Metal
# Toolchain". SwiftUIShaders compiles a `.metal` source into the app, so every
# job that builds Holmdel needs `metal`. Download only when the tool is absent:
# a warm image should not pay for the component on every run.
#
# `xcodebuild -downloadComponent MetalToolchain` can print "Done downloading"
# and return before `xcrun metal` is usable. On xcode-27-arm64 20261216.0451.1
# that gap was ~40-60 ms on two failing `Build app (iOS 27 SDK)` jobs and
# ~3-4 s on passing jobs of the same runs. Retry the probe instead of treating
# the first miss as a failed install.
#
# `--self-test` stubs `xcrun` and `xcodebuild` so the retry can be checked on
# Ubuntu. The `testflight-paths` job runs it.
set -euo pipefail

# Probe with a real invocation. `xcrun --find metal` can succeed while the
# component is still missing.
metal_available() {
  xcrun metal -v >/dev/null 2>&1
}

wait_for_metal() {
  local attempts="${METAL_TOOLCHAIN_RETRY_ATTEMPTS:-30}"
  local delay="${METAL_TOOLCHAIN_RETRY_SECONDS:-1}"
  local attempt=1
  while [ "$attempt" -le "$attempts" ]; do
    if metal_available; then
      return 0
    fi
    if [ "$attempt" -lt "$attempts" ]; then
      echo "Metal Toolchain not ready yet (attempt ${attempt}/${attempts}); retrying in ${delay}s"
      sleep "$delay"
    fi
    attempt=$((attempt + 1))
  done
  return 1
}

dump_metal_diagnostics() {
  echo "xcrun metal -v:"
  xcrun metal -v || true
  echo "xcodebuild -showComponent MetalToolchain:"
  xcodebuild -showComponent MetalToolchain || true
}

ensure_metal_toolchain() {
  if metal_available; then
    echo "Metal Toolchain already available."
    return 0
  fi

  echo "Metal Toolchain missing; downloading with xcodebuild -downloadComponent MetalToolchain"
  xcodebuild -downloadComponent MetalToolchain

  if wait_for_metal; then
    echo "Metal Toolchain installed."
    return 0
  fi

  echo "::error::Metal Toolchain is still unavailable after xcodebuild -downloadComponent MetalToolchain"
  dump_metal_diagnostics
  return 1
}

self_test() {
  local root script tmp stub_dir failures=0
  local output code downloaded
  root="$(cd "$(dirname "$0")/../.." && pwd)"
  script="$root/.github/scripts/ensure-metal-toolchain.sh"
  tmp="$(mktemp -d)"
  stub_dir="$tmp/bin"
  mkdir -p "$stub_dir"

  fail() {
    echo "FAIL: $1" >&2
    failures=$((failures + 1))
  }

  cat > "$stub_dir/xcrun" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
state="${METAL_STUB_STATE:?}"
if [ "${1:-}" != "metal" ] || [ "${2:-}" != "-v" ]; then
  echo "stub xcrun: unexpected args: $*" >&2
  exit 2
fi
if [ ! -f "$state/downloaded" ]; then
  echo "stub xcrun: metal is not installed" >&2
  exit 1
fi
count=0
if [ -f "$state/probe_count" ]; then
  count="$(cat "$state/probe_count")"
fi
count=$((count + 1))
printf '%s\n' "$count" > "$state/probe_count"
need="${METAL_STUB_READY_AFTER:-1}"
if [ "$count" -lt "$need" ]; then
  echo "stub xcrun: metal is not ready yet (probe ${count}/${need})" >&2
  exit 1
fi
echo "Apple metal stub"
EOF

  cat > "$stub_dir/xcodebuild" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
state="${METAL_STUB_STATE:?}"
case "${1:-}" in
  -downloadComponent)
    if [ "${2:-}" != "MetalToolchain" ]; then
      echo "stub xcodebuild: unexpected component ${2:-}" >&2
      exit 2
    fi
    : > "$state/downloaded"
    echo "Done downloading: Metal Toolchain stub"
    ;;
  -showComponent)
    if [ -f "$state/downloaded" ]; then
      echo "Metal Toolchain stub: downloaded"
    else
      echo "Metal Toolchain stub: missing"
      exit 1
    fi
    ;;
  *)
    echo "stub xcodebuild: unexpected args: $*" >&2
    exit 2
    ;;
esac
EOF
  chmod +x "$stub_dir/xcrun" "$stub_dir/xcodebuild"

  run_helper() {
    local case_dir="$1"
    shift
    mkdir -p "$case_dir"
    output=""
    code=0
    output="$(
      PATH="$stub_dir:$PATH" \
        METAL_STUB_STATE="$case_dir" \
        METAL_TOOLCHAIN_RETRY_ATTEMPTS=5 \
        METAL_TOOLCHAIN_RETRY_SECONDS=0 \
        "$@" \
        bash "$script" 2>&1
    )" || code=$?
  }

  # Warm image: metal is already usable, so the helper must not download.
  warm_dir="$tmp/warm"
  mkdir -p "$warm_dir"
  : > "$warm_dir/downloaded"
  run_helper "$warm_dir" env METAL_STUB_READY_AFTER=1
  if [ "$code" -ne 0 ] || [[ "$output" != *"Metal Toolchain already available."* ]]; then
    fail "warm image should skip the download, got status $code output [$output]"
  fi
  if [[ "$output" == *"downloading with xcodebuild"* ]]; then
    fail "warm image downloaded the Metal Toolchain"
  fi

  # Cold image whose first post-download probes fail, matching the CI race.
  race_dir="$tmp/race"
  run_helper "$race_dir" env METAL_STUB_READY_AFTER=3
  downloaded="$race_dir/downloaded"
  if [ "$code" -ne 0 ] || [[ "$output" != *"Metal Toolchain installed."* ]]; then
    fail "post-download race should succeed after retries, got status $code output [$output]"
  fi
  if [ ! -f "$downloaded" ]; then
    fail "post-download race never downloaded the Metal Toolchain"
  fi
  if [[ "$output" != *"Metal Toolchain not ready yet"* ]]; then
    fail "post-download race did not retry the metal probe"
  fi

  # Download succeeded, but metal never becomes usable.
  missing_dir="$tmp/missing"
  run_helper "$missing_dir" env METAL_STUB_READY_AFTER=99
  if [ "$code" -eq 0 ]; then
    fail "unavailable metal after download should fail, got output [$output]"
  fi
  if [[ "$output" != *"Metal Toolchain is still unavailable after xcodebuild -downloadComponent MetalToolchain"* ]]; then
    fail "unavailable metal after download omitted the error, got [$output]"
  fi
  if [[ "$output" != *"stub xcrun: metal is not ready yet"* ]]; then
    fail "unavailable metal after download omitted xcrun diagnostics, got [$output]"
  fi
  if [[ "$output" != *"Metal Toolchain stub: downloaded"* ]]; then
    fail "unavailable metal after download omitted component diagnostics, got [$output]"
  fi

  rm -rf "$tmp"

  if [ "$failures" -ne 0 ]; then
    echo "$failures Metal Toolchain helper self-test failure(s)." >&2
    exit 1
  fi
  echo "ensure-metal-toolchain.sh --self-test passed"
}

case "${1:-}" in
  --self-test) self_test ;;
  "") ensure_metal_toolchain ;;
  *)
    echo "usage: ensure-metal-toolchain.sh [--self-test]" >&2
    exit 2
    ;;
esac
