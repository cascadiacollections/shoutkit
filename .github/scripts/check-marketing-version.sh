#!/usr/bin/env bash
# Check MARKETING_VERSION in the Xcode project, optionally against a release tag.
#
#   check-marketing-version.sh            # every target agrees (run on each PR)
#   check-marketing-version.sh 0.5.1      # ...and equals the tag (run on a tag push)
#
# Fails (exit 1) when the project disagrees with itself: every MARKETING_VERSION
# entry must carry one value, or the embedded watch app fails App Store
# validation (docs/RELEASING.md, step 2). The number of entries is not fixed: it
# grows with every target (12 until the UI-test target, #248, made it 14), and a
# hard-coded count failed the release it was meant to guard.
#
# Fails when a tag is given and differs from that value, except for v0.4.0, which
# was tagged against a tree reading 0.5.1 on purpose (DECISIONS.md, 2026-11-01).
set -euo pipefail

tag_version="${1:-}"
tag_version="${tag_version#v}"
pbxproj="${PBXPROJ:-HolmdelApp/Holmdel.xcodeproj/project.pbxproj}"

values="$(sed -n 's/^[[:space:]]*MARKETING_VERSION = \(.*\);$/\1/p' "$pbxproj")"
count="$(printf '%s\n' "$values" | grep -c . || true)"
distinct="$(printf '%s\n' "$values" | sort -u | grep . || true)"

if [ "$count" -eq 0 ]; then
  echo "::error::No MARKETING_VERSION entries found in $pbxproj." >&2
  exit 1
fi

if [ "$(printf '%s\n' "$distinct" | wc -l | tr -d ' ')" -ne 1 ]; then
  echo "::error::MARKETING_VERSION differs between targets: $(printf '%s' "$distinct" | tr '\n' ' ')" >&2
  exit 1
fi

if [ -z "$tag_version" ]; then
  echo "MARKETING_VERSION is $distinct on all $count configurations."
elif [ "$distinct" = "$tag_version" ]; then
  echo "MARKETING_VERSION $distinct matches the tag on all $count configurations."
elif [ "$tag_version" = "0.4.0" ]; then
  echo "::warning::Tag v0.4.0 differs from MARKETING_VERSION $distinct, as intended (DECISIONS.md, 2026-11-01)."
else
  echo "::error::Tag v$tag_version differs from MARKETING_VERSION $distinct. Bump every target, or tag v$distinct." >&2
  exit 1
fi
