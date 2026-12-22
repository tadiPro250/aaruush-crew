import 'dart:async';

import 'package:flutter/material.dart' hide Page;
import 'package:get/get.dart';

import '../models.dart';
import '../session.dart';
import '../theme.dart';
import '../ui.dart';
import 'meetings.dart';
import 'people.dart';
import 'tasks.dart';

class TeamsTab extends StatelessWidget {
  const TeamsTab({super.key});

  Widget _tile(Team t, {bool child = false}) => Padding(
        padding: EdgeInsets.only(left: child ? 16 : 0),
        child: Panel(
          onTap: () => Get.to(() => TeamScreen(t.id)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                Muted(t.lastBody == null ? t.role.label : '${t.lastSender}: ${t.lastBody!.replaceAll('\n', ' ')}', lines: 1),
              ]),
            ),
            const SizedBox(width: 8),
            CountBadge(t.unread),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => Obx(() {
        final teams = session.teams;
        List<Widget> under(Team t, bool child) => [
              _tile(t, child: child),
              for (final c in teams.where((c) => c.parentId == t.id)) ...under(c, true),
            ];
        final roots = teams.where((t) => t.parentId == null || session.team(t.parentId!) == null);
        return Scaffold(
          appBar: AppBar(title: const Text('Teams'), actions: [
            if (session.isAdmin)
              IconButton(tooltip: 'Add a team', onPressed: () => newTeam(null), icon: const Icon(Icons.add)),
            const SizedBox(width: 8),
          ]),
          body: Page(children: [
            if (teams.isEmpty) const Empty("You're not in a team yet."),
            for (final r in roots) ...under(r, false),
          ]),
        );
      });
}

const _kinds = {'domain': 'Domain', 'committee': 'Committee', 'team': 'Team', 'division': 'Division', 'event': 'Event crew'};

Future<void> newTeam(Team? parent) async {
  final name = TextEditingController();
  final kinds = parent == null
      ? ['domain', 'committee', 'team', 'event']
      : parent.role == Role.organiser
          ? ['event', 'division']
          : ['event'];
  var kind = kinds.first;
  final go = await Get.dialog<bool>(AlertDialog(
    title: Text(parent == null ? 'Add a team' : 'Add under ${parent.name}'),
    content: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: name, autofocus: true, maxLength: 60, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Name', counterText: '')),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
          initialValue: kind,
          items: [for (final k in kinds) DropdownMenuItem(value: k, child: Text(_kinds[k]!))],
          onChanged: (v) => kind = v!),
    ]),
    actions: [
      TextButton(onPressed: () => Get.back(result: false), child: const Text('Cancel')),
      TextButton(onPressed: () => Get.back(result: true), child: const Text('Add')),
    ],
  ));
  if (go == true && name.text.trim().isNotEmpty) {
    await attempt(() => db.rpc('create_team', params: {'p_name': name.text, 'p_kind': kind, 'p_parent': parent?.id}), done: 'Added');
  }
}

class TeamScreen extends StatefulWidget {
  const TeamScreen(this.id, {super.key});
  final String id;
  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> with SingleTickerProviderStateMixin {
  late final tabs = TabController(length: 4, vsync: this)..addListener(() => setState(() {}));

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Obx(() {
        final team = session.team(widget.id);
        if (team == null) return Scaffold(appBar: AppBar(), body: const Center(child: Text("You're no longer in this team.")));
        final now = DateTime.now();
        final all = session.meetings.where((m) => m.teamId == team.id);
        final next = all.where((m) => !m.cancelled && m.ends.isAfter(now)).toList();
        final past = all.where((m) => m.cancelled || !m.ends.isAfter(now)).toList().reversed;
        final tasks = session.tasks.where((t) => t.teamId == team.id).toList()..sort((a, b) => (a.done ? 1 : 0) - (b.done ? 1 : 0));
        return Scaffold(
          appBar: AppBar(
            title: Text(team.name),
            actions: [
              if (team.role.leads)
                IconButton(tooltip: 'Add an event crew or division', onPressed: () => newTeam(team), icon: const Icon(Icons.group_add_outlined)),
              const SizedBox(width: 8),
            ],
            bottom: TabBar(controller: tabs, tabs: const [Tab(text: 'Chat'), Tab(text: 'Meetings'), Tab(text: 'Tasks'), Tab(text: 'People')]),
          ),
          floatingActionButton: !team.role.leads || tabs.index == 0
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => switch (tabs.index) {
                    1 => Get.to(() => MeetingForm(team)),
                    2 => Get.to(() => TaskForm(team)),
                    _ => Get.to(() => AddPersonScreen(team: team)),
                  },
                  icon: const Icon(Icons.add),
                  label: Text(const ['', 'New meeting', 'New task', 'Add person'][tabs.index]),
                ),
          body: TabBarView(controller: tabs, children: [
            ChatView(team.id, team.role.leads),
            Page(children: [
              if (next.isEmpty) const Empty('Nothing scheduled.'),
              for (final m in next) MeetingTile(m, showTeam: false),
              if (past.isNotEmpty) const Heading('Last 30 days'),
              for (final m in past) MeetingTile(m, showTeam: false),
            ]),
            Page(children: [
              if (tasks.isEmpty) const Empty('No tasks yet.'),
              for (final t in tasks) TaskTile(t, showTeam: false),
            ]),
            PeopleView(team),
          ]),
        );
      });
}

class ChatView extends StatefulWidget {
  const ChatView(this.teamId, this.leads, {super.key});
  final String teamId;
  final bool leads;
  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> with AutomaticKeepAliveClientMixin {
  final input = TextEditingController();
  List<Message>? messages;
  bool offline = false, sending = false;
  StreamSubscription? sub;
  Timer? retry;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    listen();
  }

  void listen() {
    sub?.cancel();
    sub = db.from('messages').stream(primaryKey: ['id']).eq('team_id', widget.teamId).order('created_at').limit(200).listen((rows) {
      if (!mounted) return;
      setState(() {
        messages = [for (final r in rows) Message(r)];
        offline = false;
      });
      db.rpc('mark_read', params: {'p_team': widget.teamId}).then((_) => session.refreshTeams()).catchError((_) {});
    }, onError: (_) {
      if (!mounted) return;
      setState(() => offline = true);
      retry?.cancel();
      retry = Timer(const Duration(seconds: 5), listen);
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    retry?.cancel();
    input.dispose();
    super.dispose();
  }

  Future<void> send() async {
    final text = input.text.trim();
    if (text.isEmpty || sending) return;
    setState(() => sending = true);
    final ok = await attempt(refresh: false, () => db.from('messages').insert({'team_id': widget.teamId, 'body': text}));
    if (!mounted) return;
    setState(() => sending = false);
    if (ok) input.clear();
  }

  Future<void> remove(Message m) async {
    if (await confirm('Delete this message for everyone?', 'Delete')) {
      if (await attempt(refresh: false, () => db.from('messages').delete().eq('id', m.id)) && mounted) {
        setState(() => messages?.removeWhere((x) => x.id == m.id));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = Theme.of(context).colorScheme, list = messages;
    return Column(children: [
      if (offline) const Padding(padding: EdgeInsets.all(8), child: Muted('Reconnecting…')),
      Expanded(
        child: list == null
            ? const Center(child: CircularProgressIndicator())
            : list.isEmpty
                ? const Center(child: Muted('No messages yet. Say hello.', size: 15))
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final m = list[i], older = i + 1 < list.length ? list[i + 1] : null;
                      final mine = m.senderId == session.me;
                      final newDay = older == null || fmtDay(older.at) != fmtDay(m.at);
                      final showName = !mine && (newDay || older.senderId != m.senderId);
                      return Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
                        if (newDay) Center(child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Muted(fmtDay(m.at), size: 12))),
                        if (showName)
                          Padding(
                              padding: const EdgeInsets.only(top: 10, left: 4, bottom: 3),
                              child: Text(m.sender, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700))),
                        GestureDetector(
                          onLongPress: mine || widget.leads ? () => remove(m) : null,
                          child: Container(
                            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78),
                            margin: const EdgeInsets.only(bottom: 4),
                            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                            decoration: BoxDecoration(color: mine ? orange : c.surfaceContainer, borderRadius: BorderRadius.circular(14)),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                              Text(m.body, style: TextStyle(height: 1.35, color: mine ? ink : c.onSurface)),
                              Text(fmtTime(m.at), style: TextStyle(fontSize: 11, color: mine ? ink.withValues(alpha: .75) : c.onSurfaceVariant)),
                            ]),
                          ),
                        ),
                      ]);
                    }),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
                child: TextField(
                    controller: input,
                    minLines: 1,
                    maxLines: 5,
                    maxLength: 2000,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(hintText: 'Message', counterText: ''))),
            const SizedBox(width: 4),
            IconButton(tooltip: 'Send', onPressed: sending ? null : send, icon: const Icon(Icons.send), color: orange, padding: const EdgeInsets.all(14)),
          ]),
        ),
      ),
    ]);
  }
}
