# Aurora DSQL for the AWS version, with business rules moved into TypeScript

The AWS version of Gwiazdki stores its data in Aurora DSQL, because it has a permanent free allowance and no long wake-up after idle. DSQL has no row level security, no triggers, no exclusion constraints and no extensions (checked in [the DSQL research](https://github.com/zzyx/gwiazdka/blob/research/aurora-dsql-fit/docs/research/aurora-dsql-fit.md), December 2026), so the rules the Supabase version keeps in Postgres (who may see and change what, the 22:00 Check-off deadline, Warsaw time, Payout) move into one TypeScript module that the screens and the later API both use. A short trial against a real DSQL cluster comes first; if it fails, Aurora Serverless v2 is the fallback.

## Considered Options

- **Aurora Serverless v2 (PostgreSQL)**: keeps most rules in the database as they are, but a paused cluster takes about 15 seconds to wake, and staying awake costs about 40 USD a month.
- **DynamoDB**: free at this size, but needs a full redesign of the data.
