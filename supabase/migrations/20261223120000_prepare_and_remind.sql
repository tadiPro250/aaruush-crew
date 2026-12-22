-- What to bring to a meeting, news for phones while the app is closed, and invites that can be managed.
-- Only adds to what is there, so phones still on the first version keep working.

-- ───────── what to bring or prepare ─────────
alter table meetings add column prerequisites text[] not null default '{}';
grant insert (prerequisites), update (prerequisites) on meetings to authenticated;

-- What each person has ticked off. Theirs alone: nobody else can see it.
create table meeting_prep (
  meeting_id uuid references meetings on delete cascade,
  profile_id uuid default auth.uid() references profiles on delete cascade,
  item text not null,
  primary key (meeting_id, profile_id, item)
);

create or replace function on_meeting() returns trigger language plpgsql security definer set search_path = '' as $$
declare head_line text; about text;
begin
  if tg_op = 'INSERT' then head_line := 'New meeting: ';
  elsif new.cancelled and not old.cancelled then head_line := 'Cancelled: ';
  elsif (new.starts_at, new.ends_at, new.place, new.online) is distinct from (old.starts_at, old.ends_at, old.place, old.online)
    then head_line := 'Meeting changed: ';
  elsif new.prerequisites is distinct from old.prerequisites then head_line := 'What to bring changed: ';
  elsif new.agenda is distinct from old.agenda then head_line := 'Agenda updated: ';
  else return new; end if;
  about := concat_ws(', ', (select name from public.teams where id = new.team_id),
      to_char(new.starts_at at time zone 'Asia/Kolkata', 'Dy FMDD Mon, FMHH12:MI AM'),
      case when new.online then 'online' else nullif(trim(new.place), '') end)
    || case when cardinality(new.prerequisites) > 0 and not new.cancelled then '. Bring: ' || array_to_string(new.prerequisites, ', ') else '' end;
  perform public.notify(array(select profile_id from public.people_of(new.team_id)), head_line || new.title, about, 'meeting', new.id);
  -- notify() leaves out whoever is acting. A meeting you add belongs in your own list too, but is not news to you.
  if tg_op = 'INSERT' and new.created_by is not null then
    insert into public.notifications (profile_id, title, body, kind, ref_id, read)
      values (new.created_by, head_line || new.title, about, 'meeting', new.id, true);
  end if;
  return new;
end $$;

-- ───────── phones ─────────
-- While the app is closed a phone checks for news with a key of its own. That key can only read what is below,
-- and the login itself is never used in the background. Only a hash of the key is kept here.
create table devices (
  token_hash text primary key,
  profile_id uuid not null references profiles on delete cascade,
  seen_at timestamptz not null default now()
);
create index on devices (profile_id);

create function token_hash(p_token text) returns text language sql immutable set search_path = '' as $$
  select encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex')
$$;
create function register_device(p_token text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(p_token, '') !~ '^[0-9a-f]{64}$' then raise exception 'Bad device key'; end if;
  insert into public.devices (token_hash, profile_id) values (public.token_hash(p_token), auth.uid())
    on conflict (token_hash) do update set profile_id = excluded.profile_id, seen_at = now();
  delete from public.devices where profile_id = auth.uid() and token_hash not in (
    select d.token_hash from public.devices d where d.profile_id = auth.uid() order by d.seen_at desc limit 8);
end $$;
create function forget_device(p_token text) returns void language sql security definer set search_path = '' as $$
  delete from public.devices where token_hash = public.token_hash(p_token) and profile_id = auth.uid()
$$;

-- Unread notifications after p_since, and this person's meetings for the next 8 days, each with what they still have
-- to bring. Null means the key is not known.
create function news(p_token text, p_since bigint default 0) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare who uuid;
begin
  select profile_id into who from public.devices where token_hash = public.token_hash(p_token);
  if who is null then return null; end if;
  return jsonb_build_object(
    'last', (select coalesce(max(id), 0) from public.notifications where profile_id = who),
    'notes', (select coalesce(jsonb_agg(to_jsonb(n) order by n.id), '[]') from (
      select id, title, body, kind, ref_id as ref, (extract(epoch from created_at) * 1000)::bigint as at from public.notifications
      where profile_id = who and id > p_since and not read order by id desc limit 10) n),
    'meetings', (select coalesce(jsonb_agg(to_jsonb(x) order by x.starts), '[]') from (
      select m.id, m.title, t.name as team, case when m.online then 'Online' else m.place end as "where",
        case when m.online and trim(m.place) ~* '^https?://[^\s/]+\.[^\s]+$' then trim(m.place)
             when m.online and trim(m.place) ~* '^[^\s/:@]+\.[^\s]+$' then 'https://' || trim(m.place) end as link,
        (extract(epoch from m.starts_at) * 1000)::bigint as starts,
        (extract(epoch from m.ends_at) * 1000)::bigint as ends,
        array(select b.item from unnest(m.prerequisites) with ordinality b(item, n)
              where not exists (select 1 from public.meeting_prep d where d.meeting_id = m.id and d.profile_id = who and d.item = b.item)
              order by b.n) as bring
      from public.meetings m join public.teams t on t.id = m.team_id
      left join public.rsvps r on r.meeting_id = m.id and r.profile_id = who
      where not m.cancelled and m.ends_at > now() and m.starts_at < now() + interval '8 days'
        and r.going is distinct from false
        and public.role_in(m.team_id, who) is not null
        and (r.going or m.created_by = who or exists (select 1 from public.people_of(m.team_id) p where p.profile_id = who))
      order by m.starts_at limit 20) x));
end $$;

-- A new password also cuts off phones that were signed in with the old one.
create or replace function redeem_reset(p_email text, p_code text, p_password text) returns void
language plpgsql security definer set search_path = '' as $$
declare who uuid;
begin
  if length(coalesce(p_password, '')) < 8 then raise exception 'Use at least 8 characters'; end if;
  delete from public.reset_codes r using public.profile_details d
    where d.profile_id = r.profile_id and d.email = lower(trim(p_email))
      and r.code_hash = public.code_hash(p_code) and r.expires_at > now()
    returning r.profile_id into who;
  if who is null then raise exception 'That code is wrong or has expired'; end if;
  update auth.users set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf', 10)) where id = who;
  delete from auth.sessions where user_id = who;
  delete from public.devices where profile_id = who;
end $$;

-- ───────── invites and approvers ─────────
-- Whether the signed-in person may hand this out. The same rule add_person has always applied.
create function may_give(p_team uuid, p_role public.team_role, p_office public.office) returns boolean
language sql stable security definer set search_path = '' as $$
  select (p_office is null or public.has_office(auth.uid(), 'admin')) and (p_team is not null or p_office is not null)
    and (p_team is null or coalesce(x.mine >= 'head' and p_role is not null and (p_role < x.mine or x.mine = 'organiser'), false))
  from (select public.my_role(p_team) as mine) x
$$;

create or replace function add_person(p_email text, p_name text, p_team uuid, p_role public.team_role, p_office public.office default null)
returns text language plpgsql security definer set search_path = '' as $$
declare existing uuid; c text; e text := lower(trim(p_email));
begin
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Enter a valid email address'; end if;
  if p_team is null and p_office is null then raise exception 'Pick a team'; end if;
  if p_office is not null and not public.has_office(auth.uid(), 'admin') then
    raise exception 'Only an admin can give out office roles';
  end if;
  if not public.may_give(p_team, p_role, p_office) then raise exception 'You can only add people below your own role'; end if;

  select profile_id into existing from public.profile_details where email = e;
  if existing is not null then
    if p_team is not null then
      if exists (select 1 from public.memberships where team_id = p_team and profile_id = existing) then
        raise exception 'They are already in this team';
      end if;
      insert into public.memberships values (p_team, existing, p_role);
    end if;
    if p_office is not null then
      insert into public.offices values (existing, p_office) on conflict do nothing;
      if not found and p_team is null then raise exception 'They already have this role'; end if;
    end if;
    perform public.notify(array[existing], 'You were added to ' || coalesce((select name from public.teams where id = p_team), 'the approvers'),
      case p_role when 'pc' then 'Project coordinator' else coalesce(initcap(p_role::text), '') end, 'team', p_team);
    return null;
  end if;

  if length(trim(coalesce(p_name, ''))) = 0 then raise exception 'Enter their name'; end if;
  -- Adding someone again gives a fresh code and retires the earlier one, so there is only ever one that works.
  delete from public.invites i where i.email = e and i.used_at is null
    and i.team_id is not distinct from p_team and i.office is not distinct from p_office and public.may_give(i.team_id, i.role, i.office);
  c := public.new_code();
  insert into public.invites (email, name, team_id, role, office, code_hash, created_by)
    values (e, trim(p_name), p_team, p_role, p_office, public.code_hash(c), auth.uid());
  return c;
end $$;

-- People still holding an unused code. No team: those invited as approvers.
create function pending_invites(p_team uuid) returns table (id uuid, name text, email text, role public.team_role, office public.office, expires_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select i.id, i.name, i.email, i.role, i.office, i.expires_at from public.invites i
  where i.used_at is null and i.team_id is not distinct from p_team and public.may_give(i.team_id, i.role, i.office)
  order by i.name
$$;
create function reissue_invite(p_id uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare c text := public.new_code();
begin
  update public.invites i set code_hash = public.code_hash(c), expires_at = now() + interval '14 days', created_by = auth.uid()
    where i.id = p_id and i.used_at is null and public.may_give(i.team_id, i.role, i.office);
  if not found then raise exception 'They have already joined, or the invite was cancelled'; end if;
  return c;
end $$;
create function cancel_invite(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.invites i where i.id = p_id and i.used_at is null and public.may_give(i.team_id, i.role, i.office);
  if not found then raise exception 'They have already joined, or the invite was cancelled'; end if;
end $$;

-- For someone who already has a login and was given another code. Codes only work for the email they were made for.
create function redeem_code(p_code text) returns void
language plpgsql security definer set search_path = '' as $$
declare i public.invites;
begin
  update public.invites x set used_at = now()
    where x.email = (select email from public.profile_details where profile_id = auth.uid())
      and x.used_at is null and x.expires_at > now() and x.code_hash = public.code_hash(p_code)
    returning * into i;
  if i.id is null then raise exception 'That code is not for your email, or it has expired'; end if;
  if i.team_id is not null then
    insert into public.memberships as m values (i.team_id, auth.uid(), i.role)
      on conflict (team_id, profile_id) do update set role = greatest(m.role, excluded.role);
  end if;
  if i.office is not null then insert into public.offices values (auth.uid(), i.office) on conflict do nothing; end if;
end $$;

create function office_holders() returns table (id uuid, name text, office public.office)
language sql stable security definer set search_path = '' as $$
  select p.id, p.name, o.office from public.offices o join public.profiles p on p.id = o.profile_id
  where public.has_office(auth.uid(), 'admin') order by p.name
$$;
create function remove_office(p_target uuid, p_office public.office) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.has_office(auth.uid(), 'admin') then raise exception 'Only an admin can do this'; end if;
  if p_target = auth.uid() and p_office = 'admin' then raise exception 'Another admin has to remove you'; end if;
  delete from public.offices where profile_id = p_target and office = p_office;
end $$;

-- ───────── access ─────────
alter table meeting_prep enable row level security;
alter table devices enable row level security;
revoke all on meeting_prep, devices from anon, authenticated;
grant select, delete, insert (meeting_id, item) on meeting_prep to authenticated;
create policy r on meeting_prep for select to authenticated using (profile_id = (select auth.uid()));
create policy d on meeting_prep for delete to authenticated using (profile_id = (select auth.uid()));
create policy i on meeting_prep for insert to authenticated
  with check (profile_id = (select auth.uid()) and exists (select 1 from meetings m where m.id = meeting_id));

-- People can fix the name they were invited under.
grant update (name) on profiles to authenticated;
create policy u on profiles for update to authenticated using (id = (select auth.uid()));

revoke execute on function token_hash(text), register_device(text), forget_device(text), news(text, bigint),
  may_give(uuid, team_role, office), pending_invites(uuid), reissue_invite(uuid), cancel_invite(uuid),
  redeem_code(text), office_holders(), remove_office(uuid, office) from public, anon, authenticated;
grant execute on function register_device(text), forget_device(text), pending_invites(uuid), reissue_invite(uuid),
  cancel_invite(uuid), redeem_code(text), office_holders(), remove_office(uuid, office) to authenticated;
grant execute on function news(text, bigint) to anon, authenticated;
