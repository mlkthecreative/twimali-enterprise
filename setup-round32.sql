-- Twimali Enterprise, round 32: alerts on the phone (push notifications).
-- Run after setup-round31.sql. Safe to run twice.
--
-- What this adds:
--   * push_config: holds the PUBLIC half of your alert key (the VAPID public key). You add it once, below.
--   * push_subs: one row for each phone or laptop that turned alerts on. It holds an address that only
--     the browser's own alert service understands, plus two public keys for that device. No books, no names.
--   * push_sent: remembers which alerts were already sent, so nobody is alerted twice for the same thing.
--   * push_public_key(), save_push_sub(), drop_push_sub(), my_push(): what the app calls (signed-in people only,
--     each person can only touch their own devices).
--   * push_due(), push_done(), push_gone(), push_subs_of(): used only by the alert function with the service key.
--
-- What is alerted: a running cost due in 1 to 3 days, due today, overdue, and a long time overdue;
-- and your plan ending within a week, and ended. Running costs go to owners and managers of that company.
-- Each stage is sent once. Practice companies never alert.

-- 1. Tables -------------------------------------------------------------------------------------------

create table if not exists public.push_config (
  id           integer primary key default 1 check (id = 1),
  vapid_public text not null check (char_length(vapid_public) between 60 and 120)
);
alter table public.push_config enable row level security;
revoke all on public.push_config from public, anon, authenticated;

create table if not exists public.push_subs (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references auth.users on delete cascade,
  endpoint   text not null unique check (endpoint ~ '^https://' and char_length(endpoint) <= 700),
  p256dh     text not null check (char_length(p256dh) between 20 and 200),
  auth       text not null check (char_length(auth) between 8 and 100),
  created_at timestamptz not null default now(),
  last_ok    timestamptz
);
create index if not exists push_subs_user_idx on public.push_subs (user_id);
alter table public.push_subs enable row level security;
revoke all on public.push_subs from public, anon, authenticated;

create table if not exists public.push_sent (
  user_id uuid not null references auth.users on delete cascade,
  key     text not null check (char_length(key) <= 120),
  sent_at timestamptz not null default now(),
  primary key (user_id, key)
);
alter table public.push_sent enable row level security;
revoke all on public.push_sent from public, anon, authenticated;

-- 2. What the app calls -----------------------------------------------------------------------------------

create or replace function public.push_public_key()
returns text
language plpgsql stable security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'Please sign in first.'; end if;
  return (select vapid_public from public.push_config where id = 1);
end;
$$;
revoke execute on function public.push_public_key() from public, anon;
grant  execute on function public.push_public_key() to authenticated;

create or replace function public.save_push_sub(p_endpoint text, p_p256dh text, p_auth text)
returns void
language plpgsql security definer set search_path = public
as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'Please sign in first.'; end if;
  if p_endpoint is null or p_endpoint !~ '^https://' or char_length(p_endpoint) > 700 then raise exception 'That device address is not valid.'; end if;
  if p_p256dh is null or p_auth is null then raise exception 'That device address is not valid.'; end if;
  insert into public.push_subs (user_id, endpoint, p256dh, auth) values (uid, p_endpoint, p_p256dh, p_auth)
    on conflict (endpoint) do update set user_id = excluded.user_id, p256dh = excluded.p256dh, auth = excluded.auth;
  -- at most 5 devices for each person: the oldest go first
  delete from public.push_subs where id in (
    select id from public.push_subs where user_id = uid order by created_at desc offset 5);
end;
$$;
revoke execute on function public.save_push_sub(text, text, text) from public, anon;
grant  execute on function public.save_push_sub(text, text, text) to authenticated;

create or replace function public.drop_push_sub(p_endpoint text)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'Please sign in first.'; end if;
  delete from public.push_subs where user_id = auth.uid() and endpoint = p_endpoint;
end;
$$;
revoke execute on function public.drop_push_sub(text) from public, anon;
grant  execute on function public.drop_push_sub(text) to authenticated;

create or replace function public.my_push()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'Please sign in first.'; end if;
  return jsonb_build_object('configured', exists (select 1 from public.push_config where id = 1),
                            'devices', (select count(*) from public.push_subs where user_id = auth.uid()));
end;
$$;
revoke execute on function public.my_push() from public, anon;
grant  execute on function public.my_push() to authenticated;

-- 3. What the alert function calls (service key only) ---------------------------------------------------------------

create or replace function public.push_subs_of(p_user uuid)
returns jsonb
language sql stable security definer set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object('endpoint', endpoint, 'p256dh', p256dh, 'auth', auth)), '[]'::jsonb)
    from public.push_subs where user_id = p_user;
$$;

create or replace function public.push_gone(p_endpoint text)
returns void language sql security definer set search_path = public
as $$ delete from public.push_subs where endpoint = p_endpoint; $$;

create or replace function public.push_done(p_user uuid, p_key text)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  insert into public.push_sent (user_id, key) values (p_user, p_key) on conflict do nothing;
  update public.push_subs set last_ok = now() where user_id = p_user;
  delete from public.push_sent where sent_at < now() - interval '120 days';
end;
$$;

-- Everything that should be alerted right now and was not yet, with the devices to send it to.
create or replace function public.push_due()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare today date := (now() at time zone 'UTC')::date; out jsonb;
begin
  with items as (
    -- running costs, to owners and managers
    select m.user_id,
           'rc:' || r.id || ':' || st.stage || ':' || r.next_due as key,
           c.name || ': ' || r.name ||
             case when st.d > 1 then ' is due in ' || st.d || ' days'
                  when st.d = 1 then ' is due tomorrow'
                  when st.d = 0 then ' is due today'
                  when st.d = -1 then ' is 1 day overdue'
                  else ' is ' || (-st.d) || ' days overdue' end ||
             ' (' || c.currency || ' ' || trim(to_char(r.amount, 'FM999,999,999,990.00')) || ').' as body,
           'costs|' || c.id as url
      from public.running_costs r
      join public.companies c on c.id = r.company_id and not c.is_practice
      join public.company_members m on m.company_id = c.id and m.role in ('owner', 'manager')
      cross join lateral (select (r.next_due - today) as d) x
      cross join lateral (select x.d as d, case when x.d between 1 and 3 then 'soon' when x.d = 0 then 'today'
                                               when x.d between -6 and -1 then 'late' when x.d between -30 and -7 then 'late7' end as stage) st
     where r.status = 'active' and st.stage is not null
    union all
    -- the plan itself, to people who pay for it
    select a.user_id,
           'bill:' || case when a.service_until < now() then 'ended' else 'soon' end || ':' || (a.service_until at time zone 'UTC')::date as key,
           case when a.service_until < now() then 'Your Twimali Enterprise plan has ended. Your companies are read-only.'
                else 'Your Twimali Enterprise plan ends ' || case when (a.service_until at time zone 'UTC')::date - today <= 0 then 'today.'
                     when (a.service_until at time zone 'UTC')::date - today = 1 then 'tomorrow.'
                     else 'in ' || ((a.service_until at time zone 'UTC')::date - today) || ' days.' end end as body,
           'bill' as url
      from public.billing_accounts a
     where not a.exempt
       and exists (select 1 from public.company_members m join public.companies c on c.id = m.company_id
                    where m.user_id = a.user_id and m.role = 'owner' and not c.is_practice)
       and (not public._in_group(a.user_id) or public._hosts_group(a.user_id))
       and (a.service_until < now() and a.service_until > now() - interval '30 days'
            or a.service_until >= now() and a.service_until <= now() + interval '7 days')
  )
  select coalesce(jsonb_agg(jsonb_build_object('user_id', i.user_id, 'key', i.key, 'title', 'Twimali Enterprise', 'body', i.body, 'url', i.url,
           'subs', public.push_subs_of(i.user_id))), '[]'::jsonb)
    into out
    from items i
   where exists (select 1 from public.push_subs s where s.user_id = i.user_id)
     and not exists (select 1 from public.push_sent p where p.user_id = i.user_id and p.key = i.key);
  return out;
end;
$$;

revoke execute on function public.push_subs_of(uuid)       from public, anon, authenticated;
revoke execute on function public.push_gone(text)          from public, anon, authenticated;
revoke execute on function public.push_done(uuid, text)    from public, anon, authenticated;
revoke execute on function public.push_due()               from public, anon, authenticated;
grant  execute on function public.push_subs_of(uuid)       to service_role;
grant  execute on function public.push_gone(text)          to service_role;
grant  execute on function public.push_done(uuid, text)    to service_role;
grant  execute on function public.push_due()               to service_role;

-- 4. Your alert key (public half) ---------------------------------------------------------------------------------------
-- After you make your key pair (see the setup note), run this ONE line with your PUBLIC key, then you are done here.
-- Never put the private key anywhere in this file.
--
--   insert into public.push_config (id, vapid_public) values (1, 'PASTE-YOUR-PUBLIC-KEY-HERE')
--     on conflict (id) do update set vapid_public = excluded.vapid_public;

select 'alerts ready' as result;
