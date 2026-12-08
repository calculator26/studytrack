-- =========================================================================
--  SITE APPROVAL — a new account waits for an admin before it can use anything
--  -----------------------------------------------------------------------
--  8 Dec 2026. vetting.sql let anyone in and only held chat back. This puts
--  the whole site behind approval for accounts made from now on:
--
--  * profiles.site_approved. Everyone who is already a member is approved
--    (added with a default of true, then the default becomes false), so this
--    only touches new sign-ups. Only an admin (or the server) can change it.
--  * app_flags.site_gate — the switch. true: unapproved accounts are held at
--    a "waiting for approval" screen. false: everyone gets in, as before.
--      Off: update public.app_flags set val = false where key = 'site_gate';
--      On:  update public.app_flags set val = true  where key = 'site_gate';
--  * kick_check (the pre-request hook kick.sql set up) refuses every request
--    from a held account except the handful the waiting screen needs, so the
--    gate is enforced by the server, not just hidden by the app.
--  * my_site_access() — what the app asks on sign-in to decide which screen
--    to show.
--  * admin_vet: "approve" lets them in AND into chat; "wait" lets them in but
--    keeps them out of chat. admin_vetting() also says whether each account
--    has been let in yet.
--  Realtime is not covered by the pre-request hook; the app never subscribes
--  for a held account, but this is a deterrent there, not a wall.
--  Safe to re-run; re-running does not change the switch.
-- =========================================================================

alter table public.profiles add column if not exists site_approved boolean not null default true;
alter table public.profiles alter column site_approved set default false;

create or replace function public.trg_profiles_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or public.is_admin() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.chat_approved := false;
    new.chat_muted := false;
    new.site_approved := false;
  else
    new.chat_approved := old.chat_approved;
    new.chat_muted := old.chat_muted;
    new.site_approved := old.site_approved;
  end if;
  return new;
end $$;

insert into public.app_flags(key, val) values ('site_gate', true)
  on conflict (key) do nothing;

create or replace function public.site_gate_on()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select val from public.app_flags where key = 'site_gate'), false)
$$;
revoke all on function public.site_gate_on() from public;
grant execute on function public.site_gate_on() to anon, authenticated;

/* What the app asks on sign-in. approved is true for anyone who may use the
   site: let in by an admin, an admin themselves, or everyone while the gate
   is off. */
create or replace function public.my_site_access()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'approved', not public.site_gate_on() or public.is_admin()
                or coalesce((select p.site_approved from public.profiles p where p.id = auth.uid()), false),
    'name', (select p.display_name from public.profiles p where p.id = auth.uid()))
$$;
revoke all on function public.my_site_access() from public, anon;
grant execute on function public.my_site_access() to authenticated;

/* kick.sql's pre-request hook, with the site gate added at the end. */
create or replace function public.kick_check()
returns void
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  claims jsonb := nullif(current_setting('request.jwt.claims', true), '')::jsonb;
  sid text := claims ->> 'session_id';
  sub text := claims ->> 'sub';
begin
  if sid is not null and exists (select 1 from public.kicked_sessions where session_id = sid::uuid) then
    raise sqlstate 'PT401' using message = 'Signed out', detail = 'This session was ended by an admin.';
  end if;
  if sub is not null and public.network_banned(public.request_ip())
     and not exists (select 1 from public.network_exempt e where e.user_id::text = sub) then
    raise sqlstate 'PT403' using message = 'Blocked', detail = 'Study Track is not available from this network.';
  end if;
  /* site_approval.sql: a held account may only ask whether it is in yet */
  if sub is not null and public.site_gate_on()
     and coalesce(current_setting('request.path', true), '') !~ '/rpc/(my_site_access|is_admin|device_ping|note|diag_report)$'
     and not coalesce((select p.site_approved from public.profiles p where p.id = sub::uuid), false)
     and not public.is_admin() then
    raise sqlstate 'PT403' using message = 'Awaiting approval',
      detail = 'An admin needs to approve this account before it can use Study Track.';
  end if;
end $$;
grant execute on function public.kick_check() to anon, authenticated;

/* approve: in, and into chat. wait: in, out of chat. ban: as before. */
create or replace function public.admin_vet(target uuid, decision text)
returns text
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  me   uuid := auth.uid();
  my   text := (select display_name from public.profiles where id = auth.uid());
  nm   text;
  mail text;
begin
  if not public.is_admin() then raise exception 'not an administrator'; end if;
  if target = me then raise exception 'not on yourself'; end if;
  select p.display_name, lower(u.email) into nm, mail
    from auth.users u left join public.profiles p on p.id = u.id where u.id = target;
  if mail is null then return 'gone'; end if;

  if decision = 'approve' then
    update public.profiles set chat_approved = true, site_approved = true where id = target;
    insert into public.admin_notes (user_id, reviewed_at, updated_by, updated_at)
    values (target, now(), me, now())
    on conflict (user_id) do update set reviewed_at = now();
    insert into public.admin_audit (actor_id, actor_name, action, target_user, target_name, summary)
    values (me, my, 'chat.approve', target, nm, 'approved to use the site and chat <' || mail || '>');
    return 'approved';
  elsif decision = 'wait' then
    update public.profiles set site_approved = true where id = target;
    insert into public.admin_notes (user_id, reviewed_at, updated_by, updated_at)
    values (target, now(), me, now())
    on conflict (user_id) do update set reviewed_at = now();
    insert into public.admin_audit (actor_id, actor_name, action, target_user, target_name, summary)
    values (me, my, 'chat.wait', target, nm, 'let into the site, left out of chat <' || mail || '>');
    return 'waiting';
  elsif decision = 'ban' then
    insert into public.admin_audit (actor_id, actor_name, action, target_user, target_name, summary, snapshot)
    values (me, my, 'member.ban', target, nm, 'banned and removed <' || mail || '>',
            (select to_jsonb(n) from public.admin_notes n where n.user_id = target));
    insert into public.banned_emails (email, banned_by, reason)
    values (mail, me, (select note from public.admin_notes where user_id = target))
    on conflict (email) do nothing;
    delete from auth.users where id = target;
    return 'banned';
  end if;
  raise exception 'approve, wait or ban';
end $$;
revoke all on function public.admin_vet(uuid, text) from public, anon;
grant execute on function public.admin_vet(uuid, text) to authenticated;

/* admin_vetting(): add whether each account has been let into the site. */
do $$
declare d text := pg_get_functiondef('public.admin_vetting()'::regprocedure);
begin
  if position('''site_approved''' in d) = 0 then
    execute replace(d, '''note'', n.note,', '''note'', n.note, ''site_approved'', p.site_approved,');
  end if;
end $$;

notify pgrst, 'reload schema';
