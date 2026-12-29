-- Optional fresh-project module. No live project IDs, users, data, credentials or jobs.
-- A project administrator provisions one row for the owner after verifying their Auth ID.
begin;

create schema kontur_internal;
revoke all on schema kontur_internal from public, anon, authenticated, service_role;

create table public.kontur_snapshots (
  owner_id uuid primary key references auth.users(id) on delete cascade,
  revision bigint not null default 0 check (revision between 0 and 9007199254740991),
  sealed text check (
    sealed is null or (
      octet_length(sealed) = 43728 and
      sealed ~ '^[A-Za-z0-9+/]+$'
    )
  ),
  constraint first_revision_empty check (revision > 0 or sealed is null)
);

comment on table public.kontur_snapshots is 'One owner-enrolled encrypted rollup per user. No raw banking rows or API credentials.';

alter table public.kontur_snapshots enable row level security;
alter table public.kontur_snapshots force row level security;
revoke all on table public.kontur_snapshots from public, anon, authenticated, service_role;
grant select (owner_id, revision, sealed), update (revision, sealed) on table public.kontur_snapshots to authenticated;

create policy read_own on public.kontur_snapshots for select to authenticated
using (
  owner_id = (select auth.uid())
  and (select auth.jwt() ->> 'is_anonymous') = 'false'
);
create policy update_own on public.kontur_snapshots for update to authenticated
using (
  owner_id = (select auth.uid())
  and (select auth.jwt() ->> 'is_anonymous') = 'false'
)
with check (
  owner_id = (select auth.uid())
  and (select auth.jwt() ->> 'is_anonymous') = 'false'
);

create function kontur_internal.require_next_revision()
returns trigger language plpgsql security invoker set search_path = ''
as $$
begin
  if new.owner_id is distinct from old.owner_id or new.revision <> old.revision + 1 then
    raise exception using errcode = '40001', message = 'Version conflict';
  end if;
  return new;
end
$$;
revoke all on function kontur_internal.require_next_revision() from public, anon, authenticated, service_role;
create trigger require_next_revision before update on public.kontur_snapshots
for each row execute function kontur_internal.require_next_revision();

commit;
