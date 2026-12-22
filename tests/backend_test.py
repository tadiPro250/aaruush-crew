"""End-to-end rules check against the local stack: python3 tests/backend_test.py"""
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
reset = lambda code: call("POST", "/rest/v1/rpc/redeem_reset", {"p_email": mem.email, "p_code": code, "p_password": "new-password-1"})
denied("wrong reset code", lambda: reset("ZZZZZZZZ"))
reset(c)
denied("old password", lambda: User(mem.email))
ok(User(mem.email, password="new-password-1").id == mem.id, "new password works")
denied("reset code reuse", lambda: reset(c))

# leaving cuts access at once
head.rpc("remove_member", p_team=APP, p_target=vol.id)
ok(vol.get(f"messages?team_id=eq.{APP}") == [], "removed member loses chat")
print(f"{passed} checks passed")
