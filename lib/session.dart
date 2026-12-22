import 'dart:async';
import 'dart:io';

import 'package:get/get.dart';
import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart' hide Session;

import 'models.dart';

SupabaseClient get db => Supabase.instance.client;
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

/// Everything the signed-in person can see. The server decides what that is; this only holds a copy.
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

  RealtimeChannel? _channel;
  Timer? _soon;
  int _run = 0;

  String get me => db.auth.currentUser!.id;
  bool get isAdmin => offices.contains(Office.admin);
  Team? team(String id) => teams.firstWhereOrNull((t) => t.id == id);
  int get unreadNotes => notes.where((n) => !n.read).length;
  List<Meeting> get upcoming => meetings.where((m) => !m.cancelled && m.ends.isAfter(DateTime.now())).toList();
  List<CrewTask> get myTasks => tasks.where((t) => !t.done && t.assignees.containsKey(me)).toList();

  Future<void> start() async {
    await refreshAll();
    if (db.auth.currentUser == null || _channel != null) return;
    // Every change that matters to someone also writes them a notification, so that is the one signal to watch.
    _channel = db
        .channel('crew')
        .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'notifications',
            filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'profile_id', value: me),
            callback: (_) => _later(refreshAll))
        .onPostgresChanges(
            event: PostgresChangeEvent.insert, schema: 'public', table: 'messages', callback: (_) => _later(refreshTeams))
        .subscribe();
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
    if (_channel != null) await db.removeChannel(_channel!);
    _channel = null;
    ready.value = false;
    name.value = '';
    details.clear();
    for (final RxList l in [offices, teams, meetings, tasks, passes, toApprove, notes]) {
      l.clear();
    }
  }

  Future<void> refreshTeams() async {
    final run = _run;
    final rows = await db.rpc('my_teams') as List;
    if (run == _run) teams.value = [for (final r in rows) Team(r)];
  }

  Future<void> refreshAll() async {
    final run = _run;
    try {
      final since = DateTime.now().subtract(const Duration(days: 30)).toUtc().toIso8601String();
      final r = await Future.wait<dynamic>([
        db.from('profiles').select().eq('id', me).single(),
        db.from('profile_details').select().single(),
        db.from('offices').select(),
        db.rpc('my_teams'),
        db.from('meetings').select('*, rsvps(profile_id, going)').gte('ends_at', since).order('starts_at', ascending: true),
        db.from('tasks').select('*, task_assignees(profile_id, profiles(name))').order('due_at', ascending: true),
        db.from('requests').select('*, request_events(*)').eq('applicant_id', me).order('created_at').limit(50),
        db.rpc('to_approve'),
        db.from('notifications').select().order('created_at').limit(60),
        db.from('flow_steps').select().order('position', ascending: true),
      ]).timeout(const Duration(seconds: 20));
      if (run != _run) return; // signed out while loading
      name.value = r[0]['name'];
      details.value = Json.from(r[1]);
      offices.value = [for (final o in r[2]) Office.values.byName(o['office'])];
      teams.value = [for (final t in r[3]) Team(t)];
      meetings.value = [for (final m in r[4]) Meeting(m)];
      tasks.value = [for (final t in r[5]) CrewTask(t)];
      passes.value = [for (final p in r[6]) Pass(p)];
      toApprove.value = [for (final p in r[7]) Pass(p)];
      notes.value = [for (final n in r[8]) Note(n)];
      final f = <String, List<String>>{};
      for (final s in r[9]) {
        f.putIfAbsent(s['kind'], () => []).add(s['stage']);
      }
      flows.value = f;
      error.value = null;
      ready.value = true;
    } catch (e) {
      if (run != _run) return;
      error.value = friendly(e);
      if (ready.value) rethrow; // screens already have data: let the caller show a message
    }
  }

  Future<List<Person>> people(String teamId) async =>
      [for (final p in await db.rpc('team_people', params: {'p_team': teamId}) as List) Person(p)];

  Future<Pass?> pass(String id) async {
    final r = await db.from('requests').select('*, request_events(*)').eq('id', id).maybeSingle();
    return r == null ? null : Pass(r);
  }

  Future<void> markNotesRead() async {
    if (unreadNotes == 0) return;
    await db.from('notifications').update({'read': true}).eq('read', false);
    final rows = await db.from('notifications').select().order('created_at').limit(60);
    notes.value = [for (final n in rows) Note(n)];
  }
}
