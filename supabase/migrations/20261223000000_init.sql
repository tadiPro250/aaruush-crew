-- Aaruush Crew: schema, access rules and workflows.
-- Every write that needs a decision goes through a function below; the app never enforces a rule alone.
create extension if not exists pgcrypto with schema extensions;

-- Enum order IS the hierarchy (volunteer < member < head < pc < organiser).
create type team_role as enum ('volunteer', 'member', 'head', 'pc', 'organiser');
create type team_kind as enum ('team', 'domain', 'committee', 'division', 'event');
create type office as enum ('admin', 'qa_head', 'qa_organiser', 'secretary', 'faculty');
create type request_kind as enum ('late', 'overnight', 'od');
create type request_status as enum ('pending', 'approved', 'rejected', 'cancelled');
create type stage as enum ('head', 'organiser', 'qa_head', 'qa_organiser', 'secretary', 'faculty');

create table profiles (
  id uuid primary key references auth.users on delete cascade,
  name text not null check (length(trim(name)) between 1 and 80)
);
-- Kept apart from profiles so only the owner can read it.
create table profile_details (
  profile_id uuid primary key references profiles on delete cascade,
  email text not null unique,
  reg_no text not null default '',
  phone text not null default '',
  hostel text not null default '',
  room text not null default ''
);
create table teams (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 60),
  kind team_kind not null,
  parent_id uuid references teams on delete cascade,
  unique nulls not distinct (parent_id, name)
);
create table memberships (
  team_id uuid references teams on delete cascade,
  profile_id uuid references profiles on delete cascade,
  role team_role not null,
  primary key (team_id, profile_id)
);
create index on memberships (profile_id);
create table offices (
  profile_id uuid references profiles on delete cascade,
  office office,
  primary key (profile_id, office)
);
create table invites (
  id uuid primary key default gen_random_uuid(),
  email text not null,
  name text not null,
  team_id uuid references teams on delete cascade,
  role team_role,
  office office,
  code_hash text not null unique,
  expires_at timestamptz not null default now() + interval '14 days',
  used_at timestamptz,
  created_by uuid references profiles on delete set null,
  check ((team_id is not null and role is not null) or office is not null)
);
create table reset_codes (
  profile_id uuid primary key references profiles on delete cascade,
  code_hash text not null,
  expires_at timestamptz not null default now() + interval '1 day',
  created_by uuid references profiles on delete set null
);
create table meetings (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references teams on delete cascade,
  title text not null check (length(trim(title)) between 1 and 120),
  online boolean not null,
  place text not null default '' check (length(place) <= 500), -- venue, or the joining link when online
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  agenda text[] not null default '{}',
  cancelled boolean not null default false,
  created_by uuid default auth.uid() references profiles on delete set null,
  check (ends_at > starts_at)
);
create index on meetings (team_id, starts_at);
create table rsvps (
  meeting_id uuid references meetings on delete cascade,
  profile_id uuid default auth.uid() references profiles on delete cascade,
  going boolean not null,
  primary key (meeting_id, profile_id)
);
create table tasks (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references teams on delete cascade,
  title text not null check (length(trim(title)) between 1 and 160),
  details text not null default '',
  due_at timestamptz,
  status text not null default 'todo' check (status in ('todo', 'doing', 'done')),
  created_by uuid references profiles on delete set null,
  created_at timestamptz not null default now()
);
create index on tasks (team_id);
create table task_assignees (
  task_id uuid references tasks on delete cascade,
  profile_id uuid references profiles on delete cascade,
  primary key (task_id, profile_id)
);
create table messages (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references teams on delete cascade,
  sender_id uuid default auth.uid() references profiles on delete set null,
  sender_name text not null default '',
  body text not null check (length(trim(body)) between 1 and 2000),
  created_at timestamptz not null default now()
);
create index on messages (team_id, created_at desc);
create table chat_reads (
  team_id uuid references teams on delete cascade,
  profile_id uuid references profiles on delete cascade,
  read_at timestamptz not null default now(),
  primary key (team_id, profile_id)
);
-- The approval chain is data: change rows here, not code.
create table flow_steps (
  kind request_kind,
  position int,
  stage stage not null,
  primary key (kind, position),
  unique (kind, stage)
);
create table requests (
  id uuid primary key default gen_random_uuid(),
  kind request_kind not null,
  applicant_id uuid not null references profiles on delete cascade,
  team_id uuid not null references teams on delete cascade,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  reason text not null check (length(trim(reason)) between 3 and 500),
  classes jsonb not null default '[]', -- OD only: [{"code","name","faculty","slot"}]
  applicant_name text not null,        -- copied at apply time so later edits can't change an approved pass
  reg_no text not null,
  hostel text not null default '',
  room text not null default '',
  status request_status not null default 'pending',
  stage stage,                         -- who it is waiting on; null once settled
  created_at timestamptz not null default now(),
  check (ends_at > starts_at),
  check ((status = 'pending') = (stage is not null))
);
create index on requests (applicant_id);
create index on requests (stage) where status = 'pending';
create table request_events (
  id bigint generated always as identity primary key,
  request_id uuid not null references requests on delete cascade,
  stage stage,
  action text not null check (action in ('applied', 'approved', 'rejected', 'cancelled')),
  actor_id uuid references profiles on delete set null,
  actor_name text not null,
  note text not null default '',
  at timestamptz not null default now()
);
create index on request_events (request_id);
create table notifications (
  id bigint generated always as identity primary key,
  profile_id uuid not null references profiles on delete cascade,
  title text not null,
  body text not null default '',
  kind text not null, -- meeting | task | request
  ref_id uuid,
  read boolean not null default false,
  created_at timestamptz not null default now()
);
create index on notifications (profile_id, created_at desc);

-- ───────── who is who ─────────
create function has_office(p uuid, o office) returns boolean
language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.offices x where x.profile_id = p and x.office = o) $$;

-- A person's effective role in a team, or null if it is not theirs to see.
--  * heads and above carry their role down into every sub-team
--  * people in a division also belong to its parent team, as member at most
--    (event crews don't: helping one event must not open up the whole domain)
create function role_in(t uuid, p uuid) returns public.team_role
language sql stable security definer set search_path = '' as $$
  with recursive up as (
    select id, parent_id from public.teams where id = t
    union all select x.id, x.parent_id from public.teams x join up on x.id = up.parent_id
  ), down as (
    select id from public.teams where parent_id = t and kind = 'division'
    union all select x.id from public.teams x join down on x.parent_id = down.id where x.kind = 'division'
  )
  select case when public.has_office(p, 'admin') then 'organiser'::public.team_role else (
    select max(r) from (
      select m.role r from public.memberships m join up on up.id = m.team_id
        where m.profile_id = p and (m.team_id = t or m.role >= 'head')
      union all
      select least(m.role, 'member') from public.memberships m join down on down.id = m.team_id
        where m.profile_id = p
    ) q) end
$$;
create function my_role(t uuid) returns public.team_role
language sql stable security definer set search_path = '' as $$ select public.role_in(t, auth.uid()) $$;

-- Everyone who belongs to a team: direct members plus its divisions' members.
create function people_of(t uuid) returns table (profile_id uuid, role public.team_role)
language sql stable security definer set search_path = '' as $$
  with recursive tree as (
    select id from public.teams where id = t
    union all select x.id from public.teams x join tree on x.parent_id = tree.id where x.kind = 'division'
  )
  select m.profile_id,
         max(case when m.team_id = t then m.role else least(m.role, 'member') end)
  from public.memberships m join tree on tree.id = m.team_id group by 1
$$;

create function can_decide(r public.requests, p uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select r.status = 'pending' and r.applicant_id <> p and case r.stage
    when 'head' then coalesce(public.role_in(r.team_id, p) >= 'head', false)
    when 'organiser' then coalesce(public.role_in(r.team_id, p) >= 'organiser', false)
    else public.has_office(p, r.stage::text::public.office) end
$$;
create function can_view_request(rid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.requests r where r.id = rid and (
    r.applicant_id = auth.uid()
    or coalesce(public.my_role(r.team_id) >= 'head', false)
    or public.can_decide(r, auth.uid())
    or exists (select 1 from public.request_events e where e.request_id = rid and e.actor_id = auth.uid())))
$$;

create function notify(who uuid[], n_title text, n_body text, n_kind text, n_ref uuid) returns void
language sql security definer set search_path = '' as $$
  insert into public.notifications (profile_id, title, body, kind, ref_id)
  select distinct w, n_title, n_body, n_kind, n_ref from unnest(who) w
  where w is not null and w is distinct from auth.uid()
$$;

-- ───────── accounts: invite codes, no open sign-up ─────────
create function new_code() returns text language sql volatile set search_path = '' as $$
  -- 8 characters from 32 look-alike-free symbols = 40 random bits
  select string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', get_byte(b, i) % 32 + 1, 1), '')
  from (select extensions.gen_random_bytes(8) b) x, generate_series(0, 7) i
$$;
create function code_hash(c text) returns text language sql immutable set search_path = '' as $$
  select encode(extensions.digest(upper(regexp_replace(coalesce(c, ''), '[^A-Za-z0-9]', '', 'g')), 'sha256'), 'hex')
$$;

create function on_signup() returns trigger language plpgsql security definer set search_path = '' as $$
declare i public.invites;
begin
  update public.invites set used_at = now()
    where email = lower(new.email) and used_at is null and expires_at > now()
      and code_hash = public.code_hash(new.raw_user_meta_data ->> 'code')
    returning * into i;
  if i.id is null then raise exception 'invite_invalid'; end if;
  insert into public.profiles (id, name) values (new.id, i.name);
  insert into public.profile_details (profile_id, email) values (new.id, lower(new.email));
  if i.team_id is not null then
    insert into public.memberships values (i.team_id, new.id, i.role);
  end if;
  if i.office is not null then insert into public.offices values (new.id, i.office); end if;
  return new;
end $$;
create trigger on_signup after insert on auth.users for each row execute function on_signup();

-- Returns a join code, or null when the person already has an account and was added straight away.
create function add_person(p_email text, p_name text, p_team uuid, p_role public.team_role, p_office public.office default null)
returns text language plpgsql security definer set search_path = '' as $$
declare mine public.team_role; existing uuid; c text; e text := lower(trim(p_email));
begin
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Enter a valid email address'; end if;
  if p_office is not null and not public.has_office(auth.uid(), 'admin') then
    raise exception 'Only an admin can give out office roles';
  end if;
  if p_team is not null then
    mine := public.my_role(p_team);
    if mine is null or mine < 'head' or p_role is null or (p_role >= mine and mine < 'organiser') then
      raise exception 'You can only add people below your own role';
    end if;
  elsif p_office is null then raise exception 'Pick a team';
  end if;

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
    end if;
    return null;
  end if;

  if length(trim(coalesce(p_name, ''))) = 0 then raise exception 'Enter their name'; end if;
  c := public.new_code();
  insert into public.invites (email, name, team_id, role, office, code_hash, created_by)
    values (e, trim(p_name), p_team, p_role, p_office, public.code_hash(c), auth.uid());
  return c;
end $$;

create function outranks(p_team uuid, p_target uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select public.my_role(p_team) > m.role or public.my_role(p_team) = 'organiser'
    from public.memberships m where m.team_id = p_team and m.profile_id = p_target), false)
$$;
create function set_role(p_team uuid, p_target uuid, p_role public.team_role) returns void
language plpgsql security definer set search_path = '' as $$
declare mine public.team_role := public.my_role(p_team);
begin
  if p_target = auth.uid() or coalesce(mine < 'head', true) or not public.outranks(p_team, p_target)
     or (p_role >= mine and mine < 'organiser') then
    raise exception 'You can only change roles below your own';
  end if;
  update public.memberships set role = p_role where team_id = p_team and profile_id = p_target;
end $$;
create function remove_member(p_team uuid, p_target uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if p_target <> auth.uid() and (coalesce(public.my_role(p_team) < 'head', true) or not public.outranks(p_team, p_target)) then
    raise exception 'You can only remove people below your own role';
  end if;
  delete from public.memberships where team_id = p_team and profile_id = p_target;
end $$;

-- Forgotten password: someone who outranks the person in ALL their teams issues a one-day code.
create function issue_reset(p_target uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare c text := public.new_code();
begin
  if p_target = auth.uid() then raise exception 'Ask someone above you to reset your password'; end if;
  if not public.has_office(auth.uid(), 'admin') and (
       exists (select 1 from public.offices where profile_id = p_target)
       or not exists (select 1 from public.memberships where profile_id = p_target)
       or exists (select 1 from public.memberships m where m.profile_id = p_target
                  and (coalesce(public.my_role(m.team_id) < 'head', true) or public.my_role(m.team_id) <= m.role))) then
    raise exception 'Only someone above them in every team, or an admin, can do this';
  end if;
  insert into public.reset_codes (profile_id, code_hash, created_by) values (p_target, public.code_hash(c), auth.uid())
    on conflict (profile_id) do update set code_hash = excluded.code_hash,
      expires_at = now() + interval '1 day', created_by = excluded.created_by;
  return c;
end $$;
create function redeem_reset(p_email text, p_code text, p_password text) returns void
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
end $$;

create function create_team(p_name text, p_kind public.team_kind, p_parent uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare new_id uuid;
begin
  if p_parent is null then
    if not public.has_office(auth.uid(), 'admin') then raise exception 'Only an admin can add a top-level team'; end if;
  elsif coalesce(public.my_role(p_parent) < (case when p_kind = 'event' then 'head' else 'organiser' end)::public.team_role, true) then
    raise exception 'You need a higher role in the parent team to do this';
  end if;
  if p_kind = 'division' and p_parent is null then raise exception 'A division needs a parent team'; end if;
  insert into public.teams (name, kind, parent_id) values (trim(p_name), p_kind, p_parent) returning id into new_id;
  return new_id;
end $$;

-- ───────── tasks ─────────
create function create_task(p_team uuid, p_title text, p_details text, p_due timestamptz, p_assignees uuid[]) returns uuid
language plpgsql security definer set search_path = '' as $$
declare new_id uuid; mine public.team_role := public.my_role(p_team);
begin
  if coalesce(mine < 'head', true) then raise exception 'Only heads and above can assign tasks'; end if;
  if coalesce(cardinality(p_assignees), 0) = 0 then raise exception 'Pick at least one person'; end if;
  if exists (select 1 from unnest(p_assignees) a where public.role_in(p_team, a) is null) then
    raise exception 'Someone you picked is not in this team';
  end if;
  insert into public.tasks (team_id, title, details, due_at, created_by)
    values (p_team, trim(p_title), coalesce(p_details, ''), p_due, auth.uid()) returning id into new_id;
  insert into public.task_assignees select distinct new_id, a from unnest(p_assignees) a;
  perform public.notify(p_assignees, 'New task: ' || trim(p_title),
    case when p_due is null then '' else 'Due ' || to_char(p_due at time zone 'Asia/Kolkata', 'DD Mon, HH12:MI AM') end, 'task', new_id);
  return new_id;
end $$;
create function set_task_status(p_task uuid, p_status text) returns void
language plpgsql security definer set search_path = '' as $$
declare t public.tasks;
begin
  select * into t from public.tasks where id = p_task for update;
  if t.id is null or not (coalesce(public.my_role(t.team_id) >= 'head', false) or (public.my_role(t.team_id) is not null
     and exists (select 1 from public.task_assignees where task_id = p_task and profile_id = auth.uid()))) then
    raise exception 'This task is not yours to update';
  end if;
  update public.tasks set status = p_status where id = p_task;
  if p_status = 'done' and t.status <> 'done' then
    perform public.notify(array[t.created_by], 'Task done: ' || t.title, '', 'task', t.id);
  end if;
end $$;

-- ───────── meetings ─────────
create function on_meeting() returns trigger language plpgsql security definer set search_path = '' as $$
declare head_line text; team text;
begin
  if tg_op = 'INSERT' then head_line := 'New meeting: ';
  elsif new.cancelled and not old.cancelled then head_line := 'Cancelled: ';
  elsif (new.starts_at, new.ends_at, new.place, new.online) is distinct from (old.starts_at, old.ends_at, old.place, old.online)
    then head_line := 'Meeting changed: ';
  elsif new.agenda is distinct from old.agenda then head_line := 'Agenda updated: ';
  else return new; end if;
  select name into team from public.teams where id = new.team_id;
  perform public.notify(array(select profile_id from public.people_of(new.team_id)), head_line || new.title,
    team || ', ' || to_char(new.starts_at at time zone 'Asia/Kolkata', 'DD Mon, HH12:MI AM'), 'meeting', new.id);
  return new;
end $$;
create trigger on_meeting after insert or update on meetings for each row execute function on_meeting();

-- ───────── chat ─────────
create function on_message() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.sender_id := auth.uid();
  new.created_at := now();
  select name into new.sender_name from public.profiles where id = auth.uid();
  return new;
end $$;
create trigger on_message before insert on messages for each row execute function on_message();
create function mark_read(p_team uuid) returns void language sql security definer set search_path = '' as $$
  insert into public.chat_reads (team_id, profile_id) select p_team, auth.uid() where public.my_role(p_team) is not null
  on conflict (team_id, profile_id) do update set read_at = now()
$$;

create function my_teams() returns table (id uuid, name text, kind public.team_kind, parent_id uuid,
  role public.team_role, direct boolean, last_body text, last_sender text, last_at timestamptz, unread bigint)
language sql stable security definer set search_path = '' as $$
  select t.id, t.name, t.kind, t.parent_id, r.role,
    exists (select 1 from public.people_of(t.id) p where p.profile_id = auth.uid()),
    m.body, m.sender_name, m.created_at,
    (select count(*) from public.messages x left join public.chat_reads c on c.team_id = t.id and c.profile_id = auth.uid()
      where x.team_id = t.id and x.sender_id is distinct from auth.uid() and x.created_at > coalesce(c.read_at, '-infinity'))
  from public.teams t cross join lateral (select public.my_role(t.id) as role) r
  left join lateral (select * from public.messages x where x.team_id = t.id order by x.created_at desc limit 1) m on true
  where r.role is not null order by t.name
$$;
create function team_people(p_team uuid) returns table (id uuid, name text, role public.team_role, direct boolean)
language sql stable security definer set search_path = '' as $$
  select p.id, p.name, x.role, exists (select 1 from public.memberships m where m.team_id = p_team and m.profile_id = p.id)
  from public.people_of(p_team) x join public.profiles p on p.id = x.profile_id
  where public.my_role(p_team) is not null order by x.role desc, p.name
$$;

-- ───────── late / overnight passes and OD ─────────
create function next_stage(k public.request_kind, after_stage public.stage, reached public.team_role) returns public.stage
language sql stable security definer set search_path = '' as $$
  -- `reached`: the highest club role that has already vouched for this request (the applicant's own, or the approver's)
  select f.stage from public.flow_steps f where f.kind = k
    and f.position > coalesce((select position from public.flow_steps where kind = k and stage = after_stage), 0)
    and not (f.stage = 'head' and reached >= 'head')
    and not (f.stage = 'organiser' and reached >= 'organiser')
  order by f.position limit 1
$$;
create function notify_stage(r public.requests) returns void language sql security definer set search_path = '' as $$
  select public.notify(case
      when r.stage in ('head', 'organiser') then array(
        select m.profile_id from public.memberships m
        where m.role >= r.stage::text::public.team_role and m.profile_id <> r.applicant_id
          and public.role_in(r.team_id, m.profile_id) >= r.stage::text::public.team_role)
      else array(select o.profile_id from public.offices o where o.office::text = r.stage::text and o.profile_id <> r.applicant_id) end,
    'Approval needed: ' || r.applicant_name,
    case r.kind when 'late' then 'Late permit' when 'overnight' then 'Overnight pass' else 'OD' end
      || ', ' || to_char(r.starts_at at time zone 'Asia/Kolkata', 'DD Mon'), 'request', r.id)
$$;

create function apply_request(p_kind public.request_kind, p_team uuid, p_starts timestamptz, p_ends timestamptz,
  p_reason text, p_classes jsonb default '[]') returns uuid
language plpgsql security definer set search_path = '' as $$
declare d public.profile_details; r public.requests; who text; mine public.team_role := public.my_role(p_team);
begin
  if mine is null then raise exception 'You are not in this team'; end if;
  -- one application at a time per person, so two quick taps cannot both pass the overlap check
  select * into d from public.profile_details where profile_id = auth.uid() for update;
  select name into who from public.profiles where id = auth.uid();
  if d.reg_no = '' then raise exception 'Add your registration number in Profile first'; end if;
  if p_ends <= p_starts then raise exception 'The end must be after the start'; end if;
  if p_kind = 'od' then
    if jsonb_typeof(p_classes) <> 'array' or jsonb_array_length(p_classes) = 0 then raise exception 'Add the classes you will miss'; end if;
    if p_starts < now() - interval '30 days' then raise exception 'That date is too far back'; end if;
  else
    p_classes := '[]';
    if d.hostel = '' or d.room = '' then raise exception 'Add your hostel and room in Profile first'; end if;
    if p_starts < now() then raise exception 'Pick a time that has not passed'; end if;
    if p_ends - p_starts > interval '7 days' then raise exception 'A pass can cover 7 days at most'; end if;
  end if;
  if exists (select 1 from public.requests x where x.applicant_id = auth.uid() and x.status in ('pending', 'approved')
      and (x.kind = 'od') = (p_kind = 'od') and x.starts_at < p_ends and x.ends_at > p_starts) then
    raise exception 'You already have a request for that time';
  end if;
  insert into public.requests (kind, applicant_id, team_id, starts_at, ends_at, reason, classes, applicant_name, reg_no, hostel, room, stage)
    values (p_kind, auth.uid(), p_team, p_starts, p_ends, trim(p_reason), p_classes, who, d.reg_no, d.hostel, d.room,
            public.next_stage(p_kind, null, mine)) returning * into r;
  insert into public.request_events (request_id, action, actor_id, actor_name) values (r.id, 'applied', auth.uid(), who);
  perform public.notify_stage(r);
  return r.id;
end $$;

create function decide_requests(p_ids uuid[], p_approve boolean, p_note text default '') returns int
language plpgsql security definer set search_path = '' as $$
declare r public.requests; was public.stage; nxt public.stage; me text; n int := 0; label text;
begin
  if not p_approve and length(trim(coalesce(p_note, ''))) = 0 then raise exception 'Give a reason for rejecting'; end if;
  select name into me from public.profiles where id = auth.uid();
  for r in select * from public.requests where id = any(p_ids) order by id for update loop
    if not public.can_decide(r, auth.uid()) then raise exception 'One of these is no longer waiting on you'; end if;
    if r.kind <> 'od' and p_approve and r.ends_at < now() then raise exception 'That pass has already expired'; end if;
    was := r.stage;
    nxt := case when p_approve then public.next_stage(r.kind, was,
      case when was in ('head', 'organiser') then public.my_role(r.team_id) else 'organiser' end) end;
    update public.requests set stage = nxt,
      status = case when not p_approve then 'rejected' when nxt is null then 'approved' else 'pending' end::public.request_status
      where id = r.id returning * into r;
    insert into public.request_events (request_id, stage, action, actor_id, actor_name, note)
      values (r.id, was, case when p_approve then 'approved' else 'rejected' end, auth.uid(), me, trim(coalesce(p_note, '')));
    label := case r.kind when 'late' then 'late permit' when 'overnight' then 'overnight pass' else 'OD' end;
    if r.status = 'pending' then perform public.notify_stage(r);
    else perform public.notify(array[r.applicant_id], 'Your ' || label || ' was ' || r.status, trim(coalesce(p_note, '')), 'request', r.id);
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;
create function cancel_request(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.requests;
begin
  update public.requests set status = 'cancelled', stage = null
    where id = p_id and applicant_id = auth.uid() and status in ('pending', 'approved') and ends_at > now() returning * into r;
  if r.id is null then raise exception 'This request can no longer be cancelled'; end if;
  insert into public.request_events (request_id, action, actor_id, actor_name) values (r.id, 'cancelled', auth.uid(), r.applicant_name);
end $$;
create function to_approve() returns setof public.requests
language sql stable security definer set search_path = '' as $$
  select r.* from public.requests r where r.status = 'pending' and public.can_decide(r, auth.uid()) order by r.starts_at
$$;

-- ───────── row level security ─────────
do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;
grant select on profiles, profile_details, teams, memberships, offices, meetings, rsvps, tasks, task_assignees,
  messages, flow_steps, requests, request_events, notifications to authenticated;
grant update (reg_no, phone, hostel, room) on profile_details to authenticated;
grant insert (team_id, title, online, place, starts_at, ends_at, agenda) on meetings to authenticated;
grant update (title, online, place, starts_at, ends_at, agenda, cancelled) on meetings to authenticated;
grant insert (meeting_id, profile_id, going), update (meeting_id, profile_id, going) on rsvps to authenticated; -- upsert sets every column
grant insert (team_id, body), delete on messages to authenticated;
grant delete on tasks to authenticated;
grant update (read) on notifications to authenticated;

create policy r on profiles for select to authenticated using (true);
create policy r on profile_details for select to authenticated using (profile_id = (select auth.uid()));
create policy u on profile_details for update to authenticated using (profile_id = (select auth.uid()));
create policy r on teams for select to authenticated using (true);
create policy r on flow_steps for select to authenticated using (true);
create policy r on offices for select to authenticated using (profile_id = (select auth.uid()));
create policy r on memberships for select to authenticated using (my_role(team_id) is not null);
create policy r on meetings for select to authenticated using (my_role(team_id) is not null);
create policy i on meetings for insert to authenticated with check (my_role(team_id) >= 'head');
create policy u on meetings for update to authenticated using (my_role(team_id) >= 'head');
create policy r on rsvps for select to authenticated using (exists (select 1 from meetings m where m.id = meeting_id));
create policy i on rsvps for insert to authenticated
  with check (profile_id = (select auth.uid()) and exists (select 1 from meetings m where m.id = meeting_id));
create policy u on rsvps for update to authenticated using (profile_id = (select auth.uid()))
  with check (profile_id = (select auth.uid()) and exists (select 1 from meetings m where m.id = meeting_id));
create policy r on tasks for select to authenticated using (my_role(team_id) is not null);
create policy d on tasks for delete to authenticated using (my_role(team_id) >= 'head');
create policy r on task_assignees for select to authenticated using (exists (select 1 from tasks t where t.id = task_id));
create policy r on messages for select to authenticated using (my_role(team_id) is not null);
create policy i on messages for insert to authenticated with check (my_role(team_id) is not null);
create policy d on messages for delete to authenticated using (sender_id = (select auth.uid()) or my_role(team_id) >= 'head');
create policy r on requests for select to authenticated using (can_view_request(id));
create policy r on request_events for select to authenticated using (can_view_request(request_id));
create policy r on notifications for select to authenticated using (profile_id = (select auth.uid()));
create policy u on notifications for update to authenticated using (profile_id = (select auth.uid()));

-- Functions: nothing is callable unless listed.
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function my_role(uuid), can_view_request(uuid), add_person(text, text, uuid, team_role, office),
  set_role(uuid, uuid, team_role), remove_member(uuid, uuid), issue_reset(uuid), create_team(text, team_kind, uuid),
  create_task(uuid, text, text, timestamptz, uuid[]), set_task_status(uuid, text), mark_read(uuid), my_teams(),
  team_people(uuid), apply_request(request_kind, uuid, timestamptz, timestamptz, text, jsonb),
  decide_requests(uuid[], boolean, text), cancel_request(uuid), to_approve() to authenticated;
grant execute on function redeem_reset(text, text, text) to anon, authenticated;

alter publication supabase_realtime add table messages, notifications;

-- ───────── starting data ─────────
-- Passes follow Team Envision's LP App chain. The OD chain is an assumption: edit these rows to change either.
insert into flow_steps (kind, position, stage)
  select k, p, s from unnest(array['late', 'overnight']::request_kind[]) k,
    unnest(array['head', 'organiser', 'qa_head', 'qa_organiser', 'secretary', 'faculty']::stage[]) with ordinality x(s, p);
insert into flow_steps values ('od', 1, 'head'), ('od', 2, 'organiser'), ('od', 3, 'faculty');

-- Only names published on aaruush.org / envision.aaruush.org, plus the QA committee from the LP App. Add the rest in the app.
insert into teams (name, kind) values ('Team Envision', 'team'), ('Team Outreach', 'team'), ('Quality Assurance', 'committee'),
  ('Robogyan', 'domain'), ('Fundaz', 'domain'), ('X-Zone & Esports', 'domain');
insert into teams (name, kind, parent_id) select d, 'division', (select id from teams where name = 'Team Envision')
  from unnest(array['AI/ML', 'App Development', 'Blockchain', 'Cloud & DevOps', 'Design', 'Editorial',
    'Embedded Systems & Mechatronics', 'Game Development', 'Web Development']) d;
