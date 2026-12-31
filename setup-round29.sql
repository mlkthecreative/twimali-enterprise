-- Twimali Enterprise, round 29: sharing Brainstorm notes
-- Run this once in the Supabase SQL editor of the ENTERPRISE project, after round 28.
-- It is safe to run twice. Existing notes stay private to their writer until they choose to share.
--
-- A note can be shared in two ways, and both are optional:
--   * With people who are already in the same company: "can view" or "can edit".
--   * With a link that anyone holding it can open: "can view" or "can edit". The link opens that one
--     note only. It shows nothing else. Turning the link off stops it at once; turning it on again
--     makes a new link.
-- Only the writer of a note can share it, stop sharing it, pin it, colour it, set its cost or delete it.
-- Someone who can edit may change the title, text and status (a link editor: title and text).
-- If two people save at once, the last save wins. The note shows who edited it last, and when.

-- 1. Who last edited a note ---------------------------------------------------------------------------------

alter table public.brainstorm_notes add column if not exists edited_by uuid references auth.users(id) on delete set null;
alter table public.brainstorm_notes add column if not exists edited_by_name text check (edited_by_name is null or char_length(edited_by_name) <= 60);
alter table public.brainstorm_notes add column if not exists edited_at timestamptz;

create or replace function public.brainstorm_guard()
returns trigger
language plpgsql
set search_path = public
as $$
declare nm text;
begin
  if tg_op = 'UPDATE' then
    new.owner_id := old.owner_id;
    new.company_id := old.company_id;
    new.created_at := old.created_at;
    if new.title is distinct from old.title or new.body is distinct from old.body or new.status is distinct from old.status then
      new.edited_at := now();
      new.edited_by := auth.uid();
      nm := null;
      if auth.uid() is not null and new.company_id is not null then
        select display_name into nm from public.company_members where company_id = new.company_id and user_id = auth.uid();
      end if;
      new.edited_by_name := case when auth.uid() is null then 'someone with the link' else nm end;
    else
      new.edited_at := old.edited_at; new.edited_by := old.edited_by; new.edited_by_name := old.edited_by_name;
    end if;
  end if;
  new.updated_at := now();
  return new;
end;
$$;

-- 2. Shares and links ---------------------------------------------------------------------------------------

create table if not exists public.note_shares (
  note_id    uuid not null references public.brainstorm_notes(id) on delete cascade,
  user_id    uuid not null references auth.users(id) on delete cascade,
  can_edit   boolean not null default false,
  created_at timestamptz not null default now(),
  primary key (note_id, user_id)
);
create index if not exists note_shares_user_idx on public.note_shares (user_id);

create table if not exists public.note_links (
  note_id    uuid primary key references public.brainstorm_notes(id) on delete cascade,
  token      text not null unique check (char_length(token) >= 40),
  can_edit   boolean not null default false,
  created_at timestamptz not null default now()
);

alter table public.note_shares enable row level security;
alter table public.note_links  enable row level security;

drop policy if exists note_shares_select on public.note_shares;
create policy note_shares_select on public.note_shares for select to authenticated
  using (user_id = auth.uid() or exists (select 1 from public.brainstorm_notes n where n.id = note_id and n.owner_id = auth.uid()));
drop policy if exists note_links_select on public.note_links;
create policy note_links_select on public.note_links for select to authenticated
  using (exists (select 1 from public.brainstorm_notes n where n.id = note_id and n.owner_id = auth.uid()));

revoke all on public.note_shares, public.note_links from public, anon, authenticated;
grant select on public.note_shares, public.note_links to authenticated;

-- 3. The writer shares with a person in the same company ------------------------------------------------------

create or replace function public.share_note(p_note uuid, p_user uuid, p_mode text)
returns void
language plpgsql security definer set search_path = public
as $$
declare n public.brainstorm_notes;
begin
  if auth.uid() is null then raise exception 'Please sign in first.'; end if;
  select * into n from public.brainstorm_notes where id = p_note;
  if not found or n.owner_id <> auth.uid() then raise exception 'Only the writer of a note can share it.'; end if;
  if p_mode not in ('none', 'view', 'edit') then raise exception 'Choose Not shared, Can view or Can edit.'; end if;
  if n.company_id is null then raise exception 'A note that belongs to no company can only be shared with a link.'; end if;
  if not public.is_owner(n.company_id) then raise exception 'Only an owner of the company can share its notes.'; end if;
  if p_user = n.owner_id then raise exception 'That is you.'; end if;
  if p_mode = 'none' then
    delete from public.note_shares where note_id = p_note and user_id = p_user;
    return;
  end if;
  if not exists (select 1 from public.company_members where company_id = n.company_id and user_id = p_user) then
    raise exception 'That person is not in this company.';
  end if;
  insert into public.note_shares (note_id, user_id, can_edit) values (p_note, p_user, p_mode = 'edit')
  on conflict (note_id, user_id) do update set can_edit = excluded.can_edit;
end;
$$;

-- 4. The writer turns the link on, changes it, or turns it off. Returns the link code, or null when off. -------

create or replace function public.set_note_link(p_note uuid, p_mode text)
returns text
language plpgsql security definer set search_path = public
as $$
declare n public.brainstorm_notes; t text;
begin
  if auth.uid() is null then raise exception 'Please sign in first.'; end if;
  select * into n from public.brainstorm_notes where id = p_note;
  if not found or n.owner_id <> auth.uid() then raise exception 'Only the writer of a note can share it.'; end if;
  if n.company_id is not null and not public.is_owner(n.company_id) then raise exception 'Only an owner of the company can share its notes.'; end if;
  if p_mode not in ('off', 'view', 'edit') then raise exception 'Choose Off, Can view or Can edit.'; end if;
  if p_mode = 'off' then
    delete from public.note_links where note_id = p_note;
    return null;
  end if;
  select token into t from public.note_links where note_id = p_note;
  if t is null then
    t := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
    insert into public.note_links (note_id, token, can_edit) values (p_note, t, p_mode = 'edit');
  else
    update public.note_links set can_edit = (p_mode = 'edit') where note_id = p_note;
  end if;
  return t;
end;
$$;

-- 5. What the writer sees in the Share sheet ------------------------------------------------------------------

create or replace function public.note_share_info(p_note uuid)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare n public.brainstorm_notes; ppl jsonb; lk jsonb;
begin
  if auth.uid() is null then raise exception 'Please sign in first.'; end if;
  select * into n from public.brainstorm_notes where id = p_note;
  if not found or n.owner_id <> auth.uid() then raise exception 'Only the writer of a note can share it.'; end if;
  if n.company_id is not null then
    select coalesce(jsonb_agg(jsonb_build_object('user_id', m.user_id, 'name', m.display_name, 'role', m.role,
             'mode', case when s.user_id is null then 'none' when s.can_edit then 'edit' else 'view' end) order by m.display_name), '[]'::jsonb)
      into ppl
      from public.company_members m left join public.note_shares s on s.note_id = p_note and s.user_id = m.user_id
      where m.company_id = n.company_id and m.user_id <> n.owner_id;
  else ppl := '[]'::jsonb; end if;
  select jsonb_build_object('token', l.token, 'can_edit', l.can_edit) into lk from public.note_links l where l.note_id = p_note;
  return jsonb_build_object('people', ppl, 'link', lk, 'has_company', n.company_id is not null);
end;
$$;

-- 6. Notes other people have shared with me, in a company ------------------------------------------------------

create or replace function public.shared_notes(p_company uuid)
returns table (id uuid, title text, body text, status text, updated_at timestamptz, edited_at timestamptz,
               edited_by_name text, owner_name text, can_edit boolean)
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'Please sign in first.'; end if;
  if not public.is_member(p_company) then return; end if;
  return query
    select n.id, n.title, n.body, n.status, n.updated_at, n.edited_at, n.edited_by_name,
           coalesce((select m.display_name from public.company_members m where m.company_id = n.company_id and m.user_id = n.owner_id), 'Someone'),
           s.can_edit
      from public.note_shares s join public.brainstorm_notes n on n.id = s.note_id
      where s.user_id = auth.uid() and n.company_id = p_company
      order by n.updated_at desc;
end;
$$;

-- 7. A person with edit access saves the title, text and status -----------------------------------------------

create or replace function public.edit_shared_note(p_note uuid, p_title text, p_body text, p_status text)
returns void
language plpgsql security definer set search_path = public
as $$
declare n public.brainstorm_notes;
begin
  if auth.uid() is null then raise exception 'Please sign in first.'; end if;
  select * into n from public.brainstorm_notes where id = p_note;
  if not found or n.company_id is null or not public.is_member(n.company_id)
     or not exists (select 1 from public.note_shares s where s.note_id = p_note and s.user_id = auth.uid() and s.can_edit) then
    raise exception 'You cannot edit this note.';
  end if;
  if p_status not in ('new', 'trying', 'done') then raise exception 'Choose New, Trying or Done.'; end if;
  if char_length(coalesce(p_title, '')) > 120 then raise exception 'Keep the title to 120 characters.'; end if;
  if char_length(coalesce(p_body, '')) > 4000 then raise exception 'This note is too long.'; end if;
  if char_length(btrim(coalesce(p_title, ''))) = 0 and char_length(btrim(coalesce(p_body, ''))) = 0 then raise exception 'Write something first.'; end if;
  update public.brainstorm_notes set title = btrim(p_title), body = p_body, status = p_status where id = p_note;
end;
$$;

-- 8. Anyone with the link: read, and save if the link allows it ------------------------------------------------

create or replace function public.get_link_note(p_token text)
returns table (title text, body text, status text, can_edit boolean, updated_at timestamptz, edited_at timestamptz, edited_by_name text)
language plpgsql security definer set search_path = public
as $$
begin
  if p_token is null or char_length(p_token) < 40 or char_length(p_token) > 80 then raise exception 'This link is not available.'; end if;
  return query
    select n.title, n.body, n.status, l.can_edit, n.updated_at, n.edited_at, n.edited_by_name
      from public.note_links l join public.brainstorm_notes n on n.id = l.note_id where l.token = p_token;
  if not found then raise exception 'This link is not available.'; end if;
end;
$$;

create or replace function public.edit_link_note(p_token text, p_title text, p_body text)
returns void
language plpgsql security definer set search_path = public
as $$
declare l public.note_links;
begin
  if p_token is null or char_length(p_token) < 40 or char_length(p_token) > 80 then raise exception 'This link is not available.'; end if;
  select * into l from public.note_links where token = p_token;
  if not found then raise exception 'This link is not available.'; end if;
  if not l.can_edit then raise exception 'This link is view only.'; end if;
  if char_length(coalesce(p_title, '')) > 120 then raise exception 'Keep the title to 120 characters.'; end if;
  if char_length(coalesce(p_body, '')) > 4000 then raise exception 'This note is too long.'; end if;
  if char_length(btrim(coalesce(p_title, ''))) = 0 and char_length(btrim(coalesce(p_body, ''))) = 0 then raise exception 'Write something first.'; end if;
  update public.brainstorm_notes set title = btrim(p_title), body = p_body where id = l.note_id;
end;
$$;

-- 9. Who may call what ---------------------------------------------------------------------------------------

revoke execute on function public.share_note(uuid, uuid, text) from public, anon;
revoke execute on function public.set_note_link(uuid, text) from public, anon;
revoke execute on function public.note_share_info(uuid) from public, anon;
revoke execute on function public.shared_notes(uuid) from public, anon;
revoke execute on function public.edit_shared_note(uuid, text, text, text) from public, anon;
revoke execute on function public.get_link_note(text) from public;
revoke execute on function public.edit_link_note(text, text, text) from public;
grant  execute on function public.share_note(uuid, uuid, text) to authenticated;
grant  execute on function public.set_note_link(uuid, text) to authenticated;
grant  execute on function public.note_share_info(uuid) to authenticated;
grant  execute on function public.shared_notes(uuid) to authenticated;
grant  execute on function public.edit_shared_note(uuid, text, text, text) to authenticated;
grant  execute on function public.get_link_note(text) to anon, authenticated;
grant  execute on function public.edit_link_note(text, text, text) to anon, authenticated;

-- Check: this list must show only your own email.
select u.email as billing_admin_email
  from public.billing_accounts b join auth.users u on u.id = b.user_id where b.is_admin;
