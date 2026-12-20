# Public TestFlight beta

App Store Connect app: Squan (6809239472), bundle `com.cascadiacollections.holmdel`.

Public invitation: https://testflight.apple.com/join/ZBSBTbRU

Use the existing **External beta** group. External testers need a build approved by Beta App Review; internal-only uploads cannot be used. Archive the Holmdel scheme with a new `CURRENT_PROJECT_VERSION` for all app and extension targets, from the command line with `XCODE_XCCONFIG_FILE="$PWD/HolmdelApp/Config/Shipping.xcconfig" xcodebuild archive …` so packages are size-optimized (Xcode's Product → Archive skips that file; see its header), then export using `app-store-connect` with `testFlightInternalTestingOnly` set to `false`. After processing, add the build to the group and submit it for review.

Routine builds reach TestFlight from the Xcode Cloud workflow on `main`. A push that only changes GitHub Actions, docs, or the marketing site does not upload. The path list, the App Store Connect file rule, and the manual-start override are in `docs/RELEASING.md`. The archive steps above are how a build is cut by hand when it has to be external-eligible, or when that workflow was skipped.

The same archive can be run from GitHub Actions: Actions → **TestFlight**, on `main`. Leave **upload** unchecked to stop after the signed IPA. Check it, and set **build_number** above every build of this version already in App Store Connect, to upload. The five repository secrets are listed in `docs/RELEASING.md`. The workflow archives the Holmdel scheme only. tvOS (`com.cascadiacollections.holmdel.tv`, scheme `HolmdelTVApp`) is a separate App Store Connect app and is not part of that run. On a Mac that is signed in to Xcode, `.github/scripts/testflight-archive.sh archive` is the same steps; the `xcodebuild` command above still works.

## What to Test

Tester notes live in `TestFlight/WhatToTest.en-US.txt`. Xcode Cloud reads a `TestFlight` folder beside the workspace or the xcodeproj, and this repository cannot see which of those the App Store Connect workflow uses, so `HolmdelApp/TestFlight/WhatToTest.en-US.txt` is an identical twin. Keep both files the same. Apple's limit is 4000 characters of UTF-8. `.github/scripts/testflight-what-to-test.py validate` checks that on every pull request.

When Xcode Cloud uploads a build, it attaches those notes as TestFlight **What to Test**. A push that only changes the notes still uploads, because testers receive the notes with the build (`docs/RELEASING.md`).

A manual GitHub Actions upload does not go through Xcode Cloud. After `altool` or `iTMSTransporter` succeeds, `.github/scripts/testflight-archive.sh` polls App Store Connect for `com.cascadiacollections.holmdel` at that marketing version and build number, then creates or updates the `en-US` `betaBuildLocalizations` `whatsNew` field. If the build has not appeared before the poll timeout, the upload still counts as success and the log says to paste the notes from `TestFlight/WhatToTest.en-US.txt`. The script never prints the API key or the JWT.

Initial external-eligible upload: version **0.5.1 (31)**, archived from `965dc6d` and uploaded on October 25, 2026. The review contact is configured privately in App Store Connect.
