import 'dart:async';
import 'dart:convert';

import 'package:aaruush_crew/models.dart';
import 'package:aaruush_crew/session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Wednesday 23 December 2026, 5:18 PM.
final demoNow = DateTime(2026, 12, 23, 17, 18);
String _iso(DateTime d) => d.toUtc().toIso8601String();
DateTime at(int day, int h, [int m = 0]) => DateTime(2026, 12, 23 + day, h, m);

/// Real fonts, so text in tests has its true size.
Future<void> loadFonts() async {
  for (final f in jsonDecode(await rootBundle.loadString('FontManifest.json')) as List) {
    final l = FontLoader(f['family']);
    for (final x in f['fonts']) {
      l.addFont(rootBundle.load(x['asset']));
    }
    await l.load();
  }
}

/// A person's whole workspace, held in memory. Writes change it the way the server would.
class DemoSession extends Session {
  DemoSession({this.role = 'organiser', this.empty = false}) {
    clock = () => demoNow;
    fill();
  }
  final String role;
  final bool empty;
  final calls = <String>[];
  bool fail = false;

  /// What adding a person gives back. Null: they already have a login.
  String? code = 'K7QMW2XA';

  @override
  String get me => 'me';

  static const names = {'me': 'Aarav', 'p1': 'Ananya Rao', 'p2': 'Karthik S', 'p3': 'Meera Iyer', 'p4': 'Rahul Verma', 'p5': 'Sanjana Krishnan', 'p6': 'Dev Patel', 'p7': 'Ishaan Gupta'};

  static Json teamRow(String id, String name, String kind, {String? parent, String role = 'organiser', bool direct = true, String? last, String by = 'Ananya Rao', DateTime? at, int unread = 0}) =>
      {'id': id, 'name': name, 'kind': kind, 'parent_id': parent, 'role': role, 'direct': direct, 'last_body': last, 'last_sender': last == null ? null : by, 'last_at': last == null ? null : _iso(at!), 'unread': unread};

  static Json meetingRow(String id, String title, DateTime s, DateTime e,
          {String team = 'env', bool online = false, String place = 'Tech Park, 704', List<String> agenda = const [], List<String> bring = const [], bool cancelled = false, String by = 'p1', Map<String, bool> rsvps = const {}}) =>
      {
        'id': id, 'team_id': team, 'title': title, 'online': online, 'place': place, 'starts_at': _iso(s), 'ends_at': _iso(e), 'agenda': agenda, 'prerequisites': bring, 'cancelled': cancelled,
        'created_by': by, 'rsvps': [for (final r in rsvps.entries) {'profile_id': r.key, 'going': r.value, 'profiles': {'name': names[r.key]}}],
      };

  static Json taskRow(String id, String title, {DateTime? due, String status = 'todo', List<String> who = const ['me'], String team = 'env', String details = ''}) =>
      {'id': id, 'team_id': team, 'title': title, 'details': details, 'due_at': due == null ? null : _iso(due), 'status': status, 'task_assignees': [for (final w in who) {'profile_id': w, 'profiles': {'name': names[w]}}]};

  static Json requestRow(String id, String kind, DateTime s, DateTime e, String reason, {String who = 'me', String status = 'pending', String? stage, List<Json> events = const [], List<Json> classes = const []}) => {
        'id': id, 'kind': kind, 'applicant_id': who, 'team_id': 'env', 'starts_at': _iso(s), 'ends_at': _iso(e), 'reason': reason, 'classes': classes, 'applicant_name': names[who],
        'reg_no': 'RA00000000000${who.codeUnitAt(who.length - 1)}', 'hostel': 'Paari', 'room': '512', 'status': status, 'stage': stage, 'request_events': events,
      };
  static Json eventRow(String action, String actor, DateTime at, {String? stage, String note = ''}) => {'stage': stage, 'action': action, 'actor_name': actor, 'note': note, 'at': _iso(at)};

  static Json noteRow(int id, String title, String body, String kind, String ref, DateTime at, {bool read = true}) =>
      {'id': id, 'title': title, 'body': body, 'kind': kind, 'ref_id': ref, 'read': read, 'created_at': _iso(at)};

  void fill() {
    name.value = 'Aarav';
    details.value = {'email': 'aarav@example.com', 'reg_no': empty ? '' : 'RA0000000000101', 'phone': empty ? '' : '00000 12345', 'hostel': empty ? '' : 'Paari', 'room': empty ? '' : '512'};
    offices.value = [if (role == 'organiser') Office.admin];
    flows.value = {
      for (final k in ['late', 'overnight']) k: ['head', 'organiser', 'qa_head', 'qa_organiser', 'secretary', 'faculty'],
      'od': ['head', 'organiser', 'faculty'],
    };
    ready.value = true;
    teams.value = [
      Team(teamRow('env', 'Team Envision', 'team', role: role, last: empty ? null : 'Chassis is back from the laser cutter, looks clean', at: at(0, 16, 52), unread: empty ? 0 : 3)),
      if (!empty) ...[
        Team(teamRow('emb', 'Embedded Systems & Mechatronics', 'division', parent: 'env', role: role, last: 'I have two spare L298N boards', by: 'Dev Patel', at: at(0, 11, 5), unread: 0)),
        Team(teamRow('web', 'Web Development', 'division', parent: 'env', role: role, direct: false, last: 'Pushed the schedule page', by: 'Meera Iyer', at: at(-1, 21, 14))),
        Team(teamRow('line', 'Line follower crew', 'event', parent: 'emb', role: role)),
        if (role == 'organiser') Team(teamRow('robo', 'Robogyan', 'domain', direct: false)),
        if (role == 'organiser') Team(teamRow('qa', 'Quality Assurance', 'committee', direct: false)),
      ],
    ];
    if (empty) return;
    meetings.value = [
      Meeting(meetingRow('old', 'Sponsor call', at(-3, 19), at(-3, 20), online: true, place: 'meet.google.com/abc-defg-hij', by: 'me')),
      Meeting(meetingRow('m0', 'Morning stand-up', at(0, 9), at(0, 9, 30), online: true, place: 'meet.google.com/abc-defg-hij')),
      Meeting(meetingRow('m1', 'Track build review', at(0, 18), at(0, 19),
          agenda: ['Track surface and joints', 'Line sensor test results', 'Who carries what to the venue'],
          bring: ['Laptop with the latest firmware', 'Track drawings', 'Multimeter'],
          rsvps: {'me': true, 'p1': true, 'p2': true, 'p3': true, 'p4': false, 'p5': true, 'p6': true, 'p7': true})),
      Meeting(meetingRow('m2', 'Design sync with Outreach', at(0, 21), at(0, 21, 45), online: true, place: 'https://meet.google.com/xyz-uvwx-rst', bring: ['Poster drafts'])),
      Meeting(meetingRow('m3', 'Budget sign-off', at(1, 11), at(1, 12, 30), bring: ['Receipts so far'], place: 'Dean office')),
      Meeting(meetingRow('m4', 'Venue walk-through', at(3, 16), at(3, 17), place: 'Mini Hall 2')),
      Meeting(meetingRow('m5', 'Soldering night', at(5, 20), at(5, 23), team: 'emb', place: 'Mechatronics lab', cancelled: true)),
      Meeting(meetingRow('m6', 'Volunteer briefing', at(9, 17), at(9, 18), place: 'TP Ganesan Auditorium')),
    ];
    tasks.value = [
      CrewTask(taskRow('t1', 'Order 5 mm acrylic for the track walls', due: at(-1, 18), details: 'Two sheets, 600 x 900. Quote is at https://robu.in/acrylic so ask them for the student price.')),
      CrewTask(taskRow('t2', 'Write the rules page for line follower', due: at(0, 21), status: 'doing', team: 'emb')),
      CrewTask(taskRow('t3', 'Book the 3D printer for Friday', due: at(1, 12), who: ['me', 'p6'])),
      CrewTask(taskRow('t4', 'Collect ID card photos', who: ['p5'])),
      CrewTask(taskRow('t5', 'Label the power supplies', status: 'done', who: ['p2'])),
    ];
    passes.value = [
      Pass(requestRow('r1', 'late', at(0, 16), at(0, 23, 30), 'Track testing at Tech Park before the review', status: 'approved', events: [
        eventRow('applied', 'Aarav', at(-1, 18, 5)),
        eventRow('approved', 'Asha Menon', at(-1, 18, 40), stage: 'qa_head'),
        eventRow('approved', 'Vikram Shah', at(-1, 19, 12), stage: 'qa_organiser'),
        eventRow('approved', 'Nisha Pillai', at(-1, 20, 3), stage: 'secretary'),
        eventRow('approved', 'Dr. R. Kumar', at(-1, 21, 30), stage: 'faculty'),
      ])),
      Pass(requestRow('r2', 'overnight', at(4, 21), at(5, 7), 'Final assembly of the arena', stage: 'secretary', events: [
        eventRow('applied', 'Aarav', at(0, 10, 5)),
        eventRow('approved', 'Asha Menon', at(0, 11, 20), stage: 'qa_head'),
        eventRow('approved', 'Vikram Shah', at(0, 12, 2), stage: 'qa_organiser', note: 'Carry your ID card'),
      ])),
      Pass(requestRow('r3', 'od', at(-6, 9), at(-6, 13), 'Volunteer registration desk', status: 'rejected', classes: [{'name': 'Control Systems', 'faculty': 'Dr. Latha'}], events: [
        eventRow('applied', 'Aarav', at(-8, 9)),
        eventRow('rejected', 'Dr. R. Kumar', at(-7, 9), stage: 'faculty', note: 'Too close to the cycle test'),
      ])),
    ];
    toApprove.value = [
      Pass(requestRow('a1', 'late', at(0, 20), at(0, 23), 'Arena wiring', who: 'p2', stage: 'head', events: [eventRow('applied', 'Karthik S', at(0, 14))])),
      Pass(requestRow('a2', 'od', at(1, 9), at(1, 13), 'Carrying equipment to the venue', who: 'p5', stage: 'head', classes: [{'name': 'Thermodynamics', 'faculty': 'Dr. Bose'}], events: [eventRow('applied', 'Sanjana Krishnan', at(0, 15))])),
    ];
    notes.value = [
      Note(noteRow(9, 'New meeting: Design sync with Outreach', 'Team Envision, today 9:00 PM. Bring: Poster drafts', 'meeting', 'm2', at(0, 17, 6), read: false)),
      Note(noteRow(8, 'Approval needed: Sanjana Krishnan', 'OD, 24 Dec', 'request', 'a2', at(0, 15), read: false)),
      Note(noteRow(7, 'New task: Book the 3D printer for Friday', 'Due 24 Dec, 12:00 PM', 'task', 't3', at(0, 11, 40))),
      Note(noteRow(6, 'Your late permit was approved', '', 'request', 'r1', at(-1, 21, 30))),
      Note(noteRow(5, 'Cancelled: Soldering night', 'Embedded Systems & Mechatronics, 28 Dec, 8:00 PM', 'meeting', 'm5', at(-1, 13, 2))),
    ];
    prepared.value = {'m1': {'Track drawings'}};
  }

  Future<void> _write(String what) async {
    calls.add(what);
    if (fail) throw TimeoutException(what);
  }

  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> refreshAll() async {}
  @override
  Future<void> refreshTeams() async {}
  @override
  Future<void> signIn(String email, String password) => _write('signIn $email $password');
  @override
  Future<bool> join(String email, String password, String code) async {
    await _write('join $email $password $code');
    return true;
  }

  @override
  Future<void> resetPassword(String email, String password, String code) => _write('reset $email $password $code');
  @override
  Future<void> markNotesRead() => _write('read');
  @override
  Future<void> saveMeeting(Json row, {String? id, String? teamId}) => _write('meeting ${id ?? 'new'} $teamId ${jsonEncode(row)}');
  @override
  Future<void> rsvp(Meeting m, bool going) => _write('rsvp ${m.id} $going');
  @override
  Future<void> setPrepared(Meeting m, String item, bool done) async {
    await _write('prep $item $done');
    prepared[m.id] = {...?prepared[m.id]?.where((x) => x != item), if (done) item};
  }

  @override
  Future<void> setTask(CrewTask t, String status) async {
    await _write('task ${t.id} $status');
    tasks.value = [for (final o in tasks) o.id == t.id ? t.withStatus(status) : o];
  }

  @override
  Future<List<Person>> people(String teamId) async => [
        for (final (id, role, direct) in [('me', this.role, true), ('p1', 'pc', true), ('p2', 'head', true), ('p3', 'head', true), ('p4', 'member', true), ('p5', 'member', true), ('p6', 'member', false), ('p7', 'volunteer', true)])
          Person({'id': id, 'name': names[id], 'role': role, 'direct': direct}),
      ];
  @override
  Future<List<Invite>> invites(String? teamId) async =>
      [Invite({'id': 'i1', 'name': 'Nikhil Joseph', 'email': 'nikhil@example.com', 'role': teamId == null ? null : 'volunteer', 'office': teamId == null ? 'secretary' : null, 'expires_at': _iso(at(12, 10))})];
  @override
  Future<List<OfficeHolder>> officeHolders() async => [(id: 'me', name: 'Aarav', office: Office.admin), (id: 'p1', name: 'Asha Menon', office: Office.qa_head)];
  @override
  Future<String?> addPerson(String email, String name, {String? teamId, Role? role, Office? office}) async {
    await _write('add $email $name ${role?.name ?? office?.name}');
    return code;
  }

  @override
  Future<Pass?> pass(String id) async => [...passes, ...toApprove].where((p) => p.id == id).firstOrNull;
  @override
  Future<void> decide(List<String> ids, bool approve, String note) => _write('decide ${ids.join(',')} $approve $note');
  @override
  Future<String> apply(String kind, String teamId, DateTime starts, DateTime ends, String reason, List<Json> classes) async {
    await _write('apply $kind $starts $ends $reason');
    return 'new';
  }

  @override
  Stream<List<Message>> chat(String teamId) => Stream.value([
        for (final (i, (who, body, t)) in [
          ('p1', 'Chassis is back from the laser cutter, looks clean', at(0, 16, 52)),
          ('p1', 'Pickup is at gate 3', at(0, 16, 50)),
          ('p2', 'On my way with the van', at(0, 16, 44)),
          ('me', 'Perfect. Can someone bring the hex keys to the 6 PM review?', at(0, 16, 41)),
          ('me', 'And here is the sheet: docs.google.com/spreadsheets/d/abc', at(0, 16, 40)),
          ('p3', 'Poster drafts are ready for tonight', at(-1, 21, 12)),
        ].indexed)
          Message({'id': '$i', 'sender_id': who, 'sender_name': names[who], 'body': body, 'created_at': _iso(t)}),
      ]);
  @override
  Future<void> markRead(String teamId) async {}
  @override
  Future<String> send(String teamId, String body) async {
    await _write('send $body');
    return 'sent';
  }
}

/// Lets animations finish without waiting on ones that never end.
Future<void> settle(WidgetTester t, [int ms = 2600]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}
