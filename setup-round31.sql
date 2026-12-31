-- Twimali Enterprise, round 31: the group plan (3 seats).
-- Run after setup-round30.sql. Safe to run twice.
--
-- What this adds:
--   * plan_groups and group_members: a group is the host plus up to 2 more people, each with their own login.
--     The host pays for all 3 seats, TWICE the single-plan price for the same period (so a seat costs two thirds of
--     a single plan: KES 1,200 for Kenya, 3,600 a month, 10,800 for 3 months, 39,600 a year).
--     The price follows the host's tier. An empty seat is still paid for until it is filled again.
--   * a company's sign-up fee is two thirds of the single fee for everyone in a group (KES 120 for Kenya).
--   * each person in a group can have 3 companies, and one sub-company under each of them.
--   * a member's plan time follows the host's payments by itself (a trigger), so nothing else had to change.
--   * people in a group never see each other's books. A member only sees how many seats are taken, never who.
--   * my_group(), group_create(), group_invite(email), group_cancel_invite(email), group_remove(user),
--     group_join(), group_decline(), group_leave().
-- Only paying accounts at full price can host or join: free accounts and ladder accounts (quarter, half,
-- three-quarter price) cannot.

-- 1. Tables -------------------------------------------------------------------------------------------

create table if not exists public.plan_groups (
  id         uuid primary key default gen_random_uuid(),
  host_id    uuid not null unique references auth.users on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.plan_groups enable row level security;
revoke all on public.plan_groups from public, anon, authenticated;

create table if not exists public.group_members (
  id         uuid primary key default gen_random_uuid(),
  group_id   uuid not null references public.plan_groups (id) on delete cascade,
  email      text not null check (char_length(email) between 5 and 120),
  user_id    uuid references auth.users on delete cascade,
  state      text not null default 'invited' check (state in ('invited', 'joined')),
  is_host    boolean not null default false,
  invited_at timestamptz not null default now(),
  joined_at  timestamptz,
  check ((state = 'joined') = (user_id is not null))
);
create unique index if not exists group_members_email_idx on public.group_members (lower(email));
create unique index if not exists group_members_user_idx  on public.group_members (user_id) where user_id is not null;
alter table public.group_members enable row level security;
revoke all on public.group_members from public, anon, authenticated;

alter table public.billing_accounts add column if not exists group_id uuid references public.plan_groups (id) on delete set null;

-- 2. Small helpers (server only) -----------------------------------------------------------------------

create or replace function public._in_group(p_user uuid)
returns boolean language sql stable security definer set search_path = public
as $$ select exists (select 1 from public.group_members where user_id = p_user and state = 'joined'); $$;

create or replace function public._hosts_group(p_user uuid)
returns boolean language sql stable security definer set search_path = public
as $$ select exists (select 1 from public.plan_groups where host_id = p_user); $$;

revoke execute on function public._in_group(uuid)    from public, anon, authenticated;
revoke execute on function public._hosts_group(uuid) from public, anon, authenticated;

-- The price. A host pays twice the single price for the plan (3 seats). Everyone in a group pays two thirds
-- of the single company fee. Shillings are whole, dollars keep cents.
create or replace function public._plan_price(p_kind text, p_rate integer, p_user uuid)
returns numeric language plpgsql stable security definer set search_path = public
as $$
declare base numeric; f numeric := 1;
begin
  base := public._tier_price(p_user, p_kind);
  if base is null then return null; end if;
  if p_kind = 'fee' then
    if public._in_group(p_user) then f := 2.0 / 3.0; end if;
  elsif public._hosts_group(p_user) then
    f := 2;
  end if;
  if public._tier_cur(p_user) = 'KES' then return round(base * coalesce(p_rate, 100) / 100.0 * f); end if;
  return round(base * coalesce(p_rate, 100) / 100.0 * f, 2);
end;
$$;
revoke execute on function public._plan_price(text, integer, uuid) from public, anon, authenticated;

-- 3. A member's time follows the host's payments ----------------------------------------------------------

create or replace function public._group_follow()
returns trigger language plpgsql security definer set search_path = public
as $$
declare g uuid;
begin
  select id into g from public.plan_groups where host_id = new.user_id;
  if g is not null then
    update public.billing_accounts
       set service_until = new.service_until, last_paid_at = new.last_paid_at
     where group_id = g and user_id <> new.user_id;
  end if;
  return null;
end;
$$;
revoke execute on function public._group_follow() from public, anon, authenticated;
drop trigger if exists billing_group_follow on public.billing_accounts;
create trigger billing_group_follow after update of service_until, last_paid_at on public.billing_accounts
  for each row when (old.service_until is distinct from new.service_until or old.last_paid_at is distinct from new.last_paid_at)
  execute function public._group_follow();

-- 4. Company limits inside a group --------------------------------------------------------------------------

create or replace function public._group_company_limit()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  if new.created_by is null or coalesce(new.is_practice, false) or not public._in_group(new.created_by) then return new; end if;
  if new.parent_id is null then
    if (select count(*) from public.companies c where c.created_by = new.created_by and c.parent_id is null and not coalesce(c.is_practice, false)) >= 3 then
      raise exception 'A group plan allows 3 companies for each person.';
    end if;
  else
    if exists (select 1 from public.companies c where c.parent_id = new.parent_id) then
      raise exception 'A group plan allows one sub-company for each company.';
    end if;
  end if;
  return new;
end;
$$;
revoke execute on function public._group_company_limit() from public, anon, authenticated;
drop trigger if exists company_group_limit on public.companies;
create trigger company_group_limit before insert on public.companies
  for each row execute function public._group_company_limit();

-- 5. Leaving (shared by leave, remove) --------------------------------------------------------------------

create or replace function public._group_drop(p_user uuid)
returns void language plpgsql security definer set search_path = public
as $$
begin
  delete from public.group_members where user_id = p_user and not is_host;
  update public.billing_accounts
     set group_id = null, service_until = greatest(trial_ends_at, now() - interval '1 second')
   where user_id = p_user and group_id is not null;
end;
$$;
revoke execute on function public._group_drop(uuid) from public, anon, authenticated;

-- 6. What the app asks and does ----------------------------------------------------------------------------------

create or replace function public._my_email()
returns text language sql stable security definer set search_path = public
as $$ select lower(email) from auth.users where id = auth.uid(); $$;
revoke execute on function public._my_email() from public, anon, authenticated;

create or replace function public.my_group()
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  uid uuid := auth.uid(); a public.billing_accounts; g public.plan_groups; me public.group_members; inv public.group_members;
  host_email text; seats jsonb; taken integer; cur text; total numeric; fee numeric; can boolean; why text; owns integer;
begin
  if uid is null then raise exception 'Please sign in first.'; end if;
  a := public._ensure_account(uid);
  cur := public._tier_cur(uid);
  select * into me from public.group_members where user_id = uid and state = 'joined';
  if found then
    select * into g from public.plan_groups where id = me.group_id;
    select lower(u.email) into host_email from auth.users u where u.id = g.host_id;
    select count(*) into taken from public.group_members where group_id = g.id;
    -- the host's own seat price (this is what the group pays), worked out for the host's tier
    total := public._plan_price('month', 100, g.host_id);
    fee := public._plan_price('fee', 100, g.host_id);
    if me.is_host then
      select coalesce(jsonb_agg(jsonb_build_object('email', m.email, 'state', case when m.is_host then 'host' else m.state end,
               'user_id', m.user_id, 'you', (m.user_id = uid)) order by m.is_host desc, m.invited_at), '[]'::jsonb)
        into seats from public.group_members m where m.group_id = g.id;
    else
      seats := '[]'::jsonb;
    end if;
    return jsonb_build_object('in_group', true, 'is_host', me.is_host, 'host_email', host_email, 'seats_total', 3,
      'seats_taken', taken, 'seats', seats, 'currency', public._tier_cur(g.host_id),
      'month_total', total, 'month_seat', case when total is null then null when public._tier_cur(g.host_id) = 'KES' then round(total / 3.0) else round(total / 3.0, 2) end,
      'fee', fee);
  end if;
  select * into inv from public.group_members where lower(email) = public._my_email() and state = 'invited';
  if found then
    select lower(u.email) into host_email from auth.users u join public.plan_groups pg on pg.host_id = u.id where pg.id = inv.group_id;
  end if;
  select count(*) into owns from public.company_members m join public.companies c on c.id = m.company_id
    where m.user_id = uid and m.role = 'owner' and not c.is_practice and c.parent_id is null;
  can := not a.exempt and a.rate_pct = 100 and a.country is not null and public._plan_price('month', 100, uid) is not null;
  why := case when a.exempt then 'Free accounts cannot host a group plan.'
              when a.rate_pct < 100 then 'Accounts on a pilot price cannot host a group plan.'
              when a.country is null then 'Please choose your country first.'
              when public._plan_price('month', 100, uid) is null then 'Pricing for your region is not ready yet.' end;
  return jsonb_build_object('in_group', false, 'can_host', can, 'why_not', why, 'currency', cur, 'seats_total', 3,
    'month_total', public._tier_price(uid, 'month') * 2, 'quarter_total', public._tier_price(uid, 'quarter') * 2, 'year_total', public._tier_price(uid, 'year') * 2,
    'month_seat', case when public._tier_price(uid, 'month') is null then null when cur = 'KES' then round(public._tier_price(uid, 'month') * 2 / 3.0) else round(public._tier_price(uid, 'month') * 2 / 3.0, 2) end,
    'fee', case when public._tier_price(uid, 'fee') is null then null when cur = 'KES' then round(public._tier_price(uid, 'fee') * 2 / 3.0) else round(public._tier_price(uid, 'fee') * 2 / 3.0, 2) end,
    'invite', case when inv.id is null then null else jsonb_build_object('host_email', host_email) end,
    'owns', owns);
end;
$$;
revoke execute on function public.my_group() from public, anon;
grant  execute on function public.my_group() to authenticated;

create or replace function public.group_create()
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare uid uuid := auth.uid(); a public.billing_accounts; g public.plan_groups; em text;
begin
  if uid is null then raise exception 'Please sign in first.'; end if;
  a := public._ensure_account(uid);
  if a.exempt then raise exception 'Free accounts cannot host a group plan.'; end if;
  if a.rate_pct < 100 then raise exception 'Accounts on a pilot price cannot host a group plan.'; end if;
  if a.country is null then raise exception 'Please choose your country first.'; end if;
  if public._plan_price('month', 100, uid) is null then raise exception 'Pricing for your region is not ready yet.'; end if;
  if public._in_group(uid) then raise exception 'You are already in a group plan.'; end if;
  em := public._my_email();
  if exists (select 1 from public.group_members where lower(email) = em) then raise exception 'You have an invitation to a group plan. Answer it first.'; end if;
  insert into public.plan_groups (host_id) values (uid) returning * into g;
  insert into public.group_members (group_id, email, user_id, state, is_host, joined_at) values (g.id, em, uid, 'joined', true, now());
  update public.billing_accounts set group_id = g.id where user_id = uid;
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.group_create() from public, anon;
grant  execute on function public.group_create() to authenticated;

create or replace function public.group_invite(p_email text)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare uid uuid := auth.uid(); g public.plan_groups; em text := lower(btrim(coalesce(p_email, ''))); n integer;
begin
  if uid is null then raise exception 'Please sign in first.'; end if;
  select * into g from public.plan_groups where host_id = uid for update;
  if not found then raise exception 'Only the host of a group plan can invite people.'; end if;
  if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or char_length(em) > 120 then raise exception 'Please type a full email address.'; end if;
  select count(*) into n from public.group_members where group_id = g.id;
  if n >= 3 then raise exception 'All 3 seats are taken or reserved.'; end if;
  if exists (select 1 from public.group_members where lower(email) = em) then
    raise exception 'That email is already in a group plan.';
  end if;
  insert into public.group_members (group_id, email) values (g.id, em);
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.group_invite(text) from public, anon;
grant  execute on function public.group_invite(text) to authenticated;

create or replace function public.group_cancel_invite(p_email text)
returns void
language plpgsql security definer set search_path = public
as $$
declare uid uuid := auth.uid(); g public.plan_groups;
begin
  if uid is null then raise exception 'Please sign in first.'; end if;
  select * into g from public.plan_groups where host_id = uid;
  if not found then raise exception 'Only the host of a group plan can do this.'; end if;
  delete from public.group_members where group_id = g.id and lower(email) = lower(btrim(coalesce(p_email, ''))) and state = 'invited';
end;
$$;
revoke execute on function public.group_cancel_invite(text) from public, anon;
grant  execute on function public.group_cancel_invite(text) to authenticated;

create or replace function public.group_remove(p_user uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare uid uuid := auth.uid(); g public.plan_groups;
begin
  if uid is null then raise exception 'Please sign in first.'; end if;
  select * into g from public.plan_groups where host_id = uid;
  if not found then raise exception 'Only the host of a group plan can do this.'; end if;
  if p_user is null or p_user = uid then raise exception 'You cannot remove the host.'; end if;
  if not exists (select 1 from public.group_members where group_id = g.id and user_id = p_user) then raise exception 'That person is not in your group.'; end if;
  perform public._group_drop(p_user);
end;
$$;
revoke execute on function public.group_remove(uuid) from public, anon;
grant  execute on function public.group_remove(uuid) to authenticated;

create or replace function public.group_join()
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare uid uuid := auth.uid(); a public.billing_accounts; inv public.group_members; h public.billing_accounts; g public.plan_groups; owns integer;
begin
  if uid is null then raise exception 'Please sign in first.'; end if;
  a := public._ensure_account(uid);
  if a.exempt then raise exception 'Free accounts cannot join a group plan.'; end if;
  if a.rate_pct < 100 then raise exception 'Accounts on a pilot price cannot join a group plan.'; end if;
  if public._in_group(uid) then raise exception 'You are already in a group plan.'; end if;
  select * into inv from public.group_members where lower(email) = public._my_email() and state = 'invited' for update;
  if not found then raise exception 'There is no invitation for your email.'; end if;
  select count(*) into owns from public.company_members m join public.companies c on c.id = m.company_id
    where m.user_id = uid and m.role = 'owner' and not c.is_practice and c.parent_id is null;
  if owns > 3 then raise exception 'You own more than 3 companies, so you cannot join a group plan.'; end if;
  select * into g from public.plan_groups where id = inv.group_id;
  select * into h from public.billing_accounts where user_id = g.host_id;
  update public.group_members set user_id = uid, state = 'joined', joined_at = now() where id = inv.id;
  update public.billing_accounts set group_id = g.id, service_until = h.service_until, last_paid_at = h.last_paid_at where user_id = uid;
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.group_join() from public, anon;
grant  execute on function public.group_join() to authenticated;

create or replace function public.group_decline()
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'Please sign in first.'; end if;
  delete from public.group_members where lower(email) = public._my_email() and state = 'invited';
end;
$$;
revoke execute on function public.group_decline() from public, anon;
grant  execute on function public.group_decline() to authenticated;

create or replace function public.group_leave()
returns void
language plpgsql security definer set search_path = public
as $$
declare uid uuid := auth.uid(); me public.group_members;
begin
  if uid is null then raise exception 'Please sign in first.'; end if;
  select * into me from public.group_members where user_id = uid and state = 'joined';
  if not found then raise exception 'You are not in a group plan.'; end if;
  if me.is_host then raise exception 'The host cannot leave. Take the members out first, or stop paying.'; end if;
  perform public._group_drop(uid);
end;
$$;
revoke execute on function public.group_leave() from public, anon;
grant  execute on function public.group_leave() to authenticated;

-- 7. A member does not pay the plan themselves: the host does -------------------------------------------------------

create or replace function public.ps_start(p_user uuid, p_kind text, p_company uuid, p_ref text)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare a public.billing_accounts; amt numeric; cur text; owns boolean; fee public.company_fees; prac boolean;
begin
  if p_user is null or p_ref is null or char_length(p_ref) < 8 then raise exception 'Bad request.'; end if;
  a := public._ensure_account(p_user);
  if a.exempt then raise exception 'Your account is free. There is nothing to pay.'; end if;
  if a.country is null then raise exception 'Please choose your country first.'; end if;
  cur := public._tier_cur(p_user);
  if p_kind in ('month', 'quarter', 'year') then
    if public._in_group(p_user) and not public._hosts_group(p_user) then
      raise exception 'Your plan is paid by the host of your group plan.';
    end if;
    if not exists (select 1 from public.company_members m join public.companies c on c.id = m.company_id
                   where m.user_id = p_user and m.role = 'owner' and not c.is_practice) then
      raise exception 'You do not own a company yet, so there is no plan to pay for.';
    end if;
    amt := public._plan_price(p_kind, a.rate_pct, p_user);
  elsif p_kind = 'fee' then
    select exists (select 1 from public.company_members where company_id = p_company and user_id = p_user and role = 'owner') into owns;
    if not owns then raise exception 'Only an owner can pay a company''s sign-up fee.'; end if;
    select c.is_practice into prac from public.companies c where c.id = p_company;
    if coalesce(prac, true) then raise exception 'Practice is free.'; end if;
    insert into public.company_fees (company_id) values (p_company) on conflict do nothing;
    select * into fee from public.company_fees where company_id = p_company;
    if fee.paid_at is not null then raise exception 'This company''s sign-up fee is already paid.'; end if;
    amt := public._fee_for(a.rate_pct, p_user);
  else
    raise exception 'Bad request.';
  end if;
  if amt is null or amt <= 0 then raise exception 'Pricing for your region is not ready yet.'; end if;
  if p_kind = 'fee' then update public.company_fees set amount = amt, currency = cur where company_id = p_company; end if;
  insert into public.paystack_payments (reference, user_id, kind, company_id, amount, currency, account_country)
    values (p_ref, p_user, p_kind, case when p_kind = 'fee' then p_company end, amt, cur, a.country);
  return jsonb_build_object('amount', amt, 'currency', cur);
end;
$$;
revoke execute on function public.ps_start(uuid, text, uuid, text) from public, anon, authenticated;
grant  execute on function public.ps_start(uuid, text, uuid, text) to service_role;

-- 8. The billing admin list shows who is in a group (adds group and host to each row) ---------------------------

create or replace function public.admin_groups()
returns jsonb
language plpgsql security definer set search_path = public
as $$
begin
  if not public._is_billing_admin() then raise exception 'Not allowed.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('host', (select lower(u.email) from auth.users u where u.id = g.host_id),
             'seats', (select count(*) from public.group_members m where m.group_id = g.id),
             'joined', (select count(*) from public.group_members m where m.group_id = g.id and m.state = 'joined'))
           order by g.created_at) from public.plan_groups g), '[]'::jsonb);
end;
$$;
revoke execute on function public.admin_groups() from public, anon;
grant  execute on function public.admin_groups() to authenticated;

select 'group plan ready' as result;
