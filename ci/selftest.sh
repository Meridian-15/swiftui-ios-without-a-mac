#!/bin/bash
# Fast offline checks for scripts, project.yml parsing, Swift source layout, simulator selection,
# Xcode version selection, and mocked archive/export flow.
# Needs no Xcode build, no simulator, and no Apple account. Runs on Linux or macOS.
set -euo pipefail

cd "$(dirname "$0")/.."
passed=0

ok() {
  passed=$((passed + 1))
  printf 'PASS: %s\n' "$1"
}

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# 1. Shell syntax check on every script.
for s in ci/*.sh; do
  bash -n "$s" || fail "bash -n $s"
done
ok "bash -n on all ci/*.sh scripts"

# 2. SwiftUI source, unit test, UI test, and AGENTS.md layout checks.
for f in project.yml AGENTS.md Sources/HelloApp.swift Sources/TapCounter.swift Sources/ContentView.swift Tests/HelloSwiftUITests.swift UITests/HelloSwiftUIUITests.swift; do
  [ -s "$f" ] || fail "missing or empty $f"
done
grep -q '@main' Sources/HelloApp.swift || fail "Sources/HelloApp.swift missing @main"
grep -q 'accessibilityIdentifier("tapButton")' Sources/ContentView.swift || fail "Sources/ContentView.swift missing tapButton accessibilityIdentifier"
grep -q '@testable import HelloSwiftUI' Tests/HelloSwiftUITests.swift || fail "Tests/HelloSwiftUITests.swift missing @testable import"
grep -q 'XCUIApplication()' UITests/HelloSwiftUIUITests.swift || fail "UITests/HelloSwiftUIUITests.swift missing XCUIApplication"
ok "SwiftUI sources, unit test, UI test, and AGENTS.md layout"

# 3. project.yml metadata resolution (including quotes, comments, bundleIdPrefix, and overrides).
# shellcheck source=ci/common.sh
. ci/common.sh
[ "$(project_meta project_name)" = "HelloSwiftUI" ] || fail "project_name mismatch: $(project_meta project_name)"
[ "$(project_meta app_target)" = "HelloSwiftUI" ] || fail "app_target mismatch: $(project_meta app_target)"
[ "$(project_meta scheme)" = "HelloSwiftUI" ] || fail "scheme mismatch: $(project_meta scheme)"
[ "$(project_meta bundle_id)" = "com.example.HelloSwiftUI" ] || fail "bundle_id mismatch: $(project_meta bundle_id)"
[ "$(project_meta xcodeproj)" = "HelloSwiftUI.xcodeproj" ] || fail "xcodeproj mismatch"
[ "$(project_meta pbxproj)" = "HelloSwiftUI.xcodeproj/project.pbxproj" ] || fail "pbxproj mismatch"

cat > "$tmp/custom.yml" <<'YAML'
name: "My App" # inline comment
options:
  bundleIdPrefix: com.acme
targets:
  MacHelper:
    type: application
    platform: macOS
    sources: [MacSources]
  HelperLib:
    type: framework
    platform: iOS
  PocketApp:
    type: application
    platform: iOS
    sources: [Sources]
  PocketAppTests:
    type: bundle.unit-test
    platform: iOS
YAML
[ "$(CI_PROJECT_YML="$tmp/custom.yml" project_meta project_name)" = "My App" ] || fail "quoted project_name mismatch"
[ "$(CI_PROJECT_YML="$tmp/custom.yml" project_meta app_target)" = "PocketApp" ] || fail "iOS application target selection mismatch"
[ "$(CI_PROJECT_YML="$tmp/custom.yml" project_meta bundle_id)" = "com.acme.PocketApp" ] || fail "bundleIdPrefix fallback mismatch"
[ "$(CI_PROJECT_YML="$tmp/custom.yml" CI_BUNDLE_ID="org.override.app" project_meta bundle_id)" = "org.override.app" ] || fail "CI_BUNDLE_ID override mismatch"
[ "$(CI_PROJECT_YML="$tmp/custom.yml" CI_SCHEME="CustomScheme" project_meta scheme)" = "CustomScheme" ] || fail "CI_SCHEME override mismatch"
ok "project.yml parsing, iOS application target detection, and overrides"

# 3b. find_app_bundle skips UI test runner bundles and handles spaces in app names.
mkdir -p "$tmp/sim-products/My Custom App.app" "$tmp/sim-products/HelloSwiftUIUITests-Runner.app"
found_app="$(find_app_bundle "$tmp/sim-products" "HelloSwiftUI")"
[ "$found_app" = "$tmp/sim-products/My Custom App.app" ] || fail "find_app_bundle failed with Runner.app present: $found_app"
ok "find_app_bundle ignores UI test runner bundles and handles spaced app names"

# 4. Simulator picker handles duplicate iOS 27.2 runtimes, iPhone Duo, numeric versions, and fallbacks.
sim_standard="$(pick_iphone_simulator <<'JSON'
{
  "runtimes": [
    {"name": "iOS 27.0", "identifier": "rt-27-0", "isAvailable": true},
    {"name": "iOS 27.1", "identifier": "rt-27-1", "isAvailable": true},
    {"name": "iOS 27.2", "identifier": "rt-27-2-a", "isAvailable": true},
    {"name": "iOS 27.2", "identifier": "rt-27-2-b", "isAvailable": true},
    {"name": "watchOS 27.2", "identifier": "rt-w-27-2", "isAvailable": true}
  ],
  "devices": {
    "rt-27-0": [{"name": "iPhone 17", "udid": "00000000-0000-0000-0000-000000000001", "isAvailable": true}],
    "rt-27-1": [{"name": "iPhone Duo", "udid": "00000000-0000-0000-0000-000000000002", "isAvailable": true}],
    "rt-27-2-a": [
      {"name": "iPhone Air", "udid": "00000000-0000-0000-0000-000000000003", "isAvailable": true},
      {"name": "iPhone 17", "udid": "00000000-0000-0000-0000-000000000004", "isAvailable": true},
      {"name": "iPhone 18 Pro", "udid": "00000000-0000-0000-0000-000000000005", "isAvailable": true}
    ],
    "rt-27-2-b": [
      {"name": "iPhone Duo", "udid": "00000000-0000-0000-0000-000000000006", "isAvailable": true}
    ],
    "rt-w-27-2": [{"name": "Apple Watch Series 12", "udid": "00000000-0000-0000-0000-000000000007", "isAvailable": true}]
  }
}
JSON
)"
[ "$sim_standard" = "iOS 27.2|iPhone 17|00000000-0000-0000-0000-000000000004" ] || fail "pick_iphone_simulator picked wrong device: $sim_standard"

sim_fallback="$(pick_iphone_simulator <<'JSON'
{
  "runtimes": [
    {"name": "iOS 27.2", "identifier": "rt-2", "isAvailable": true},
    {"name": "iOS 27.10", "identifier": "rt-10", "isAvailable": true}
  ],
  "devices": {
    "rt-2": [{"name": "iPhone 17", "udid": "00000000-0000-0000-0000-000000000010", "isAvailable": true}],
    "rt-10": [
      {"name": "iPhone Duo", "udid": "00000000-0000-0000-0000-000000000011", "isAvailable": true},
      {"name": "iPhone Air", "udid": "00000000-0000-0000-0000-000000000012", "isAvailable": true}
    ]
  }
}
JSON
)"
[ "$sim_fallback" = "iOS 27.10|iPhone Air|00000000-0000-0000-0000-000000000012" ] || fail "pick_iphone_simulator fallback failed: $sim_fallback"
ok "pick_iphone_simulator merges duplicate runtimes and prefers standard iPhones"

# 5. ci/secrets.sh fails clearly when secrets are missing and never echoes values.
out="$(env -i PATH="$PATH" HOME="$HOME" bash ci/secrets.sh 2>&1 || true)"
case "$out" in
  *"CERTIFICATE_P12"*"CERTIFICATE_PASSWORD"*"PROVISIONING_PROFILE"*) ;;
  *) fail "ci/secrets.sh did not name all 3 signing secrets: $out" ;;
esac
out_up="$(env -i PATH="$PATH" HOME="$HOME" CERTIFICATE_P12=x CERTIFICATE_PASSWORD=supersecret-val PROVISIONING_PROFILE=z bash ci/secrets.sh upload 2>&1 || true)"
case "$out_up" in
  *"APP_STORE_KEY"*"APP_STORE_KEY_ID"*"APP_STORE_ISSUER_ID"*) ;;
  *) fail "ci/secrets.sh upload did not name all 3 upload secrets: $out_up" ;;
esac
case "$out_up" in
  *"supersecret-val"*) fail "ci/secrets.sh echoed a secret value" ;;
esac
ok "ci/secrets.sh missing-secret checks and zero secret leakage"

# 6. macOS-specific checks: ci/xcode.sh and mocked ci/archive.sh.
if command -v plutil >/dev/null 2>&1; then
  xc_dir="$tmp/apps"
  make_xcode() {
    local name="$1" ver="$2"
    mkdir -p "$xc_dir/$name/Contents/Developer"
    cat > "$xc_dir/$name/Contents/version.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleShortVersionString</key><string>$ver</string></dict></plist>
PLIST
  }

  make_xcode "Xcode_27.1.app" "27.1"
  make_xcode "Xcode_27.2.app" "27.2"
  make_xcode "Xcode_27.3_Release_Candidate.app" "27.3"
  ln -s "$xc_dir/Xcode_27.3_Release_Candidate.app" "$xc_dir/Xcode_27.3.app"

  picked="$(CI_APPLICATIONS="$xc_dir" bash ci/xcode.sh 27)"
  case "$picked" in
    *"Selected Xcode 27.2"*) ;;
    *) fail "ci/xcode.sh 27 did not skip RC and pick 27.2: $picked" ;;
  esac

  if CI_APPLICATIONS="$xc_dir" bash ci/xcode.sh 28 >/dev/null 2>&1; then
    fail "ci/xcode.sh 28 should fail when Xcode 28 is absent"
  fi
  ok "ci/xcode.sh skips Release Candidate symlink and picks finished 27.2"

  # Mocked ci/archive.sh test: invalid build number rejection + target-only signing patch + restore.
  arch_repo="$tmp/repo"
  mkdir -p "$arch_repo/ci" "$arch_repo/HelloSwiftUI.xcodeproj" "$arch_repo/mockbin"
  cp ci/common.sh ci/archive.sh "$arch_repo/ci/"
  cp project.yml "$arch_repo/"

  cat > "$arch_repo/HelloSwiftUI.xcodeproj/project.pbxproj" <<'PBX'
// !$*UTF8*$!
{
	archiveVersion = 1;
	classes = {
	};
	objectVersion = 55;
	objects = {
		100000000000000000000001 /* HelloSwiftUI */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = 100000000000000000000002;
			name = HelloSwiftUI;
			productType = "com.apple.product-type.application";
		};
		100000000000000000000002 = {
			isa = XCConfigurationList;
			buildConfigurations = (
				100000000000000000000003,
			);
		};
		100000000000000000000003 /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				CURRENT_PROJECT_VERSION = 1;
				PRODUCT_BUNDLE_IDENTIFIER = com.example.HelloSwiftUI;
				PRODUCT_NAME = "$(TARGET_NAME)";
			};
			name = Release;
		};
		200000000000000000000001 /* HelloSwiftUITests */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = 200000000000000000000002;
			name = HelloSwiftUITests;
			productType = "com.apple.product-type.bundle.unit-test";
		};
		200000000000000000000002 = {
			isa = XCConfigurationList;
			buildConfigurations = (
				200000000000000000000003,
			);
		};
		200000000000000000000003 /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				PRODUCT_BUNDLE_IDENTIFIER = com.example.HelloSwiftUI.tests;
			};
			name = Release;
		};
	};
	rootObject = 100000000000000000000001;
}
PBX

  cp "$arch_repo/HelloSwiftUI.xcodeproj/project.pbxproj" "$tmp/pbx.before"

  cat > "$arch_repo/mockbin/xcodebuild" <<'MOCK'
#!/bin/bash
set -euo pipefail
mode="$1"
shift
archive_path="" export_path="" export_plist="" scheme=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -archivePath) archive_path="$2"; shift 2 ;;
    -exportPath) export_path="$2"; shift 2 ;;
    -exportOptionsPlist) export_plist="$2"; shift 2 ;;
    -scheme) scheme="$2"; shift 2 ;;
    *) shift ;;
  esac
done
if [ "$mode" = "archive" ]; then
  [ "$scheme" = "HelloSwiftUI" ] || { echo "bad scheme: $scheme" >&2; exit 1; }
  grep -q 'CODE_SIGN_STYLE = Manual;' "HelloSwiftUI.xcodeproj/project.pbxproj"
  grep -q 'CURRENT_PROJECT_VERSION = "42";' "HelloSwiftUI.xcodeproj/project.pbxproj"
  grep -q 'PROVISIONING_PROFILE_SPECIFIER = "11111111-2222-3333-4444-555555555555";' "HelloSwiftUI.xcodeproj/project.pbxproj"
  grep -q 'PRODUCT_BUNDLE_IDENTIFIER = com.example.HelloSwiftUI.tests;' "HelloSwiftUI.xcodeproj/project.pbxproj"
  mkdir -p "$archive_path/dSYMs"
  echo "dummy-dsym" > "$archive_path/dSYMs/HelloSwiftUI.app.dSYM"
elif [ "$mode" = "-exportArchive" ]; then
  [ "$(plutil -extract "provisioningProfiles.com\.custom\.hello" raw "$export_plist")" = "11111111-2222-3333-4444-555555555555" ]
  mkdir -p "$export_path"
  echo "dummy-ipa" > "$export_path/HelloSwiftUI.ipa"
fi
MOCK
  chmod +x "$arch_repo/mockbin/xcodebuild"

  if (cd "$arch_repo" && SIGN_IDENTITY=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA SIGN_TEAM=TEAM123456 SIGN_PROFILE=11111111-2222-3333-4444-555555555555 SIGN_BUNDLE_ID=com.custom.hello SIGN_METHOD=app-store-connect CI_BUILD_NUMBER=1.2.3.4 bash ci/archive.sh >/dev/null 2>&1); then
    fail "ci/archive.sh accepted 4-part CFBundleVersion"
  fi

  (cd "$arch_repo" && PATH="$arch_repo/mockbin:$PATH" SIGN_IDENTITY=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA SIGN_TEAM=TEAM123456 SIGN_PROFILE=11111111-2222-3333-4444-555555555555 SIGN_BUNDLE_ID=com.custom.hello SIGN_METHOD=app-store-connect CI_BUILD_NUMBER=42 bash ci/archive.sh >/dev/null)
  [ -s "$arch_repo/ci-out/ipa/App.ipa" ] || fail "ci/archive.sh did not produce App.ipa"
  [ -s "$arch_repo/ci-out/ipa/dSYMs.zip" ] || fail "ci/archive.sh did not produce dSYMs.zip"
  cmp -s "$tmp/pbx.before" "$arch_repo/HelloSwiftUI.xcodeproj/project.pbxproj" || fail "ci/archive.sh did not restore project.pbxproj"
  ok "ci/archive.sh mocked archive, target-only patch, export.plist escaping, and cleanup restore"
fi

# 5b. ci/upload.sh rejects base64-encoded .p8 keys and strips Windows CRLF.
up_repo="$tmp/upload-repo"
mkdir -p "$up_repo/ci-out/ipa" "$up_repo/mockbin"
echo "dummy-ipa" > "$up_repo/ci-out/ipa/App.ipa"
cat > "$up_repo/mockbin/xcrun" <<'MOCK'
#!/bin/bash
set -euo pipefail
[ "$1" = "altool" ] && [ "$2" = "--upload-package" ]
key_file="$API_PRIVATE_KEYS_DIR/AuthKey_ABC1234567.p8"
[ -f "$key_file" ]
! grep -q $'\r' "$key_file"
grep -q 'BEGIN PRIVATE KEY' "$key_file"
MOCK
chmod +x "$up_repo/mockbin/xcrun"
if (cd "$up_repo" && PATH="$up_repo/mockbin:$PATH" APP_STORE_KEY="LS0tLS1CRUdJTiBQUklWQVRFIEtFWS0tLS0t" APP_STORE_KEY_ID="ABC1234567" APP_STORE_ISSUER_ID="00000000-0000-0000-0000-000000000000" bash "$OLDPWD/ci/upload.sh" >/dev/null 2>&1); then
  fail "ci/upload.sh accepted base64-encoded APP_STORE_KEY"
fi
(cd "$up_repo" && PATH="$up_repo/mockbin:$PATH" APP_STORE_KEY=$'-----BEGIN PRIVATE KEY-----\r\nTESTKEY\r\n-----END PRIVATE KEY-----\r' APP_STORE_KEY_ID=" ABC1234567 " APP_STORE_ISSUER_ID=" 00000000-0000-0000-0000-000000000000 " bash "$OLDPWD/ci/upload.sh" >/dev/null)
ok "ci/upload.sh rejects base64 .p8 input and strips CRLF/whitespace"

# 7. Workflows use minimal permissions, reference existing scripts, and ci/simulator.sh builds before booting.
python3 - <<'PY'
import os, re
for wf in (".github/workflows/ios.yml", ".github/workflows/scripts.yml"):
    with open(wf, encoding="utf-8") as f:
        text = f.read()
    assert "permissions:\n  contents: read" in text, f"{wf} missing minimal contents: read permission"
    for match in re.findall(r"\bci/[a-z0-9_-]+\.sh\b", text):
        assert os.path.isfile(match), f"Workflow {wf} references missing script {match}"
with open("ci/simulator.sh", encoding="utf-8") as f:
    sim = f.read()
assert sim.index("build-for-testing") < sim.index("simctl boot"), "ci/simulator.sh must compile before booting simulator"
PY
ok "workflow permissions, script references, and build-before-boot order verified"

echo "All $passed offline checks passed."
