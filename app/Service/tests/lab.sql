-- Substitutes Supabase-specific extensions for this isolated in-memory test only.
create role anon;
create role service_role;
create role authenticated;
create schema vault;
create schema extensions;
create schema net;
create schema cron;
create table vault.secrets(id uuid primary key default gen_random_uuid(),name text unique,secret text);
create view vault.decrypted_secrets as select id,name,secret as decrypted_secret from vault.secrets;
create function vault.create_secret(text,text,text) returns uuid language sql as $$
 insert into vault.secrets(name,secret) values($2,$1) returning id
$$;
create function vault.update_secret(uuid,text) returns void language sql as $$
 update vault.secrets set secret=$2 where id=$1
$$;
create function extensions.gen_random_bytes(int) returns bytea language plpgsql as $$
begin
 if $1<>32 then raise exception 'wrong test size';end if;
 return sha256(convert_to(gen_random_uuid()::text,'utf8'));
end
$$;
create table net.queue(id bigint generated always as identity,url text,headers jsonb,body jsonb);
create function net.http_post(url text,headers jsonb,body jsonb,timeout_milliseconds int) returns bigint language sql as $$
 insert into net.queue(url,headers,body) values($1,$2,$3) returning id
$$;
create table cron.jobs(id bigint generated always as identity,name text,schedule text,body text);
create function cron.schedule(text,text,text) returns bigint language sql as $$
 insert into cron.jobs(name,schedule,body) values($1,$2,$3) returning id
$$;
