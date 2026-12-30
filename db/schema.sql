-- The Gwiazdki schema for Aurora DSQL, tried on a dev cluster in issue #87.
-- It replaces supabase/migrations/ on the aws branch. Findings:
-- docs/research/aurora-dsql-trial.md.
--
-- Only data lives here. Every rule that RLS, the SQL functions and the trigger
-- enforced in Supabase moves into the family module (lib/family/, issue #88):
-- who may see and change what, School days, the Check-off deadline, the clock,
-- "Contracts never overlap", Join code hashing and forgetting photos at Payout.
--
-- DSQL rules this file follows:
-- - One DDL statement per transaction: run each statement on its own.
-- - Indexes are CREATE INDEX ASYNC. Plain Postgres (local, CI) doesn't know
--   ASYNC: strip the word there.
-- - No triggers, policies, extensions, EXCLUDE or PL/pgSQL EXCEPTION blocks.
-- - Primary keys are fixed at CREATE TABLE.
-- - user_id columns hold the Cognito user's sub. There is no auth.users
--   table to point at, so they carry no foreign key.

-- Families ------------------------------------------------------------------

create table public.families (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now()
);

create table public.parents (
  user_id uuid primary key,
  family_id uuid not null references public.families on delete cascade
);

create table public.children (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families on delete cascade,
  -- Set once the child has joined on their own device with a Join code.
  user_id uuid unique,
  name text not null check (length(trim(name)) > 0)
);

-- A Task is on one child's own list. It counts on School days from
-- active_from until (not including) active_until.
create table public.tasks (
  id uuid primary key default gen_random_uuid(),
  child_id uuid not null references public.children on delete cascade,
  name text not null check (length(trim(name)) > 0),
  icon text not null,
  position integer not null default 0,
  active_from date not null,
  active_until date,
  check (active_until is null or active_until > active_from)
);

-- A child has at most one open Contract (the index below). That Contracts
-- never overlap is checked by the family module, which locks the child's row
-- with SELECT ... FOR UPDATE first.
create table public.contracts (
  id uuid primary key default gen_random_uuid(),
  child_id uuid not null references public.children on delete cascade,
  starts_on date not null,
  ends_on date not null,
  grosze_per_star integer not null check (grosze_per_star > 0),
  weekly_bonus_stars integer not null default 3 check (weekly_bonus_stars >= 0),
  closed_on date,
  check (ends_on >= starts_on)
);

create unique index async contracts_one_open_per_child
  on public.contracts (child_id) where closed_on is null;

-- A Check-off is a child's claim that they did one Task on one School day.
create table public.check_offs (
  task_id uuid not null references public.tasks on delete cascade,
  day date not null,
  created_at timestamptz not null default now(),
  primary key (task_id, day)
);

-- An Approval is the parent's decision on one Task on one School day.
create table public.approvals (
  task_id uuid not null references public.tasks on delete cascade,
  day date not null,
  approved boolean not null,
  decided_at timestamptz not null default now(),
  primary key (task_id, day)
);

create index async tasks_child_id on public.tasks (child_id);
create index async contracts_child_id on public.contracts (child_id);
create index async children_family_id on public.children (family_id);
create index async parents_family_id on public.parents (family_id);

-- Join codes ------------------------------------------------------------------
-- Only a hash of the code is stored. The family module makes the code and
-- its SHA-256 hash in Node.

create table public.join_codes (
  code_hash text primary key,
  child_id uuid not null references public.children on delete cascade,
  expires_at timestamptz not null,
  used_at timestamptz
);

create index async join_codes_child_id on public.join_codes (child_id);

-- Payouts -------------------------------------------------------------------
-- A Payout is the single act that closes a Contract. It records what was
-- paid, so a past Contract shows its Payout without recomputing anything.

create table public.payouts (
  contract_id uuid primary key references public.contracts on delete cascade,
  paid_on date not null,
  task_stars integer not null check (task_stars >= 0),
  bonus_stars integer not null default 0 check (bonus_stars >= 0),
  amount_grosze integer not null check (amount_grosze >= 0),
  -- Check-offs still waiting for Approval at closing; they counted as 0.
  not_counted integer not null default 0 check (not_counted >= 0),
  -- The end date before closing, when the Contract was closed early.
  planned_ends_on date not null
);

-- Weekly bonuses ------------------------------------------------------------
-- A decision is stored, never the amount: a granted week is worth the
-- Contract's current Weekly bonus size.

create table public.weekly_bonuses (
  contract_id uuid not null references public.contracts on delete cascade,
  -- The week's Monday.
  week_of date not null check (extract(isodow from week_of) = 1),
  granted boolean not null,
  decided_at timestamptz not null default now(),
  primary key (contract_id, week_of)
);

-- Photo of the day ------------------------------------------------------------
-- The picture lives in S3; a row says the day has one and when it was added.
-- The Payout deletes the Contract's rows in the same transaction.

create table public.day_photos (
  child_id uuid not null references public.children on delete cascade,
  day date not null,
  added_at timestamptz not null default now(),
  primary key (child_id, day)
);

-- Stars -----------------------------------------------------------------------
-- Each child's Star balance in their open Contract: one Star per approved
-- Task, plus the granted Weekly bonuses. Computed on every read. Without RLS
-- it shows every child: always filter by child_id.

create view public.star_balances as
  select
    c.child_id,
    c.id as contract_id,
    c.grosze_per_star,
    (from_tasks.stars + from_bonuses.stars)::int as stars,
    from_tasks.stars::int as task_stars,
    from_bonuses.stars::int as bonus_stars
  from public.contracts c
  cross join lateral (
    select count(*) as stars
    from public.tasks t
    join public.approvals a on a.task_id = t.id and a.approved and a.day between c.starts_on and c.ends_on
    where t.child_id = c.child_id
  ) from_tasks
  cross join lateral (
    select count(*) * c.weekly_bonus_stars as stars
    from public.weekly_bonuses w
    where w.contract_id = c.id and w.granted
  ) from_bonuses
  where c.closed_on is null;
