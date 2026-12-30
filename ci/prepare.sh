#!/bin/bash
# Installs XcodeGen if absent and generates the .xcodeproj from project.yml.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

xcodeproj="$(project_meta xcodeproj || true)"
app_target="$(project_meta app_target || true)"
bundle_id="$(project_meta bundle_id || true)"

if [ -z "$xcodeproj" ] || [ -z "$app_target" ]; then
  stop "Could not read project.yml" "Check that project.yml exists at the repository root with a top-level name and an application target."
fi

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "=== Installing XcodeGen with Homebrew ==="
  HOMEBREW_NO_AUTO_UPDATE=1 brew install xcodegen
fi

xcodegen --version
echo "=== Generating $xcodeproj from project.yml ==="
xcodegen generate

if [ ! -f "$xcodeproj/project.pbxproj" ]; then
  stop "XcodeGen did not create $xcodeproj" "Check project.yml syntax and target sources."
fi

echo "Generated $xcodeproj (target: $app_target, bundle ID: ${bundle_id:-unset})"
