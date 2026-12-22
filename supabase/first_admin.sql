-- Run ONCE on a new database (SQL editor) after changing the email and name. It prints the first admin's join code.
with c as (select new_code() code)
, i as (insert into invites (email, name, team_id, role, office, code_hash)
  select lower('CHANGE_ME@example.com'), 'CHANGE ME', (select id from teams where name = 'Team Envision'), 'organiser', 'admin', code_hash(code) from c)
select code from c;
