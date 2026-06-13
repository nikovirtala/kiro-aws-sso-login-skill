---
name: aws-sso-login
description: >
  Authenticate to an AWS account via IAM Identity Center (AWS SSO) from a
  headless sandbox, where the user completes the browser sign-in. Use this when
  the user wants you to access THEIR AWS account (not the sandbox's built-in
  role) and provides an SSO start URL / region / account / role. Drives the
  OIDC device-authorization flow manually because background polling processes
  do not survive between commands here.
---

# AWS SSO Login (headless device flow)

## When to use this skill
- The user wants you to operate against their own AWS account using AWS IAM
  Identity Center (SSO), and they can complete a sign-in in their own browser.
- You need a login link + code to hand to the user, then exchange their approval
  for credentials that the shell `aws` CLI can use via a named profile.

## Why the normal approach does NOT work here
A headless sandbox has two hard constraints that break the usual `aws sso login`:

1. **Background processes don't persist between commands.** `aws sso login`
   starts, prints a URL, then blocks while polling. When a shell command
   returns, its child processes are reaped — so the poller dies before the user
   finishes, and no token is ever cached. A persistent background-process helper
   may also be unavailable or get cancelled in this environment.
2. **The default PKCE flow uses a localhost redirect.** Modern AWS CLI v2
   defaults to an authorization-code+PKCE flow with `redirect_uri` =
   `http://127.0.0.1:<port>/oauth/callback`. That callback points at the
   *sandbox*, which the user's browser cannot reach. So the link is unusable.

**Solution:** drive the OIDC **device-authorization grant** manually as a series
of discrete, non-blocking AWS API calls (`sso-oidc register-client`,
`start-device-authorization`, `create-token`). Persist intermediate state to
`~/.aws/oidc` (the home dir survives between commands), relay the URL+code to the
user, and after approval exchange the device code for a token and write it into
the SSO cache so a named profile works.

> Note: `aws sso login ... --use-device-code` would produce the right *kind* of
> link, but it still needs one persistent poller process — which doesn't survive
> here. The manual flow below avoids any long-running process.

## Inputs to collect from the user
- `sso_start_url`  e.g. `https://my-org.awsapps.com/start`
- `sso_region`     e.g. `eu-west-1`
- `account_id`     e.g. `123456789012`
- `role_name`      the permission set, e.g. `ViewOnlyAccess`
- `region`         default region for the profile, e.g. `eu-west-1`
- `output`         e.g. `json`
- a profile name and sso-session name (you can default both, e.g. `viewonly` /
  a short session alias derived from the org)

## Procedure

> In the steps below, `<skill-dir>` is the directory that contains this
> `SKILL.md` (i.e. `.kiro/skills/aws-sso-login/`). Invoke the scripts using
> their absolute path in the current workspace.

### 1. Write the AWS config (profile + sso-session)
Write `~/.aws/config` via the shell (a workspace-restricted file writer cannot
reach the home directory):
```bash
mkdir -p ~/.aws
cat > ~/.aws/config <<CFG
[sso-session SESSION_NAME]
sso_start_url = SSO_START_URL
sso_region = SSO_REGION
sso_registration_scopes = sso:account:access

[profile PROFILE_NAME]
sso_session = SESSION_NAME
sso_account_id = ACCOUNT_ID
sso_role_name = ROLE_NAME
region = REGION
output = OUTPUT
CFG
```

### 2. Start the device flow and get the link
```bash
bash <skill-dir>/scripts/start.sh "SSO_START_URL" "SSO_REGION"
```
This registers a client, requests device authorization, saves state to
`~/.aws/oidc`, and prints `USER_CODE`, `LOGIN_URL`, and `EXPIRES_IN`.

### 3. Relay to the user and WAIT
Give the user the `LOGIN_URL` (autofills the code) and the `USER_CODE`. Tell them
the code expires (typically ~10 min). Wait for them to confirm approval.

### 4. Exchange approval for a token + write SSO cache
```bash
bash <skill-dir>/scripts/finish.sh "SESSION_NAME"
```
This calls `create-token`, then writes the token into
`~/.aws/sso/cache/<sha1(session_name)>.json` in the exact format the CLI expects.

### 5. Verify
```bash
aws sts get-caller-identity --profile PROFILE_NAME
```
Expect the user's account/role in the ARN.

## Using the session afterward
- Run all calls with `--profile PROFILE_NAME`, e.g.
  `aws s3 ls --profile viewonly`.
- These credentials live in the **shell** SSO cache. Any dedicated built-in AWS
  tools (e.g. a boto3 runner or `call_aws`) may keep using the *sandbox's*
  injected role, NOT this profile. For the user's account, go through the shell
  + profile.

## Caveats & troubleshooting
- **Read-only roles** (e.g. `ViewOnlyAccess`) return `AccessDenied` on any
  mutating call — expected.
- **Token expiry:** the access token lasts several hours. When it expires, rerun
  from step 2 (a fresh device code).
- **Expired/`authorization_pending` device code:** if the user is slow, the code
  may expire — just rerun `start.sh` for a new one. `create-token` returns
  `authorization_pending` if called before the user approves; wait and retry.
- **`Token does not exist` from the profile:** the cache wasn't written (often a
  dead poller from a non-manual attempt). Use the manual `finish.sh` step.
- **Don't echo secrets:** `accessToken`, `clientSecret`, and the device code are
  sensitive. Only ever surface the public `LOGIN_URL` and `USER_CODE` to the user.
