import 'package:intl/intl.dart';

typedef Json = Map<String, dynamic>;

DateTime _t(dynamic v) => DateTime.parse(v as String).toLocal();
String fmtDay(DateTime d) {
  final now = DateTime.now();
  final days = DateTime(d.year, d.month, d.day).difference(DateTime(now.year, now.month, now.day)).inHours / 24;
  return switch (days.round()) { 0 => 'Today', 1 => 'Tomorrow', -1 => 'Yesterday', _ => DateFormat('EEE d MMM').format(d) };
}

String fmtTime(DateTime d) => DateFormat('h:mm a').format(d);
String fmtWhen(DateTime d) => '${fmtDay(d)}, ${fmtTime(d)}';

/// Order matters: later roles outrank earlier ones, same as team_role in the database.
enum Role {
  volunteer('Volunteer'),
  member('Member'),
  head('Head'),
  pc('Project coordinator'),
  organiser('Organiser');

  const Role(this.label);
  final String label;
  bool get leads => index >= head.index;

  /// Roles this one may hand out.
  List<Role> get grantable => this == organiser ? values : leads ? values.sublist(0, index) : const [];
}

enum Office {
  admin('Admin'),
  qa_head('QA head'), // ignore: constant_identifier_names
  qa_organiser('QA organiser'), // ignore: constant_identifier_names
  secretary('Secretary'),
  faculty('Faculty coordinator');

  const Office(this.label);
  final String label;
}

const stageLabels = {
  'head': 'Head',
  'organiser': 'Organiser',
  'qa_head': 'QA head',
  'qa_organiser': 'QA organiser',
  'secretary': 'Secretary',
  'faculty': 'Faculty',
};

class Team {
  Team(Json j)
      : id = j['id'],
        name = j['name'],
        kind = j['kind'],
        parentId = j['parent_id'],
        role = Role.values.byName(j['role']),
        direct = j['direct'],
        lastBody = j['last_body'],
        lastSender = j['last_sender'],
        unread = j['unread'];
  final String id, name, kind;
  final String? parentId, lastBody, lastSender;
  final Role role;

  /// False when it is only visible because of a role in a parent team.
  final bool direct;
  final int unread;
}

class Person {
  Person(Json j)
      : id = j['id'],
        name = j['name'],
        role = Role.values.byName(j['role']),
        direct = j['direct'];
  final String id, name;
  final Role role;
  final bool direct;
}

class Meeting {
  Meeting(Json j)
      : id = j['id'],
        teamId = j['team_id'],
        title = j['title'],
        online = j['online'],
        place = j['place'],
        starts = _t(j['starts_at']),
        ends = _t(j['ends_at']),
        agenda = List<String>.from(j['agenda']),
        cancelled = j['cancelled'],
        rsvps = {for (final r in j['rsvps'] as List) r['profile_id'] as String: r['going'] as bool};
  final String id, teamId, title, place;
  final bool online, cancelled;
  final DateTime starts, ends;
  final List<String> agenda;
  final Map<String, bool> rsvps;
  int get going => rsvps.values.where((g) => g).length;
}

class CrewTask {
  CrewTask(Json j)
      : id = j['id'],
        teamId = j['team_id'],
        title = j['title'],
        details = j['details'],
        due = j['due_at'] == null ? null : _t(j['due_at']),
        status = j['status'],
        assignees = {for (final a in j['task_assignees'] as List) a['profile_id'] as String: a['profiles']['name'] as String};
  final String id, teamId, title, details, status;
  final DateTime? due;
  final Map<String, String> assignees;
  bool get done => status == 'done';
  bool get overdue => !done && due != null && due!.isBefore(DateTime.now());
}

class PassEvent {
  PassEvent(Json j)
      : stage = j['stage'],
        action = j['action'],
        actor = j['actor_name'],
        note = j['note'],
        at = _t(j['at']);
  final String? stage;
  final String action, actor, note;
  final DateTime at;
}

const kindLabels = {'late': 'Late permit', 'overnight': 'Overnight pass', 'od': 'OD'};

class Pass {
  Pass(Json j)
      : id = j['id'],
        kind = j['kind'],
        applicantId = j['applicant_id'],
        teamId = j['team_id'],
        starts = _t(j['starts_at']),
        ends = _t(j['ends_at']),
        reason = j['reason'],
        classes = List<Json>.from(j['classes']),
        name = j['applicant_name'],
        regNo = j['reg_no'],
        hostel = j['hostel'],
        room = j['room'],
        status = j['status'],
        stage = j['stage'],
        events = [for (final e in (j['request_events'] as List? ?? const [])) PassEvent(e)]..sort((a, b) => a.at.compareTo(b.at));
  final String id, kind, applicantId, teamId, reason, name, regNo, hostel, room, status;
  final String? stage;
  final DateTime starts, ends;
  final List<Json> classes;
  final List<PassEvent> events;
  String get label => kindLabels[kind]!;
  String get when => fmtDay(starts) == fmtDay(ends)
      ? '${fmtDay(starts)}, ${fmtTime(starts)} to ${fmtTime(ends)}'
      : '${fmtWhen(starts)} to ${fmtWhen(ends)}';
}

class Note {
  Note(Json j)
      : id = j['id'],
        title = j['title'],
        body = j['body'],
        kind = j['kind'],
        refId = j['ref_id'],
        read = j['read'],
        at = _t(j['created_at']);
  final int id;
  final String title, body, kind;
  final String? refId;
  final bool read;
  final DateTime at;
}

class Message {
  Message(Json j)
      : id = j['id'],
        senderId = j['sender_id'],
        sender = j['sender_name'],
        body = j['body'],
        at = _t(j['created_at']);
  final String id, sender, body;
  final String? senderId;
  final DateTime at;
}
