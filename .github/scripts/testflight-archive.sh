#!/usr/bin/env bash
# Archive the ShoutKit iOS app and, when asked, upload that IPA to TestFlight.
#
# The Holmdel scheme is the iPhone and iPad app. Its Embed Watch Content phase
# puts the watch companion inside the same archive, and the phone and watch
# widgets ride along. tvOS is HolmdelTVApp, bundle com.cascadiacollections.holmdel.tv,
# a separate App Store Connect app, and this script does not archive it.
# Mac Catalyst is a destination of the Holmdel scheme; generic/platform=iOS
# does not include it.
#
# Local, signed into Xcode, login keychain (the hand archive still works too;
# see docs/TESTFLIGHT.md):
#
#   .github/scripts/testflight-archive.sh archive
#   BUILD_NUMBER=32 .github/scripts/testflight-archive.sh archive
#   BUILD_NUMBER=32 UPLOAD=1 ASC_KEY_ID=... ASC_ISSUER_ID=... \
#     ASC_KEY_PATH=~/AuthKey_XXXXXXXXXX.p8 \
#     .github/scripts/testflight-archive.sh archive
#
# GitHub Actions sets REQUIRE_SIGNING=1 and passes the repository secrets.
# The names to create are in docs/RELEASING.md. This script never prints those
# values. It is bash 3.2 compatible: that is /bin/bash on the macOS runner.
# After a successful upload it asks App Store Connect to set What to Test
# from TestFlight/WhatToTest.en-US.txt. A slow processing queue is a warning.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCHEME="Holmdel"
WORKSPACE="$ROOT/Holmdel.xcworkspace"
DESTINATION="generic/platform=iOS"
CONFIGURATION="Release"
APPLE_TEAM_ID="${APPLE_TEAM_ID:-9L45FNA7XM}"
ARCHIVE_DIR="$ROOT/build-archives/testflight"
if [ -n "${RUNNER_TEMP:-}" ]; then
  SIGNING_DIR="$RUNNER_TEMP/shoutkit-signing"
else
  SIGNING_DIR="$ARCHIVE_DIR/signing"
fi
STATE_FILE="${SHOUTKIT_SIGNING_STATE:-$SIGNING_DIR/state}"
PATHS_FILE="${SHOUTKIT_SIGNING_PATHS:-$SIGNING_DIR/paths}"
XCCONFIG="$ROOT/HolmdelApp/Config/Shipping.xcconfig"

die() {
  echo "::error::$*" >&2
  exit 1
}

upload_requested() {
  case "${UPLOAD:-}" in
    1 | true | TRUE | yes | YES) return 0 ;;
    *) return 1 ;;
  esac
}

bundle_id_for() {
  case "$1" in
    app) printf '%s\n' "com.cascadiacollections.holmdel" ;;
    widget) printf '%s\n' "com.cascadiacollections.holmdel.Widgets" ;;
    watch) printf '%s\n' "com.cascadiacollections.holmdel.watch" ;;
    watch-widget) printf '%s\n' "com.cascadiacollections.holmdel.watch.widgets" ;;
    *) die "Unknown bundle role: $1" ;;
  esac
}

validate_team() {
  if ! printf '%s' "$APPLE_TEAM_ID" | grep -Eq '^[A-Z0-9]{10}$'; then
    die "APPLE_TEAM_ID must be the 10-character Apple Developer team id."
  fi
}

validate_build_number() {
  local trimmed
  trimmed="$(printf '%s' "${BUILD_NUMBER:-}" | tr -d '[:space:]')"
  BUILD_NUMBER="$trimmed"
  if [ -z "$BUILD_NUMBER" ]; then
    if upload_requested; then
      die "upload is true and build_number is empty. Pass an integer higher than every build of this version already in App Store Connect. The committed CURRENT_PROJECT_VERSION stays 2."
    fi
    return 0
  fi
  if ! printf '%s' "$BUILD_NUMBER" | grep -Eq '^[1-9][0-9]*$'; then
    die "build_number must be a positive integer without leading zeros."
  fi
}

validate_key_id() {
  if ! printf '%s' "${ASC_KEY_ID:-}" | grep -Eq '^[A-Za-z0-9]{10}$'; then
    die "APP_STORE_CONNECT_API_KEY_ID must be the 10-character App Store Connect key id."
  fi
}

validate_issuer() {
  if ! printf '%s' "${ASC_ISSUER_ID:-}" | grep -Eq '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'; then
    die "APP_STORE_CONNECT_ISSUER_ID must be the issuer UUID shown on the App Store Connect API page."
  fi
}

validate_what_to_test() {
  command -v python3 >/dev/null 2>&1 || die "python3 is required to validate TestFlight What to Test notes."
  python3 "$ROOT/.github/scripts/testflight-what-to-test.py" validate --changelog \
    || die "TestFlight/WhatToTest.en-US.txt is missing or invalid. Xcode Cloud and this upload both read that file."
}

apply_what_to_test() {
  local version="$1" build="$2" status=0
  [ -n "${ASC_KEY_PATH:-}" ] || {
    echo "::warning::Upload succeeded, but ASC_KEY_PATH is unset, so What to Test was not applied. Paste the notes from TestFlight/WhatToTest.en-US.txt."
    return 0
  }
  python3 "$ROOT/.github/scripts/testflight-what-to-test.py" apply \
    --version "$version" \
    --build "$build" \
    --key-id "$ASC_KEY_ID" \
    --issuer-id "$ASC_ISSUER_ID" \
    --key-path "$ASC_KEY_PATH" || status=$?
  if [ "$status" -ne 0 ]; then
    echo "::warning::Upload succeeded, but What to Test could not be applied (status ${status}). Paste the notes from TestFlight/WhatToTest.en-US.txt."
  fi
  return 0
}

check_inputs() {
  validate_team
  validate_build_number
  if upload_requested; then
    if [ -z "${ASC_KEY_ID:-}" ] || [ -z "${ASC_ISSUER_ID:-}" ]; then
      die "upload requires APP_STORE_CONNECT_API_KEY_ID and APP_STORE_CONNECT_ISSUER_ID."
    fi
    if [ -z "${ASC_KEY_PATH:-}" ] && [ -z "${ASC_KEY_P8:-}" ]; then
      die "upload requires APP_STORE_CONNECT_API_KEY_P8 (or ASC_KEY_PATH locally)."
    fi
    validate_key_id
    validate_issuer
    validate_what_to_test
  fi
}

require_ci_secrets() {
  local missing
  missing=""
  if [ -z "${ASC_KEY_ID:-}" ]; then
    missing="$missing APP_STORE_CONNECT_API_KEY_ID"
  fi
  if [ -z "${ASC_ISSUER_ID:-}" ]; then
    missing="$missing APP_STORE_CONNECT_ISSUER_ID"
  fi
  if [ -z "${ASC_KEY_P8:-}" ] && [ -z "${ASC_KEY_PATH:-}" ]; then
    missing="$missing APP_STORE_CONNECT_API_KEY_P8"
  fi
  if [ -z "${APPLE_DISTRIBUTION_P12_BASE64:-}" ] && [ -z "${APPLE_DISTRIBUTION_P12_PATH:-}" ]; then
    missing="$missing APPLE_DISTRIBUTION_CERTIFICATE_P12_BASE64"
  fi
  if [ -z "${APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD:-}" ]; then
    missing="$missing APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD"
  fi
  if [ -n "$missing" ]; then
    die "Missing GitHub Actions secrets:$missing. Add them under repository Actions secrets (docs/RELEASING.md)."
  fi
  validate_key_id
  validate_issuer
}

decode_base64_to() {
  local dest="$1"
  if ! python3 -c 'import sys,base64; sys.stdout.buffer.write(base64.b64decode(sys.stdin.read()))' >"$dest"; then
    rm -f "$dest"
    return 1
  fi
  return 0
}

write_p8() {
  local dest="$1" raw
  raw="$(printf '%s' "${ASC_KEY_P8:-}" | tr -d '\r')"
  if printf '%s' "$raw" | grep -q 'PRIVATE KEY'; then
    printf '%s\n' "$raw" >"$dest"
    return 0
  fi
  if ! printf '%s' "$raw" | decode_base64_to "$dest"; then
    die "APP_STORE_CONNECT_API_KEY_P8 is neither a PEM private key nor base64 of one."
  fi
}

assert_private_key() {
  local file="$1"
  if ! grep -q 'PRIVATE KEY' "$file"; then
    die "APP_STORE_CONNECT_API_KEY_P8 is not a PEM private key. Paste the .p8 file, including the BEGIN and END lines, or base64 of that file."
  fi
}

assert_p12_readable() {
  local file="$1" err
  [ -s "$file" ] || die "The distribution certificate file is empty."
  [ -n "${APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD:-}" ] || die "APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD is empty. Re-export the .p12 with a password."
  case "$APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD" in
    *$'\n'*) die "APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD must be a single line." ;;
  esac
  err="$(mktemp)"
  if ! openssl pkcs12 -in "$file" -nokeys -passin env:APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD >/dev/null 2>"$err"; then
    if ! grep -q -F -- "$APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD" "$err"; then
      cat "$err" >&2 || true
    fi
    rm -f "$err"
    die "Could not read the distribution certificate. Check APPLE_DISTRIBUTION_CERTIFICATE_P12_BASE64 and APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD."
  fi
  rm -f "$err"
}

record_path() {
  mkdir -p "$(dirname "$PATHS_FILE")"
  printf '%s\n' "$1" >>"$PATHS_FILE"
  chmod 600 "$PATHS_FILE"
}

write_state() {
  local keychain="$1" default_before="$2" search_before="$3"
  mkdir -p "$(dirname "$STATE_FILE")"
  printf 'keychain=%s\ndefault_before=%s\nsearch_before=%s\n' \
    "$keychain" "$default_before" "$search_before" >"$STATE_FILE"
  chmod 600 "$STATE_FILE"
}

prepare_api_key() {
  local dest
  validate_key_id
  validate_issuer
  mkdir -p "$SIGNING_DIR/private_keys"
  dest="$SIGNING_DIR/private_keys/AuthKey_${ASC_KEY_ID}.p8"
  if [ -n "${ASC_KEY_P8:-}" ]; then
    write_p8 "$dest"
    record_path "$dest"
  elif [ -n "${ASC_KEY_PATH:-}" ]; then
    [ -f "$ASC_KEY_PATH" ] || die "ASC_KEY_PATH does not exist."
    if [ "$ASC_KEY_PATH" != "$dest" ]; then
      cp "$ASC_KEY_PATH" "$dest"
      record_path "$dest"
    fi
  else
    die "Missing GitHub Actions secret APP_STORE_CONNECT_API_KEY_P8."
  fi
  chmod 600 "$dest"
  assert_private_key "$dest"
  ASC_KEY_PATH="$dest"
  export ASC_KEY_PATH
}

materialize_p12() {
  local dest="$SIGNING_DIR/distribution.p12"
  mkdir -p "$SIGNING_DIR"
  if [ -n "${APPLE_DISTRIBUTION_P12_PATH:-}" ]; then
    [ -s "$APPLE_DISTRIBUTION_P12_PATH" ] || die "APPLE_DISTRIBUTION_P12_PATH is missing or empty."
    if [ "$APPLE_DISTRIBUTION_P12_PATH" != "$dest" ]; then
      cp "$APPLE_DISTRIBUTION_P12_PATH" "$dest"
      record_path "$dest"
    fi
  else
    [ -n "${APPLE_DISTRIBUTION_P12_BASE64:-}" ] || die "Missing GitHub Actions secret APPLE_DISTRIBUTION_CERTIFICATE_P12_BASE64."
    if ! printf '%s' "$APPLE_DISTRIBUTION_P12_BASE64" | decode_base64_to "$dest"; then
      die "APPLE_DISTRIBUTION_CERTIFICATE_P12_BASE64 is not valid base64."
    fi
    record_path "$dest"
  fi
  chmod 600 "$dest"
  printf '%s\n' "$dest"
}

prepare_keychain() {
  local p12 keychain password default_before search_before login identities
  if ! command -v security >/dev/null 2>&1; then
    die "The distribution certificate was provided, but this machine has no security(1) keychain. The archive step has to run on macOS."
  fi
  p12="$(materialize_p12)"
  assert_p12_readable "$p12"
  keychain="$SIGNING_DIR/shoutkit-signing.keychain-db"
  default_before="$(security default-keychain 2>/dev/null | tr -d '[:space:]"' || true)"
  search_before="$SIGNING_DIR/keychains-before.txt"
  security list-keychains -d user 2>/dev/null | sed 's/^[[:space:]]*//;s/"//g' >"$search_before" || true
  write_state "$keychain" "$default_before" "$search_before"
  record_path "$keychain"
  record_path "$search_before"
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  password="$(openssl rand -base64 32)"
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    echo "::add-mask::$password"
  fi
  security create-keychain -p "$password" "$keychain"
  security set-keychain-settings -lut 21600 "$keychain"
  security unlock-keychain -p "$password" "$keychain"
  security default-keychain -s "$keychain"
  login="$HOME/Library/Keychains/login.keychain-db"
  security list-keychains -d user -s "$keychain" "$login"
  security import "$p12" -k "$keychain" -P "$APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD" -f pkcs12 -A
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null
  unset password
  rm -f "$p12"
  identities="$(security find-identity -v -p codesigning "$keychain")"
  printf '%s\n' "$identities"
  if ! printf '%s\n' "$identities" | grep -Eq 'Apple Distribution|iPhone Distribution'; then
    die "The temporary keychain has no Apple Distribution identity. Export the Apple Distribution certificate for team ${APPLE_TEAM_ID}, not a development certificate."
  fi
  if ! printf '%s\n' "$identities" | grep -q "$APPLE_TEAM_ID"; then
    die "The distribution certificate is not for team ${APPLE_TEAM_ID}."
  fi
  APPLE_KEYCHAIN_PATH="$keychain"
  export APPLE_KEYCHAIN_PATH
  echo "Signing: temporary keychain, automatic provisioning (team ${APPLE_TEAM_ID})."
}

setup_signing() {
  umask 077
  mkdir -p "$SIGNING_DIR"
  chmod 700 "$SIGNING_DIR"
  : >"$PATHS_FILE"
  chmod 600 "$PATHS_FILE"
  if [ "${REQUIRE_SIGNING:-}" = "1" ]; then
    require_ci_secrets
  fi
  if [ "${REQUIRE_SIGNING:-}" = "1" ] || [ -n "${ASC_KEY_P8:-}${ASC_KEY_PATH:-}" ]; then
    prepare_api_key
  fi
  if [ "${REQUIRE_SIGNING:-}" = "1" ] || [ -n "${APPLE_DISTRIBUTION_P12_BASE64:-}${APPLE_DISTRIBUTION_P12_PATH:-}" ]; then
    prepare_keychain
  else
    write_state "" "" ""
    echo "Signing: login keychain. No distribution certificate was passed."
  fi
  unset ASC_KEY_P8 APPLE_DISTRIBUTION_P12_BASE64 APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD || true
}

restore_search_list() {
  local file="$1" line chains
  [ -f "$file" ] || return 0
  chains=()
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || continue
    chains+=("$line")
  done <"$file"
  if [ "${#chains[@]}" -gt 0 ]; then
    # ${name[@]+...} is safe for an empty array under set -u on bash 4.4,
    # and the length check above means it is non-empty here anyway.
    security list-keychains -d user -s ${chains[@]+"${chains[@]}"} >/dev/null 2>&1 || true
  fi
}

cleanup_signing() {
  local keychain="" default_before="" search_before="" line
  if [ -f "$STATE_FILE" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
      case "$line" in
        keychain=*) keychain="${line#keychain=}" ;;
        default_before=*) default_before="${line#default_before=}" ;;
        search_before=*) search_before="${line#search_before=}" ;;
      esac
    done <"$STATE_FILE"
  fi
  if [ -n "$keychain" ] && command -v security >/dev/null 2>&1; then
    security delete-keychain "$keychain" >/dev/null 2>&1 || true
  fi
  if [ -n "$search_before" ]; then
    restore_search_list "$search_before"
  fi
  if [ -n "$default_before" ] && command -v security >/dev/null 2>&1; then
    security default-keychain -s "$default_before" >/dev/null 2>&1 || true
  fi
  if [ -f "$PATHS_FILE" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
      [ -n "$line" ] || continue
      rm -rf -- "$line" || true
    done <"$PATHS_FILE"
  fi
  rm -f -- "$STATE_FILE" "$PATHS_FILE"
  if [ -n "${RUNNER_TEMP:-}" ]; then
    if command -v security >/dev/null 2>&1; then
      security delete-keychain "$RUNNER_TEMP/shoutkit-signing/shoutkit-signing.keychain-db" >/dev/null 2>&1 || true
    fi
    rm -rf -- "$RUNNER_TEMP/shoutkit-signing" "$RUNNER_TEMP/private_keys" "$RUNNER_TEMP/distribution.p12"
  fi
  return 0
}

finish() {
  status=$?
  trap - EXIT INT TERM
  cleanup_signing || true
  exit "$status"
}

write_export_options() {
  local dest="$1"
  validate_team
  # method app-store-connect and testFlightInternalTestingOnly false are what
  # docs/TESTFLIGHT.md requires for an external-eligible build. destination
  # stays export: xcodebuild's upload destination ignores the API key and
  # wants a signed-in Apple ID, which a runner does not have. altool uploads
  # the IPA afterwards, and only when upload is requested.
  cat >"$dest" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>destination</key>
	<string>export</string>
	<key>manageAppVersionAndBuildNumber</key>
	<false/>
	<key>method</key>
	<string>app-store-connect</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>stripSwiftSymbols</key>
	<true/>
	<key>teamID</key>
	<string>${APPLE_TEAM_ID}</string>
	<key>testFlightInternalTestingOnly</key>
	<false/>
	<key>uploadSymbols</key>
	<true/>
</dict>
</plist>
EOF
}

print_plan() {
  local upload_label="no" build_label="(committed CURRENT_PROJECT_VERSION)" signing_label="login keychain"
  if upload_requested; then
    upload_label="yes"
  fi
  if [ -n "${BUILD_NUMBER:-}" ]; then
    build_label="$BUILD_NUMBER"
  fi
  if [ "${REQUIRE_SIGNING:-}" = "1" ] || [ -n "${APPLE_DISTRIBUTION_P12_BASE64:-}${APPLE_DISTRIBUTION_P12_PATH:-}" ]; then
    signing_label="temporary keychain"
  fi
  cat <<EOF
scheme: ${SCHEME}
workspace: Holmdel.xcworkspace
destination: ${DESTINATION}
configuration: ${CONFIGURATION}
team: ${APPLE_TEAM_ID}
bundle: $(bundle_id_for app)
watch: embedded
widgets: embedded
tvos: excluded
mac-catalyst: excluded
upload: ${upload_label}
build_number: ${build_label}
signing: ${signing_label}
EOF
}

plist_get() {
  local key="$1" file="$2" value
  value="$(/usr/libexec/PlistBuddy -c "Print :${key}" "$file" 2>/dev/null)" || die "Missing ${key} in ${file}"
  printf '%s' "$value" | tr -d '[:space:]'
}

verify_app() {
  local app="$1" check_signature="$2"
  local watch widget watch_widget version build commit companion widget_id watch_id watch_widget_id signature
  [ -d "$app" ] || die "No app bundle at ${app}"
  watch="$app/Watch/HolmdelWatchApp.app"
  widget="$app/PlugIns/HolmdelWidgets.appex"
  watch_widget="$watch/PlugIns/HolmdelWatchWidgets.appex"
  [ -d "$watch" ] || die "No Watch/HolmdelWatchApp.app. The Holmdel target's Embed Watch Content phase did not produce a companion."
  [ -d "$widget" ] || die "No PlugIns/HolmdelWidgets.appex in the app bundle."
  [ -d "$watch_widget" ] || die "No Watch/HolmdelWatchApp.app/PlugIns/HolmdelWatchWidgets.appex in the app bundle."
  [ "$(plist_get CFBundleIdentifier "$app/Info.plist")" = "$(bundle_id_for app)" ] || die "Phone bundle id is not $(bundle_id_for app)."
  widget_id="$(plist_get CFBundleIdentifier "$widget/Info.plist")"
  [ "$widget_id" = "$(bundle_id_for widget)" ] || die "Widget bundle id is ${widget_id}."
  watch_id="$(plist_get CFBundleIdentifier "$watch/Info.plist")"
  [ "$watch_id" = "$(bundle_id_for watch)" ] || die "Watch bundle id is ${watch_id}."
  watch_widget_id="$(plist_get CFBundleIdentifier "$watch_widget/Info.plist")"
  [ "$watch_widget_id" = "$(bundle_id_for watch-widget)" ] || die "Watch widget bundle id is ${watch_widget_id}."
  companion="$(plist_get WKCompanionAppBundleIdentifier "$watch/Info.plist")"
  [ "$companion" = "$(bundle_id_for app)" ] || die "Watch companion id is ${companion}, expected $(bundle_id_for app)."
  if /usr/libexec/PlistBuddy -c "Print :WKBackgroundModes" "$watch/Info.plist" >/dev/null 2>&1; then
    die "Embedded watch app declares WKBackgroundModes. That key takes only watchOS session types; upload validation rejects it."
  fi
  version="$(plist_get CFBundleShortVersionString "$app/Info.plist")"
  build="$(plist_get CFBundleVersion "$app/Info.plist")"
  commit="$(plist_get GitCommitSHA "$app/Info.plist")"
  [ -n "$version" ] || die "CFBundleShortVersionString is empty."
  [ -n "$build" ] || die "CFBundleVersion is empty."
  if [ -n "${BUILD_NUMBER:-}" ] && [ "$build" != "$BUILD_NUMBER" ]; then
    die "CFBundleVersion is ${build}, expected ${BUILD_NUMBER}."
  fi
  if [ "$commit" = "local" ] || [ "$commit" != "$GIT_COMMIT_SHA" ]; then
    die "GitCommitSHA is ${commit}, expected ${GIT_COMMIT_SHA}. Settings → About would not name this commit."
  fi
  if [ -e "$app/Frameworks/DebugSupport.framework" ]; then
    die "DebugSupport.framework is embedded. Release must not ship Pulse."
  fi
  if [ -f "$app/Holmdel" ] && command -v otool >/dev/null 2>&1; then
    if otool -L "$app/Holmdel" | grep -q "DebugSupport.framework"; then
      die "The app binary loads DebugSupport.framework."
    fi
  fi
  if [ "$check_signature" = "yes" ]; then
    signature="$(codesign -dv --verbose=4 "$app" 2>&1 || true)"
    printf '%s\n' "$signature" | head -20
    if ! printf '%s\n' "$signature" | grep -q "Authority=Apple Distribution"; then
      die "Exported app is not signed by an Apple Distribution certificate."
    fi
    if ! codesign --verify --deep --strict "$app"; then
      die "codesign --verify --deep --strict failed for ${app}."
    fi
  fi
  VERIFIED_VERSION="$version"
  VERIFIED_BUILD="$build"
  echo "Verified ${app}: ${version} (${build}) · ${commit}; watch companion ${companion}."
}

resolve_commit() {
  if [ -z "${GIT_COMMIT_SHA:-}" ]; then
    GIT_COMMIT_SHA="$(git -C "$ROOT" rev-parse --short=7 HEAD)"
  fi
  GIT_COMMIT_SHA="$(printf '%s' "$GIT_COMMIT_SHA" | tr -d '[:space:]')"
  if ! printf '%s' "$GIT_COMMIT_SHA" | grep -Eq '^[0-9a-f]{7,40}$'; then
    die "GIT_COMMIT_SHA must be the commit this archive was built from."
  fi
  export GIT_COMMIT_SHA
}

run_logged() {
  local log="$1" status
  shift
  set +e
  "$@" 2>&1 | tee "$log"
  status=$?
  set -e
  if [ "$status" -ne 0 ]; then
    grep -E "error:|fatal error:" "$log" | sort -u | head -20 | sed 's/^/::error::/' || true
    die "Command failed (${status}). Log: ${log}"
  fi
}

auth_flags() {
  AUTH_FLAGS=()
  if [ -n "${ASC_KEY_PATH:-}" ]; then
    AUTH_FLAGS=(
      -allowProvisioningUpdates
      -authenticationKeyPath "$ASC_KEY_PATH"
      -authenticationKeyID "$ASC_KEY_ID"
      -authenticationKeyIssuerID "$ASC_ISSUER_ID"
    )
  fi
}

upload_ipa() {
  local ipa="$1" home_copy private_copy
  [ -n "${ASC_KEY_PATH:-}" ] || die "upload requires APP_STORE_CONNECT_API_KEY_P8."
  validate_key_id
  validate_issuer
  home_copy="$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8"
  private_copy="$HOME/.private_keys/AuthKey_${ASC_KEY_ID}.p8"
  install_key_copy "$home_copy"
  install_key_copy "$private_copy"
  echo "Uploading $(basename "$ipa") to App Store Connect for TestFlight."
  if xcrun --find altool >/dev/null 2>&1; then
    (
      cd "$SIGNING_DIR"
      xcrun altool --upload-app --type ios --file "$ipa" \
        --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
    )
    return 0
  fi
  if xcrun --find iTMSTransporter >/dev/null 2>&1; then
    xcrun iTMSTransporter -m upload -assetFile "$ipa" \
      -apiKey "$ASC_KEY_ID" -apiIssuer "$ASC_ISSUER_ID"
    return 0
  fi
  die "Neither xcrun altool nor xcrun iTMSTransporter is on PATH, so the IPA was not uploaded."
}

install_key_copy() {
  local dest="$1"
  if [ "$dest" = "$ASC_KEY_PATH" ]; then
    return 0
  fi
  if [ -e "$dest" ] && ! cmp -s "$ASC_KEY_PATH" "$dest"; then
    die "Refusing to overwrite ${dest}. Move that API key aside first."
  fi
  if [ ! -e "$dest" ]; then
    mkdir -p "$(dirname "$dest")"
    record_path "$dest"
    cp "$ASC_KEY_PATH" "$dest"
    chmod 600 "$dest"
  fi
}

write_summary() {
  local ipa="$1" upload_label="no" body
  if upload_requested; then
    upload_label="yes"
  fi
  body="$(printf '%s\n' \
    "### TestFlight archive" \
    "" \
    "- Scheme: Holmdel for iOS, watch companion and widgets embedded" \
    "- Version: ${VERIFIED_VERSION} (${VERIFIED_BUILD}) · ${GIT_COMMIT_SHA}" \
    "- Team: ${APPLE_TEAM_ID}" \
    "- Upload: ${upload_label}" \
    "- tvOS and Mac Catalyst: not in this archive" \
    "- IPA (runner disk only, not a GitHub artifact): \`${ipa}\`")"
  printf '%s\n' "$body"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    printf '%s\n' "$body" >>"$GITHUB_STEP_SUMMARY"
  fi
}

archive_app() {
  local archive export_dir ipa ipa_count settings_build
  trap finish EXIT INT TERM
  check_inputs
  setup_signing
  [ -f "$XCCONFIG" ] || die "Missing ${XCCONFIG}"
  [ -d "$WORKSPACE" ] || die "Missing Holmdel.xcworkspace"
  command -v xcodebuild >/dev/null 2>&1 || die "xcodebuild is not on PATH."
  resolve_commit
  export XCODE_XCCONFIG_FILE="$XCCONFIG"
  cd "$ROOT"
  mkdir -p "$ARCHIVE_DIR"
  archive="$ARCHIVE_DIR/Holmdel.xcarchive"
  export_dir="$ARCHIVE_DIR/export"
  rm -rf "$archive" "$export_dir"
  auth_flags
  echo "Archiving ${SCHEME} (${CONFIGURATION}) for ${DESTINATION}."
  echo "GIT_COMMIT_SHA=${GIT_COMMIT_SHA} team=${APPLE_TEAM_ID} xcconfig=${XCODE_XCCONFIG_FILE}"
  settings_build=()
  if [ -n "${BUILD_NUMBER:-}" ]; then
    settings_build=("CURRENT_PROJECT_VERSION=${BUILD_NUMBER}")
  fi
  # shellcheck disable=SC2086
  run_logged "$ARCHIVE_DIR/xcodebuild-archive.log" \
    xcodebuild \
    -workspace "$WORKSPACE" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -destination "$DESTINATION" \
    -archivePath "$archive" \
    -derivedDataPath "$ROOT/DerivedData" \
    ${AUTH_FLAGS[@]+"${AUTH_FLAGS[@]}"} \
    "DEVELOPMENT_TEAM=${APPLE_TEAM_ID}" \
    CODE_SIGN_STYLE=Automatic \
    "GIT_COMMIT_SHA=${GIT_COMMIT_SHA}" \
    ${settings_build[@]+"${settings_build[@]}"} \
    ${APPLE_KEYCHAIN_PATH:+"OTHER_CODE_SIGN_FLAGS=--keychain ${APPLE_KEYCHAIN_PATH}"} \
    archive
  verify_app "$archive/Products/Applications/Holmdel.app" no
  write_export_options "$ARCHIVE_DIR/ExportOptions.plist"
  echo "Exporting a signed IPA (testFlightInternalTestingOnly false)."
  run_logged "$ARCHIVE_DIR/xcodebuild-export.log" \
    xcodebuild -exportArchive \
    -archivePath "$archive" \
    -exportPath "$export_dir" \
    -exportOptionsPlist "$ARCHIVE_DIR/ExportOptions.plist" \
    ${AUTH_FLAGS[@]+"${AUTH_FLAGS[@]}"}
  ipa_count="$(find "$export_dir" -name '*.ipa' -print | wc -l | tr -d '[:space:]')"
  [ "$ipa_count" = "1" ] || die "Expected one IPA in ${export_dir}, found ${ipa_count}."
  ipa="$(find "$export_dir" -name '*.ipa' -print)"
  IPA_UNPACK="$(mktemp -d)"
  record_path "$IPA_UNPACK"
  unzip -q "$ipa" -d "$IPA_UNPACK"
  verify_app "$IPA_UNPACK/Payload/Holmdel.app" yes
  rm -rf "$IPA_UNPACK"
  if upload_requested; then
    upload_ipa "$ipa"
    echo "Upload finished. App Store Connect still has to process the build. Add it to the External beta group by hand (docs/TESTFLIGHT.md)."
    apply_what_to_test "$VERIFIED_VERSION" "$VERIFIED_BUILD"
  else
    echo "Upload skipped. Signed IPA: ${ipa}"
  fi
  write_summary "$ipa"
}

cmd_check() {
  local p12
  check_inputs
  if [ "${REQUIRE_SIGNING:-}" = "1" ]; then
    # finish deletes key material on the way out, including when the p12
    # password is rejected after the files have been written.
    trap finish EXIT INT TERM
    require_ci_secrets
    umask 077
    mkdir -p "$SIGNING_DIR"
    prepare_api_key
    p12="$(materialize_p12)"
    assert_p12_readable "$p12"
    rm -f "$p12"
  fi
  print_plan
}

usage() {
  echo "usage: testflight-archive.sh archive | --check | cleanup-signing | --write-export-options FILE | --self-test" >&2
  exit 2
}

self_test() {
  local failures=0 script workflow tmp p12 output code triggers upload_default secret_file
  script="$ROOT/.github/scripts/testflight-archive.sh"
  workflow="$ROOT/.github/workflows/testflight.yml"
  tmp="$(mktemp -d)"

  fail() {
    echo "FAIL: $1" >&2
    failures=$((failures + 1))
  }

  [ -x "$script" ] || fail "testflight-archive.sh is not executable"
  [ -f "$workflow" ] || fail "testflight.yml is missing"
  [ -f "$ROOT/.github/scripts/testflight-what-to-test.py" ] || fail "testflight-what-to-test.py is missing"
  [ -f "$ROOT/TestFlight/WhatToTest.en-US.txt" ] || fail "TestFlight/WhatToTest.en-US.txt is missing"
  [ -f "$ROOT/HolmdelApp/TestFlight/WhatToTest.en-US.txt" ] || fail "HolmdelApp/TestFlight/WhatToTest.en-US.txt is missing"
  if ! grep -q "apply_what_to_test" "$script"; then
    fail "archive script must apply What to Test after upload"
  fi
  python3 "$ROOT/.github/scripts/testflight-what-to-test.py" validate --changelog >/dev/null \
    || fail "What to Test notes failed validation"

  triggers="$(awk '
    $0 == "on:" { in_on = 1; next }
    in_on && $0 !~ /^ / { in_on = 0 }
    in_on && $0 ~ /^  [A-Za-z0-9_]+:/ { print $1 }
  ' "$workflow")"
  if [ "$triggers" != "workflow_dispatch:" ]; then
    fail "testflight.yml triggers must be only workflow_dispatch, got [$triggers]"
  fi
  if grep -q "contents: write" "$workflow"; then
    fail "testflight.yml must not request contents: write"
  fi
  if ! grep -q "if: always()" "$workflow"; then
    fail "testflight.yml must clean the keychain in if: always()"
  fi
  if ! grep -q "runs-on: xcode-27" "$workflow"; then
    fail "testflight.yml must use the xcode-27 runner"
  fi
  if ! grep -q "use_xcode_27.sh" "$workflow"; then
    fail "testflight.yml must select Xcode 27 with use_xcode_27.sh"
  fi
  if grep -q "sort -V" "$workflow"; then
    fail "testflight.yml must not pick an Xcode with sort -V"
  fi
  if ! grep -q "refs/heads/main" "$workflow"; then
    fail "testflight.yml must refuse to run off main (and version tags)"
  fi
  # Build the forbidden flag in a variable so this guard does not contain it.
  tv_scheme="HolmdelTVApp"
  if grep -n -- "-scheme ${tv_scheme}" "$workflow" "$script"; then
    fail "tvOS must not be archived by the iOS TestFlight workflow"
  fi
  upload_default="$(awk '
    $0 ~ /^      upload:$/ { in_up = 1; next }
    in_up && $0 ~ /^      [A-Za-z0-9_]+:$/ { in_up = 0 }
    in_up && $0 ~ /default:/ { print $2 }
  ' "$workflow")"
  if [ "$upload_default" != "false" ]; then
    fail "upload input must default to false, got [$upload_default]"
  fi

  for name in \
    APP_STORE_CONNECT_API_KEY_ID \
    APP_STORE_CONNECT_ISSUER_ID \
    APP_STORE_CONNECT_API_KEY_P8 \
    APPLE_DISTRIBUTION_CERTIFICATE_P12_BASE64 \
    APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD
  do
    if ! grep -q "secrets.${name}" "$workflow"; then
      fail "workflow does not reference secrets.${name}"
    fi
    if ! grep -q "$name" "$ROOT/docs/RELEASING.md"; then
      fail "docs/RELEASING.md does not name ${name}"
    fi
  done

  if [ "$(bundle_id_for app)" != "com.cascadiacollections.holmdel" ]; then
    fail "phone bundle id"
  fi
  if [ "$(bundle_id_for widget)" != "com.cascadiacollections.holmdel.Widgets" ]; then
    fail "widget bundle id"
  fi
  if [ "$(bundle_id_for watch)" != "com.cascadiacollections.holmdel.watch" ]; then
    fail "watch bundle id"
  fi
  if [ "$(bundle_id_for watch-widget)" != "com.cascadiacollections.holmdel.watch.widgets" ]; then
    fail "watch widget bundle id"
  fi

  APPLE_TEAM_ID="9L45FNA7XM" write_export_options "$tmp/ExportOptions.plist" || fail "export options"
  if ! grep -q "<string>app-store-connect</string>" "$tmp/ExportOptions.plist"; then
    fail "export method"
  fi
  if ! grep -q "<string>9L45FNA7XM</string>" "$tmp/ExportOptions.plist"; then
    fail "export team"
  fi
  if ! grep -q "<string>automatic</string>" "$tmp/ExportOptions.plist"; then
    fail "export signing style"
  fi
  if ! grep -q "<string>export</string>" "$tmp/ExportOptions.plist"; then
    fail "export destination"
  fi
  if ! grep -A1 "<key>testFlightInternalTestingOnly</key>" "$tmp/ExportOptions.plist" | grep -q "<false/>"; then
    fail "testFlightInternalTestingOnly must be false"
  fi
  if ! grep -A1 "<key>manageAppVersionAndBuildNumber</key>" "$tmp/ExportOptions.plist" | grep -q "<false/>"; then
    fail "manageAppVersionAndBuildNumber must be false"
  fi

  code=0
  UPLOAD=true BUILD_NUMBER="" bash "$script" --check >/dev/null 2>"$tmp/err" || code=$?
  if [ "$code" -eq 0 ]; then
    fail "upload without a build number should fail"
  fi
  code=0
  UPLOAD=false BUILD_NUMBER="0" bash "$script" --check >/dev/null 2>>"$tmp/err" || code=$?
  if [ "$code" -eq 0 ]; then
    fail "build number 0 should fail"
  fi
  code=0
  UPLOAD=false BUILD_NUMBER="032" bash "$script" --check >/dev/null 2>>"$tmp/err" || code=$?
  if [ "$code" -eq 0 ]; then
    fail "leading zero should fail"
  fi
  code=0
  UPLOAD=false BUILD_NUMBER="abc" bash "$script" --check >/dev/null 2>>"$tmp/err" || code=$?
  if [ "$code" -eq 0 ]; then
    fail "non-numeric build number should fail"
  fi
  code=0
  APPLE_TEAM_ID="not-a-team" UPLOAD=false BUILD_NUMBER="" bash "$script" --check >/dev/null 2>>"$tmp/err" || code=$?
  if [ "$code" -eq 0 ]; then
    fail "bad team id should fail"
  fi

  output="$(UPLOAD=false BUILD_NUMBER="32" APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD="p12-secret-value-xyz" ASC_KEY_P8="MARKERPRIVATEDATA" bash "$script" --check 2>&1)" || fail "--check dry-run plan failed: $output"
  printf '%s\n' "$output" | grep -q "scheme: Holmdel" || fail "plan scheme"
  printf '%s\n' "$output" | grep -q "destination: generic/platform=iOS" || fail "plan destination"
  printf '%s\n' "$output" | grep -q "tvos: excluded" || fail "plan tvos"
  printf '%s\n' "$output" | grep -q "mac-catalyst: excluded" || fail "plan catalyst"
  printf '%s\n' "$output" | grep -q "upload: no" || fail "plan upload"
  printf '%s\n' "$output" | grep -q "build_number: 32" || fail "plan build"
  printf '%s\n' "$output" | grep -q "signing: login keychain" || fail "plan signing"
  if printf '%s\n' "$output" | grep -q "p12-secret-value-xyz"; then
    fail "plan printed the certificate password"
  fi
  if printf '%s\n' "$output" | grep -q "MARKERPRIVATEDATA"; then
    fail "plan printed API key material"
  fi

  output="$(REQUIRE_SIGNING=1 UPLOAD=false BUILD_NUMBER="" bash "$script" --check 2>&1 || true)"
  for name in \
    APP_STORE_CONNECT_API_KEY_ID \
    APP_STORE_CONNECT_ISSUER_ID \
    APP_STORE_CONNECT_API_KEY_P8 \
    APPLE_DISTRIBUTION_CERTIFICATE_P12_BASE64 \
    APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD
  do
    printf '%s\n' "$output" | grep -q "$name" || fail "missing-secret error did not name ${name}"
  done

  openssl req -x509 -newkey rsa:2048 -keyout "$tmp/key.pem" -out "$tmp/cert.pem" \
    -days 1 -nodes -subj "/CN=TestFlight archive self-test" >/dev/null 2>&1
  openssl pkcs12 -export -out "$tmp/dist.p12" -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
    -passout pass:test-password
  printf '%s\n' "-----BEGIN PRIVATE KEY-----" "MARKERPRIVATEDATA" "-----END PRIVATE KEY-----" >"$tmp/AuthKey.p8"
  output="$(
    REQUIRE_SIGNING=1 \
      UPLOAD=false \
      BUILD_NUMBER=32 \
      ASC_KEY_ID=ABCDEF1234 \
      ASC_ISSUER_ID=00000000-0000-0000-0000-000000000000 \
      ASC_KEY_PATH="$tmp/AuthKey.p8" \
      APPLE_DISTRIBUTION_P12_PATH="$tmp/dist.p12" \
      APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD=test-password \
      SHOUTKIT_SIGNING_STATE="$tmp/check-state" \
      SHOUTKIT_SIGNING_PATHS="$tmp/check-paths" \
      bash "$script" --check 2>&1
  )" || fail "REQUIRE_SIGNING --check should accept a readable p12: $output"
  printf '%s\n' "$output" | grep -q "signing: temporary keychain" || fail "plan should say temporary keychain"
  if printf '%s\n' "$output" | grep -q "test-password"; then
    fail "--check printed the p12 password"
  fi
  if printf '%s\n' "$output" | grep -q "MARKERPRIVATEDATA"; then
    fail "--check printed the private key body"
  fi
  code=0
  REQUIRE_SIGNING=1 \
    UPLOAD=false \
    BUILD_NUMBER=32 \
    ASC_KEY_ID=ABCDEF1234 \
    ASC_ISSUER_ID=00000000-0000-0000-0000-000000000000 \
    ASC_KEY_PATH="$tmp/AuthKey.p8" \
    APPLE_DISTRIBUTION_P12_PATH="$tmp/dist.p12" \
    APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD=wrong-password \
    SHOUTKIT_SIGNING_STATE="$tmp/bad-state" \
    SHOUTKIT_SIGNING_PATHS="$tmp/bad-paths" \
    bash "$script" --check >"$tmp/bad-out" 2>"$tmp/bad-err" || code=$?
  if [ "$code" -eq 0 ]; then
    fail "wrong p12 password should fail"
  fi
  if grep -q "wrong-password" "$tmp/bad-out" "$tmp/bad-err"; then
    fail "wrong-password text leaked into --check output"
  fi
  for leaked in \
    "$ROOT/build-archives/testflight/signing/distribution.p12" \
    "$ROOT/build-archives/testflight/signing/private_keys/AuthKey_ABCDEF1234.p8" \
    "${RUNNER_TEMP:-/nonexistent}/shoutkit-signing/distribution.p12" \
    "${RUNNER_TEMP:-/nonexistent}/shoutkit-signing/private_keys/AuthKey_ABCDEF1234.p8"
  do
    if [ -e "$leaked" ]; then
      fail "key material left at ${leaked}"
    fi
  done

  secret_file="$tmp/delete-me.p8"
  printf '%s\n' "secret" >"$secret_file"
  keep_file="$tmp/keep-me"
  printf '%s\n' "keep" >"$keep_file"
  # Assign directly. A VAR=value prefix on a shell function is not reliable
  # on the bash 3.2 that ships with macOS.
  PATHS_FILE="$tmp/paths"
  STATE_FILE="$tmp/state"
  : >"$PATHS_FILE"
  printf 'keychain=\ndefault_before=\nsearch_before=\n' >"$STATE_FILE"
  record_path "$secret_file"
  cleanup_signing
  if [ -e "$secret_file" ]; then
    fail "cleanup left a recorded secret file"
  fi
  if [ ! -f "$keep_file" ]; then
    fail "cleanup removed a file it did not record"
  fi
  STATE_FILE="$tmp/missing-state"
  PATHS_FILE="$tmp/missing-paths"
  cleanup_signing

  rm -rf "$tmp"
  if [ "$failures" -ne 0 ]; then
    echo "$failures TestFlight archive self-test failure(s)." >&2
    exit 1
  fi
  echo "TestFlight archive self-test passed."
}

case "${1:-}" in
  archive) archive_app ;;
  --check) cmd_check ;;
  cleanup-signing) cleanup_signing ;;
  --write-export-options)
    [ -n "${2:-}" ] || usage
    write_export_options "$2"
    ;;
  --self-test) self_test ;;
  *) usage ;;
esac
