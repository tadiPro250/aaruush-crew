"""Fills the LOCAL database with made-up people so the app has something to show.
Run on a fresh database: supabase db reset && python3 tests/demo_data.py
Every login uses password123."""
from datetime import datetime, timedelta, timezone
from api import User, first_admin

IST = timezone(timedelta(hours=5, minutes=30))
today = datetime.now(IST).replace(hour=0, minute=0, second=0, microsecond=0)
at = lambda day, h, m=0: (today + timedelta(days=day, hours=h, minutes=m)).isoformat()

organiser = first_admin("organiser@demo.local", "Asha Demo")
teams = {t["name"]: t["id"] for t in organiser.get("teams?select=id,name")}
ENV, EMB, APP = teams["Team Envision"], teams["Embedded Systems & Mechatronics"], teams["App Development"]


def join(who, name, team=None, role=None, office=None):
    email = f"{who}@demo.local"
    code = organiser.rpc("add_person", p_email=email, p_name=name, p_team=team, p_role=role, p_office=office)
    u = User(email, code)
    u.patch(f"profile_details?profile_id=eq.{u.id}", reg_no="RA00000000" + str(len(who)).zfill(2), hostel="Demo Hostel", room="204")
    return u


head = join("head", "Ravi Demo", EMB, "head")
member = join("member", "Meera Demo", EMB, "member")
volunteer = join("volunteer", "Kiran Demo", EMB, "volunteer")
join("coordinator", "Divya Demo", ENV, "pc")
join("appdev", "Nikhil Demo", APP, "member")
qa_head, qa_org, secretary, faculty = (join(o, n, office=o) for o, n in (
    ("qa_head", "QA Head Demo"), ("qa_organiser", "QA Organiser Demo"), ("secretary", "Secretary Demo"), ("faculty", "Faculty Demo")))
crew = organiser.rpc("create_team", p_name="Line follower crew", p_kind="event", p_parent=EMB)
for u in (member, volunteer):
    organiser.rpc("add_person", p_email=u.email, p_name="", p_team=crew, p_role="volunteer")

head.post("meetings", team_id=EMB, title="Track build review", online=False, place="Mini Hall 2", starts_at=at(1, 17), ends_at=at(1, 18),
          agenda=["Finalise the arena size", "Motor driver spares", "Who stays back on Friday"], prerequisites=["Arena drawing", "Multimeter"])
soon = lambda minutes: (datetime.now(IST) + timedelta(minutes=minutes)).isoformat()
head.post("meetings", team_id=EMB, title="Sensor board check", online=True, place="https://meet.google.com/", starts_at=soon(42), ends_at=soon(102),
          agenda=["Boards that failed", "Order more connectors"], prerequisites=["Laptop with the latest firmware", "Your sensor board", "Multimeter"])
organiser.post("meetings", team_id=ENV, title="Envision weekly sync", online=True, place="https://meet.google.com/", starts_at=at(2, 20), ends_at=at(2, 20, 45),
               agenda=["Division updates", "Website freeze date"])
head.rpc("create_task", p_team=EMB, p_title="Solder six sensor boards", p_details="Use the new layout. Test each one before handing over.", p_due=at(2, 18), p_assignees=[volunteer.id, member.id])
head.rpc("create_task", p_team=EMB, p_title="Book the lab for Friday", p_details="", p_due=at(1, 12), p_assignees=[member.id])
for u, text in ((head, "Arena sheets arrive tomorrow morning"), (member, "I can collect them from the gate"), (volunteer, "I'll help carry, free after 10"), (head, "Great, thanks both")):
    u.post("messages", team_id=EMB, body=text)

late = volunteer.rpc("apply_request", p_kind="late", p_team=EMB, p_starts=at(1, 21), p_ends=at(1, 23, 30), p_reason="Arena setup for the line follower event")
head.rpc("decide_requests", p_ids=[late], p_approve=True)
done = volunteer.rpc("apply_request", p_kind="overnight", p_team=EMB, p_starts=at(4, 20), p_ends=at(5, 7), p_reason="Overnight stage and arena build")
for u in (head, organiser, qa_head, qa_org, secretary, faculty):
    u.rpc("decide_requests", p_ids=[done], p_approve=True)
volunteer.rpc("apply_request", p_kind="od", p_team=EMB, p_starts=at(1, 8), p_ends=at(1, 12), p_reason="Collecting arena material",
              p_classes=[{"name": "Control Systems", "faculty": "Dr Demo"}])
member.rpc("apply_request", p_kind="late", p_team=EMB, p_starts=at(1, 21), p_ends=at(1, 23), p_reason="Testing sensor boards")
print("Sign in as organiser / head / member / volunteer / faculty @demo.local, password123")
