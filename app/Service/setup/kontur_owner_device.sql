-- One owner's device authorization. No bank data or private keys.
-- This table is not in an exposed schema. There are no client-granted roles.
create table pf_internal.kontur_device (
  singleton boolean primary key default true check (singleton),
  public_key text not null check (public_key ~ '^04[0-9a-f]{128}$' and length(public_key)=130),
  added_at timestamptz not null default now(),
  revoked_at timestamptz,
  opened bigint not null default 0 check (opened >= 0),
  last_request bigint not null default 0 check (last_request >= 0),
  session_key text check (session_key ~ '^04[0-9a-f]{128}$' and length(session_key)=130),
  seen_at timestamptz,
  preview_opened bigint not null default 0 check (preview_opened >= 0),
  preview_request bigint not null default 0 check (preview_request >= 0),
  preview_key text check (preview_key ~ '^04[0-9a-f]{128}$' and length(preview_key)=130),
  check ((preview_opened=0 and preview_request=0 and preview_key is null) or
         (preview_opened>0 and preview_request>0 and preview_key is not null)),
  check ((opened=0 and last_request=0 and session_key is null) or
         (opened>0 and last_request>0 and session_key is not null))
);
alter table pf_internal.kontur_device enable row level security;
create policy kontur_device_private on pf_internal.kontur_device as restrictive
  for all to public using(false) with check(false);
revoke all on pf_internal.kontur_device from public, anon, authenticated, service_role;
