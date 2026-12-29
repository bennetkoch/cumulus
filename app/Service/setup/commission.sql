-- A scoped 150 second setup ticket. The server obtains all keys from Vault.
-- A missing function may be retried by the database owner. After first use
-- the envelope prevents a second run, regardless of the caller.
create function pf_internal.start_once() returns bigint language plpgsql
security invoker set search_path='' as $$
declare t text; request_id bigint;
begin
 t:=encode(extensions.gen_random_bytes(32),'hex');
 update pf_internal.engine set bootstrap_check=encode(sha256(convert_to(t,'UTF8')),'hex'),
    setup_until=now()+interval '150 seconds'
 where singleton and envelope is null and (lease is null or busy_until<now())
    and (setup_until is null or setup_until<now());
 if not found then raise exception 'Active or already provisioned'; end if;
 select net.http_post(
   url:='https://__PROJECT_REF__.supabase.co/functions/v1/finance',
   headers:=jsonb_build_object('content-type','application/json','x-region','eu-central-1','x-pf-setup',t),
   body:=jsonb_build_object('action','bootstrap'),
   timeout_milliseconds:=115000) into request_id;
 return request_id;
end $$;
revoke all on function pf_internal.start_once() from public,anon,authenticated,service_role;
select pf_internal.start_once();
commit;
