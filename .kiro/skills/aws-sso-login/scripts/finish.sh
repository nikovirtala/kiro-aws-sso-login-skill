#!/usr/bin/env bash
# Exchange an approved device code for a token and write the AWS CLI SSO cache.
# Run AFTER the user approves the login in their browser.
# Usage: finish.sh <sso_session_name>
set -euo pipefail

SSO_SESSION="${1:?usage: finish.sh <sso_session_name>}"
STATE_DIR="${HOME}/.aws/oidc"
SSO_REGION="$(cat "$STATE_DIR/sso_region")"
START_URL="$(cat "$STATE_DIR/start_url")"

CID=$(python3 -c "import json,os;print(json.load(open(os.path.expanduser('~/.aws/oidc/client.json')))['clientId'])")
CSEC=$(python3 -c "import json,os;print(json.load(open(os.path.expanduser('~/.aws/oidc/client.json')))['clientSecret'])")
DCODE=$(python3 -c "import json,os;print(json.load(open(os.path.expanduser('~/.aws/oidc/device.json')))['deviceCode'])")

aws sso-oidc create-token \
  --client-id "$CID" --client-secret "$CSEC" \
  --grant-type "urn:ietf:params:oauth:grant-type:device_code" \
  --device-code "$DCODE" --region "$SSO_REGION" \
  --output json > "$STATE_DIR/token.json"

mkdir -p ~/.aws/sso/cache
python3 - "$SSO_SESSION" "$START_URL" "$SSO_REGION" <<'PY'
import json, os, hashlib, datetime, sys
session_name, start_url, region = sys.argv[1], sys.argv[2], sys.argv[3]
home = os.path.expanduser('~')
client = json.load(open(f'{home}/.aws/oidc/client.json'))
tok = json.load(open(f'{home}/.aws/oidc/token.json'))
now = datetime.datetime.now(datetime.timezone.utc)
iso = lambda dt: dt.strftime('%Y-%m-%dT%H:%M:%SZ')
cache = {
    "startUrl": start_url,
    "region": region,
    "accessToken": tok["accessToken"],
    "expiresAt": iso(now + datetime.timedelta(seconds=int(tok['expiresIn']))),
    "clientId": client["clientId"],
    "clientSecret": client["clientSecret"],
    "registrationExpiresAt": iso(datetime.datetime.fromtimestamp(client["clientSecretExpiresAt"], datetime.timezone.utc)),
}
if tok.get("refreshToken"):
    cache["refreshToken"] = tok["refreshToken"]
fn = hashlib.sha1(session_name.encode("utf-8")).hexdigest() + ".json"
path = f'{home}/.aws/sso/cache/{fn}'
json.dump(cache, open(path, 'w'))
print("Wrote SSO cache:", path)
print("Token expiresAt:", cache["expiresAt"])
PY
