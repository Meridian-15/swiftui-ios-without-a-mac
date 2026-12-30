#!/bin/bash
# Picks the newest finished Xcode on this Mac without sudo via DEVELOPER_DIR.
#   ci/xcode.sh        the newest finished Xcode
#   ci/xcode.sh 27     the newest finished 27.x, or a clear error if missing
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

want="${1:-}" best='' best_version='' found=''
for app in "${CI_APPLICATIONS:-/Applications}"/Xcode*.app; do
  [ -d "$app/Contents/Developer" ] || continue
  real="$(cd "$app" && pwd -P)"
  version="$(plutil -extract CFBundleShortVersionString raw "$real/Contents/version.plist" 2>/dev/null)" || continue
  # Skip betas and release candidates so simulator runtimes match a finished SDK.
  case "${real##*/}" in *[Bb]eta* | *[Cc]andidate* | *_RC*) continue ;; esac
  case "$found " in *" $version "*) ;; *) found="$found $version" ;; esac
  if [ -n "$want" ]; then
    case "$version" in
      "$want"|"$want".*) ;;
      *) continue ;;
    esac
  fi
  newest="$(printf '%s\n%s\n' "$best_version" "$version" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"
  if [ "$newest" != "$best_version" ]; then
    best="$real"
    best_version="$version"
  fi
done

if [ -z "$best" ]; then
  stop "No finished Xcode${want:+ $want} on this Mac" "Installed finished versions:${found:- none}.
On GitHub Actions, Xcode 27 lives on the xcode-27 runner label."
fi

dev_dir="$best/Contents/Developer"
tell DEVELOPER_DIR "$dev_dir"
export DEVELOPER_DIR="$dev_dir"
echo "Selected Xcode $best_version ($dev_dir)"
if [ -z "${CI_APPLICATIONS:-}" ]; then
  xcodebuild -version
fi
