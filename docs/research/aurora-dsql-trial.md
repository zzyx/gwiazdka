# Aurora DSQL trial

The trial for [issue #87](https://github.com/zzyx/gwiazdka/issues/87), run on 2026-12-30 against a throwaway DSQL cluster in the dev environment (`eu-north-1`), deleted afterwards. It checks the findings of [the DSQL research](https://github.com/zzyx/gwiazdka/blob/research/aurora-dsql-fit/docs/research/aurora-dsql-fit.md) on a real cluster.

**Result: DSQL works for Gwiazdki.** The schema, the seed family and every query the screens need ran with no changes beyond the ones the research predicted. No fallback to Aurora Serverless v2, so [ADR 0001](../adr/0001-aurora-dsql-for-the-aws-version.md) stands.

What the trial left behind:

- [`db/schema.sql`](../../db/schema.sql): the DSQL schema. It holds tables, keys, checks, indexes and the `star_balances` view, and no rules.
- [`db/seed.sql`](../../db/seed.sql): the fake family, without Supabase's `auth.users`.

## What changed from the Supabase schema

- **Rules left the database.** RLS policies, the `private.*` and `public.*` functions, the photo trigger and `private.clock()` are gone. They go to the family module (#88). The exclusion constraint ("Contracts never overlap") is gone too. The partial unique index still enforces "one open Contract per child".
- **No `auth.users`.** `parents.user_id` and `children.user_id` are plain uuids (the Cognito `sub`), with no foreign key.
- **Indexes are `CREATE INDEX ASYNC`.** Each one returns a `job_id`. The runner waits for it with `call sys.wait_for_job(job_id)`. Plain Postgres doesn't know `ASYNC`, so the local runner must strip it.
- **One statement per transaction for DDL.** Applying the schema statement by statement took 104 s, mostly waiting on the five index jobs. The seed (DML only) ran as one transaction in 0.6 s.
- `star_balances` loses `security_invoker`, since without RLS there's nothing to invoke. It shows every child, so always filter by `child_id`.

## Checked on the cluster

| What | Result |
| --- | --- |
| Screen reads: the viewer, Inbox, Today, History, Star balances (joins, `left join … is null`, `= any(array(…))`, `date_trunc('week', …)`) | ✅ |
| Screen writes: Check-off insert and undo (`delete … using … returning`), Approval and Weekly bonus upserts (`on conflict … do update … returning`), photo row | ✅ |
| `cross join lateral` in `star_balances` | ✅ Balance 14 → 17 after a granted Weekly bonus |
| `generate_series(date, date, interval)` | ✅ |
| Foreign keys, check constraints, partial unique index | ✅ Errors `23503`, `23514`, `23505`, the same as Postgres |
| Warsaw time across the spring DST change (`(d + 1) + time '22:00' at time zone 'Europe/Warsaw'`) | ✅ 21:00 UTC before the change, 20:00 UTC after. The session time zone is `UTC`. |
| `sha256(bytea)` built in (no pgcrypto) | ✅ Same hash as Node's `createHash('sha256')` |
| PL/pgSQL returning `public.payouts`, `select * into` a `public.contracts` variable, `raise … using errcode = '42501'` | ✅ All three work, in case the module ever wants a function. |
| Version, isolation | `PostgreSQL 16`, `repeatable read` |
| Polish collation (`collate "pl-PL-x-icu"`) | ❌ `42704`. Only byte order: `Ola, Zosia, ania, Ćwir, Łucja`. Sort names in JS with `Intl.Collator('pl')`. |

## Concurrency: write skew is real, and `FOR UPDATE` fixes it

Two connections, with both transactions open at the same time:

| Race | No lock | `select … for update` on the row the rule depends on |
| --- | --- | --- |
| Two overlapping Contracts for one child: each reads "no overlap", then inserts | both commit: **overlap stored** | second commit fails `40001` (`OC000`) |
| Child undoes a Check-off while the parent approves it | both commit: **Approval without a Check-off** | second commit fails `40001` |

So the family module should:

- lock the child's `children` row before the overlap check in create and update Contract;
- lock the Task's `tasks` row in Check-off, undo, and Approval;
- retry the whole transaction on `40001`.

## The 3,000-row limit counts cascades

- Inserting 3,000 rows in one transaction works; 3,001 fails with `54000 transaction row limit exceeded`.
- Deleting a child with 1 Task and 3,000 Check-offs fails the same way, because the cascade counts. Deleting the Check-offs in batches first works. The data copy (#97) and any "delete a child" must batch.

## For the family module and the local setup

- **node-postgres turns `date` into a JS `Date` at local midnight** (`2026-12-30` came back as `2026-12-29T23:00:00Z` on a Warsaw laptop). Supabase returned strings. Set `pg.types.setTypeParser(1082, (v) => v)` so days stay `YYYY-MM-DD` strings.
- **Connecting:** `DsqlSigner` from `@aws-sdk/dsql-signer` makes the token locally. `getDbConnectAdminAuthToken()` is for user `admin`, and `getDbConnectAuthToken()` is for an app role. Use `pg.Client` with `ssl: { rejectUnauthorized: true }`, database `postgres`, port 5432. The endpoint is `<cluster-id>.dsql.eu-north-1.on.aws`. No VPC is needed.
- **Local Postgres (#89):** apply `db/schema.sql` statement by statement with `ASYNC` stripped. Add the lint that fails on `create trigger|create policy|create extension|exclude using|exception when|truncate` in `db/`.

## Cost

The whole trial used **124 DPU**: the schema, the seed, every query above, the 3,000-row inserts and deletes, and two dozen connections. Storage was 81 KB. That's 0.12 % of the 100,000 DPU free each month.

Stockholm prices from the AWS Price List API (`AuroraDSQL`, `eu-north-1`, read 2026-12-30), for usage past the free allowance:

- USD 0.0000095 per DPU (USD 9.50 per million);
- USD 0.36 per GB-month of storage;
- point-in-time recovery: USD 0.11 per GB-month, and USD 0.022 per GB restored.

The cluster was created by hand with `aws dsql create-cluster`, tagged `Project=gwiazdki, Environment=dev`, and deleted the same day. The dev cluster itself comes from CDK (#91).

The metrics to watch are `TotalDPU` and `ClusterStorageSize` in the `AWS/AuroraDSQL` CloudWatch namespace, by `ClusterId`. `OccConflicts` counts `40001`s.
