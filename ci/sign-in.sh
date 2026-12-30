#!/bin/bash
# Validates Apple signing secrets, creates an isolated 6-hour keychain, and installs the profile.
# ci/clean.sh removes the temporary keychain and profile after the run.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"
umask 077

profile="$TEMP/ios-build-$RUN.mobileprovision"
plist="$TEMP/ios-build-$RUN.plist"
certificate="$TEMP/ios-build-$RUN.p12"

cleanup() {
  rm -f "$profile" "$plist" "$certificate"
  unlock_list
}
trap cleanup EXIT

"$(dirname "$0")/secrets.sh"

printf '%s' "$PROVISIONING_PROFILE" | tr -d '[:space:]' | base64 -D > "$profile" 2>/dev/null || true
if ! /usr/bin/openssl smime -inform der -verify -noverify -in "$profile" -out "$plist" 2>/dev/null || ! plutil -lint "$plist" >/dev/null; then
  stop "PROVISIONING_PROFILE is not a valid provisioning profile" "Encode the .mobileprovision file as base64: \`base64 < profile.mobileprovision | gh secret set PROVISIONING_PROFILE\`"
fi

read_profile() {
  local value
  if value="$(plutil -extract "$1" raw "$plist" 2>/dev/null)"; then printf '%s' "$value"; fi
}
uuid="$(read_profile UUID)"
name="$(read_profile Name)"
team="$(read_profile TeamIdentifier.0)"
ends="$(read_profile ExpirationDate)"
app="$(read_profile Entitlements.application-identifier)"
app="${app#*.}"

if [ -z "$uuid" ] || [ -z "$team" ] || [ -z "$ends" ] || [ -z "$app" ]; then
  stop "PROVISIONING_PROFILE is missing required fields" "Could not read UUID, TeamIdentifier, ExpirationDate, or application-identifier from the profile."
fi

if [ "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \> "$ends" ]; then
  stop "The provisioning profile has expired" "\"$name\" expired on ${ends%T*}. Regenerate it at https://developer.apple.com/account/resources/profiles and update PROVISIONING_PROFILE."
fi
if [ "$(read_profile IsXcodeManaged)" = true ]; then
  stop "Xcode manages this profile" "\"$name\" was created automatically by Xcode and cannot be used for manual CI signing. Create an App Store Connect profile at https://developer.apple.com/account/resources/profiles."
fi

ours="$(project_meta bundle_id || true)"
if [ -z "$ours" ]; then
  stop "Could not determine bundle ID" "Set PRODUCT_BUNDLE_IDENTIFIER on your application target in project.yml or pass CI_BUNDLE_ID."
fi
# shellcheck disable=SC2254
case "$ours" in
  $app) ;;
  *) stop "Bundle ID mismatch" "The profile is for $app, while project.yml defines $ours. Update PRODUCT_BUNDLE_IDENTIFIER in project.yml or create a profile for $ours." ;;
esac

if [ "$(read_profile ProvisionsAllDevices)" = true ]; then method=enterprise
elif [ "$(read_profile Entitlements.get-task-allow)" = true ]; then method=debugging
elif [ -n "$(read_profile ProvisionedDevices)" ]; then method=release-testing
else method='app-store-connect'; fi

password="$(/usr/bin/openssl rand -hex 24)"
if [ -e "$KEYCHAIN" ]; then security delete-keychain "$KEYCHAIN"; fi
security create-keychain -p "$password" "$KEYCHAIN"
security set-keychain-settings -u -t 21600 "$KEYCHAIN"
security unlock-keychain -p "$password" "$KEYCHAIN"

lock_list
others=()
while IFS= read -r line; do
  if [ -n "$line" ] && [ "$line" != "$KEYCHAIN" ]; then others+=("$line"); fi
done < <(listed_keychains)
security list-keychains -d user -s "$KEYCHAIN" ${others[@]+"${others[@]}"}
unlock_list

printf '%s' "$CERTIFICATE_P12" | tr -d '[:space:]' | base64 -D > "$certificate" 2>/dev/null || true
if ! said="$(security import "$certificate" -k "$KEYCHAIN" -f pkcs12 -P "$CERTIFICATE_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security -T /usr/bin/productsign 2>&1)"; then
  stop "macOS rejected the .p12 certificate" "security import said: $said

Check these three causes:
- CERTIFICATE_PASSWORD does not match the password used to export the .p12.
- CERTIFICATE_P12 is truncated or not base64-encoded.
- OpenSSL 3 created the .p12 without \`-legacy\`, which macOS rejects as a wrong password. Re-export with \`openssl pkcs12 -export -legacy\`."
fi

identities="$(security find-identity -p codesigning "$KEYCHAIN" | sed -n 's/^ *[0-9]*) \([0-9A-F]\{40\}\) .*/\1/p' | sort -u)"
if [ -z "$identities" ]; then
  stop "Private key missing from .p12" "The .p12 contains only the public certificate. Export the certificate together with its private key."
fi
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$KEYCHAIN" >/dev/null

identity='' number=0
while allowed="$(plutil -extract "DeveloperCertificates.$number" raw "$plist" 2>/dev/null)"; do
  hash="$(printf '%s' "$allowed" | base64 -D | shasum | cut -d' ' -f1 | tr a-f A-F)"
  case "$identities" in *"$hash"*) identity="$hash"; break ;; esac
  number=$((number + 1))
done
if [ -z "$identity" ]; then
  stop "Certificate and profile do not match" "The profile \"$name\" was made for a different certificate. Edit it at https://developer.apple.com/account/resources/profiles to include this distribution certificate."
fi

mkdir -p "$PROFILES" "$KEEP"
if [ ! -e "$PROFILES/$uuid.mobileprovision" ]; then
  echo "$uuid" > "$KEEP/profile-$RUN"
  cp "$profile" "$PROFILES/$uuid.mobileprovision"
fi

tell SIGN_IDENTITY "$identity"
tell SIGN_TEAM "$team"
tell SIGN_PROFILE "$uuid"
tell SIGN_BUNDLE_ID "$ours"
tell SIGN_METHOD "$method"
echo "Ready to sign $ours with \"$name\" (expires ${ends%T*}, method $method)."
