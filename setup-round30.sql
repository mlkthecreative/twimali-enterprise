-- Twimali Enterprise, round 30: prices by region (tiers). Run after round 29. Safe to run twice.
--
-- What this adds:
--   * price_tiers: one row per price list (Tier 1 to 4, and Tier 3 for Kenya in shillings). Each has a
--     currency and a monthly, 3-month and yearly price and the once-only company fee. A price left empty
--     means "not set yet". Only the billing admin (you) can change them.
--   * countries: 218 economies from the World Bank income groups (FY2027) and "Another country", each
--     pointing at a tier. Countries not on the list use Tier 1. Only you can move a country.
--   * billing_accounts.country: chosen once, locked. Only you can change it (admin_set_user_country).
--     Accounts that exist today are set to Kenya, once, the first time this file runs.
--   * Prices are worked out on the server from that country (and the ladder rate on top). The app only
--     shows them, and the payment function takes the amount and currency from the database.
--   * Each payment records the currency charged, the account's country at the time and the card's country
--     (from Paystack, after the charge). Nothing warns anybody. admin_payment_countries() lists them for you.
--   * Where a region has no price yet, the person sees "Pricing for your region is not ready yet", the free
--     time still applies, and the company sign-up fee is not asked for until a price is set.

-- 1. Tables ------------------------------------------------------------------------------------

create table if not exists public.price_tiers (
  code          text primary key,
  sort          integer not null default 0,
  label         text not null,
  currency      text not null check (currency in ('KES', 'USD')),
  price_month   numeric(12,2) check (price_month   is null or price_month   >= 0),
  price_quarter numeric(12,2) check (price_quarter is null or price_quarter >= 0),
  price_year    numeric(12,2) check (price_year    is null or price_year    >= 0),
  price_fee     numeric(12,2) check (price_fee     is null or price_fee     >= 0)
);
alter table public.price_tiers enable row level security;
revoke all on public.price_tiers from public, anon, authenticated;

create table if not exists public.countries (
  code      text primary key,
  name      text not null unique,
  tier_code text not null references public.price_tiers (code)
);
alter table public.countries enable row level security;
revoke all on public.countries from public, anon, authenticated;

insert into public.price_tiers (code, sort, label, currency, price_month, price_quarter, price_year, price_fee) values
  ('T1',   10, 'Tier 1 · High income',          'USD', 30,   null,  null,  3),
  ('T2',   20, 'Tier 2 · Upper-middle income',  'USD', 27,   null,  null,  2.70),
  ('T3',   30, 'Tier 3 · Lower-middle income',  'USD', null, null,  null,  null),
  ('T3KE', 35, 'Tier 3 · Kenya',                'KES', 1800, 5400,  19800, 180),
  ('T4',   40, 'Tier 4 · Low income',           'USD', 9,    null,  null,  0.90)
on conflict (code) do nothing;

insert into public.countries (code, name, tier_code) values
  ('AS', 'American Samoa', 'T1'),
  ('AD', 'Andorra', 'T1'),
  ('AG', 'Antigua and Barbuda', 'T1'),
  ('AW', 'Aruba', 'T1'),
  ('AU', 'Australia', 'T1'),
  ('AT', 'Austria', 'T1'),
  ('BS', 'Bahamas', 'T1'),
  ('BH', 'Bahrain', 'T1'),
  ('BB', 'Barbados', 'T1'),
  ('BE', 'Belgium', 'T1'),
  ('BM', 'Bermuda', 'T1'),
  ('VG', 'British Virgin Islands', 'T1'),
  ('BN', 'Brunei', 'T1'),
  ('BG', 'Bulgaria', 'T1'),
  ('CA', 'Canada', 'T1'),
  ('KY', 'Cayman Islands', 'T1'),
  ('CHI', 'Channel Islands', 'T1'),
  ('CL', 'Chile', 'T1'),
  ('CR', 'Costa Rica', 'T1'),
  ('HR', 'Croatia', 'T1'),
  ('CW', 'Curaçao', 'T1'),
  ('CY', 'Cyprus', 'T1'),
  ('CZ', 'Czechia', 'T1'),
  ('DK', 'Denmark', 'T1'),
  ('EE', 'Estonia', 'T1'),
  ('FO', 'Faroe Islands', 'T1'),
  ('FI', 'Finland', 'T1'),
  ('FR', 'France', 'T1'),
  ('PF', 'French Polynesia', 'T1'),
  ('DE', 'Germany', 'T1'),
  ('GI', 'Gibraltar', 'T1'),
  ('GR', 'Greece', 'T1'),
  ('GL', 'Greenland', 'T1'),
  ('GU', 'Guam', 'T1'),
  ('GY', 'Guyana', 'T1'),
  ('HK', 'Hong Kong', 'T1'),
  ('HU', 'Hungary', 'T1'),
  ('IS', 'Iceland', 'T1'),
  ('IE', 'Ireland', 'T1'),
  ('IM', 'Isle of Man', 'T1'),
  ('IL', 'Israel', 'T1'),
  ('IT', 'Italy', 'T1'),
  ('JP', 'Japan', 'T1'),
  ('KR', 'South Korea', 'T1'),
  ('KW', 'Kuwait', 'T1'),
  ('LV', 'Latvia', 'T1'),
  ('LI', 'Liechtenstein', 'T1'),
  ('LT', 'Lithuania', 'T1'),
  ('LU', 'Luxembourg', 'T1'),
  ('MO', 'Macao', 'T1'),
  ('MT', 'Malta', 'T1'),
  ('MC', 'Monaco', 'T1'),
  ('NR', 'Nauru', 'T1'),
  ('NL', 'Netherlands', 'T1'),
  ('NC', 'New Caledonia', 'T1'),
  ('NZ', 'New Zealand', 'T1'),
  ('MP', 'Northern Mariana Islands', 'T1'),
  ('NO', 'Norway', 'T1'),
  ('OM', 'Oman', 'T1'),
  ('PW', 'Palau', 'T1'),
  ('PA', 'Panama', 'T1'),
  ('PL', 'Poland', 'T1'),
  ('PT', 'Portugal', 'T1'),
  ('PR', 'Puerto Rico', 'T1'),
  ('QA', 'Qatar', 'T1'),
  ('RO', 'Romania', 'T1'),
  ('RU', 'Russia', 'T1'),
  ('SM', 'San Marino', 'T1'),
  ('SA', 'Saudi Arabia', 'T1'),
  ('SC', 'Seychelles', 'T1'),
  ('SG', 'Singapore', 'T1'),
  ('SX', 'Sint Maarten', 'T1'),
  ('SK', 'Slovakia', 'T1'),
  ('SI', 'Slovenia', 'T1'),
  ('ES', 'Spain', 'T1'),
  ('KN', 'St. Kitts and Nevis', 'T1'),
  ('MF', 'St. Martin', 'T1'),
  ('SE', 'Sweden', 'T1'),
  ('CH', 'Switzerland', 'T1'),
  ('TW', 'Taiwan', 'T1'),
  ('TT', 'Trinidad and Tobago', 'T1'),
  ('TC', 'Turks and Caicos Islands', 'T1'),
  ('AE', 'United Arab Emirates', 'T1'),
  ('GB', 'United Kingdom', 'T1'),
  ('US', 'United States', 'T1'),
  ('UY', 'Uruguay', 'T1'),
  ('VI', 'US Virgin Islands', 'T1'),
  ('AL', 'Albania', 'T2'),
  ('DZ', 'Algeria', 'T2'),
  ('AR', 'Argentina', 'T2'),
  ('AM', 'Armenia', 'T2'),
  ('AZ', 'Azerbaijan', 'T2'),
  ('BY', 'Belarus', 'T2'),
  ('BZ', 'Belize', 'T2'),
  ('BA', 'Bosnia and Herzegovina', 'T2'),
  ('BW', 'Botswana', 'T2'),
  ('BR', 'Brazil', 'T2'),
  ('CV', 'Cabo Verde', 'T2'),
  ('CN', 'China', 'T2'),
  ('CO', 'Colombia', 'T2'),
  ('CU', 'Cuba', 'T2'),
  ('DM', 'Dominica', 'T2'),
  ('DO', 'Dominican Republic', 'T2'),
  ('EC', 'Ecuador', 'T2'),
  ('SV', 'El Salvador', 'T2'),
  ('GQ', 'Equatorial Guinea', 'T2'),
  ('FJ', 'Fiji', 'T2'),
  ('GA', 'Gabon', 'T2'),
  ('GE', 'Georgia', 'T2'),
  ('GD', 'Grenada', 'T2'),
  ('GT', 'Guatemala', 'T2'),
  ('ID', 'Indonesia', 'T2'),
  ('IR', 'Iran', 'T2'),
  ('IQ', 'Iraq', 'T2'),
  ('JM', 'Jamaica', 'T2'),
  ('JO', 'Jordan', 'T2'),
  ('KZ', 'Kazakhstan', 'T2'),
  ('XK', 'Kosovo', 'T2'),
  ('LY', 'Libya', 'T2'),
  ('MY', 'Malaysia', 'T2'),
  ('MV', 'Maldives', 'T2'),
  ('MH', 'Marshall Islands', 'T2'),
  ('MU', 'Mauritius', 'T2'),
  ('MX', 'Mexico', 'T2'),
  ('FM', 'Micronesia', 'T2'),
  ('MD', 'Moldova', 'T2'),
  ('MN', 'Mongolia', 'T2'),
  ('ME', 'Montenegro', 'T2'),
  ('MK', 'North Macedonia', 'T2'),
  ('PY', 'Paraguay', 'T2'),
  ('PE', 'Peru', 'T2'),
  ('PH', 'Philippines', 'T2'),
  ('WS', 'Samoa', 'T2'),
  ('RS', 'Serbia', 'T2'),
  ('ZA', 'South Africa', 'T2'),
  ('LK', 'Sri Lanka', 'T2'),
  ('LC', 'St. Lucia', 'T2'),
  ('VC', 'St. Vincent and the Grenadines', 'T2'),
  ('SR', 'Suriname', 'T2'),
  ('TH', 'Thailand', 'T2'),
  ('TO', 'Tonga', 'T2'),
  ('TR', 'Türkiye', 'T2'),
  ('TM', 'Turkmenistan', 'T2'),
  ('TV', 'Tuvalu', 'T2'),
  ('UA', 'Ukraine', 'T2'),
  ('VN', 'Vietnam', 'T2'),
  ('AO', 'Angola', 'T3'),
  ('BD', 'Bangladesh', 'T3'),
  ('BJ', 'Benin', 'T3'),
  ('BT', 'Bhutan', 'T3'),
  ('BO', 'Bolivia', 'T3'),
  ('KH', 'Cambodia', 'T3'),
  ('CM', 'Cameroon', 'T3'),
  ('KM', 'Comoros', 'T3'),
  ('CG', 'Congo (Republic)', 'T3'),
  ('CI', 'Côte d''Ivoire', 'T3'),
  ('DJ', 'Djibouti', 'T3'),
  ('EG', 'Egypt', 'T3'),
  ('SZ', 'Eswatini', 'T3'),
  ('GH', 'Ghana', 'T3'),
  ('GN', 'Guinea', 'T3'),
  ('HT', 'Haiti', 'T3'),
  ('HN', 'Honduras', 'T3'),
  ('IN', 'India', 'T3'),
  ('KE', 'Kenya', 'T3KE'),
  ('KI', 'Kiribati', 'T3'),
  ('KG', 'Kyrgyzstan', 'T3'),
  ('LA', 'Laos', 'T3'),
  ('LB', 'Lebanon', 'T3'),
  ('LS', 'Lesotho', 'T3'),
  ('MR', 'Mauritania', 'T3'),
  ('MA', 'Morocco', 'T3'),
  ('MM', 'Myanmar', 'T3'),
  ('NA', 'Namibia', 'T3'),
  ('NP', 'Nepal', 'T3'),
  ('NI', 'Nicaragua', 'T3'),
  ('NG', 'Nigeria', 'T3'),
  ('PK', 'Pakistan', 'T3'),
  ('PG', 'Papua New Guinea', 'T3'),
  ('ST', 'São Tomé and Príncipe', 'T3'),
  ('SN', 'Senegal', 'T3'),
  ('SB', 'Solomon Islands', 'T3'),
  ('TJ', 'Tajikistan', 'T3'),
  ('TZ', 'Tanzania', 'T3'),
  ('TL', 'Timor-Leste', 'T3'),
  ('TG', 'Togo', 'T3'),
  ('TN', 'Tunisia', 'T3'),
  ('UZ', 'Uzbekistan', 'T3'),
  ('VU', 'Vanuatu', 'T3'),
  ('VE', 'Venezuela', 'T3'),
  ('PS', 'West Bank and Gaza', 'T3'),
  ('ZM', 'Zambia', 'T3'),
  ('ZW', 'Zimbabwe', 'T3'),
  ('AF', 'Afghanistan', 'T4'),
  ('BF', 'Burkina Faso', 'T4'),
  ('BI', 'Burundi', 'T4'),
  ('CF', 'Central African Republic', 'T4'),
  ('TD', 'Chad', 'T4'),
  ('CD', 'Congo (Democratic Republic)', 'T4'),
  ('ER', 'Eritrea', 'T4'),
  ('ET', 'Ethiopia', 'T4'),
  ('GM', 'Gambia', 'T4'),
  ('GW', 'Guinea-Bissau', 'T4'),
  ('KP', 'North Korea', 'T4'),
  ('LR', 'Liberia', 'T4'),
  ('MG', 'Madagascar', 'T4'),
  ('MW', 'Malawi', 'T4'),
  ('ML', 'Mali', 'T4'),
  ('MZ', 'Mozambique', 'T4'),
  ('NE', 'Niger', 'T4'),
  ('RW', 'Rwanda', 'T4'),
  ('SL', 'Sierra Leone', 'T4'),
  ('SO', 'Somalia', 'T4'),
  ('SS', 'South Sudan', 'T4'),
  ('SD', 'Sudan', 'T4'),
  ('SY', 'Syria', 'T4'),
  ('UG', 'Uganda', 'T4'),
  ('YE', 'Yemen', 'T4'),
  ('ZZ', 'Another country or territory', 'T1')
on conflict (code) do nothing;

-- 2. Columns -----------------------------------------------------------------------------------

do $$
begin
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'billing_accounts' and column_name = 'country') then
    alter table public.billing_accounts add column country text references public.countries (code);
    update public.billing_accounts set country = 'KE';   -- the accounts that exist now, once
  end if;
end $$;

alter table public.company_fees      add column if not exists currency        text not null default 'KES';
alter table public.paystack_payments add column if not exists card_country    text;
alter table public.paystack_payments add column if not exists account_country text;
alter table public.billing_payments  add column if not exists currency        text not null default 'KES';
alter table public.billing_payments  add column if not exists card_country    text;
alter table public.billing_payments  add column if not exists account_country text;
alter table public.paystack_payments drop constraint if exists paystack_payments_currency_check;
alter table public.paystack_payments add constraint paystack_payments_currency_check check (currency in ('KES', 'USD'));

-- 3. Price helpers (server only) -----------------------------------------------------------------

-- one price of the tier this account's country belongs to; null when the country or the price is not set
create or replace function public._tier_price(p_user uuid, p_kind text)
returns numeric language sql stable security definer set search_path = public
as $$
  select case p_kind when 'month' then t.price_month when 'quarter' then t.price_quarter
                     when 'year' then t.price_year when 'fee' then t.price_fee end
    from public.billing_accounts a
    join public.countries c on c.code = a.country
    join public.price_tiers t on t.code = c.tier_code
   where a.user_id = p_user;
$$;

create or replace function public._tier_cur(p_user uuid)
returns text language sql stable security definer set search_path = public
as $$
  select coalesce((select t.currency from public.billing_accounts a
                    join public.countries c on c.code = a.country
                    join public.price_tiers t on t.code = c.tier_code
                   where a.user_id = p_user), 'KES');
$$;

-- the price at a given ladder rate (100, 75, 50 or 25). Shillings are whole, dollars keep cents.
create or replace function public._plan_price(p_kind text, p_rate integer, p_user uuid)
returns numeric language sql stable security definer set search_path = public
as $$
  select case when public._tier_price(p_user, p_kind) is null then null
              when public._tier_cur(p_user) = 'KES' then round(public._tier_price(p_user, p_kind) * coalesce(p_rate, 100) / 100.0)
              else round(public._tier_price(p_user, p_kind) * coalesce(p_rate, 100) / 100.0, 2) end;
$$;

create or replace function public._fee_for(p_rate integer, p_user uuid)
returns numeric language sql stable security definer set search_path = public
as $$ select public._plan_price('fee', p_rate, p_user); $$;

revoke execute on function public._tier_price(uuid, text)              from public, anon, authenticated;
revoke execute on function public._tier_cur(uuid)                      from public, anon, authenticated;
revoke execute on function public._plan_price(text, integer, uuid)    from public, anon, authenticated;
revoke execute on function public._fee_for(integer, uuid)              from public, anon, authenticated;

-- may this company be written to? Same as before, except a company is not held back by a sign-up fee
-- whose price is not set yet for the owner's region.
create or replace function public.billing_ok(cid uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select coalesce((select c.is_practice from public.companies c where c.id = cid), false)
      or exists (
        select 1
        from public.company_members m
        left join public.billing_accounts b on b.user_id = m.user_id
        left join auth.users u on u.id = m.user_id
        where m.company_id = cid and m.role = 'owner'
          and ( coalesce(b.exempt, false)
             or ( coalesce(b.service_until, u.created_at + interval '1 month') >= now()
                  and ( exists (select 1 from public.company_fees f where f.company_id = cid and f.paid_at is not null)
                        or public._fee_for(coalesce(b.rate_pct, 100), m.user_id) is null ) ) )
      );
$$;
revoke execute on function public.billing_ok(uuid) from public, anon, authenticated;

-- 4. Choosing a country (once) ---------------------------------------------------------------------

create or replace function public.country_list()
returns jsonb
language sql stable security definer set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'name', c.name)
           order by (c.code = 'ZZ'), c.name), '[]'::jsonb) from public.countries c;
$$;
revoke execute on function public.country_list() from public;
grant  execute on function public.country_list() to anon, authenticated;

create or replace function public.set_my_country(p_code text)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare uid uuid := auth.uid(); a public.billing_accounts; c public.countries;
begin
  if uid is null then raise exception 'Please sign in first.'; end if;
  a := public._ensure_account(uid);
  if a.country is not null then
    raise exception 'Your country is already set. Only the owner of Twimali Enterprise can change it.';
  end if;
  select * into c from public.countries where code = upper(btrim(coalesce(p_code, '')));
  if not found then raise exception 'Please choose your country from the list.'; end if;
  update public.billing_accounts set country = c.code where user_id = uid;
  return jsonb_build_object('country', c.code, 'name', c.name);
end;
$$;
revoke execute on function public.set_my_country(text) from public, anon;
grant  execute on function public.set_my_country(text) to authenticated;

-- 5. What the app reads -----------------------------------------------------------------------------

create or replace function public.my_billing()
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  uid uuid := auth.uid();
  a public.billing_accounts;
  st text; dl integer; owns integer; cos jsonb; pays jsonb; plans jsonb; cn text;
begin
  if uid is null then raise exception 'Please sign in first.'; end if;
  a := public._ensure_account(uid);
  dl := ceil(extract(epoch from (a.service_until - now())) / 86400.0)::integer;
  st := case when a.exempt then 'exempt'
             when a.service_until < now() then 'ended'
             when a.last_paid_at is null then 'free'
             else 'active' end;
  select name into cn from public.countries where code = a.country;
  select count(*) into owns from public.company_members m join public.companies c on c.id = m.company_id
    where m.user_id = uid and m.role = 'owner' and not c.is_practice;
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', c.id, 'name', c.name, 'role', m.role, 'practice', c.is_practice, 'parent_id', c.parent_id,
           'fee', case when f.paid_at is not null then coalesce(f.amount, 0) else public._fee_for(a.rate_pct, uid) end,
           'fee_currency', case when f.paid_at is not null then f.currency else public._tier_cur(uid) end,
           'fee_paid', (f.paid_at is not null),
           'writable', public.billing_ok(c.id), 'reason', public._billing_reason(c.id)
         ) order by c.created_at), '[]'::jsonb)
    into cos
    from public.company_members m
    join public.companies c on c.id = m.company_id
    left join public.company_fees f on f.company_id = c.id
    where m.user_id = uid;
  select coalesce(jsonb_agg(jsonb_build_object('kind', p.kind, 'amount', p.amount, 'currency', p.currency, 'at', p.created_at, 'company', p.company_id)
           order by p.created_at desc), '[]'::jsonb)
    into pays from (select * from public.billing_payments where user_id = uid order by created_at desc limit 20) p;
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'months', x.n, 'price', x.p) order by x.n), '[]'::jsonb)
    into plans
    from (values ('month', 1, public._plan_price('month', a.rate_pct, uid)),
                 ('quarter', 3, public._plan_price('quarter', a.rate_pct, uid)),
                 ('year', 12, public._plan_price('year', a.rate_pct, uid))) as x(id, n, p)
   where x.p is not null;
  return jsonb_build_object(
    'status', st, 'exempt', a.exempt, 'admin', a.is_admin, 'owns', owns, 'rate', a.rate_pct,
    'service_until', a.service_until, 'days_left', dl, 'free_month', (a.last_paid_at is null),
    'soon', (not a.exempt and a.service_until >= now() and dl <= 7),
    'tiered', true, 'country', a.country, 'country_name', cn, 'country_set', (a.country is not null),
    'currency', public._tier_cur(uid), 'priced', (public._plan_price('month', a.rate_pct, uid) is not null),
    'price', public._plan_price('month', a.rate_pct, uid), 'fee', public._fee_for(a.rate_pct, uid),
    'plans', plans, 'companies', cos, 'payments', pays);
end;
$$;
revoke execute on function public.my_billing() from public, anon;
grant  execute on function public.my_billing() to authenticated;

create or replace function public.my_fac()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare a public.billing_accounts;
begin
  select * into a from public.billing_accounts where user_id = auth.uid();
  if not found then return jsonb_build_object('welcome', false, 'via_code', false, 'rate', 100); end if;
  return jsonb_build_object(
    'welcome', (a.fac_welcome and (a.exempt or a.rate_pct < 100)),
    'via_code', ((a.fac_no is not null and a.exempt) or a.invited_by is not null),
    'rate', a.rate_pct,
    'free_months', public._free_months(a.rate_pct),
    'currency', public._tier_cur(a.user_id),
    'prices', jsonb_build_object('month', public._plan_price('month', a.rate_pct, a.user_id), 'quarter', public._plan_price('quarter', a.rate_pct, a.user_id),
                                 'year', public._plan_price('year', a.rate_pct, a.user_id), 'fee', public._fee_for(a.rate_pct, a.user_id)));
end;
$$;
revoke execute on function public.my_fac() from public, anon;
grant  execute on function public.my_fac() to authenticated;

-- 6. Taking a code: the company fee follows the tier -------------------------------------------------

create or replace function public.claim_free_code(p_code text)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare uid uuid := auth.uid(); h bytea; r public.free_codes; s public.share_codes; a public.billing_accounts; t timestamptz; n integer;
begin
  if uid is null then raise exception 'Sign in first.'; end if;
  if (select count(*) from public.fac_attempts where user_id = uid and at > now() - interval '1 hour') >= 5 then
    return jsonb_build_object('ok', false);
  end if;
  a := public._ensure_account(uid);
  if a.exempt then return jsonb_build_object('ok', false); end if;
  h := public._fac_hash(p_code);

  select * into r from public.free_codes where code_hash = h and claimed_by is null for update;
  if found then
    update public.free_codes set claimed_by = uid, claimed_at = now() where no = r.no;
    update public.billing_accounts set exempt = true, fac_welcome = true, fac_no = r.no, rate_pct = 100 where user_id = uid;
    update public.company_fees set amount = coalesce(public._fee_for(100, uid), amount), currency = public._tier_cur(uid) where paid_at is null
      and company_id in (select company_id from public.company_members where user_id = uid and role = 'owner');
    return jsonb_build_object('ok', true);
  end if;

  select * into s from public.share_codes where code_hash = h and kind = 'ent' and claimed_by is null for update;
  if found and s.owner_id <> uid and a.rate_pct = 100 and a.last_paid_at is null and a.invited_by is null and a.fac_no is null then
    n := public._free_months(s.rate_pct);
    t := now() + (n || ' months')::interval;
    update public.share_codes set claimed_by = uid, claimed_at = now() where id = s.id;
    update public.billing_accounts
       set rate_pct = s.rate_pct, invited_by = s.owner_id, fac_welcome = true,
           trial_ends_at = t, service_until = greatest(service_until, t)
     where user_id = uid;
    update public.company_fees set amount = coalesce(public._fee_for(s.rate_pct, uid), amount), currency = public._tier_cur(uid) where paid_at is null
      and company_id in (select company_id from public.company_members where user_id = uid and role = 'owner');
    return jsonb_build_object('ok', true);
  end if;

  insert into public.fac_attempts (user_id) values (uid);
  return jsonb_build_object('ok', false);
end;
$$;
revoke execute on function public.claim_free_code(text) from public, anon;
grant  execute on function public.claim_free_code(text) to authenticated;

-- 7. Paying: the server picks the amount and the currency --------------------------------------------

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

drop function if exists public.ps_finish(text, numeric, text);
create or replace function public.ps_finish(p_ref text, p_amount numeric, p_currency text, p_card_country text default null)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare r public.paystack_payments; a public.billing_accounts; until_ timestamptz; n integer; cc text;
begin
  select * into r from public.paystack_payments where reference = p_ref for update;
  if not found then raise exception 'Unknown payment.'; end if;
  if r.status = 'paid' then return jsonb_build_object('status', 'paid', 'kind', r.kind, 'again', true); end if;
  if upper(coalesce(p_currency, '')) <> r.currency or p_amount is distinct from r.amount then
    update public.paystack_payments set status = 'failed' where reference = p_ref;
    raise exception 'The amount did not match, so nothing was counted.';
  end if;
  cc := nullif(upper(left(btrim(coalesce(p_card_country, '')), 3)), '');
  update public.paystack_payments set status = 'paid', paid_at = now(), card_country = cc where reference = p_ref;
  if r.kind in ('month', 'quarter', 'year') then
    n := case r.kind when 'month' then 1 when 'quarter' then 3 else 12 end;
    a := public._ensure_account(r.user_id);
    update public.billing_accounts
       set service_until = greatest(service_until, now()) + (n || ' months')::interval, last_paid_at = now()
     where user_id = r.user_id returning service_until into until_;
    insert into public.billing_payments (user_id, kind, amount, currency, method, card_country, account_country)
      values (r.user_id, r.kind, r.amount, r.currency, 'paystack', cc, r.account_country);
  else
    insert into public.company_fees (company_id) values (r.company_id) on conflict do nothing;
    update public.company_fees set paid_at = coalesce(paid_at, now()), amount = r.amount, currency = r.currency where company_id = r.company_id;
    insert into public.billing_payments (user_id, company_id, kind, amount, currency, method, card_country, account_country)
      values (r.user_id, r.company_id, 'fee', r.amount, r.currency, 'paystack', cc, r.account_country);
  end if;
  return jsonb_build_object('status', 'paid', 'kind', r.kind, 'service_until', until_);
end;
$$;
revoke execute on function public.ps_finish(text, numeric, text, text) from public, anon, authenticated;
grant  execute on function public.ps_finish(text, numeric, text, text) to service_role;

-- 8. Billing admin (you) ---------------------------------------------------------------------------------

create or replace function public.admin_mark_paid(p_user uuid, p_months integer default 1)
returns timestamptz
language plpgsql security definer set search_path = public
as $$
declare a public.billing_accounts; n integer := greatest(1, least(coalesce(p_months, 1), 12));
begin
  if not public._is_billing_admin() then raise exception 'Not allowed.'; end if;
  a := public._ensure_account(p_user);
  update public.billing_accounts
     set service_until = greatest(service_until, now()) + (n || ' months')::interval, last_paid_at = now()
   where user_id = p_user
   returning * into a;
  insert into public.billing_payments (user_id, kind, amount, currency, created_by, account_country)
    values (p_user, 'month', coalesce(public._plan_price('month', a.rate_pct, p_user), 0) * n, public._tier_cur(p_user), auth.uid(), a.country);
  return a.service_until;
end;
$$;
revoke execute on function public.admin_mark_paid(uuid, integer) from public, anon;
grant  execute on function public.admin_mark_paid(uuid, integer) to authenticated;

create or replace function public.admin_mark_fee_paid(p_company uuid, p_paid boolean default true)
returns void
language plpgsql security definer set search_path = public
as $$
declare owner_id uuid; amt numeric; a public.billing_accounts;
begin
  if not public._is_billing_admin() then raise exception 'Not allowed.'; end if;
  insert into public.company_fees (company_id) values (p_company) on conflict do nothing;
  select user_id into owner_id from public.company_members where company_id = p_company and role = 'owner' order by created_at limit 1;
  if p_paid and owner_id is not null then
    select * into a from public.billing_accounts where user_id = owner_id;
    amt := coalesce(public._fee_for(coalesce(a.rate_pct, 100), owner_id), 0);
    update public.company_fees set paid_at = now(), amount = amt, currency = public._tier_cur(owner_id) where company_id = p_company;
    insert into public.billing_payments (user_id, company_id, kind, amount, currency, created_by, account_country)
      values (owner_id, p_company, 'fee', amt, public._tier_cur(owner_id), auth.uid(), a.country);
  else
    update public.company_fees set paid_at = null where company_id = p_company;
  end if;
end;
$$;
revoke execute on function public.admin_mark_fee_paid(uuid, boolean) from public, anon;
grant  execute on function public.admin_mark_fee_paid(uuid, boolean) to authenticated;

create or replace function public.admin_list()
returns jsonb
language plpgsql security definer set search_path = public
as $$
begin
  if not public._is_billing_admin() then raise exception 'Not allowed.'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'user_id', u.id, 'email', u.email,
      'exempt', coalesce(b.exempt, false), 'rate', coalesce(b.rate_pct, 100),
      'country', b.country, 'country_name', (select c0.name from public.countries c0 where c0.code = b.country),
      'currency', public._tier_cur(u.id),
      'service_until', coalesce(b.service_until, u.created_at + interval '1 month'),
      'last_paid_at', b.last_paid_at,
      'status', case when coalesce(b.exempt, false) then 'exempt'
                     when coalesce(b.service_until, u.created_at + interval '1 month') < now() then 'ended'
                     when b.last_paid_at is null then 'free' else 'active' end,
      'companies', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name,
                         'fee', case when f.paid_at is not null then coalesce(f.amount, 0) else public._fee_for(coalesce(b.rate_pct, 100), u.id) end,
                         'fee_currency', case when f.paid_at is not null then f.currency else public._tier_cur(u.id) end,
                         'fee_paid', (f.paid_at is not null))
                       order by c.created_at), '[]'::jsonb)
                    from public.company_members m join public.companies c on c.id = m.company_id
                    left join public.company_fees f on f.company_id = c.id
                    where m.user_id = u.id and m.role = 'owner' and not c.is_practice)
    ) order by u.created_at)
    from auth.users u left join public.billing_accounts b on b.user_id = u.id
    where exists (select 1 from public.company_members m join public.companies c on c.id = m.company_id
                  where m.user_id = u.id and m.role = 'owner' and not c.is_practice)
  ), '[]'::jsonb);
end;
$$;
revoke execute on function public.admin_list() from public, anon;
grant  execute on function public.admin_list() to authenticated;

-- the price lists and how many countries use each
create or replace function public.admin_tiers()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
begin
  if not public._is_billing_admin() then raise exception 'Not allowed.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('code', t.code, 'label', t.label, 'currency', t.currency,
           'month', t.price_month, 'quarter', t.price_quarter, 'year', t.price_year, 'fee', t.price_fee,
           'countries', (select count(*) from public.countries c where c.tier_code = t.code)) order by t.sort, t.code)
           from public.price_tiers t), '[]'::jsonb);
end;
$$;
revoke execute on function public.admin_tiers() from public, anon;
grant  execute on function public.admin_tiers() to authenticated;

-- change one price list. An empty price means "not set yet".
create or replace function public.admin_set_tier(p_code text, p_month numeric default null, p_quarter numeric default null,
                                                 p_year numeric default null, p_fee numeric default null)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if not public._is_billing_admin() then raise exception 'Not allowed.'; end if;
  if least(coalesce(p_month, 0), coalesce(p_quarter, 0), coalesce(p_year, 0), coalesce(p_fee, 0)) < 0 then
    raise exception 'A price cannot be below zero.';
  end if;
  if greatest(coalesce(p_month, 0), coalesce(p_quarter, 0), coalesce(p_year, 0), coalesce(p_fee, 0)) > 1000000 then
    raise exception 'That price is too large.';
  end if;
  update public.price_tiers set price_month = p_month, price_quarter = p_quarter, price_year = p_year, price_fee = p_fee where code = p_code;
  if not found then raise exception 'That price list does not exist.'; end if;
end;
$$;
revoke execute on function public.admin_set_tier(text, numeric, numeric, numeric, numeric) from public, anon;
grant  execute on function public.admin_set_tier(text, numeric, numeric, numeric, numeric) to authenticated;

-- a new, empty price list (all prices not set yet)
create or replace function public.admin_add_tier(p_label text, p_currency text)
returns text
language plpgsql security definer set search_path = public
as $$
declare n integer := 1; c text; lbl text := btrim(coalesce(p_label, ''));
begin
  if not public._is_billing_admin() then raise exception 'Not allowed.'; end if;
  if char_length(lbl) < 2 or char_length(lbl) > 60 then raise exception 'Give the price list a name of 2 to 60 characters.'; end if;
  if p_currency not in ('KES', 'USD') then raise exception 'The currency must be KES or USD.'; end if;
  loop
    c := 'X' || n;
    exit when not exists (select 1 from public.price_tiers where code = c);
    n := n + 1;
  end loop;
  insert into public.price_tiers (code, sort, label, currency) values (c, 100 + n, lbl, p_currency);
  return c;
end;
$$;
revoke execute on function public.admin_add_tier(text, text) from public, anon;
grant  execute on function public.admin_add_tier(text, text) to authenticated;

create or replace function public.admin_countries()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
begin
  if not public._is_billing_admin() then raise exception 'Not allowed.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('code', c.code, 'name', c.name, 'tier', c.tier_code,
           'people', (select count(*) from public.billing_accounts b where b.country = c.code)) order by (c.code = 'ZZ'), c.name)
           from public.countries c), '[]'::jsonb);
end;
$$;
revoke execute on function public.admin_countries() from public, anon;
grant  execute on function public.admin_countries() to authenticated;

create or replace function public.admin_set_country_tier(p_country text, p_tier text)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if not public._is_billing_admin() then raise exception 'Not allowed.'; end if;
  if not exists (select 1 from public.price_tiers where code = p_tier) then raise exception 'That price list does not exist.'; end if;
  update public.countries set tier_code = p_tier where code = p_country;
  if not found then raise exception 'That country is not on the list.'; end if;
end;
$$;
revoke execute on function public.admin_set_country_tier(text, text) from public, anon;
grant  execute on function public.admin_set_country_tier(text, text) to authenticated;

-- the only way to change somebody's locked country
create or replace function public.admin_set_user_country(p_user uuid, p_country text)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if not public._is_billing_admin() then raise exception 'Not allowed.'; end if;
  if not exists (select 1 from public.countries where code = p_country) then raise exception 'That country is not on the list.'; end if;
  perform public._ensure_account(p_user);
  update public.billing_accounts set country = p_country where user_id = p_user;
end;
$$;
revoke execute on function public.admin_set_user_country(uuid, text) from public, anon;
grant  execute on function public.admin_set_user_country(uuid, text) to authenticated;

-- every online payment: account country against the card's country (only you can read this)
create or replace function public.admin_payment_countries()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
begin
  if not public._is_billing_admin() then raise exception 'Not allowed.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
           'at', p.paid_at, 'email', u.email, 'kind', p.kind, 'amount', p.amount, 'currency', p.currency,
           'account_country', p.account_country,
           'account_name', (select c.name from public.countries c where c.code = p.account_country),
           'card_country', p.card_country,
           'result', case when p.card_country is null then 'nocard'
                          when p.card_country = p.account_country then 'match' else 'check' end) order by p.paid_at desc)
           from (select * from public.paystack_payments where status = 'paid' order by paid_at desc limit 200) p
           left join auth.users u on u.id = p.user_id), '[]'::jsonb);
end;
$$;
revoke execute on function public.admin_payment_countries() from public, anon;
grant  execute on function public.admin_payment_countries() to authenticated;

-- 9. Old price helpers go --------------------------------------------------------------------------------

drop function if exists public._plan_price(text, integer);
drop function if exists public._fee_for(integer);
