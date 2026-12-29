-- Additional hard stops for an operator-managed host. This is not a
-- general-purpose invitation to share a Supabase project. No customer data
-- is needed. Unrelated database objects must not be accessible to a client.
do $isolation$
declare
  cohost boolean:=current_setting('cumulus.reviewed_existing_host',true)='yes';
  existing boolean:=to_regnamespace('pf_internal') is not null;
begin
  if current_setting('cumulus.install_mode',true) is distinct from 'managed' then
    raise exception 'Install managed inside an atomic transaction';
  end if;
  if existing is distinct from coalesce(cohost,false) then
    raise exception 'Host selection disagrees with the operator review';
  end if;
  if exists(select from pg_roles where rolname='cumulus_receipt_writer')
     or exists(select from pg_trigger where tgrelid in ('auth.users'::regclass,'auth.sessions'::regclass) and not tgisinternal)
     or exists(select from pg_publication where puballtables)
     or exists(select from pg_publication_namespace where pnnspid='public'::regnamespace)
     or exists(select from pg_policy p where p.polrelid in (select oid from pg_class where relnamespace=to_regnamespace('storage')))
     or exists(select from auth.users) or exists(select from auth.sessions) then
    raise exception 'Non-empty Auth, storage policies, triggers, publication or reserved role';
  end if;
  if exists(select from pg_class c where c.relnamespace='public'::regnamespace and c.relkind in ('r','p','v','m','f')
      and c.relname<>'spatial_ref_sys' and not exists(select from pg_depend d where d.classid='pg_class'::regclass and d.objid=c.oid and d.deptype='e')
      and (not existing or c.relname not in ('pf_snapshot','pf_live') or not c.relrowsecurity or not c.relforcerowsecurity
        or has_table_privilege('authenticated',c.oid,'select,update,insert,delete,truncate,trigger,references')
        or has_any_column_privilege('authenticated',c.oid,'select,update,insert,references'))) then
    raise exception 'Unexpected public application tables or grants';
  end if;
  if exists(select from pg_proc p where p.pronamespace='public'::regnamespace
      and not exists(select from pg_depend d where d.classid='pg_proc'::regclass and d.objid=p.oid and d.deptype='e')
      and (has_function_privilege('authenticated',p.oid,'execute')
        or (has_function_privilege('anon',p.oid,'execute') and (not existing or p.proname<>'pf_publish')))) then
    raise exception 'Unexpected public routine';
  end if;
  if existing and (
    (select count(*) from pg_class c where c.relnamespace=to_regnamespace('pf_internal')
      and c.relkind='r' and c.relrowsecurity and c.relname in ('engine','sessions','tickets','receipt_files','kontur_device','kontur_read_audit'))<>6
    or (select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relname in ('pf_snapshot','pf_live')
      and c.relkind='r' and c.relrowsecurity and c.relforcerowsecurity)<>2
    or exists(select from pg_policy where polrelid in (to_regclass('public.pf_snapshot'),to_regclass('public.pf_live'))
      and (polroles<>array[(select oid from pg_roles where rolname='anon')] or polname not in ('pf_live_read','pf_read','pf_write')))
    or exists(select from pg_roles r where r.rolname in ('anon','authenticated') and
      (has_schema_privilege(r.oid,to_regnamespace('vault'),'usage')
       or has_schema_privilege(r.oid,to_regnamespace('pf_internal'),'usage')
       or has_schema_privilege(r.oid,to_regnamespace('storage'),'create')))) then
    raise exception 'Owner isolation review no longer matches this host';
  end if;
end;
$isolation$;
