-- =============================================================================
-- RidexInd — Fix RLS "infinite recursion" bug + correct security policies
-- =============================================================================
--
-- WHY THIS FILE EXISTS
--   The admin panel could not load drivers or bookings, and the
--   approve / reject / suspend buttons did nothing. The cause was a broken
--   Row Level Security (RLS) policy on the "drivers" and "bookings" tables
--   that referenced itself, producing:
--       ERROR 42P17: infinite recursion detected in policy for relation "drivers"
--   Every read/update on those tables failed, so the panel showed nothing.
--
-- THE FIX
--   Replace the recursive policies with clean, non-recursive ones. Admin access
--   is decided from the signed-in user's email in their auth token
--   (auth.jwt() ->> 'email') — this never reads a table, so it cannot recurse.
--
-- HOW TO APPLY (one time, ~2 minutes)
--   1. Open https://supabase.com/dashboard  ->  your RidexInd project
--   2. Left sidebar  ->  "SQL Editor"  ->  "New query"
--   3. Paste this ENTIRE file and click "Run"
--   4. You should see "Success. No rows returned"
--   5. Reload your website / admin panel — drivers and bookings now load,
--      and Approve / Reject / Suspend work on real data.
--
--   SAFE TO RUN: it only changes security rules. It does NOT touch, delete,
--   or add any of your real data.
-- =============================================================================

begin;

-- -----------------------------------------------------------------------------
-- Admin check helper — reads the email from the auth token only (no recursion)
-- -----------------------------------------------------------------------------
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select lower(coalesce(auth.jwt() ->> 'email', '')) = lower('atulsingh93892@gmail.com');
$$;

grant execute on function public.is_admin() to anon, authenticated;

-- Helper to drop every existing policy on a table (clears the broken ones)
create or replace function public._drop_all_policies(tbl text)
returns void
language plpgsql
as $$
declare
  pol record;
begin
  for pol in
    select policyname from pg_policies
    where schemaname = 'public' and tablename = tbl
  loop
    execute format('drop policy if exists %I on public.%I', pol.policyname, tbl);
  end loop;
end;
$$;

-- =============================================================================
-- DRIVERS
--   Statuses used by the app: 'Pending' (new signup), 'Active' (approved),
--   'Suspended', 'Rejected'.
-- =============================================================================
alter table public.drivers enable row level security;
select public._drop_all_policies('drivers');

-- Public can see only APPROVED (Active) drivers — needed for ride matching.
create policy "drivers_public_read_active"
  on public.drivers for select
  using (status = 'Active');

-- A driver can read their own row, in any status.
create policy "drivers_read_own"
  on public.drivers for select
  using (auth.uid() = id);

-- A driver creates their own row on signup (forced Pending by the app).
create policy "drivers_insert_own"
  on public.drivers for insert
  with check (auth.uid() = id);

-- A driver can update their own profile row.
create policy "drivers_update_own"
  on public.drivers for update
  using (auth.uid() = id)
  with check (auth.uid() = id);

-- Admin: full control (read every driver, approve/reject/suspend, delete).
create policy "drivers_admin_all"
  on public.drivers for all
  using (public.is_admin())
  with check (public.is_admin());

-- =============================================================================
-- BOOKINGS
-- =============================================================================
alter table public.bookings enable row level security;
select public._drop_all_policies('bookings');

-- Anyone can create a booking (the public booking form, guest or logged in).
create policy "bookings_insert_public"
  on public.bookings for insert
  with check (true);

-- Read: admin sees all; a rider sees their own; a driver sees rides assigned
-- to them.
create policy "bookings_read_scoped"
  on public.bookings for select
  using (
    public.is_admin()
    or auth.uid() = user_id
    or auth.uid() = driver_id
  );

-- Update: admin (any change); the assigned driver; and assignment of a ride
-- that is not yet assigned (used by the auto-match step right after booking).
create policy "bookings_update_scoped"
  on public.bookings for update
  using (
    public.is_admin()
    or auth.uid() = driver_id
    or driver_id is null
  )
  with check (true);

-- Delete: admin only.
create policy "bookings_admin_delete"
  on public.bookings for delete
  using (public.is_admin());

-- =============================================================================
-- PROFILES  (rider name / phone)
-- =============================================================================
alter table public.profiles enable row level security;
select public._drop_all_policies('profiles');

create policy "profiles_read_own_or_admin"
  on public.profiles for select
  using (auth.uid() = id or public.is_admin());

create policy "profiles_insert_own"
  on public.profiles for insert
  with check (auth.uid() = id);

create policy "profiles_update_own"
  on public.profiles for update
  using (auth.uid() = id)
  with check (auth.uid() = id);

-- =============================================================================
-- CONTACT_MESSAGES  (contact form)
--   The old policy referenced auth.users and caused "permission denied for
--   table users". This version does not reference auth.users.
-- =============================================================================
alter table public.contact_messages enable row level security;
select public._drop_all_policies('contact_messages');

-- Anyone can submit a contact message.
create policy "contact_insert_public"
  on public.contact_messages for insert
  with check (true);

-- Only the admin can read / delete messages.
create policy "contact_admin_read"
  on public.contact_messages for select
  using (public.is_admin());

create policy "contact_admin_delete"
  on public.contact_messages for delete
  using (public.is_admin());

-- -----------------------------------------------------------------------------
-- Clean up the temporary helper
-- -----------------------------------------------------------------------------
drop function if exists public._drop_all_policies(text);

commit;

-- =============================================================================
-- DONE. Quick check (optional): run the lines below one at a time.
--   select public.is_admin();                  -- true only when you are signed in as admin
--   select count(*) from public.drivers;       -- should no longer error
--   select count(*) from public.bookings;      -- should no longer error
-- =============================================================================
