-- Owner-authorized reads only. No account aliases, arguments, amounts, keys or response bodies.
-- Replay window is 90 seconds. Keep the last 30 days, with a hard rolling per-profile quota.
create table pf_internal.kontur_read_audit (
  proof_hash text primary key check (proof_hash ~ '^[0-9a-f]{64}$' and length(proof_hash)=64),
  profile_ref text not null check (profile_ref ~ '^[0-9a-f]{64}$' and length(profile_ref)=64),
  called_at timestamptz not null default clock_timestamp(),
  operation text not null check (operation in (
    'tools/list', 'get_accounts', 'get_transactions', 'get_balances', 'get_recurring_expenses',
    'get_cashflow', 'get_net_worth', 'get_debts', 'get_subscriptions', 'get_receipts',
    'get_data_quality', 'simulate_cashflow', 'compare_periods', 'invalid'
  )),
  allowed boolean not null default false
);
create index kontur_read_recent on pf_internal.kontur_read_audit(called_at desc);
create index kontur_read_profile on pf_internal.kontur_read_audit(profile_ref,called_at desc);
alter table pf_internal.kontur_read_audit enable row level security;
create policy kontur_read_private on pf_internal.kontur_read_audit as restrictive
  for all to public using(false) with check(false);
revoke all on pf_internal.kontur_read_audit from public, anon, authenticated, service_role;
