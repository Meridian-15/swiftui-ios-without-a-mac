#!/bin/bash
# Uploads ci-out/ipa/App.ipa to TestFlight via an App Store Connect API key.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"
umask 077

: "${APP_STORE_KEY:?Run ci/secrets.sh upload to see what is missing}" "${APP_STORE_KEY_ID:?}" "${APP_STORE_ISSUER_ID:?}"
if [ "${SIGN_METHOD:-app-store-connect}" != app-store-connect ]; then
  stop "Profile is not for App Store Connect" "It is for $SIGN_METHOD. TestFlight requires an App Store Connect provisioning profile."
fi
if [ ! -f ci-out/ipa/App.ipa ]; then
  stop "ci-out/ipa/App.ipa not found" "Run ci/archive.sh before ci/upload.sh."
fi

key_id="$(printf '%s' "$APP_STORE_KEY_ID" | tr -d '[:space:]')"
issuer_id="$(printf '%s' "$APP_STORE_ISSUER_ID" | tr -d '[:space:]')"
key_pem="$(printf '%s' "$APP_STORE_KEY" | tr -d '\r')"

case "$key_pem" in
  *"BEGIN PRIVATE KEY"*) ;;
  *) stop "APP_STORE_KEY is not a raw .p8 key" "Pass the raw AuthKey_XXXXXXXXXX.p8 text starting with -----BEGIN PRIVATE KEY-----, not base64." ;;
esac

folder="$(mktemp -d "$TEMP/key.XXXXXX")"
trap 'rm -rf "${folder:?}"' EXIT
printf '%s\n' "$key_pem" > "$folder/AuthKey_$key_id.p8"

echo "=== Uploading ci-out/ipa/App.ipa to App Store Connect ==="
API_PRIVATE_KEYS_DIR="$folder" xcrun altool --upload-package ci-out/ipa/App.ipa \
  --api-key "$key_id" \
  --api-issuer "$issuer_id"
