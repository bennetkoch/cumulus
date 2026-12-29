-- Cumulus schema v1. Run atomically with an administrator on a dedicated Supabase
-- project. Set cumulus.install_mode = 'managed' in the same transaction for a
-- managed operator. Installation is additive and refuses a second installation.
-- Auth and Storage policies owned by Supabase are never edited.
begin;
set local lock_timeout = '4s';
set local statement_timeout = '45s';

do $install$
declare mode text := coalesce(nullif(current_setting('cumulus.install_mode',true),''),'self_hosted');
  store text := coalesce(nullif(current_setting('cumulus.store_environment',true),''),'Production');
begin
  if mode not in ('managed','self_hosted') then raise exception 'Unknown installation mode'; end if;
  if store not in ('Production','Sandbox') or
    (store='Sandbox' and (mode <> 'managed' or to_regnamespace('pf_internal') is not null or to_regclass('public.pf_snapshot') is not null))
    then raise exception 'Sandbox requires a separate managed test project'; end if;
  if to_regrole('cumulus_receipt_writer') is not null then
    raise exception 'Reserved role already exists. Refusing to reuse it.';
  end if;
  if to_regnamespace('cumulus_private') is not null or to_regclass('public.cumulus_workspaces') is not null
    or exists(select 1 from pg_proc where pronamespace='public'::regnamespace and proname like 'cumulus\_%')
    then raise exception 'Cumulus objects already exist. Check version before upgrading.'; end if;
  if (to_regnamespace('pf_internal') is not null or to_regclass('public.pf_snapshot') is not null)
    and (mode <> 'managed' or current_setting('cumulus.reviewed_existing_host',true) is distinct from 'yes')
    then raise exception 'Existing owner service. An explicit operator review is required.'; end if;
  if exists(select from pg_roles r where r.rolname in ('anon','authenticated')
      and (r.rolbypassrls or r.rolsuper or r.rolcreaterole or r.rolcreatedb or r.rolreplication
        or pg_has_role(r.oid, 'service_role', 'member')
        or has_schema_privilege(r.oid, 'public','create')
        or has_schema_privilege(r.oid, 'auth','create')
        or has_table_privilege(r.oid,'auth.users','select,insert,update,delete')
        or has_any_column_privilege(r.oid,'auth.sessions','select,insert,update')))
     or pg_has_role('authenticated','anon','member') or pg_has_role('anon','authenticated','member')
    then raise exception 'Unexpected client roles or privileges'; end if;
  if to_regclass('auth.sessions') is null or to_regprocedure('auth.uid()') is null
    or to_regprocedure('auth.jwt()') is null or current_setting('server_version_num')::int < 150000
    then raise exception 'Supabase Auth and Postgres 15+ are required'; end if;
  if mode='self_hosted' and exists(
    select from pg_class r where r.relnamespace='public'::regnamespace and r.relkind in ('r','p','m','v','f')
      and r.relname <> 'spatial_ref_sys'
      and not exists(select from pg_depend d where d.classid='pg_class'::regclass and d.objid=r.oid and d.deptype='e')
    ) then raise exception 'Self-hosting requires an empty, dedicated project.'; end if;
  if mode='managed' and exists(select from auth.users) then
    raise exception 'Managed installation requires a dedicated, unused Auth directory';
  end if;
end;
$install$;

create schema cumulus_private;
revoke all on schema cumulus_private from public, anon, authenticated, service_role;
do $version$
begin
  if current_setting('cumulus.install_mode',true)='managed' then
    comment on schema cumulus_private is 'cumulus/v1/managed';
  else
    comment on schema cumulus_private is 'cumulus/v1/self_hosted';
  end if;
end;
$version$;
alter default privileges in schema cumulus_private revoke execute on functions from public;
alter default privileges in schema cumulus_private revoke all on tables from public,anon,authenticated,service_role;

create table cumulus_private.installation (
  id boolean primary key default true check (id), mode text not null check (mode in ('self_hosted','managed')),
  accepting_members boolean not null default false,
  store_environment text not null default 'Production' check (store_environment in ('Production','Sandbox')),
  installed_at timestamptz not null default clock_timestamp()
);
-- The return path stays available to existing users. Operators open new
-- managed enrollments only after mail and storefront delivery have passed.
insert into cumulus_private.installation(mode,store_environment,accepting_members)
values(coalesce(nullif(current_setting('cumulus.install_mode',true),''),'self_hosted'),
       coalesce(nullif(current_setting('cumulus.store_environment',true),''),'Production'),
       current_setting('cumulus.install_mode',true) is distinct from 'managed');

create table cumulus_private.members (
  owner_id uuid primary key references auth.users(id) on delete cascade,
  store_token uuid unique not null default gen_random_uuid(),
  joined_at timestamptz not null default clock_timestamp()
);

-- No email address, Apple account, raw receipt or unencrypted banking record.
create table cumulus_private.entitlements (
  purchase_hash text primary key check (purchase_hash ~ '^[0-9a-f]{64}$'),
  store_token uuid not null references cumulus_private.members(store_token) on delete cascade,
  purchased_at timestamptz not null,
  valid_until timestamptz not null, signed_at timestamptz not null, revoked boolean not null,
  environment text not null check(environment in ('Production','Sandbox'))
);
create index cumulus_entitlement_owner on cumulus_private.entitlements(store_token,valid_until);
alter table cumulus_private.installation enable row level security;
alter table cumulus_private.members enable row level security;
alter table cumulus_private.entitlements enable row level security;
revoke all on all tables in schema cumulus_private from public,anon,authenticated,service_role;
create policy no_install_access on cumulus_private.installation as restrictive for all to public using(false) with check(false);
create policy no_members_access on cumulus_private.members as restrictive for all to public using(false) with check(false);
create policy no_billing_access on cumulus_private.entitlements as restrictive for all to public using(false) with check(false);

-- The only exposed table is an opaque, authenticated envelope. The owner comes
-- from the verified JWT. Neither identity nor workspace can change during a save.
create table public.cumulus_workspaces (
  owner_id uuid primary key default auth.uid() references cumulus_private.members(owner_id) on delete cascade,
  workspace_id uuid not null,
  revision bigint not null default 1 check (revision between 1 and 9007199254740991),
  edit_id uuid not null,
  sealed text not null check (octet_length(sealed) between 48 and 8388608 and
      sealed like 'CM1.%' and length(sealed) % 4 = 0 and substring(sealed from 5) !~ '[^A-Za-z0-9+/=]'),
  updated_at timestamptz not null default clock_timestamp()
);
alter table public.cumulus_workspaces enable row level security;
alter table public.cumulus_workspaces force row level security;
revoke all on public.cumulus_workspaces from public,anon,authenticated,service_role;

-- No user-supplied identifiers, metadata claims or dynamic SQL in the auth path.
-- OAuth clients and stale bearer tokens cannot inherit a finance session.
create function cumulus_private.identity(fresh boolean default false) returns uuid
language sql stable security definer set search_path = '' as $$
  select u.id from auth.users u
  join auth.sessions s on s.user_id = u.id
  where u.id = (select auth.uid())
    and s.id = (select (auth.jwt()->>'session_id')::uuid)
    and (select auth.jwt()->>'role') = 'authenticated'
    and (select auth.jwt()->>'is_anonymous') = 'false'
    and (select auth.jwt()->>'aud') = 'authenticated'
    and u.email is not null and u.is_anonymous is false and u.email_confirmed_at is not null
    and u.deleted_at is null and (u.banned_until is null or u.banned_until <= now())
    and (s.not_after is null or s.not_after > now())
    and (to_jsonb(s)->>'oauth_client_id') is null
    and (not fresh or s.created_at >= now() - interval '5 minutes')
    and (not exists (select 1 from auth.mfa_factors f where f.user_id=u.id and f.status='verified')
         or (select auth.jwt()->>'aal')='aal2')
$$;

create function cumulus_private.access(write_access boolean) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from cumulus_private.members m cross join cumulus_private.installation i
    where m.owner_id=(select cumulus_private.identity(false)) and
      (not write_access or i.mode='self_hosted' or exists(
         select 1 from cumulus_private.entitlements e where e.store_token=m.store_token
         and not e.revoked and e.valid_until>now() and e.environment=i.store_environment
      ))
  )
$$;

create function cumulus_private.status() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'version',1,'mode',i.mode,'registered',m.owner_id is not null,
    'write',cumulus_private.access(true),'new_accounts',i.accepting_members,
    'store_token',case when i.mode='managed' then m.store_token end,
    'paid_until',(select max(e.valid_until) from cumulus_private.entitlements e
                  where e.store_token=m.store_token and not e.revoked and e.environment=i.store_environment),
    'account_deletion',coalesce(u.created_at>=i.installed_at,false)
  ) from cumulus_private.installation i
  left join cumulus_private.members m on m.owner_id=(select cumulus_private.identity(false))
  left join auth.users u on u.id=m.owner_id
$$;

create function cumulus_private.enroll() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare actor uuid := cumulus_private.identity(false);
begin
  if actor is null then raise insufficient_privilege using message='Sign in with a verified email first'; end if;
  if not exists(select from cumulus_private.members where owner_id=actor) then
    if not exists(select from cumulus_private.installation where accepting_members) then
      raise insufficient_privilege using message='New account registration is closed';
    end if;
    insert into cumulus_private.members(owner_id) values(actor) on conflict(owner_id) do nothing;
  end if;
  return cumulus_private.status();
end
$$;

create function cumulus_private.step_revision() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if tg_op='INSERT' then
    if new.revision<>1 then raise exception 'Initial revision must be one' using errcode='40001'; end if;
  elsif new.owner_id<>old.owner_id or new.workspace_id<>old.workspace_id
        or new.revision<>old.revision+1 or new.edit_id=old.edit_id or new.sealed=old.sealed then
    raise exception 'Refresh this workspace' using errcode='40001';
  end if;
  new.updated_at=clock_timestamp();
  return new;
end
$$;
create trigger cumulus_step before insert or update on public.cumulus_workspaces
for each row execute function cumulus_private.step_revision();

-- Full account closure only affects a confirmed Cumulus enrollment on a fresh
-- session. Existing Auth identities pre-dating installation are never removed.
create function cumulus_private.close_account(confirmation uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare actor uuid := cumulus_private.identity(true);
begin
  if actor is null or confirmation is distinct from actor then
    raise insufficient_privilege using message='Sign in again to close this account';
  end if;
  perform 1 from cumulus_private.members m join auth.users u on u.id=m.owner_id
    cross join cumulus_private.installation i
    where m.owner_id=actor and u.created_at>=i.installed_at for update of m;
  if not found then raise insufficient_privilege using message='No dedicated Cumulus identity'; end if;
  delete from auth.sessions where user_id=actor;
  delete from auth.users where id=actor;
  if not found then raise exception 'Account removal failed'; end if;
  return jsonb_build_object('deleted',true);
end
$$;

-- A dedicated verifier can call this one routine, without a service-role key.
-- A new signature on an old renewal period cannot undo a more recent renewal.
-- Sandbox receipts are accepted only on a separate Sandbox installation.
create function cumulus_private.record_purchase(
  account_token uuid, receipt_hash text, ends_at timestamptz, event_at timestamptz,
  is_revoked boolean, store_environment text, period_at timestamptz
) returns boolean language plpgsql volatile security definer set search_path='' as $$
begin
  if account_token is null or receipt_hash is null or ends_at is null or event_at is null
    or is_revoked is null or store_environment not in ('Production','Sandbox') or store_environment is null
    or not exists (select from cumulus_private.installation i where i.mode='managed' and i.store_environment=$6)
    or period_at is null or not isfinite(period_at) or period_at>=ends_at or period_at>event_at+interval '5 minutes'
    or not exists (select from cumulus_private.members where store_token=account_token)
    or event_at>now()+interval '5 minutes' or ends_at>now()+interval '40 days'
    or not isfinite(event_at) or not isfinite(ends_at)
    then return false; end if;
  insert into cumulus_private.entitlements as e
   (purchase_hash,store_token,purchased_at,valid_until,signed_at,revoked,environment)
   values(receipt_hash,account_token,period_at,ends_at,event_at,is_revoked,store_environment)
   on conflict(purchase_hash) do update set purchased_at=excluded.purchased_at, valid_until=excluded.valid_until,
    signed_at=excluded.signed_at, revoked=excluded.revoked
   where e.store_token=excluded.store_token and e.environment=excluded.environment
    and (e.purchased_at<excluded.purchased_at or
        (e.purchased_at=excluded.purchased_at and
         (e.signed_at<excluded.signed_at or
          (e.signed_at=excluded.signed_at and (excluded.revoked or
           (e.revoked=excluded.revoked and e.valid_until=excluded.valid_until))))));
  return found;
end
$$;

-- Only security-invoker façades are in an API-exposed schema.
create function public.cumulus_status() returns jsonb
language sql stable security invoker set search_path='' as $$select cumulus_private.status()$$;
create function public.cumulus_enroll() returns jsonb
language sql volatile security invoker set search_path='' as $$select cumulus_private.enroll()$$;
create function public.cumulus_close_account(confirmation uuid) returns jsonb
language sql volatile security invoker set search_path='' as $$select cumulus_private.close_account(confirmation)$$;

revoke all on all functions in schema cumulus_private from public,anon,authenticated,service_role;
revoke all on function public.cumulus_status(),public.cumulus_enroll(),public.cumulus_close_account(uuid)
 from public,anon,authenticated,service_role;
grant usage on schema cumulus_private to anon,authenticated;
grant execute on function cumulus_private.status(),public.cumulus_status() to anon,authenticated;
grant execute on function cumulus_private.access(boolean),cumulus_private.enroll(),public.cumulus_enroll(),
  cumulus_private.close_account(uuid),public.cumulus_close_account(uuid) to authenticated;
-- No public billing RPC. A managed operator must provision this role over
-- verified TLS, separately, with a private SCRAM credential. It starts locked.
do $billing$
begin
 if current_setting('cumulus.install_mode',true)='managed' then
  create role cumulus_receipt_writer nologin noinherit connection limit 4;
  alter role cumulus_receipt_writer set search_path = '';
  alter role cumulus_receipt_writer set statement_timeout='6s';
  grant usage on schema cumulus_private to cumulus_receipt_writer;
  grant execute on function cumulus_private.record_purchase(uuid,text,timestamptz,timestamptz,boolean,text,timestamptz)
    to cumulus_receipt_writer;
 end if;
end;
$billing$;
grant select,delete on public.cumulus_workspaces to authenticated;
grant insert(workspace_id,edit_id,sealed),update(revision,edit_id,sealed) on public.cumulus_workspaces to authenticated;

create policy read_own on public.cumulus_workspaces for select to authenticated
 using (owner_id=(select auth.uid()) and (select cumulus_private.access(false)));
create policy create_own on public.cumulus_workspaces for insert to authenticated
 with check (owner_id=(select auth.uid()) and (select cumulus_private.access(true)) and revision=1);
create policy update_own on public.cumulus_workspaces for update to authenticated
 using (owner_id=(select auth.uid()) and (select cumulus_private.access(true)))
 with check (owner_id=(select auth.uid()) and (select cumulus_private.access(true)));
create policy remove_own on public.cumulus_workspaces for delete to authenticated
 using (owner_id=(select auth.uid()) and (select cumulus_private.access(false)));
notify pgrst, 'reload schema';
commit;
