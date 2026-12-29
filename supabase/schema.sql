-- FARDIN PLAYER backend schema for Supabase (Postgres + Auth + RLS).
-- Run this once in the Supabase dashboard: SQL Editor -> New query -> Run.
-- Secure sign-in uses Supabase Auth (email + password); payment approval runs
-- on the server through the security-definer functions below.

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null default '',
  is_admin boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.payment_requests (
  id bigserial primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  user_name text not null default '',
  amount int not null default 200,
  note text not null default '',
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz
);

create table if not exists public.access (
  user_id uuid primary key references auth.users(id) on delete cascade,
  expires_at timestamptz not null
);

alter table public.profiles enable row level security;
alter table public.payment_requests enable row level security;
alter table public.access enable row level security;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.profiles p where p.id = auth.uid() and p.is_admin);
$$;

create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, name)
  values (new.id, coalesce(nullif(new.raw_user_meta_data->>'name', ''), split_part(coalesce(new.email, ''), '@', 1)))
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

drop policy if exists "profiles_read" on public.profiles;
create policy "profiles_read" on public.profiles
  for select using (id = auth.uid() or public.is_admin());

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own" on public.profiles
  for update using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists "requests_read" on public.payment_requests;
create policy "requests_read" on public.payment_requests
  for select using (user_id = auth.uid() or public.is_admin());

drop policy if exists "requests_insert_own" on public.payment_requests;
create policy "requests_insert_own" on public.payment_requests
  for insert with check (user_id = auth.uid() and status = 'pending');

drop policy if exists "access_read" on public.access;
create policy "access_read" on public.access
  for select using (user_id = auth.uid() or public.is_admin());

create or replace function public.submit_payment_request(user_name text) returns public.payment_requests
language plpgsql security definer set search_path = public as $$
declare
  existing public.payment_requests;
  created public.payment_requests;
begin
  if auth.uid() is null then
    raise exception 'not authenticated';
  end if;
  select * into existing from public.payment_requests
    where user_id = auth.uid() and status = 'pending'
    order by created_at desc limit 1;
  if found then
    return existing;
  end if;
  insert into public.payment_requests (user_id, user_name, amount, note)
  values (auth.uid(), coalesce(user_name, ''), 200, '')
  returning * into created;
  return created;
end;
$$;

create or replace function public.approve_payment_request(req_id bigint) returns void
language plpgsql security definer set search_path = public as $$
declare
  owner uuid;
begin
  if not public.is_admin() then
    raise exception 'admin only';
  end if;
  update public.payment_requests
    set status = 'approved', reviewed_at = now()
    where id = req_id and status = 'pending'
    returning user_id into owner;
  if owner is null then
    raise exception 'request not found or already reviewed';
  end if;
  insert into public.access (user_id, expires_at)
    values (owner, now() + interval '30 days')
  on conflict (user_id) do update
    set expires_at = greatest(public.access.expires_at, now()) + interval '30 days';
end;
$$;

create or replace function public.reject_payment_request(req_id bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'admin only';
  end if;
  update public.payment_requests
    set status = 'rejected', reviewed_at = now()
    where id = req_id and status = 'pending';
  if not found then
    raise exception 'request not found or already reviewed';
  end if;
end;
$$;

create or replace function public.admin_grant_month(target uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'admin only';
  end if;
  insert into public.access (user_id, expires_at)
    values (target, now() + interval '30 days')
  on conflict (user_id) do update
    set expires_at = greatest(public.access.expires_at, now()) + interval '30 days';
end;
$$;

create or replace function public.admin_revoke_access(target uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'admin only';
  end if;
  delete from public.access where user_id = target;
end;
$$;

create or replace function public.admin_delete_user(target uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'admin only';
  end if;
  if target = auth.uid() then
    raise exception 'cannot delete yourself';
  end if;
  delete from public.profiles where id = target;
end;
$$;

grant execute on function public.submit_payment_request(text) to authenticated;
grant execute on function public.approve_payment_request(bigint) to authenticated;
grant execute on function public.reject_payment_request(bigint) to authenticated;
grant execute on function public.admin_grant_month(uuid) to authenticated;
grant execute on function public.admin_revoke_access(uuid) to authenticated;
grant execute on function public.admin_delete_user(uuid) to authenticated;

-- Make an account the admin (run once with the admin's email):
-- update public.profiles set is_admin = true
--   where id = (select id from auth.users where email = 'admin@example.com');
