# AWS account setup

How the Gwiazdki AWS account was set up, so it can be repeated. Steps are done once, by a person, in the AWS console and in the Mac terminal.

Status: **draft**. Steps written before the live session. Tick each box as it is done and fix any step that turns out different in the console.

This repo is public. Never write a password, MFA code, access key or recovery code here. Record only *where* something lives (for example "password manager item `AWS root – Gwiazdki`").

## 0. Old AWS accounts

You may have AWS accounts from before. Anything still running there can cost money.

- [ ] List the email addresses that might own an old account.
- [ ] For each, open <https://signin.aws.amazon.com>, choose **Root user**, enter the email, then **Forgot password**. No reset email means no account on that address.
- [ ] For each account you get into: open **Billing and Cost Management → Bills** and check the last few months.
- [ ] If something costs money: delete it, or close the whole account (**Account → Close account**). A closed account can be reopened for 90 days.
- [ ] Note the result below in "What we found".

## 1. Create the account

Open <https://portal.aws.amazon.com/billing/signup>.

- [ ] **Root user email:** use an address only you control and will keep for years. A plus address (`name+aws-gwiazdki@…`) keeps it separate from your other mail.
- [ ] **Account name:** `gwiazdki`.
- [ ] Confirm the email code, then set a long root password. Save it in your password manager.
- [ ] **Contact information:** Personal.
- [ ] **Payment card:** AWS takes a small temporary charge to check it.
- [ ] **Phone check:** SMS or call.
- [ ] **Account plan:** choose **Paid plan**. A Free plan account closes after 6 months unless upgraded, which would put the family's data at risk. The sign-up credits apply to the Paid plan too.
- [ ] **Support plan:** Basic (free).

## 2. Lock away the root user

The root user can do anything, including closing the account. Use it only for the few tasks that need it.

- [ ] Sign in as root. Open the account menu (top right) → **Security credentials**.
- [ ] **Multi-factor authentication → Assign MFA device.** A passkey or an authenticator app. Add a second device as backup if you have one.
- [ ] Make sure there are **no access keys** for the root user.
- [ ] Open the account menu → **Account** → **IAM user and role access to Billing information** → **Activate**. Without this the everyday admin can't see costs.
- [ ] Set the console region to **Europe (Frankfurt) eu-central-1** (top bar).

## 3. Everyday admin through IAM Identity Center

Day-to-day work, including the CLI, uses a separate admin user that signs in through the IAM Identity Center access portal.

- [ ] In the console (region Frankfurt), open **IAM Identity Center → Enable**. Accept enabling it with AWS Organizations.
- [ ] **Users → Add user:** username `misha`, your email, your name. Accept the invitation email and set a password and MFA.
- [ ] **Permission sets → Create permission set → Predefined → AdministratorAccess.** Session duration 8 hours.
- [ ] **AWS accounts →** tick the `gwiazdki` account **→ Assign users or groups →** `misha` **→** `AdministratorAccess`.
- [ ] Copy the **AWS access portal URL** from the Identity Center dashboard (`https://d-…awsapps.com/start`). Save it in your password manager next to the admin login.
- [ ] Sign out of root. Sign in through the access portal and open the account as `AdministratorAccess`. Check the region is Frankfurt.

## 4. Budget alerts

Alerts by email if the bill passes 5 or 10 USD in a month.

- [ ] **Billing and Cost Management → Budgets → Create budget → Customize → Cost budget.**
- [ ] Name `gwiazdki-monthly`, period Monthly, recurring, fixed amount **10 USD**.
- [ ] Alerts, all to your email:
  - Actual cost at 50% (5 USD).
  - Actual cost at 100% (10 USD).
  - Forecasted cost at 100% (10 USD).
- [ ] **Billing preferences:** turn on **Free Tier usage alerts** with your email.

The first two budgets in an account are free.

## 5. AWS CLI on the Mac, signed in with SSO

- [ ] Install: `brew install awscli`, then `aws --version` (expect `aws-cli/2.…`).
- [ ] Run `aws configure sso` and answer:
  - SSO session name: `gwiazdki`
  - SSO start URL: the access portal URL from step 3
  - SSO region: `eu-central-1`
  - Registration scopes: press Enter for the default
  - Approve in the browser, then pick the `gwiazdki` account and `AdministratorAccess`
  - Default client region: `eu-central-1`, output format: `json`
  - Profile name: `gwiazdki-admin`
- [ ] Check it works: `aws sts get-caller-identity --profile gwiazdki-admin`. It shows the account ID and an `AWSReservedSSO_AdministratorAccess` role.
- [ ] Each new day: `aws sso login --profile gwiazdki-admin`.

The CLI stores the settings in `~/.aws/config` and the short-lived tokens in `~/.aws/sso/cache/`. Neither goes in the repo.

## What we found

Fill in during the session. No secrets.

| Thing | Where it lives / value |
| --- | --- |
| Old accounts checked | |
| Root login and MFA | password manager item: |
| Admin login and MFA | password manager item: |
| Access portal URL | password manager item: |
| Account ID | password manager item (kept out of this public repo) |
| CLI profile | `gwiazdki-admin` in `~/.aws/config` |
| Budget | `gwiazdki-monthly`, 10 USD, alerts at 5 and 10 |

## Next

The CDK bootstrap and the GitHub Actions OIDC role come later, in "Build the dev environment with CDK" (#91) and "Deploy to dev from GitHub Actions" (#92).
