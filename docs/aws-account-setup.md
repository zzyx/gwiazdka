# AWS account setup

How the Gwiazdki AWS account was set up, so it can be repeated. Steps are done once, by a person, in the browser and in the Mac terminal.

Status: **draft**. Tick each box as it is done and fix any step that turns out different.

This repo is public. Never write a password, MFA code, access key, recovery code or the 12-digit account ID here. Record only *where* something lives (for example "password manager item `AWS – Gwiazdki`").

## The kind of account we use

AWS has two kinds of sign-up ([comparison](https://docs.aws.amazon.com/accounts/latest/reference/sign-up-for-aws.html)). We use **Sign up for AWS (new)**:

- Everything is managed at <https://settings.aws.com>. The app lives in a *project*, which is an AWS account underneath.
- There is **no root user**. An AWS Builder ID owns the project and already has administrator access, so there is no IAM Identity Center to set up.
- AWS picks the region from the contact address and it can't be changed. Ours is **Europe (Stockholm), `eu-north-1`**.
- AWS adds [security policies we can't edit](https://docs.aws.amazon.com/accounts/latest/reference/scps-and-rcps-for-projects.html). They block other regions, apart from some use of `us-east-1` and `us-west-2`.

If a policy blocks something we need, [advanced features](https://docs.aws.amazon.com/accounts/latest/reference/activate-advanced-features.html) can be turned on. That needs the Paid plan and can't be undone.

## 0. Old AWS accounts

You may have AWS accounts from before. Anything still running there can cost money.

- [x] List the email addresses that might own an old account.
- [x] For each, open <https://signin.aws.amazon.com>, choose **Root user**, enter the email, then **Forgot password**. No reset email means there is probably no account on that address.
- [x] For each account you get into: open **Billing and Cost Management → Bills** and check the last few months. (None found, so nothing to check.)
- [x] If something costs money: delete it, or close the whole account (**Account → Close account**). A closed account can be reopened for 90 days. (Nothing to close.)
- [x] Note the result below in "What we found".

## 1. Create the account

- [x] Sign up at <https://signin.aws.amazon.com/signup?request_type=builderId>. We chose **Continue with GitHub**, so the GitHub account is the AWS login.
- [x] Add a payment card. The only card can't be deleted later, only replaced by another.
- [x] In **Manage projects**, rename "New Project" to `gwiazdki`.
- [x] Save the login in your password manager. (Not needed: GitHub is the login.)

## 2. Turn on MFA

This login can do everything, including closing the project. AWS says that if you lose every MFA device, the account can't be recovered, so register two.

- [x] Signed up with Google, Apple, GitHub or Amazon: turn on two-step verification in that account instead, and skip the rest of this step. (GitHub two-factor is on, 2026-12-28.)
- [x] ~~Signed up with email and password~~ (not our case): open <https://settings.aws.com> → **Manage security and sign-in** → **Security** → **Register device**.
- [x] ~~Register a first device (an authenticator app, or Touch ID / passkey).~~
- [x] ~~Register a second one as backup.~~

## 3. AWS CLI on the Mac

- [x] Install: `brew install awscli`, then `aws --version` (2.32.0 or later).
- [x] Sign in: `aws login --profile gwiazdki-admin`. Enter `eu-north-1` as the region, then pick the `gwiazdki` project in the browser.
- [x] Optional: the first sign-in offers to install AWS skills for Claude Code, connect the AWS MCP server, and update the skills automatically. We took the skills and the updates, not the MCP server. The updates add a hook to `~/.claude/settings.json`.
- [x] Check it: `aws sts get-caller-identity --profile gwiazdki-admin` shows the project's account ID.
- [x] Check the region: `aws configure list --profile gwiazdki-admin` shows `eu-north-1`.

The sign-in lasts up to 12 hours. After that, run `aws login --profile gwiazdki-admin` again. Settings are kept in `~/.aws/config` and short-lived tokens in `~/.aws/login/cache/`. Neither goes in the repo.

## 4. Check that AWS's policies allow what we need

From reading the policies, none of these is denied. Prove it before building on the account.

- [x] A GitHub Actions OIDC provider can be created (tested on 2026-12-28, then deleted; #92 creates the real one).
- [x] `cdk bootstrap` works in `eu-north-1` (2026-12-28). Its `CDKToolkit` stack stays; every CDK deploy needs it.

GitHub Actions actually signing in through OIDC is proved later, in "Deploy to dev from GitHub Actions" (#92).

## 5. Upgrade to the Paid plan

A Free plan account closes after 6 months or when the credits run out, whichever comes first, and would take the family's data with it. The upgrade can't be undone. Remaining credits are used before the card is charged.

- [x] <https://settings.aws.com> → **Billing** → **Upgrade** → **Get started** → **Upgrade account**.
- [x] Choose **Set spend limits** and set **20 USD** (the lowest allowed) for the `gwiazdki` project. There are three optional early cost controls ([docs](https://docs.aws.amazon.com/accounts/latest/reference/create-spend-limit.html)), set under **Edit spend limit**:
  - **Stop new resource launches** (about 7 days before the limit): running things keep running, but nothing new can be created, so deploys fail. Our page shows it without an **Enable** link, which suggests it is on. We left it as it is: it only acts if spending is heading for 20 USD, and the budget texts come well before that.
  - **Pause idle resources** (about 5 days before) and **Pause top cost drivers** (about 4 days before): **off**. Leave them off; pausing the app's resources is what the limit itself does.

Without a spend limit there is no ceiling on the bill. With one, AWS pauses the project at the limit, so the app goes down until the limit is raised. We chose a short outage over a surprise bill ([spend limits](https://docs.aws.amazon.com/accounts/latest/reference/create-spend-limit.html)). The budget alerts in step 6 warn well before 20 USD.

## 6. Budget alerts by text message

Texts only; they don't stop spending (the spend limit does). Done from the CLI with the `gwiazdki-admin` profile.

- [x] Verify the phone number in the SMS sandbox (new accounts can only text verified numbers): `aws sns create-sms-sandbox-phone-number --phone-number <number>`, then `aws sns verify-sms-sandbox-phone-number` with the code AWS texts. A Polish number works without renting a sender number.
- [x] Create the SNS topic `gwiazdki-budget-alerts` in `eu-north-1` and subscribe the phone number by SMS.
- [x] Add a statement to the topic's default policy that lets `budgets.amazonaws.com` publish, limited to this account (`aws:SourceAccount`, `aws:SourceArn` = `arn:aws:budgets::<account>:*`). A statement naming `arn:aws:iam::<account>:root` is rejected: this kind of account has no root user.
- [x] Create the monthly cost budget `gwiazdki-monthly` of **10 USD** that leaves out credits (`IncludeCredit: false`), so it shows real usage while credits still pay for it.
- [x] Alerts to the topic: actual cost over 50% (5 USD), actual cost over 100% (10 USD), forecasted cost over 100% (10 USD).

Texts are capped at 1 USD a month (the SNS default `MonthlySpendLimit`), so the alerts themselves can't run up a bill.

## What we found

No secrets.

| Thing | Where it lives / value |
| --- | --- |
| Old accounts checked | none found (2026-12-28) |
| Kind of account | Sign up for AWS (new), project `gwiazdki` |
| Region | `eu-north-1` (Stockholm) |
| Login and MFA | GitHub account; MFA is GitHub's two-factor authentication |
| Account ID | password manager item (kept out of this public repo) |
| CLI profile | `gwiazdki-admin` in `~/.aws/config` |
| Spend limit | 20 USD on project `gwiazdki`; stop new resource launches probably on, the pausing controls off (checked 2026-12-28) |
| Budget | `gwiazdki-monthly`, 10 USD, credits left out; texts at 5 and 10 USD and on a 10 USD forecast |
| Alert topic | SNS `gwiazdki-budget-alerts` in `eu-north-1`, SMS to Misha's phone (number in the AWS account only) |

## Next

The dev environment comes in "Build the dev environment with AWS CDK" (#91), and the GitHub Actions role in "Deploy to dev from GitHub Actions" (#92).
