-- Cumulus dedicated host, before opening the writer or accepting clients.
-- Generate with operator/review.mjs. Use a fresh, trusted read-only session
-- with search_path=pg_catalog,pg_temp. Never apply this template as a migration.
-- Output contains only a decision and fixed category names. Any error is HOLD.
with baseline as (
/* BASELINE */
), host as (
  select to_regnamespace('public') as pub,
         to_regnamespace('auth') as auth_ns,
         to_regnamespace('storage') as storage_ns,
         to_regnamespace('cumulus_private') as internal,
         to_regclass('public.cumulus_workspaces') as workspace,
         to_regclass('cumulus_private.members') as members,
         to_regclass('cumulus_private.entitlements') as entitlements,
         to_regclass('cumulus_private.installation') as installation,
         to_regclass('auth.users') as users,
         to_regrole('cumulus_receipt_writer') as writer
), client as (
  select * from pg_roles where rolname in ('anon','authenticated','cumulus_receipt_writer')
), protected_ns as (
  select n.oid from pg_namespace n
    where n.nspname in ('public','cumulus_private','auth','storage','vault','pf_internal','realtime')
), app_tables as (
  select c.* from host h, pg_class c
    where c.oid in (h.workspace,h.members,h.entitlements,h.installation)
), app_code as (
  select p.* from host h, pg_proc p
    where p.pronamespace=h.internal
       or (p.pronamespace=h.pub and p.proname like 'cumulus\_%')
), grants as (
  -- Include column grants. Owner rights are implicit. verify.sql separately
  -- checks the effective rights of the project roles for each object.
  select n.nspowner as owner, n.nspacl as acl from host h, pg_namespace n where n.oid=h.internal
  union all select relowner,relacl from app_tables
  union all select c.relowner,a.attacl from app_tables c join pg_attribute a on a.attrelid=c.oid
    where a.attnum>0 and not a.attisdropped
  union all select proowner,proacl from app_code
), target_keys as (
  select * from (values
    ('cumulus_private.members','owner_id','auth.users','id'),
    ('public.cumulus_workspaces','owner_id','cumulus_private.members','owner_id'),
    ('cumulus_private.entitlements','store_token','cumulus_private.members','store_token')
  ) k(src,field,dst,parent_field)
), cascades as (
  select k.src,con.oid from target_keys k
  join pg_constraint con on con.conrelid=to_regclass(k.src) and con.confrelid=to_regclass(k.dst)
  join pg_attribute a on a.attrelid=con.conrelid and a.attname=k.field
  join pg_attribute b on b.attrelid=con.confrelid and b.attname=k.parent_field
  where con.contype='f' and con.confdeltype='c' and con.confupdtype='a'
    and con.convalidated and not con.condeferrable and con.conkey=array[a.attnum]
    and con.confkey=array[b.attnum] and not (a.attisdropped or b.attisdropped)
    and (select count(*) from pg_trigger t where t.tgconstraint=con.oid
      and t.tgisinternal and t.tgenabled='O')=4
), column_map as (
  select a.attrelid,
    string_agg(a.attname || ':' || format_type(a.atttypid,a.atttypmod),',' order by a.attnum) as definition,
    bool_and(a.attnotnull and a.attgenerated='' and a.attidentity='') as required
  from pg_attribute a join app_tables c on c.oid=a.attrelid
  where a.attnum>0 and not a.attisdropped group by a.attrelid
), primary_keys as (
  select con.conrelid from host h, pg_constraint con
  join pg_attribute a on a.attrelid=con.conrelid and con.conkey=array[a.attnum]
  where con.contype='p' and con.convalidated and not con.condeferrable and not a.attisdropped and
    ((con.conrelid in (h.members,h.workspace) and a.attname='owner_id')
      or (con.conrelid=h.entitlements and a.attname='purchase_hash')
      or (con.conrelid=h.installation and a.attname='id'))
), findings as (
  select 'read_only' as category where current_setting('transaction_read_only')<>'on'
  union all select 'catalog_path' where current_setting('search_path') not in
    ('pg_catalog, pg_temp','pg_catalog,pg_temp')
  union all select 'baseline' where (select cumulus_check from baseline) is distinct from /* EXPECTED */
  union all select 'owner_service' where to_regnamespace('pf_internal') is not null
    or to_regclass('public.pf_snapshot') is not null or to_regclass('public.pf_live') is not null
  union all select 'other_schema' where exists(
    select from pg_namespace n where n.nspname not like 'pg\_%'
      and n.nspname not in ('information_schema','public','cumulus_private','auth','storage',
        'extensions','graphql','graphql_public','realtime','_realtime','vault','supabase_functions',
        'supabase_migrations','pgsodium','pgsodium_masks','pgbouncer','net','cron'))
  union all select 'other_relation' from host h where exists(
    select from pg_class c where c.relnamespace in (h.pub,h.internal)
      and c.relkind in ('r','p','v','m','S','f') and c.oid not in (select oid from app_tables)
      and not (c.relnamespace=h.pub and exists(
        select from pg_depend d where d.classid='pg_class'::regclass
          and d.objid=c.oid and d.deptype='e')))
  union all select 'other_routine' from host h where exists(
    select from pg_proc p where p.pronamespace=h.pub and p.oid not in (select oid from app_code)
      and not exists(select from pg_depend d where d.classid='pg_proc'::regclass
        and d.objid=p.oid and d.deptype='e'))
  union all select 'ownership' from host h join pg_namespace n on n.oid=h.internal where
    exists(select from app_tables a where a.relowner<>n.nspowner)
    or exists(select from app_code p where p.proowner<>n.nspowner)
    or exists(select from client c where pg_has_role(c.oid,n.nspowner,'member'))
  union all select 'table_shape' where (select count(*) from app_tables)<>4
    or exists(select from app_tables t, host h where t.relkind<>'r' or t.relispartition
      or t.relpersistence<>'p' or not t.relrowsecurity or t.relforcerowsecurity<>(t.oid=h.workspace))
    or exists(select from pg_inherits i where i.inhrelid in (select oid from app_tables)
      or i.inhparent in (select oid from app_tables))
  union all select 'columns_or_key' from host h where (select count(*) from primary_keys)<>4
    or (select count(*) from column_map)<>4 or exists(
      select from column_map c where not c.required or c.definition is distinct from
        case c.attrelid
          when h.workspace then 'owner_id:uuid,workspace_id:uuid,revision:bigint,edit_id:uuid,sealed:text,updated_at:timestamp with time zone'
          when h.members then 'owner_id:uuid,store_token:uuid,joined_at:timestamp with time zone'
          when h.installation then 'id:boolean,mode:text,accepting_members:boolean,store_environment:text,installed_at:timestamp with time zone'
          when h.entitlements then 'purchase_hash:text,store_token:uuid,purchased_at:timestamp with time zone,valid_until:timestamp with time zone,signed_at:timestamp with time zone,revoked:boolean,environment:text'
        end)
  union all select 'routine_settings' where exists(
    select from app_code p where p.proretset or p.proleakproof or p.proisstrict or p.proparallel<>'u'
      or p.provolatile<>case when p.proname in ('identity','access','status','cumulus_status')
        then 's'::"char" else 'v'::"char" end
      or p.pronargdefaults<>case when p.proname='identity' then 1 else 0 end
      or (p.proname='identity' and pg_get_expr(p.proargdefaults,0) is distinct from 'false')
      or (p.proname in ('cumulus_close_account','close_account') and
        p.proargnames is distinct from array['confirmation']))
  union all select 'delete_cascade' where (select count(distinct src) from cascades)<>3
    or (select count(*) from pg_constraint c where c.contype='f' and
       (c.conrelid in (select oid from app_tables) or c.confrelid in (select oid from app_tables)))<>3
  union all select 'rewrite_or_trigger' from host h where
    exists(select from pg_rewrite r where r.ev_class in (select oid from app_tables))
    or exists(select from pg_trigger t where not t.tgisinternal
      and t.tgrelid in (h.members,h.installation,h.entitlements,h.users,
        to_regclass('auth.sessions'),to_regclass('auth.mfa_factors')))
  union all select 'publication' where exists(select from pg_publication where puballtables)
    or exists(select from pg_publication_namespace where pnnspid in (select oid from protected_ns))
    or exists(select from pg_publication_rel r join pg_class t on t.oid=r.prrelid
      where t.relnamespace in (select oid from protected_ns))
  union all select 'storage_policy' from host h where exists(
    select from pg_policy p join pg_class c on c.oid=p.polrelid where c.relnamespace=h.storage_ns)
  union all select 'storage_access' from host h where exists(
    select from pg_class t, client r where t.relnamespace=h.storage_ns and t.relkind in ('r','p','v','m','f')
      and (has_table_privilege(r.oid,t.oid,'truncate,trigger') or (not t.relrowsecurity and
        (has_any_column_privilege(r.oid,t.oid,'select,insert,update,references')
          or has_table_privilege(r.oid,t.oid,'delete')))))
  union all select 'auth_access' from host h where exists(
    select from pg_class t, client r where t.relnamespace=h.auth_ns and t.relkind in ('r','p','v','m','f')
      and (has_any_column_privilege(r.oid,t.oid,'select,insert,update,references')
        or has_table_privilege(r.oid,t.oid,'delete,truncate,trigger')))
  union all select 'client_role' where exists(select from client r where
    r.rolcanlogin or r.rolsuper or r.rolbypassrls or r.rolcreaterole or r.rolcreatedb or r.rolreplication
    or has_database_privilege(r.oid,current_database(),'create')
    or exists(select from pg_auth_members m where m.member=r.oid)
    or exists(select from protected_ns n where has_schema_privilege(r.oid,n.oid,'create')))
  union all select 'role_membership' where exists(
    select from pg_auth_members m join client r on r.oid=m.roleid
    join pg_roles member_role on member_role.oid=m.member
    where member_role.rolname not in ('authenticator','postgres','supabase_admin'))
  union all select 'delegation' where exists(
    select from grants g cross join lateral aclexplode(g.acl) a where a.grantee<>g.owner
      and (a.is_grantable or a.privilege_type='MAINTAIN' or a.grantee not in (select oid from client)))
  union all select 'writer_lock' from host h join pg_roles r on r.oid=h.writer
    where r.rolcanlogin or r.rolconnlimit<>4 or exists(
      select from pg_auth_members m where m.roleid=h.writer)
)
select case when count(*)=0 then 'CATALOG_MATCH' else 'HOLD' end as decision,
  coalesce(array_agg(category order by category),array[]::text[]) as findings
from findings;
