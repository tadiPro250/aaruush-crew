"""End-to-end rules check against the local stack: supabase db reset && python3 tests/backend_test.py"""
import time
from datetime import datetime, timedelta, timezone
from api import ApiError, User, call, first_admin, sql

run = str(int(time.time()))
mail = lambda n: f"{n}.{run}@test.local"
at = lambda h: (datetime.now(timezone.utc) + timedelta(hours=h)).isoformat()
passed = 0


def ok(cond, what):
    global passed
    assert cond, "FAILED: " + what
    passed += 1


def denied(what, fn, text=""):
    try:
        r = fn()
    except ApiError as e:
        return ok(text in str(e), f"{what} (wrong error: {e})")
    ok(r == [], f"{what} was allowed: {r}")


admin = first_admin(mail("admin"), "Admin")
teams = {t["name"]: t["id"] for t in admin.get("teams?select=id,name")}
ENV, APP, WEB, ROBO = (teams[n] for n in ("Team Envision", "App Development", "Web Development", "Robogyan"))


def join(by, name, team=None, role=None, office=None):
    code = by.rpc("add_person", p_email=mail(name), p_name=name.title(), p_team=team, p_role=role, p_office=office)
    return User(mail(name), code)


# accounts
denied("signup without code", lambda: User(mail("nobody"), "AAAAAAAA"))
org = join(admin, "org", ENV, "organiser")
code = org.rpc("add_person", p_email=mail("head"), p_name="Head", p_team=APP, p_role="head")
denied("code used with another email", lambda: User(mail("thief"), code))
head = User(mail("head"), code.lower()[:4] + "-" + code[4:])
denied("code reuse", lambda: User(mail("head"), code))
vol, mem = join(head, "vol", APP, "volunteer"), join(head, "mem", APP, "member")
webvol = join(org, "webvol", WEB, "volunteer")
robo = join(admin, "robo", ROBO, "head")
qh, qo, sec, fac = (join(admin, o, office=o) for o in ("qa_head", "qa_organiser", "secretary", "faculty"))
denied("head adds a head", lambda: head.rpc("add_person", p_email=mail("x"), p_name="X", p_team=APP, p_role="head"), "below your own role")
denied("volunteer adds someone", lambda: vol.rpc("add_person", p_email=mail("x"), p_name="X", p_team=APP, p_role="volunteer"))
denied("organiser gives out an office", lambda: org.rpc("add_person", p_email=mail("x"), p_name="X", p_team=None, p_role=None, p_office="admin"))
denied("self promotion", lambda: head.rpc("set_role", p_team=APP, p_target=head.id, p_role="organiser"))
denied("member promotes", lambda: mem.rpc("set_role", p_team=APP, p_target=vol.id, p_role="member"))
denied("direct membership write", lambda: vol.post("memberships", team_id=ROBO, profile_id=vol.id, role="organiser"))
denied("direct office write", lambda: vol.post("offices", profile_id=vol.id, office="admin"))
denied("reading invites", lambda: org.get("invites"))
denied("anonymous read", lambda: call("GET", "/rest/v1/profiles"))
ok(len(vol.get("profile_details")) == 1, "private details are owner-only")
denied("editing someone's details", lambda: vol.patch(f"profile_details?profile_id=eq.{mem.id}", room="1"))

# visibility
seen = lambda u: {t["name"]: t["role"] for t in u.rpc("my_teams")}
ok(seen(vol) == {"App Development": "volunteer", "Team Envision": "volunteer"}, f"volunteer teams {seen(vol)}")
ok(seen(head)["Team Envision"] == "member", "division head is only a member of the parent team")
ok(seen(org)["Web Development"] == "organiser", "organiser reaches every division")
ok(set(seen(robo)) == {"Robogyan"}, "domain head sees only their domain")
crew = robo.rpc("create_team", p_name="Reroute crew " + run, p_kind="event", p_parent=ROBO)
ok(robo.rpc("add_person", p_email=mail("vol"), p_name="", p_team=crew, p_role="volunteer") is None, "existing account joins directly")
ok("Robogyan" not in seen(vol), "event crew does not open the whole domain")
denied("volunteer creates a team", lambda: vol.rpc("create_team", p_name="X", p_kind="event", p_parent=APP))

# meetings
m = head.post("meetings", team_id=APP, title="Standup", online=True, place="https://meet.example/abc", starts_at=at(2), ends_at=at(3), agenda=["Demo", "Bugs"])
ok(vol.get(f"meetings?id=eq.{m['id']}")[0]["agenda"] == ["Demo", "Bugs"], "member sees agenda")
ok(webvol.get(f"meetings?id=eq.{m['id']}") == [], "other division cannot see it")
denied("volunteer schedules", lambda: vol.post("meetings", team_id=APP, title="x", online=False, place="", starts_at=at(1), ends_at=at(2)))
denied("volunteer edits", lambda: vol.patch(f"meetings?id=eq.{m['id']}", title="hacked"))
vol.post("rsvps", meeting_id=m["id"], going=True)
upsert = lambda **row: call("POST", "/rest/v1/rsvps", {"meeting_id": m["id"], **row}, vol.token, "resolution=merge-duplicates,return=representation")
ok(upsert(profile_id=vol.id, going=False)[0]["going"] is False, "changing an RSVP")
denied("RSVP for someone else", lambda: upsert(profile_id=mem.id, going=True))
denied("RSVP to a hidden meeting", lambda: webvol.post("rsvps", meeting_id=m["id"], going=True))
ok(any(n["kind"] == "meeting" for n in vol.get("notifications")), "meeting notifies members")
ok(webvol.get("notifications") == [], "and nobody else")

ok(vol.get("meetings?select=*,rsvps(profile_id,going,profiles(name))&order=starts_at.asc")[0]["rsvps"][0]["profiles"]["name"] == "Vol", "the app's own meeting query")

# what to bring
night = head.post("meetings", team_id=APP, title="Build night", online=True, place="meet.example.com/abc", starts_at=at(30), ends_at=at(31), prerequisites=["Laptop", "Hex keys"])["id"]
about = lambda u: u.get(f"notifications?ref_id=eq.{night}&order=id.desc")
ok(about(vol)[0]["body"].endswith(", online. Bring: Laptop, Hex keys") and not about(vol)[0]["read"], f"notification says what to bring: {about(vol)[0]}")
ok([(n["title"], n["read"]) for n in about(head)] == [("New meeting: Build night", True)], "the meeting you add is in your own list, already read")
head.patch(f"meetings?id=eq.{night}", prerequisites=["Laptop"])
ok(about(vol)[0]["title"] == "What to bring changed: Build night" and len(about(head)) == 1, "a new list of things to bring is news")
denied("volunteer changes what to bring", lambda: vol.patch(f"meetings?id=eq.{night}", prerequisites=[]))
tick = lambda u, **row: call("POST", "/rest/v1/meeting_prep", {"meeting_id": night, "item": "Laptop", **row}, u.token, "resolution=ignore-duplicates,return=minimal")
tick(vol); tick(vol)
ok([p["item"] for p in vol.get("meeting_prep")] == ["Laptop"], "ticking twice keeps one")
ok(mem.get("meeting_prep") == [] and head.get("meeting_prep") == [], "what you ticked is yours alone")
denied("ticking for someone else", lambda: tick(vol, profile_id=mem.id))
denied("ticking on a hidden meeting", lambda: tick(webvol))
vol.delete(f"meeting_prep?meeting_id=eq.{night}&item=eq.Laptop")
ok(vol.get("meeting_prep") == [], "unticking")

# news for a phone while the app is closed
key, other = "ab" * 32, "cd" * 32
news = lambda k=key, since=0: call("POST", "/rest/v1/rpc/news", {"p_token": k, "p_since": since})
ok(news() is None, "an unknown phone gets nothing")
denied("a weak key", lambda: vol.rpc("register_device", p_token="abc"), "Bad device key")
denied("registering while signed out", lambda: call("POST", "/rest/v1/rpc/register_device", {"p_token": key}))
vol.rpc("register_device", p_token=key); vol.rpc("register_device", p_token=key)
n = news()
ok([x["title"] for x in n["notes"]][-2:] == ["New meeting: Build night", "What to bring changed: Build night"], "unread news, oldest first")
ok([(x["title"], x["link"], x["bring"], x["where"], x["team"]) for x in n["meetings"]] == [("Build night", "https://meet.example.com/abc", ["Laptop"], "Online", "App Development")],
   f"meetings ahead, without the declined one: {n['meetings']}")
ok(abs(n["meetings"][0]["starts"] / 1000 - time.time() - 30 * 3600) < 60, "start time in milliseconds")
ok(news(since=n["last"])["notes"] == [], "nothing twice")
tick(vol)
ok(news()["meetings"][0]["bring"] == [], "only what is still to be packed")
vol.patch("notifications?read=eq.false", read=True)
ok(news()["notes"] == [], "what was read in the app is not repeated")
head.patch(f"meetings?id=eq.{night}", place="javascript:alert(1)//a.b")
ok(news()["meetings"][0]["link"] is None, "only web links can be opened")
webvol.rpc("register_device", p_token=other)
ok(news(other)["meetings"] == [] and news(other)["notes"] == [], "each phone sees its own person's news")
webvol.rpc("forget_device", p_token=key)
ok(news() is not None, "nobody can sign out another person's phone")
vol.rpc("forget_device", p_token=key)
ok(news() is None, "signing out stops the news")
denied("reading devices", lambda: vol.get("devices"))

# tasks
t = head.rpc("create_task", p_team=APP, p_title="Fix login", p_details="", p_due=at(24), p_assignees=[vol.id])
denied("volunteer assigns", lambda: vol.rpc("create_task", p_team=APP, p_title="x", p_details="", p_due=None, p_assignees=[mem.id]))
denied("assign an outsider", lambda: head.rpc("create_task", p_team=APP, p_title="x", p_details="", p_due=None, p_assignees=[robo.id]))
denied("non-assignee updates", lambda: mem.rpc("set_task_status", p_task=t, p_status="done"))
vol.rpc("set_task_status", p_task=t, p_status="done")
ok(mem.get(f"tasks?id=eq.{t}")[0]["status"] == "done", "assignee completes task")
ok(any(n["title"].startswith("Task done") for n in head.get("notifications")), "assigner is told")

# chat
msg = vol.post("messages", team_id=APP, body="hello")
ok(msg["sender_id"] == vol.id and msg["sender_name"] == "Vol", "sender stamped by the server")
denied("forged sender", lambda: vol.post("messages", team_id=APP, body="x", sender_id=head.id))
denied("post to another team", lambda: vol.post("messages", team_id=ROBO, body="x"))
ok(webvol.get(f"messages?team_id=eq.{APP}") == [], "other division cannot read chat")
denied("delete another's message", lambda: mem.delete(f"messages?id=eq.{msg['id']}"))
unread = lambda u: next(x["unread"] for x in u.rpc("my_teams") if x["id"] == APP)
ok(unread(mem) == 1 and unread(vol) == 0, "unread count")
mem.rpc("mark_read", p_team=APP)
ok(unread(mem) == 0, "mark read")

# passes: full chain
late = lambda u, a=5, b=8, kind="late", **k: u.rpc("apply_request", p_kind=kind, p_team=APP, p_starts=at(a), p_ends=at(b), p_reason="Stage setup", **k)
denied("apply without reg no", lambda: late(vol), "registration number")
for u in (vol, head, org, mem):
    u.patch(f"profile_details?profile_id=eq.{u.id}", reg_no="RA" + run, hostel="Hostel A", room="101")
r = late(vol)
denied("overlapping pass", lambda: late(vol, 6, 9, "overnight"), "already have")
denied("pass in the past", lambda: late(mem, -3, 2))
denied("editing a request directly", lambda: vol.patch(f"requests?id=eq.{r}", status="approved"))
decide = lambda u, i, yes=True, note="": u.rpc("decide_requests", p_ids=[i], p_approve=yes, p_note=note)
state = lambda i: sql(f"select status || ':' || coalesce(stage::text, '-') from requests where id = '{i}'")
denied("self approval", lambda: decide(vol, r))
denied("peer approval", lambda: decide(mem, r))
denied("skipping the queue", lambda: decide(fac, r))
ok(webvol.get(f"requests?id=eq.{r}") == [] and mem.get(f"requests?id=eq.{r}") == [], "passes are private from peers")
for u, nxt in ((head, "organiser"), (org, "qa_head"), (qh, "qa_organiser"), (qo, "secretary"), (sec, "faculty")):
    ok(any(x["id"] == r for x in u.rpc("to_approve")), f"waiting for {nxt}'s predecessor")
    ok(any(n["ref_id"] == r for n in u.get("notifications")), "approver notified")
    decide(u, r)
    ok(state(r) == "pending:" + nxt, state(r))
denied("deciding twice", lambda: decide(sec, r))
decide(fac, r)
ok(state(r) == "approved:-", state(r))
ok(any(n["title"] == "Your late permit was approved" for n in vol.get("notifications")), "applicant told")
ok(len(vol.get(f"request_events?request_id=eq.{r}")) == 7, "full history visible to applicant")
vol.rpc("cancel_request", p_id=r)
ok(state(r) == "cancelled:-", "cancel")

# stage skipping, rejection, OD
ok(state(late(head)) == "pending:organiser", "head skips the head step")
ok(state(late(org)) == "pending:qa_head", "organiser goes straight to QA")
r2 = late(mem, kind="overnight")
decide(org, r2)
ok(state(r2) == "pending:qa_head", "organiser approval covers the head step")
denied("reject without reason", lambda: decide(qh, r2, False), "reason")
decide(qh, r2, False, "Too many people")
ok(state(r2) == "rejected:-", "reject")
denied("OD without classes", lambda: late(mem, -30, -28, "od"), "classes")
od = late(mem, -30, -28, "od", p_classes=[{"code": "21MHC301", "name": "Robotics", "faculty": "Dr A", "slot": "A"}])
decide(head, od); decide(org, od); decide(fac, od)
ok(state(od) == "approved:-", "OD chain")

# password reset
denied("head resets organiser", lambda: head.rpc("issue_reset", p_target=org.id))
denied("head resets someone also in another team", lambda: head.rpc("issue_reset", p_target=vol.id))
c = head.rpc("issue_reset", p_target=mem.id)
mem.rpc("register_device", p_token=key)
reset = lambda code: call("POST", "/rest/v1/rpc/redeem_reset", {"p_email": mem.email, "p_code": code, "p_password": "new-password-1"})
denied("wrong reset code", lambda: reset("ZZZZZZZZ"))
reset(c)
denied("old password", lambda: User(mem.email))
ok(User(mem.email, password="new-password-1").id == mem.id, "new password works")
denied("reset code reuse", lambda: reset(c))
ok(news() is None, "a new password cuts off phones signed in with the old one")
mem = User(mem.email, password="new-password-1")

# invites that can be managed
invite = lambda by, team, role: by.rpc("add_person", p_email=mail("late"), p_name="Late", p_team=team, p_role=role)
first, second = invite(head, APP, "member"), invite(head, APP, "volunteer")
denied("the earlier of two codes", lambda: User(mail("late"), first))
waiting = head.rpc("pending_invites", p_team=APP)
ok([(w["email"], w["role"]) for w in waiting] == [(mail("late"), "volunteer")], "one invite per person and team")
ok(mem.rpc("pending_invites", p_team=APP) == [] and robo.rpc("pending_invites", p_team=APP) == [], "only people who could have sent it see it")
denied("member takes over an invite", lambda: mem.rpc("reissue_invite", p_id=waiting[0]["id"]))
third = head.rpc("reissue_invite", p_id=waiting[0]["id"])
denied("the code before a new one was made", lambda: User(mail("late"), second))
for_web = invite(org, WEB, "head")
late_joiner = User(mail("late"), third)
denied("someone else's code", lambda: mem.rpc("redeem_code", p_code=for_web), "not for your email")
late_joiner.rpc("redeem_code", p_code=for_web.lower())
ok(seen(late_joiner)["Web Development"] == "head" and seen(late_joiner)["App Development"] == "volunteer", "a second code adds the second team")
denied("the same code twice", lambda: late_joiner.rpc("redeem_code", p_code=for_web))
org.rpc("add_person", p_email=mail("gone"), p_name="Gone", p_team=WEB, p_role="pc")
ok(late_joiner.rpc("pending_invites", p_team=WEB) == [], "a head cannot touch an invite above them")
gone = org.rpc("pending_invites", p_team=WEB)[0]["id"]
denied("a head cancels it", lambda: late_joiner.rpc("cancel_invite", p_id=gone))
org.rpc("cancel_invite", p_id=gone)
ok(org.rpc("pending_invites", p_team=WEB) == [], "cancelled")
denied("adding without a role", lambda: org.rpc("add_person", p_email=mail("x"), p_name="X", p_team=WEB, p_role=None), "below your own role")
ok(org.rpc("add_person", p_email=mail("late"), p_name="", p_team=ENV, p_role="member") is None, "added straight away")
ok(any(x["title"] == "You were added to Team Envision" and x["ref_id"] == ENV for x in late_joiner.get("notifications")), "and told about it")

# approvers
ok(org.rpc("office_holders") == [], "only admins see who holds an office")
ok({(x["id"], x["office"]) for x in admin.rpc("office_holders")} >= {(admin.id, "admin"), (qh.id, "qa_head"), (fac.id, "faculty")}, "admin sees them all")
denied("organiser removes an approver", lambda: org.rpc("remove_office", p_target=fac.id, p_office="faculty"))
denied("removing yourself as admin", lambda: admin.rpc("remove_office", p_target=admin.id, p_office="admin"), "Another admin")
admin.rpc("remove_office", p_target=fac.id, p_office="faculty")
ok(fac.get("offices") == [], "office removed")

# names
mem.patch(f"profiles?id=eq.{mem.id}", name="Mem Two")
ok(mem.get(f"profiles?id=eq.{mem.id}")[0]["name"] == "Mem Two", "fixing your own name")
denied("renaming someone else", lambda: mem.patch(f"profiles?id=eq.{head.id}", name="X"))

# nothing else can be called
can_call = lambda who: set(sql(f"select p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('{who}', p.oid, 'execute')").split())
ok(can_call("anon") == {"redeem_reset", "news"}, f"signed out: {can_call('anon')}")
ok(can_call("authenticated") == set("my_role can_view_request add_person set_role remove_member issue_reset create_team create_task set_task_status mark_read my_teams "
    "team_people apply_request decide_requests cancel_request to_approve redeem_reset news register_device forget_device pending_invites reissue_invite cancel_invite "
    "redeem_code office_holders remove_office".split()), f"signed in: {can_call('authenticated')}")

# leaving cuts access at once
head.rpc("remove_member", p_team=APP, p_target=vol.id)
ok(vol.get(f"messages?team_id=eq.{APP}") == [], "removed member loses chat")
print(f"{passed} checks passed")
