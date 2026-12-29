

-- The service role and the Data API have no access to the engine tables.
create table pf_internal.engine (
 singleton boolean primary key default true check(singleton),
 seq bigint not null default 0,
 envelope text, bootstrap_check text, setup_until timestamptz,
 busy_until timestamptz, lease uuid, run_at timestamptz, result text
);
insert into pf_internal.engine(singleton) values(true);
create table pf_internal.sessions (
 token_check text primary key, expires timestamptz not null
);
create table pf_internal.tickets (
 token_check text primary key, expires timestamptz not null
);
alter table pf_internal.engine enable row level security;
alter table pf_internal.sessions enable row level security;
alter table pf_internal.tickets enable row level security;
revoke all on all tables in schema pf_internal from public,anon,authenticated,service_role;
do $$
begin
 perform vault.create_secret(encode(extensions.gen_random_bytes(32),'hex'),'pf_cloud_key','Private Finance engine encryption. Do not copy.');
 perform vault.create_secret(encode(extensions.gen_random_bytes(32),'hex'),'pf_phone_pair','Private Finance one-time phone pairing. Rotates after successful pairing.');
end;
$$;
-- The reader policies also apply to the referenced snapshot, hence the same role isolation.
create table public.pf_live(
 slot text primary key check(slot='portal'),
 revision bigint not null check(revision>0),
 payload text not null check(octet_length(payload) between 44 and 12582912 and left(payload,4)='UEZM')
);
alter table public.pf_live enable row level security;
alter table public.pf_live force row level security;
revoke all on public.pf_live from public,anon,authenticated,service_role;
grant select on public.pf_live to anon;
create policy pf_live_read on public.pf_live for select to anon using(
 exists(select 1 from public.pf_snapshot s where s.slot=pf_live.slot)
);
create function pf_internal.dispatch() returns bigint language plpgsql security invoker set search_path='' as $$
declare t text; request_id bigint;
begin
 if not exists(select 1 from pf_internal.engine where singleton and envelope is not null) then return null; end if;
 delete from pf_internal.tickets where expires<now();
 delete from pf_internal.sessions where expires<now();
 t:=encode(extensions.gen_random_bytes(32),'hex');
 insert into pf_internal.tickets values (encode(sha256(convert_to(t,'UTF8')),'hex'),now()+interval '150 seconds');
 select net.http_post(
   url:='https://__PROJECT_REF__.supabase.co/functions/v1/finance',
   headers:=jsonb_build_object('content-type','application/json','x-region','eu-central-1'),
   body:=jsonb_build_object('action','scheduled','ticket',t),
   timeout_milliseconds:=115000) into request_id;
 return request_id;
end $$;
revoke all on function pf_internal.dispatch() from public,anon,authenticated,service_role;
