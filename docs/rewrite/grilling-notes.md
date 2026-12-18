# Rewrite on AWS: grilling session notes

Status: **grilling done** (2026-12-17). Work is tracked in GitHub issue #81 "Map: Move Gwiazdki to AWS"; these notes stay for context until "Remove the grilling notes" (#103). Research findings live on the never-merged branches `research/aurora-dsql-fit` and `research/cognito-join-codes`.
To continue: run `/wayfinder` with map #81.

## What was asked for

- Rewrite Gwiazdki in a different ecosystem: AWS (to learn it, S3 and so on).
- Also a learning project: development with Claude Code, testing as a developer and test engineer.
- The family uses the app now, with real data. Old and new run side by side until Misha signs off on the new one.
- No new features. The stack is negotiable.
- Wanted:
  - AWS account setup, step by step, from scratch
  - an API for the main operations (Contracts, Tasks, Approvals, adding a user)
  - Docker (not installed yet), app running on localhost
  - Playwright UI and API tests (framework details to come later)
  - logging, to learn it and to track issues, with a free tool (Datadog, Coralogix or other)

## Facts found (2026-12-17)

- Today: Next.js 16 on Vercel, Supabase (Auth, Postgres with RLS, Storage), eu-west-1. See `docs/architecture.md`.
- Business rules live in the database: RLS policies, SQL functions, a trigger, Warsaw-time clock. pgTAP tests pin them down.
- No API: all writes are Next.js server actions. Families and children are added by hand with SQL.
- Open wayfinder map #59 (Playwright suite for the current app); #65 to #69 still open.
- Repo is public. Docker, AWS CLI and psql are not installed; Node, npm, brew and Supabase CLI are. Apple Silicon.
- AWS accounts opened after July 2025 choose a Free or Paid plan. The Free plan closes the account after 6 months or when credits run out. https://aws.amazon.com/free/faqs/
- Permanent free log tiers (mostly third-party figures, recheck): Grafana Cloud, New Relic, Axiom. Datadog and Coralogix looked trial-only.

## Decisions

- New version uses fake data while being built; real data is copied over once when it is ready.
- Claude Code writes all code and tests. Misha gives tasks (by voice and comments) and reviews PRs.
- Keep TypeScript (and the current screens).
- A separate API (REST, OpenAPI) comes in a later stage, with its API tests. "Add user" is assumed to move there too.
- Tests: a very small Playwright smoke suite, written for the current app and reused unchanged on the new one. Fuller tests are for the new version only.
- Budget: up to 10 USD a month, aiming for close to nothing.
- Same repo, on a branch.

- Switch the family to AWS first (same app, same screens), API afterwards. Rules sit in one module the API can reuse.
- Sign-off: smoke tests pass on the new version and Star balances match after the data copy.
- Database: Aurora DSQL after a short trial; fallback Aurora Serverless v2. See `docs/adr/0001-aurora-dsql-for-the-aws-version.md`.
- App runs on Lambda, shipped as a Docker image, same image locally.
- Sign-in with Cognito; at the switch the parent sets a new password and the child joins with a new Join code.
- The web address may change; Misha is fine with that.
- AWS resources defined in AWS CDK (TypeScript); account itself created by hand.
- Long-lived `aws` branch, small PRs into it, merge `main` into it after each fix.

## Facts found in round 2

- Aurora DSQL runs in Frankfurt and Ireland (also London, Paris, Spain, Stockholm). https://aws.amazon.com/about-aws/whats-new/2026/07/amazon-aurora-dsql-available-in-spain/
- DSQL: no triggers, no PL/pgSQL; foreign keys reportedly added Aug 2026; row level security unconfirmed. No local DSQL emulator known.
- Aurora Serverless v2 can pause at 0 ACU, wakes in about 15 s; 0.5 ACU floor about 44 USD a month.

- No domain: the free CloudFront address.
- Region: Stockholm (eu-north-1). Changed from Frankfurt on 2026-12-18: the new kind of AWS account picks the region from the address and it can't be changed. See `docs/aws-account-setup.md`.
- One AWS account, two environments: dev (fake data) and prod (the family). No per-PR previews.
- Local: Postgres in Docker; dev DSQL in AWS is the real check.
- Next.js standalone in a Docker image with Lambda Web Adapter, behind CloudFront.
- Photos: private S3 bucket, signed links for 6 months, deleted at Payout.
- Deploys: GitHub Actions with OIDC; `aws` branch to dev, `main` to prod after the switch.
- Smoke suite: run locally against the current app; for the new version, run in CI/CD.
- Logging: structured JSON to CloudWatch first, no names, photos or Join codes; pick Grafana Cloud, New Relic or Axiom later.
- New wayfinder map "Move Gwiazdki to AWS" replaces #59; #65 to #69 move into it. Done at the end of the session, not before.
- End of session: many small tickets, one small PR each.
- AWS account: set up together in a session, writing a guide in `docs/` as we go.

- Fresh AWS account.
- Switch day: any day; its own ticket, done once all other tickets are done and tests pass. Copy everything (history, paid-out Contracts, open Contract's photos).
- Old Vercel/Supabase app stays untouched for one month after the switch, then is shut down.
- Test clock (#69): deferred, decided later together with the end-to-end tests.
- Docker Desktop.
- Order of work as proposed (16 steps, small PRs). Step 9 = sign-in (Cognito) and Join codes; explained to Misha.
- Logging: a normal level and a debug level, switchable.
- API sign-in: same Cognito tokens, keep it simple.

Still waiting on Misha: Playwright framework details.

- `LOG_LEVEL` per environment: debug on local and dev, info on prod, changeable without code.
- Tickets created with /wayfinder: a new map replacing #59; Playwright framework details and the test clock as open grilling tickets.
- Keep these notes for new agents; a last ticket removes them. The ADR is committed in the first PR on the `aws` branch.

## Module design (codebase-design, 2026-12-17)

Written into each ticket as a "Module design" section (#88 holds the overall picture).
- One deep **family module** (`lib/family/`) with every rule, authorization inside, viewer passed in; typed results. Server actions and the later API are thin adapters over it.
- **Clock** is a real seam (system vs settable) and answers #69. Database, S3 and Cognito are local-substitutable (Postgres, MinIO, moto in Docker): no in-memory fakes, no ports.
- **`lib/auth`**: signIn, joinWithCode, currentViewer, signOut; the `Viewer` value is the seam to the family module.
- Logging only at the edges (one wrapper), JSON to stdout.
- Copy script checks Star balances through the family module.
- CDK: one `GwiazdkiStage` construct, dev and prod as two instances.
- Today's `lib/` helper tests are replaced by interface tests as coverage moves over.
