#!/usr/bin/env bash
# Start the AWS SSO OIDC device-authorization flow.
# Usage: start.sh <sso_start_url> <sso_region>
# Prints USER_CODE, LOGIN_URL (autofills code), and EXPIRES_IN.
set -euo pipefail

START_URL="${1:?usage: start.sh <sso_start_url> <sso_region>}"
SSO_REGION="${2:?usage: start.sh <sso_start_url> <sso_region>}"
STATE_DIR="${HOME}/.aws/oidc"
mkdir -p "$STATE_DIR"

aws sso-oidc register-client \
  --client-name kiro-cli --client-type public \
  --region "$SSO_REGION" --output json > "$STATE_DIR/client.json"

CID=$(python3 -c "import json,os;print(json.load(open(os.path.expanduser('~/.aws/oidc/client.json')))['clientId'])")
CSEC=$(python3 -c "import json,os;print(json.load(open(os.path.expanduser('~/.aws/oidc/client.json')))['clientSecret'])")

printf '%s' "$START_URL"  > "$STATE_DIR/start_url"
printf '%s' "$SSO_REGION" > "$STATE_DIR/sso_region"

aws sso-oidc start-device-authorization \
  --client-id "$CID" --client-secret "$CSEC" \
  --start-url "$START_URL" --region "$SSO_REGION" \
  --output json > "$STATE_DIR/device.json"

python3 - <<'PY'
import json, os
d = json.load(open(os.path.expanduser('~/.aws/oidc/device.json')))
print("USER_CODE:", d['userCode'])
print("LOGIN_URL:", d['verificationUriComplete'])
print("VERIFICATION_URI:", d['verificationUri'])
print("EXPIRES_IN:", d['expiresIn'])
PY
