import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' show ClientException;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Session;

import 'models.dart';
import 'phone.dart';

SupabaseClient get _db => Supabase.instance.client;
Session get session => Get.find<Session>();

/// Turns any failure into something a person can act on.
String friendly(Object e) {
  if (e is AuthException) {
    if (e.message.contains('Database error saving new user') || e.message.contains('invite_invalid')) {
      return 'That code does not match this email, or it has expired. Ask your head for a new one.';
    }
    if (e is AuthRetryableFetchException) return "Can't reach the server. Check your connection.";
    if (e.code == 'user_already_exists') return 'This email already has an account. Sign in instead.';
    if (e.code == 'invalid_credentials') return 'Wrong email or password.';
    if (e.code == 'over_request_rate_limit') return 'Too many tries. Wait a minute and try again.';
    return e.message;
  }
  if (e is PostgrestException) {
    if (e.code == 'P0001') return e.message; // raised by our own database functions
    if (e.code == '42501') return "Your role doesn't allow that.";
    if (e.code == '23505') return 'That already exists.';
    return 'That could not be saved. Check the details and try again.';
  }
  if (e is SocketException || e is ClientException || e is TimeoutException) return "Can't reach the server. Check your connection.";
  return 'Something went wrong. Try again.';
}

/// Everything the signed-in person can see and do. The server decides what is allowed; this holds a copy
/// and is the only place that talks to it, so screens never make a request themselves.
class Session extends GetxService {
  final ready = false.obs;
  final error = RxnString();
  final name = ''.obs;
  final details = <String, dynamic>{}.obs;
  final offices = <Office>[].obs;
  final teams = <Team>[].obs;
  final meetings = <Meeting>[].obs;
  final tasks = <CrewTask>[].obs;
  final passes = <Pass>[].obs;
  final toApprove = <Pass>[].obs;
  final notes = <Note>[].obs;
  final flows = <String, List<String>>{}.obs;

  /// Prerequisites this person has ticked off, by meeting.
  final prepared = <String, Set<String>>{}.obs;

  /// Something new arrived while the app was open.
  void Function(Note)? onNews;

  RealtimeChannel? _channel;
  Timer? _soon;
  int _run = 0;
  bool _registered = false;

  String get me => _db.auth.currentUser!.id;
  bool get isAdmin => offices.contains(Office.admin);
  bool get leadsAny => teams.any((t) => t.role.leads);
  Team? team(String id) => teams.firstWhereOrNull((t) => t.id == id);
  int get unreadNotes => notes.where((n) => !n.read).length;
  List<CrewTask> get myTasks => tasks.where((t) => !t.done && t.assignees.containsKey(me)).toList();

  /// Belongs on this person's own schedule, rather than one they can merely see because they oversee the team.
  bool concerns(Meeting m) => m.rsvps.containsKey(me) || m.createdBy == me || (team(m.teamId)?.direct ?? false);
  bool declined(Meeting m) => m.rsvps[me]?.going == false;

  /// This person's meetings that are still ahead or happening now, soonest first.
  List<Meeting> get upcoming => meetings.where((m) => !m.over && concerns(m) && !declined(m)).toList();

  // ───────── account ─────────
  Future<void> signIn(String email, String password) => _db.auth.signInWithPassword(email: email, password: password);

  /// True once signed in. False only if the server is set to confirm emails, which this app does not need. See README.
  Future<bool> join(String email, String password, String code) async =>
      (await _db.auth.signUp(email: email, password: password, data: {'code': code})).session != null;

  Future<void> resetPassword(String email, String password, String code) async {
    await _db.rpc('redeem_reset', params: {'p_email': email, 'p_code': code, 'p_password': password});
    await signIn(email, password);
  }

  Future<void> signOut() async {
    final token = (await SharedPreferences.getInstance()).getString('device');
    if (token != null) await _db.rpc('forget_device', params: {'p_token': token}).timeout(const Duration(seconds: 4)).catchError((_) {});
    try {
      await _db.auth.signOut();
    } on AuthException {
      // Offline, most likely. The login is already gone from this phone.
    }
  }

  // ───────── loading ─────────
  Future<void> start() async {
    await refreshAll();
    if (_db.auth.currentUser == null || _channel != null) return;
    // Every change that matters to someone also writes them a notification, so that is the one signal to watch.
    _channel = _db
        .channel('crew')
        .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'notifications',
            filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'profile_id', value: me),
            callback: (_) {
              if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) Phone.pull();
              _later(refreshAll);
            })
        .onPostgresChanges(
            event: PostgresChangeEvent.insert, schema: 'public', table: 'messages', callback: (_) => _later(refreshTeams))
        .subscribe();
  }

  /// Back on screen. Live updates stop while the phone sleeps, so catch up, and register this phone again
  /// in case the server has forgotten it: without that its reminders would stay silent.
  Future<void> resume() {
    _registered = false;
    return refreshAll();
  }

  void _later(Future<void> Function() f) {
    // A pending full refresh already covers teams, so never let a chat message replace it.
    if (f == refreshTeams && (_soon?.isActive ?? false)) return;
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 400), () => f().catchError((_) {}));
  }

  Future<void> stop() async {
    _soon?.cancel();
    _run++;
    // However the login ended, this phone must stop showing its reminders.
    _registered = false;
    await Phone.clear();
    await (await SharedPreferences.getInstance()).remove('device');
    final old = _channel;
    _channel = null;
    if (old != null) await _db.removeChannel(old);
    ready.value = false;
    name.value = '';
    details.clear();
    prepared.clear();
    for (final RxList l in [offices, teams, meetings, tasks, passes, toApprove, notes]) {
      l.clear();
    }
  }

  Future<void> refreshTeams() async {
    final run = _run;
    final rows = await _db.rpc('my_teams') as List;
    if (run == _run) teams.value = [for (final r in rows) Team(r)];
  }

  Future<void> refreshAll() async {
    final run = _run;
    try {
      final since = DateTime.now().subtract(const Duration(days: 30)).toUtc().toIso8601String();
      final r = await Future.wait<dynamic>([
        _db.from('profiles').select().eq('id', me).single(),
        _db.from('profile_details').select().single(),
        _db.from('offices').select(),
        _db.rpc('my_teams'),
        _db.from('meetings').select('*, rsvps(profile_id, going, profiles(name))').gte('ends_at', since).order('starts_at', ascending: true),
        _db.from('tasks').select('*, task_assignees(profile_id, profiles(name))').order('due_at', ascending: true),
        _db.from('requests').select('*, request_events(*)').eq('applicant_id', me).order('created_at').limit(50),
        _db.rpc('to_approve'),
        _db.from('notifications').select().order('created_at').limit(60),
        _db.from('flow_steps').select().order('position', ascending: true),
        _db.from('meeting_prep').select(),
      ]).timeout(const Duration(seconds: 20));
      if (run != _run) return; // signed out while loading
      final known = {for (final n in notes) n.id}, first = !ready.value;
      name.value = r[0]['name'];
      details.value = Json.from(r[1]);
      offices.value = [for (final o in r[2]) Office.values.byName(o['office'])];
      teams.value = [for (final t in r[3]) Team(t)];
      meetings.value = [for (final m in r[4]) Meeting(m)];
      tasks.value = [for (final t in r[5]) CrewTask(t)];
      passes.value = [for (final p in r[6]) Pass(p)];
      toApprove.value = [for (final p in r[7]) Pass(p)];
      notes.value = [for (final n in r[8]) Note(n)];
      final f = <String, List<String>>{}, prep = <String, Set<String>>{};
      for (final s in r[9]) {
        (f[s['kind']] ??= []).add(s['stage']);
      }
      for (final p in r[10]) {
        (prep[p['meeting_id']] ??= {}).add(p['item']);
      }
      flows.value = f;
      prepared.value = prep;
      error.value = null;
      ready.value = true;
      if (!first) {
        final fresh = notes.where((n) => !n.read && !known.contains(n.id) && !_mine(n)).toList();
        if (fresh.isNotEmpty) onNews?.call(fresh.first);
      }
      unawaited(syncPhone());
    } catch (e) {
      if (run != _run) return;
      error.value = friendly(e);
      if (ready.value) rethrow; // screens already have data: let the caller show a message
    }
  }

  /// A meeting this person just made themselves is not news to them.
  bool _mine(Note n) => n.kind == 'meeting' && meetings.any((m) => m.id == n.refId && m.createdBy == me);

  // ───────── the phone: reminders and background checks ─────────
  static const leads = {0: 'Off', 10: '10 min', 15: '15 min', 30: '30 min', 60: '1 hour'};
  final lead = 30.obs;

  Future<void> syncPhone() async {
    final prefs = await SharedPreferences.getInstance();
    lead.value = prefs.getInt('lead') ?? 30;
    var token = prefs.getString('device');
    if (token == null || !_registered) {
      final r = Random.secure();
      token ??= [for (var i = 0; i < 32; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
      try {
        await _db.rpc('register_device', params: {'p_token': token});
        await prefs.setString('device', token);
        _registered = true;
      } catch (_) {
        token = null; // reminders still work for what is loaded; background checks start once this succeeds
      }
    }
    await Phone.sync(
        meetings: upcoming.where((m) => m.starts.difference(clock()).inDays < 8).take(20).toList(),
        teamName: (m) => team(m.teamId)?.name ?? '',
        toBring: (m) => m.bring.where((b) => !(prepared[m.id]?.contains(b) ?? false)).toList(),
        lead: lead.value,
        lastNote: notes.fold(0, (a, n) => max(a, n.id)),
        unread: unreadNotes,
        token: token);
  }

  /// Whether this phone lets the app show notifications: 'granted', 'ask' or 'denied'.
  final access = 'granted'.obs;
  final hideAsk = false.obs;

  Future<void> checkAccess() async {
    hideAsk.value = (await SharedPreferences.getInstance()).getBool('hideAsk') ?? false;
    access.value = await Phone.permission();
  }

  Future<void> turnOnNotifications() async {
    if (access.value == 'ask') {
      access.value = await Phone.askPermission();
      if (access.value == 'granted') await syncPhone();
    } else if (access.value == 'denied') {
      await Phone.openSettings();
    }
  }

  Future<void> dismissAsk() async {
    hideAsk.value = true;
    await (await SharedPreferences.getInstance()).setBool('hideAsk', true);
  }

  Future<void> setLead(int minutes) async {
    lead.value = minutes;
    await (await SharedPreferences.getInstance()).setInt('lead', minutes);
    await syncPhone();
  }

  // ───────── appearance ─────────
  final look = ThemeMode.system.obs;
  Future<void> loadLook() async => look.value = ThemeMode.values.byName((await SharedPreferences.getInstance()).getString('look') ?? 'system');
  Future<void> setLook(ThemeMode m) async {
    look.value = m;
    await (await SharedPreferences.getInstance()).setString('look', m.name);
  }

  // ───────── notifications ─────────
  Future<void> markNotesRead() async {
    if (unreadNotes == 0) return;
    await _db.from('notifications').update({'read': true}).eq('read', false);
    final rows = await _db.from('notifications').select().order('created_at').limit(60);
    notes.value = [for (final n in rows) Note(n)];
    unawaited(syncPhone()); // takes the ones just read out of the phone's own list
  }

  // ───────── meetings ─────────
  Future<void> saveMeeting(Json row, {String? id, String? teamId}) =>
      id == null ? _db.from('meetings').insert({...row, 'team_id': teamId}) : _db.from('meetings').update(row).eq('id', id);
  Future<void> cancelMeeting(String id) => _db.from('meetings').update({'cancelled': true}).eq('id', id);
  Future<void> rsvp(Meeting m, bool going) => _db.from('rsvps').upsert({'meeting_id': m.id, 'profile_id': me, 'going': going});

  /// Ticks or unticks a prerequisite at once, then saves it. Puts it back if saving fails.
  Future<void> setPrepared(Meeting m, String item, bool done) async {
    void show(bool d) => prepared[m.id] = {...?prepared[m.id]?.where((x) => x != item), if (d) item};
    show(done);
    try {
      done
          ? await _db.from('meeting_prep').upsert({'meeting_id': m.id, 'item': item}, ignoreDuplicates: true)
          : await _db.from('meeting_prep').delete().eq('meeting_id', m.id).eq('item', item);
      unawaited(syncPhone());
    } catch (_) {
      show(!done);
      rethrow;
    }
  }

  // ───────── tasks ─────────
  bool canUpdate(CrewTask t) => t.assignees.containsKey(me) || (team(t.teamId)?.role.leads ?? false);

  Future<void> setTask(CrewTask t, String status) async {
    void show(CrewTask x) => tasks.value = [for (final o in tasks) o.id == x.id ? x : o];
    show(t.withStatus(status));
    try {
      await _db.rpc('set_task_status', params: {'p_task': t.id, 'p_status': status});
    } catch (_) {
      show(t);
      rethrow;
    }
  }

  Future<void> createTask(String teamId, String title, String details, DateTime? due, List<String> who) => _db.rpc('create_task', params: {
        'p_team': teamId,
        'p_title': title,
        'p_details': details,
        'p_due': due?.toUtc().toIso8601String(),
        'p_assignees': who,
      });
  Future<void> deleteTask(String id) => _db.from('tasks').delete().eq('id', id);

  // ───────── teams and people ─────────
  Future<List<Person>> people(String teamId) async =>
      [for (final p in await _db.rpc('team_people', params: {'p_team': teamId}) as List) Person(p)];

  /// People still holding an unused code. With no team: people invited as approvers.
  Future<List<Invite>> invites(String? teamId) async =>
      [for (final i in await _db.rpc('pending_invites', params: {'p_team': teamId}) as List) Invite(i)];

  /// Admins only: everyone with an office.
  Future<List<OfficeHolder>> officeHolders() async =>
      [for (final r in await _db.rpc('office_holders') as List) (id: r['id'] as String, name: r['name'] as String, office: Office.values.byName(r['office']))];
  Future<void> removeOffice(String who, Office office) => _db.rpc('remove_office', params: {'p_target': who, 'p_office': office.name});

  /// The join code, or null when they already have a login and were added straight away.
  Future<String?> addPerson(String email, String name, {String? teamId, Role? role, Office? office}) async => await _db.rpc('add_person', params: {
        'p_email': email,
        'p_name': name,
        'p_team': teamId,
        'p_role': role?.name,
        'p_office': office?.name,
      }) as String?;
  Future<String> newInviteCode(String inviteId) async => await _db.rpc('reissue_invite', params: {'p_id': inviteId}) as String;
  Future<void> cancelInvite(String inviteId) => _db.rpc('cancel_invite', params: {'p_id': inviteId});
  Future<void> redeemCode(String code) => _db.rpc('redeem_code', params: {'p_code': code});
  Future<void> setRole(String teamId, String who, Role role) =>
      _db.rpc('set_role', params: {'p_team': teamId, 'p_target': who, 'p_role': role.name});
  Future<void> removeMember(String teamId, String who) => _db.rpc('remove_member', params: {'p_team': teamId, 'p_target': who});
  Future<String> resetCode(String who) async => await _db.rpc('issue_reset', params: {'p_target': who}) as String;
  Future<void> createTeam(String name, String kind, String? parentId) =>
      _db.rpc('create_team', params: {'p_name': name, 'p_kind': kind, 'p_parent': parentId});

  // ───────── chat ─────────
  Stream<List<Message>> chat(String teamId) => _db
      .from('messages')
      .stream(primaryKey: ['id'])
      .eq('team_id', teamId)
      .order('created_at')
      .limit(200)
      .map((rows) => [for (final r in rows) Message(r)]);

  /// Returns the new message's id.
  Future<String> send(String teamId, String body) async =>
      (await _db.from('messages').insert({'team_id': teamId, 'body': body}).select('id').single())['id'];
  Future<void> unsend(String id) => _db.from('messages').delete().eq('id', id);
  Future<void> markRead(String teamId) async {
    await _db.rpc('mark_read', params: {'p_team': teamId});
    await refreshTeams();
  }

  // ───────── passes and OD ─────────
  Future<Pass?> pass(String id) async {
    final r = await _db.from('requests').select('*, request_events(*)').eq('id', id).maybeSingle();
    return r == null ? null : Pass(r);
  }

  /// Returns the new request's id.
  Future<String> apply(String kind, String teamId, DateTime starts, DateTime ends, String reason, List<Json> classes) async =>
      await _db.rpc('apply_request', params: {
        'p_kind': kind,
        'p_team': teamId,
        'p_starts': starts.toUtc().toIso8601String(),
        'p_ends': ends.toUtc().toIso8601String(),
        'p_reason': reason,
        'p_classes': classes,
      }) as String;
  Future<void> decide(List<String> ids, bool approve, String note) =>
      _db.rpc('decide_requests', params: {'p_ids': ids, 'p_approve': approve, 'p_note': note});
  Future<void> cancelPass(String id) => _db.rpc('cancel_request', params: {'p_id': id});

  // ───────── profile ─────────
  Future<void> saveDetails(String newName, Json row) async {
    if (newName != name.value) await _db.from('profiles').update({'name': newName}).eq('id', me);
    await _db.from('profile_details').update(row).eq('profile_id', me);
  }
}
