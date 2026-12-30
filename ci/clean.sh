#!/bin/bash
# Removes temporary keychains and provisioning profiles before or after a CI run.
#   ci/clean.sh before     remove stale leftovers from previous crashed runs
#   ci/clean.sh after      also remove this run's temporary keychain and profile
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"
trap unlock_list EXIT
when="${1:-after}"

take_profile() {
  local uuid
  uuid="$(cat "$1" 2>/dev/null || true)"
  if [[ "$uuid" =~ ^[0-9A-Za-z-]+$ ]]; then
    rm -f "${PROFILES:?}/${uuid:?}.mobileprovision"
    echo "Removed provisioning profile $uuid"
  fi
  rm -f "${1:?}"
}

if [ "$when" = after ]; then
  if [ -e "$KEYCHAIN" ]; then
    lock_list
    if security delete-keychain "$KEYCHAIN" 2>/dev/null; then
      echo "Removed this run's temporary keychain"
    else
      rm -f "${KEYCHAIN:?}"
    fi
    unlock_list
  fi
  if [ -e "$KEEP/profile-$RUN" ]; then take_profile "$KEEP/profile-$RUN"; fi
  for ending in p12 plist mobileprovision; do rm -f "${TEMP:?}/ios-build-${RUN:?}.$ending"; done
fi

if [ -d "$KEEP" ]; then
  while IFS= read -r note; do take_profile "$note"; done < <(find "$KEEP" -maxdepth 1 -name 'profile-*' -mmin +360)
fi

if command -v security >/dev/null 2>&1; then
  lock_list
  stay=() gone=0
  while IFS= read -r line; do
    case "$line" in
      '') ;;
      */ios-build-*.keychain-db)
        if [ -e "$line" ] && [ -z "$(find "$line" -mmin +360)" ]; then
          stay+=("$line")
        else
          rm -f "${line:?}"
          gone=1
        fi
        ;;
      *) stay+=("$line") ;;
    esac
  done < <(listed_keychains)
  if [ "$gone" = 1 ]; then
    security list-keychains -d user -s ${stay[@]+"${stay[@]}"}
    echo "Removed stale CI keychains from the macOS search list"
  fi
  unlock_list
fi

df -h "$HOME" | awk 'NR == 2 {print $4 " free on this machine"}'
