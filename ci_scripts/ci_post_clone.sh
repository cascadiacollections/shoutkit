#!/bin/bash
# Xcode Cloud runs this after clone. The workflow may point at the workspace
# (this copy) or at HolmdelApp/Holmdel.xcodeproj (the twin beside it). Both
# files must stay identical; .github/scripts/testflight-changes.sh holds the
# rule and is what CI executes.
set -euo pipefail

repo="${CI_PRIMARY_REPOSITORY_PATH:-}"
if [ -z "$repo" ] || [ ! -f "$repo/.github/scripts/testflight-changes.sh" ]; then
  exit 0
fi

# Stamp the commit into Settings -> About (AppInfo.versionString), so a tester's
# screenshot names the revision. Release.xcconfig, which Beta includes, defaults
# GIT_COMMIT_SHA to "local", and AppInfo hides that value. CI_COMMIT is set by
# Xcode Cloud. A failed stamp only warns: it must never stop an upload.
xcconfig="$repo/HolmdelApp/Config/Release.xcconfig"
if [ -n "${CI_COMMIT:-}" ] && grep -q '^GIT_COMMIT_SHA = local$' "$xcconfig" 2>/dev/null; then
  sed -i '' "s/^GIT_COMMIT_SHA = local$/GIT_COMMIT_SHA = ${CI_COMMIT:0:7}/" "$xcconfig" \
    && echo "Stamped GIT_COMMIT_SHA = ${CI_COMMIT:0:7}" \
    || echo "warning: could not stamp GIT_COMMIT_SHA into $xcconfig"
else
  echo "warning: GIT_COMMIT_SHA not stamped (CI_COMMIT unset, or $xcconfig has no 'GIT_COMMIT_SHA = local' line)."
fi

exec /bin/bash "$repo/.github/scripts/testflight-changes.sh" gate
