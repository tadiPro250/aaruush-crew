import 'package:intl/intl.dart';

typedef Json = Map<String, dynamic>;

/// The time right now. Tests and the demo swap it for a fixed one.
DateTime Function() clock = DateTime.now;

DateTime _t(dynamic v) => DateTime.parse(v as String).toLocal();
DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);
bool sameDay(DateTime a, DateTime b) => dayOf(a) == dayOf(b);

/// Dates apart, whatever the time of day.
int _days(DateTime from, DateTime to) => DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

String fmtDay(DateTime d) =>
    switch (_days(clock(), d)) { 0 => 'Today', 1 => 'Tomorrow', -1 => 'Yesterday', _ => DateFormat('EEE d MMM').format(d) };

String fmtTime(DateTime d) => DateFormat('h:mm a').format(d);
String fmtWhen(DateTime d) => '${fmtDay(d)}, ${fmtTime(d)}';

/// The same words inside a sentence: "today", but still "Thu 24 Dec".
String inline(String when) => when.startsWith(RegExp('To|Yes')) ? when[0].toLowerCase() + when.substring(1) : when;

/// "Just now", "12 min ago", then the time of day.
String fmtAgo(DateTime d) {
  final m = clock().difference(d).inMinutes;
  return m < 1 ? 'Just now' : m < 60 ? '$m min ago' : fmtTime(d);
}

/// "5:00 to 6:00 PM", or "11:30 AM to 1:00 PM" when it crosses noon.
String fmtRange(DateTime a, DateTime b) =>
    '${(a.hour < 12) == (b.hour < 12) && sameDay(a, b) ? DateFormat('h:mm').format(a) : fmtTime(a)} to ${fmtTime(b)}';

/// "42 min", "3 h 20 min", "2 days". Rounds up, so it never says 0 while there is time left.
String fmtSpan(Duration d) {
  final m = (d.inSeconds / 60).ceil();
  if (m < 60) return '$m min';
  if (m < 24 * 60) return m % 60 == 0 || m >= 600 ? '${(m / 60).round()} h' : '${m ~/ 60} h ${m % 60} min';
  return _plural((m / 1440).round());
}

String _plural(int days) => days == 1 ? '1 day' : '$days days';

/// "in 42 min", "in 3 h 20 min". From a day ahead it counts dates, so what is called tomorrow is never "in 2 days".
String fmtIn(DateTime then, DateTime now) => then.difference(now).inHours < 24 ? 'in ${fmtSpan(then.difference(now))}' : 'in ${_plural(_days(now, then))}';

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
        lastAt = j['last_at'] == null ? null : _t(j['last_at']),
        unread = j['unread'];
  final String id, name, kind;
  final String? parentId, lastBody, lastSender;
  final DateTime? lastAt;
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

/// Someone who has been given a code but has not used it yet.
class Invite {
  Invite(Json j)
      : id = j['id'],
        name = j['name'],
        email = j['email'],
        role = j['role'] == null ? null : Role.values.byName(j['role']),
        office = j['office'] == null ? null : Office.values.byName(j['office']),
        expires = _t(j['expires_at']);
  final String id, name, email;
  final Role? role;
  final Office? office;
  final DateTime expires;
}

typedef OfficeHolder = ({String id, String name, Office office});

typedef Rsvp = ({String name, bool going});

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
        bring = List<String>.from(j['prerequisites'] ?? const []),
        cancelled = j['cancelled'],
        createdBy = j['created_by'],
        rsvps = {
          for (final r in j['rsvps'] as List) r['profile_id'] as String: (name: (r['profiles']?['name'] ?? '') as String, going: r['going'] as bool)
        };
  final String id, teamId, title, place;
  final String? createdBy;
  final bool online, cancelled;
  final DateTime starts, ends;
  final List<String> agenda;

  /// What to bring or prepare.
  final List<String> bring;
  final Map<String, Rsvp> rsvps;

  bool get live => !cancelled && !clock().isBefore(starts) && clock().isBefore(ends);
  bool get over => cancelled || !clock().isBefore(ends);
  String get where => online ? 'Online' : place;

  /// The joining link, if it is one a browser can open.
  Uri? get link {
    if (!online || place.trim().isEmpty) return null;
    final u = Uri.tryParse(place.contains('://') ? place.trim() : 'https://${place.trim()}');
    return u != null && {'https', 'http'}.contains(u.scheme) && u.host.contains('.') ? u : null;
  }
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
  CrewTask._(CrewTask t, this.status)
      : id = t.id,
        teamId = t.teamId,
        title = t.title,
        details = t.details,
        due = t.due,
        assignees = t.assignees;
  final String id, teamId, title, details, status;
  final DateTime? due;
  final Map<String, String> assignees;
  bool get done => status == 'done';
  bool get overdue => !done && due != null && due!.isBefore(clock());
  CrewTask withStatus(String s) => CrewTask._(this, s);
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
  bool get over => !clock().isBefore(ends);
  bool get pending => status == 'pending';
  bool get valid => status == 'approved' && !over;
  bool get inUse => valid && !clock().isBefore(starts);

  /// Still worth looking at: waiting, or approved and not finished.
  bool get active => !over && (pending || status == 'approved');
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
