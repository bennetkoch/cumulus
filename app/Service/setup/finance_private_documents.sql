-- Owner receipts use separate authenticated ciphertext. Nothing in the
-- exposed schema, no file URLs, object names, content types or amounts.
create table pf_internal.receipt_files (
  file_id uuid primary key,
  sealed text not null check (
    left(sealed,4)='UEZM' and octet_length(sealed) between 44 and 3932160
    and octet_length(sealed)%4=0
  )
);
alter table pf_internal.receipt_files enable row level security;
create policy receipts_private on pf_internal.receipt_files as restrictive for all to public using(false) with check(false);
revoke all on pf_internal.receipt_files from public, anon, authenticated, service_role;

