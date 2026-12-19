#!/usr/bin/env bash
# Install the unofficial rattleup prebuilt of Anthropic Rattle, pinned by SHA-256.
# Linux x86-64 with AVX2 only. Does not use `curl | sh`.
#
# The release archive unpacks as:
#   rattle-x86_64-linux/bin/rattle
#   rattle-x86_64-linux/bin/rattle-run
set -euo pipefail

VERSION="rattle-3237c1496"
ARCHIVE="rattle-x86_64-linux.tar.gz"
PREFIX="rattle-x86_64-linux"
SHA256="fd8940895869c128ae6f43b01366ef292168f139a247633582601b729179fcca"
COMPILER_SHA256="f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0"
URL="https://github.com/mikamika06/rattleup/releases/download/${VERSION}/${ARCHIVE}"
HOME_DIR="${RATTLE_HOME:-$HOME/.rattle}"

if [ "$(uname -s)" != Linux ] || [ "$(uname -m)" != x86_64 ]; then
  echo "Rattle proved builds need Linux x86-64." >&2
  exit 1
fi
if ! grep -qw avx2 /proc/cpuinfo; then
  echo "Rattle needs AVX2." >&2
  exit 1
fi

if [ -x "$HOME_DIR/bin/rattle" ] && [ -x "$HOME_DIR/bin/rattle-run" ]; then
  got="$(sha256sum "$HOME_DIR/bin/rattle" | cut -d ' ' -f 1)"
  if [ "$got" = "$COMPILER_SHA256" ]; then
    echo "Rattle already installed at $HOME_DIR"
    exit 0
  fi
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
curl -fsSL --retry 3 -o "$work/$ARCHIVE" "$URL"
echo "$SHA256  $work/$ARCHIVE" | sha256sum -c -
mkdir -p "$work/unpacked"
tar -xzf "$work/$ARCHIVE" -C "$work/unpacked"

compiler_dir="$work/unpacked/$PREFIX"
if [ ! -x "$compiler_dir/bin/rattle" ] || [ ! -x "$compiler_dir/bin/rattle-run" ]; then
  echo "archive is missing $PREFIX/bin/rattle or $PREFIX/bin/rattle-run" >&2
  echo "archive layout:" >&2
  tar -tzf "$work/$ARCHIVE" | awk -F/ 'NF<=3 {print}' >&2
  exit 1
fi

got="$(sha256sum "$compiler_dir/bin/rattle" | cut -d ' ' -f 1)"
if [ "$got" != "$COMPILER_SHA256" ]; then
  echo "compiler SHA-256 mismatch: $got" >&2
  exit 1
fi

rm -rf "$HOME_DIR"
mkdir -p "$(dirname "$HOME_DIR")"
mv "$compiler_dir" "$HOME_DIR"
echo "Installed Rattle at $HOME_DIR"
"$HOME_DIR/bin/rattle-run" --help >/dev/null
