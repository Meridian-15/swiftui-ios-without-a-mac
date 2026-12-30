#!/bin/bash
# Archives and exports a signed Release .ipa from the XcodeGen-generated Xcode project.
# Patches manual signing strictly on the application target's Release configuration so
# test targets are untouched, then restores project.pbxproj on exit.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"
: "${SIGN_IDENTITY:?Run ci/sign-in.sh first}" "${SIGN_TEAM:?}" "${SIGN_PROFILE:?}" "${SIGN_BUNDLE_ID:?}" "${SIGN_METHOD:?}"

app_target="$(project_meta app_target || true)"
scheme="$(project_meta scheme || true)"
xcodeproj="$(project_meta xcodeproj || true)"
pbxproj="$(project_meta pbxproj || true)"
configuration="${CI_CONFIGURATION:-Release}"
build_number="${CI_BUILD_NUMBER:-${GITHUB_RUN_NUMBER:-1}}"

if [ -z "$xcodeproj" ] || [ ! -f "$pbxproj" ]; then
  stop "Missing Xcode project" "Run ci/prepare.sh before ci/archive.sh."
fi

if ! printf '%s' "$build_number" | grep -Eq '^[0-9]+(\.[0-9]+){0,2}$'; then
  stop "Invalid CFBundleVersion: $build_number" "Apple requires CFBundleVersion to be one to three dot-separated integers (for example 42 or 1.0.42)."
fi

work="$(mktemp -d "$TEMP/ios-archive-$RUN.XXXXXX")"
pbx_backup="$work/project.pbxproj.orig"
cp "$pbxproj" "$pbx_backup"

cleanup() {
  if [ -f "$pbx_backup" ]; then
    mv -f "$pbx_backup" "$pbxproj"
  fi
  rm -rf "${work:?}"
}
trap cleanup EXIT

resolved_scheme="$(python3 - "$pbxproj" "$xcodeproj" "$app_target" "$scheme" "$configuration" "$SIGN_IDENTITY" "$SIGN_TEAM" "$SIGN_PROFILE" "$SIGN_BUNDLE_ID" "$build_number" <<'PY'
import json, os, re, subprocess, sys
from xml.sax.saxutils import escape

pbx_path, xcodeproj, target_name, scheme_name, config_name, identity, team, profile, bundle_id, build_num = sys.argv[1:11]
proj = json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", pbx_path]).decode())
objs = proj.get("objects", {})

target_id = None
target = None
for oid, obj in objs.items():
    if obj.get("isa") == "PBXNativeTarget" and obj.get("name") == target_name:
        target_id, target = oid, obj
        break
if target is None:
    for oid, obj in objs.items():
        if obj.get("isa") == "PBXNativeTarget" and obj.get("productType") == "com.apple.product-type.application":
            target_id, target = oid, obj
            break
if target is None:
    sys.exit(f"Could not find iOS application target {target_name!r} in {pbx_path}")

resolved_target = target.get("name", target_name)
cfg_ids = objs.get(target.get("buildConfigurationList", ""), {}).get("buildConfigurations", [])
cfg_id = None
for cid in cfg_ids:
    if objs.get(cid, {}).get("name") == config_name:
        cfg_id = cid
        break
if cfg_id is None:
    sys.exit(f"Could not find {config_name!r} configuration on target {resolved_target!r}")

with open(pbx_path, "r", encoding="utf-8") as f:
    text = f.read()

cfg_pat = re.compile(
    r"(\b" + re.escape(cfg_id) + r"\b[^{]*\{[^}]*?buildSettings\s*=\s*\{)(.*?)(\n[ \t]*\};)",
    re.S,
)
match = cfg_pat.search(text)
if not match:
    sys.exit(f"Could not locate buildSettings block for configuration {cfg_id} in {pbx_path}")

body = match.group(2)
indent_m = re.search(r'\n([ \t]+)[A-Z"]', body)
indent = indent_m.group(1) if indent_m else "\t\t\t\t"

updates = [
    ("CODE_SIGN_STYLE", "Manual"),
    ("CODE_SIGN_IDENTITY", f'"{identity}"'),
    ('"CODE_SIGN_IDENTITY[sdk=iphoneos*]"', f'"{identity}"'),
    ("DEVELOPMENT_TEAM", team),
    ("PRODUCT_BUNDLE_IDENTIFIER", f'"{bundle_id}"'),
    ("PROVISIONING_PROFILE_SPECIFIER", f'"{profile}"'),
    ("CURRENT_PROJECT_VERSION", f'"{build_num}"'),
]

for key, val in updates:
    line_pat = re.compile(r"^[ \t]*" + re.escape(key) + r"\s*=.*?;[ \t]*$", re.M)
    replacement = f"{indent}{key} = {val};"
    if line_pat.search(body):
        body = line_pat.sub(lambda _, r=replacement: r, body)
    else:
        body += f"\n{replacement}"

with open(pbx_path, "w", encoding="utf-8") as f:
    f.write(text[:match.start(2)] + body + text[match.end(2):])

chosen_scheme = scheme_name or resolved_target
scheme_dir = os.path.join(xcodeproj, "xcshareddata", "xcschemes")
scheme_path = os.path.join(scheme_dir, f"{chosen_scheme}.xcscheme")
if not os.path.exists(scheme_path):
    os.makedirs(scheme_dir, exist_ok=True)
    proj_container = escape(os.path.basename(xcodeproj))
    esc_name = escape(resolved_target)
    esc_app = escape(f"{resolved_target}.app")
    esc_cfg = escape(config_name)
    scheme_xml = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2700" version="1.7">
   <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">
            <BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{escape(target_id)}" BuildableName="{esc_app}" BlueprintName="{esc_name}" ReferencedContainer="container:{proj_container}"/>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <ArchiveAction buildConfiguration="{esc_cfg}" revealArchiveInOrganizer="YES"/>
</Scheme>
'''
    with open(scheme_path, "w", encoding="utf-8") as f:
        f.write(scheme_xml)

sys.stdout.write(chosen_scheme)
PY
)"

plutil -lint "$pbxproj" >/dev/null

mkdir -p ci-out/ipa

echo "=== Archiving and signing with Xcode ==="
xcodebuild archive \
  -project "$xcodeproj" \
  -scheme "$resolved_scheme" \
  -configuration "$configuration" \
  -destination 'generic/platform=iOS' \
  -archivePath "$work/App.xcarchive" \
  -derivedDataPath "$work/derived-data"

options="$work/export.plist"
plutil -create xml1 "$options"
plutil -insert method -string "$SIGN_METHOD" "$options"
plutil -insert teamID -string "$SIGN_TEAM" "$options"
plutil -insert signingStyle -string manual "$options"
plutil -insert signingCertificate -string "$SIGN_IDENTITY" "$options"
plutil -insert provisioningProfiles -dictionary "$options"
plutil -insert "provisioningProfiles.${SIGN_BUNDLE_ID//./\\.}" -string "$SIGN_PROFILE" "$options"

echo "=== Exporting signed IPA ==="
xcodebuild -exportArchive \
  -archivePath "$work/App.xcarchive" \
  -exportPath "$work/out" \
  -exportOptionsPlist "$options"

ipa=''
for candidate in "$work"/out/*.ipa; do
  if [ -f "$candidate" ]; then
    ipa="$candidate"
    break
  fi
done
if [ -z "$ipa" ]; then
  stop "Signed IPA was not created" "xcodebuild -exportArchive finished without writing a .ipa file to $work/out."
fi

mv -f "$ipa" ci-out/ipa/App.ipa
if [ -d "$work/App.xcarchive/dSYMs" ]; then
  ditto -c -k --keepParent "$work/App.xcarchive/dSYMs" ci-out/ipa/dSYMs.zip
fi
ls -lh ci-out/ipa
