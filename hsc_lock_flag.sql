-- =========================================================================
--  HSC LOCK FLAG — one switch for the end-of-HSC logging locks
--  -----------------------------------------------------------------------
--  14 Dec 2026. exams_over.sql (no study for a subject after its last paper)
--  and hsc_done_lock.sql (nothing at all after your last paper) were right
--  during the exams. With the HSC over, members want to keep logging, so both
--  now ask one switch first:
--
--  * app_flags.hsc_locks — true: the locks apply, as before. false: logging
--    works like it did during the year. The app reads the same switch on
--    every load, so flipping it needs no deploy.
--      Off: update public.app_flags set val = false where key = 'hsc_locks';
--      On:  update public.app_flags set val = true  where key = 'hsc_locks';
--  * hsc_locks_on() — what the triggers and the app read. A missing flag
--    reads as on, so a half-run migration keeps the old behaviour.
--  The other session rules (overlaps, the daily cap, exam clashes) are not
--  touched. Run after exams_over.sql and hsc_done_lock.sql; re-running either
--  of those drops its trigger's check, so re-run this after them.
--  Safe to re-run; re-running does not change the switch.
-- =========================================================================
insert into public.app_flags(key, val) values ('hsc_locks', false)
  on conflict (key) do nothing;

create or replace function public.hsc_locks_on()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select val from public.app_flags where key = 'hsc_locks'), true)
$$;
revoke all on function public.hsc_locks_on() from public;
grant execute on function public.hsc_locks_on() to anon, authenticated;

/* Both lock triggers return early while the switch is off. */
do $$
declare
  fn text;
  d  text;
begin
  foreach fn in array array['public.trg_sessions_exam_over()', 'public.trg_sessions_hsc_done()'] loop
    d := pg_get_functiondef(fn::regprocedure);
    if position('hsc_locks_on' in d) = 0 then
      d := replace(d, 'if auth.uid() is null then return new; end if;',
        E'if auth.uid() is null then return new; end if;\n  /* hsc_lock_flag.sql: the switch */\n  if not public.hsc_locks_on() then return new; end if;');
      if position('hsc_locks_on' in d) = 0 then
        raise exception '% did not have the expected first line; not patched', fn;
      end if;
      execute d;
    end if;
  end loop;
end $$;

notify pgrst, 'reload schema';
