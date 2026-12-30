# AWS

The account, region and the reasons behind each setting are in `docs/aws-account-setup.md`.

## Ask Misha before every call to the account

Ask Misha before you run anything that reaches the AWS account: `aws`, `cdk`, scripts using the SDK, even read-only checks like `aws sts get-caller-identity`. Name the commands and what they will do, then run only what Misha approved. Each run needs its own yes. A ticket that says "create X", or Misha choosing that ticket, is not that yes. Until then, prepare the code and the exact commands.

The CLI on Misha's Mac usually still has a valid login: a login from 2026-12-18 still worked on 2026-12-30, because the CLI refreshes it by itself. So a command can succeed without Misha knowing it ran.

## Console facts come from the AWS docs

What a console setting does, which options are optional and what they default to: fetch the AWS doc page before telling Misha, and link that page in the guide next to the step. Console labels and defaults change, and the new kind of AWS account behaves differently from the classic one (no root user, a fixed region, AWS-managed policies), so memory is often wrong here.

## Keep the account private

The repo is public. The 12-digit account ID, phone numbers, keys and MFA codes stay out of it: write "password manager item" or "in the AWS account only" instead. CI's `secrets` job runs gitleaks with `.gitleaks.toml` over every commit and fails on them. To run it locally, install gitleaks and run `gitleaks git --redact .`.
