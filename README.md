# kiro-aws-sso-login-skill

A [Kiro](https://kiro.dev) agent skill that lets the agent authenticate to an
AWS account via **IAM Identity Center (AWS SSO)** from a headless sandbox, where
**you** complete the sign-in in your own browser.

## Why this exists

In a headless sandbox the usual `aws sso login` does not work, for two reasons:

1. **Background processes don't survive between agent commands.** `aws sso login`
   blocks while polling for your approval; when the command returns, the poller
   is killed before you finish, so no token is ever cached.
2. **The default PKCE flow redirects to `127.0.0.1` on the sandbox**, which your
   browser cannot reach — so the login link is unusable.

This skill instead drives the OIDC **device-authorization grant** manually as
discrete, non-blocking API calls, persisting state to `~/.aws/oidc`. The agent
hands you a real login URL + code, you approve in your browser, and the agent
exchanges that approval for a token written into the AWS CLI SSO cache.

## Layout

```
.kiro/skills/aws-sso-login/
├── SKILL.md            # when/why/how — the agent loads this on demand
└── scripts/
    ├── start.sh        # register client + start device auth -> prints LOGIN_URL + USER_CODE
    └── finish.sh       # exchange approval for a token + write the SSO cache
```

## Usage

Install by placing the `.kiro/skills/aws-sso-login/` directory in your workspace
(or user-level `~/.kiro/skills/`). Then ask Kiro to log in to your AWS account
and provide:

- SSO start URL (e.g. `https://my-org.awsapps.com/start`)
- SSO region (e.g. `eu-west-1`)
- account ID, role / permission-set name (e.g. `ViewOnlyAccess`)
- default region and output format

The agent will:

1. Write `~/.aws/config` with an `sso-session` and `profile`.
2. Run `scripts/start.sh` and give you a `LOGIN_URL` + `USER_CODE`.
3. Wait for you to approve in the browser.
4. Run `scripts/finish.sh` to mint and cache the token.
5. Verify with `aws sts get-caller-identity --profile <profile>`.

Afterwards, AWS calls are made through the shell with `--profile <profile>`.

## Notes

- Credentials live in the shell SSO cache; a sandbox's built-in AWS tooling may
  still use its own injected role rather than this profile.
- The SSO access token is short-lived (a few hours); re-run the flow when it
  expires.
- Only the public `LOGIN_URL` and `USER_CODE` are ever shown — tokens, client
  secret, and device code stay on the sandbox.
