#!/bin/bash
# Compiles an unsigned Release iphoneos .app bundle from the XcodeGen-generated project.
# Uses `xcodebuild archive` with signing disabled so Swift Package dependencies resolve
# cleanly and test targets are excluded from the device build.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

xcodeproj="$(project_meta xcodeproj || true)"
app_target="$(project_meta app_target || true)"
scheme="$(project_meta scheme || true)"

if [ -z "$xcodeproj" ] || [ ! -d "$xcodeproj" ]; then
  stop "Missing Xcode project" "Run ci/prepare.sh before ci/build-unsigned.sh."
fi

work="$(mktemp -d "$TEMP/ios-unsigned-$RUN.XXXXXX")"
trap 'rm -rf "${work:?}"' EXIT

echo "=== Building unsigned Release iphoneos bundle ==="
xcodebuild archive \
  -project "$xcodeproj" \
  -scheme "$scheme" \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$work/App.xcarchive" \
  -derivedDataPath "$work/derived-data" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" \
  -quiet

app="$(find_app_bundle "$work/App.xcarchive/Products/Applications" "$app_target" || true)"
if [ -z "$app" ] || [ ! -d "$app" ]; then
  stop "Unsigned Release .app bundle was not created" "Expected a .app bundle under $work/App.xcarchive/Products/Applications."
fi

mkdir -p ci-out
out_zip="ci-out/${app_target}-unsigned.app.zip"
rm -f "$out_zip"
ditto -c -k --keepParent "$app" "$out_zip"

ls -lh "$out_zip"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  printf '### Unsigned Release device bundle\n\n- Target: `%s` (`iphoneos`, arm64)\n- Artifact: `ios-unsigned-app` (`%s`)\n' \
    "$app_target" "$(basename "$out_zip")" >> "$GITHUB_STEP_SUMMARY"
fi
