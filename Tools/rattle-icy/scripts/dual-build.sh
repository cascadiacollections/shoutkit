#!/usr/bin/env bash
# Dual-build the ICY demuxer with rustc and proved Rattle, then compare transcripts.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

mkdir -p src build
python3 scripts/strip_rt.py proof/src/main.rt src/icy.rs
python3 scripts/strip_rt.py proof/src/main.rt src/icy_lib.rs --lib
python3 scripts/swift_parity.py

mkdir -p build
rustc --edition 2021 -D warnings src/icy.rs -o build/rattle-icy-rustc
./build/rattle-icy-rustc > build/rustc.out

if [ "${SKIP_RATTLE:-}" = 1 ]; then
  echo "SKIP_RATTLE=1: rustc build only"
  cat build/rustc.out
  exit 0
fi

RATTLE_HOME="${RATTLE_HOME:-$HOME/.rattle}"
export PATH="$RATTLE_HOME/bin:$PATH"
if ! command -v rattle-run >/dev/null; then
  echo "rattle-run not on PATH; run scripts/install-rattle.sh" >&2
  exit 1
fi

rattle-run --proved --name icy --build-only -o build/rattle-icy-rattle proof
./build/rattle-icy-rattle > build/rattle.out

if ! cmp -s build/rustc.out build/rattle.out; then
  echo "rustc and Rattle transcripts differ" >&2
  diff -u build/rustc.out build/rattle.out >&2 || true
  exit 1
fi

if [ -f vectors/golden.txt ]; then
  if ! cmp -s build/rustc.out vectors/golden.txt; then
    echo "transcript does not match vectors/golden.txt" >&2
    diff -u vectors/golden.txt build/rustc.out >&2 || true
    exit 1
  fi
fi

echo "dual-build: rustc and proved Rattle transcripts match"
cat build/rustc.out
