#!/bin/bash
# Checks that signing (and optionally TestFlight upload) secrets exist before booking a Mac.
#   ci/secrets.sh           checks signing secrets
#   ci/secrets.sh upload    checks signing and App Store Connect API secrets
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

missing='' how=''
need() {
  if [ -n "${!1:-}" ]; then return; fi
  missing="$missing${missing:+, }$1"
  how="$how
- **$1**: $2"
}

need CERTIFICATE_P12 "Your Apple Distribution certificate and private key as a base64-encoded .p12 file (\`base64 < certificate.p12 | gh secret set CERTIFICATE_P12\`)."
need CERTIFICATE_PASSWORD "The password you set when exporting certificate.p12 (\`gh secret set CERTIFICATE_PASSWORD\`)."
need PROVISIONING_PROFILE "Your App Store Connect provisioning profile for this app's bundle ID, base64-encoded (\`base64 < profile.mobileprovision | gh secret set PROVISIONING_PROFILE\`)."

if [ "${1:-}" = upload ]; then
  need APP_STORE_KEY "The raw text of your App Store Connect API private key .p8 file with the App Manager role (\`gh secret set APP_STORE_KEY < AuthKey_XXXXXXXXXX.p8\`)."
  need APP_STORE_KEY_ID "The 10-character key ID from the AuthKey_XXXXXXXXXX.p8 filename (\`gh secret set APP_STORE_KEY_ID\`)."
  need APP_STORE_ISSUER_ID "The Issuer ID shown above the list of API keys in App Store Connect (\`gh secret set APP_STORE_ISSUER_ID\`)."
fi

if [ -n "$missing" ]; then
  stop "Missing signing secrets: $missing" "Your SwiftUI code is not the problem. Add these secrets in Settings, Secrets and variables, Actions (fork pull requests never receive secrets):
$how

See README.md for how to generate each file on Windows without a Mac."
fi

echo "All required secrets are present."
