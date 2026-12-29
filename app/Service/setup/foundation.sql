-- One fresh, dedicated project only. Intentionally fails before a second install.
begin;
do $$
begin
 if to_regnamespace('pf_internal') is not null
    or to_regclass('public.pf_snapshot') is not null or to_regclass('public.pf_live') is not null
    or exists(select 1 from vault.secrets where name in ('pf_web_config','pf_cloud_key','pf_phone_pair'))
 then raise exception 'Existing finance service or conflicting vault. Use its upgrade procedure.'; end if;
end;
$$;
create schema pf_internal;
revoke all on schema pf_internal from public, anon, authenticated, service_role;
create table public.pf_snapshot (
 slot text primary key check(slot in ('owner','portal')),
 revision bigint not null default 0 check(revision>=0),
 brief text,
 rules text,
 portal_hash text,
 constraint pf_source_guard check(
  (slot='owner' and brief is null and portal_hash is null) or
  (slot='portal' and rules is null and portal_hash is not null and length(portal_hash)=64)
 )
);
alter table public.pf_snapshot enable row level security;
alter table public.pf_snapshot force row level security;
revoke all on public.pf_snapshot from public,anon,authenticated,service_role;
grant select(slot,revision,brief) on public.pf_snapshot to anon;
create policy pf_read on public.pf_snapshot for select to anon using (
 slot='portal' and portal_hash=(select encode(sha256(convert_to(
 nullif(current_setting('request.headers',true),'')::jsonb->>'x-pf-token','UTF8')),'hex'))
);

-- The browser never receives the protected reader. Keep this config exclusively
-- in Vault and the trusted private web runtime. No secret is selected for display.
do $$
declare
 t text:=encode(extensions.gen_random_bytes(32),'hex');
begin
 perform vault.create_secret(jsonb_build_object(
    'token',t,'live',encode(extensions.gen_random_bytes(32),'hex'),
    'brief',encode(extensions.gen_random_bytes(32),'hex'),'floor',1,'liveFloor',1
 )::text,'pf_web_config','Owner web worker only. Keep private.');
 insert into public.pf_snapshot(slot,portal_hash) values ('owner',null),
    ('portal',encode(sha256(convert_to(t,'UTF8')),'hex'));
end;
$$;
