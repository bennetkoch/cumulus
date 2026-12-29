-- Restrictive deny policies keep these tables closed even if an API grant is added later.
create policy engine_private on pf_internal.engine as restrictive for all to public using(false) with check(false);
create policy sessions_private on pf_internal.sessions as restrictive for all to public using(false) with check(false);
create policy tickets_private on pf_internal.tickets as restrictive for all to public using(false) with check(false);
