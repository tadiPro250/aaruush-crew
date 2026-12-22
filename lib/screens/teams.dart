import 'package:flutter/material.dart';
import 'package:get/get.dart' show Obx;

import '../icons.dart';
import '../models.dart';
import '../session.dart';
import '../theme.dart';
import '../ui.dart';
import 'chat.dart';
import 'meetings.dart';
import 'people.dart';
import 'tasks.dart';

class TeamsTab extends StatelessWidget {
  const TeamsTab({super.key});

  Widget _row(BuildContext context, Team t) => InkWell(
        onTap: () => open(TeamScreen(t.id)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(children: [
            TeamMark(t.kind, size: 42),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.strong.copyWith(fontWeight: t.unread > 0 ? FontWeight.w700 : null)),
                Muted(t.lastBody == null ? 'No messages yet' : '${t.lastSender!.split(' ').first}: ${t.lastBody!.replaceAll('\n', ' ')}', lines: 1),
              ]),
            ),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (t.lastAt != null) Muted(sameDay(t.lastAt!, clock()) ? fmtTime(t.lastAt!) : fmtDay(t.lastAt!), style: T.tiny),
              const SizedBox(height: 4),
              CountBadge(t.unread),
            ]),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => Obx(() {
        final teams = session.teams;
        bool under(Team t) => t.parentId != null && session.team(t.parentId!) != null;
        List<Team> below(Team t) => [for (final c in teams.where((c) => c.parentId == t.id)) ...[c, ...below(c)]];
        List<Widget> cards(bool direct) => [
              for (final root in teams.where((t) => !under(t) && t.direct == direct))
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Group(children: [_row(context, root), for (final c in below(root)) _row(context, c)]),
                ),
            ];
        final yours = cards(true), others = cards(false);
        return TabPage('Teams', trailing: session.isAdmin ? IconButton(tooltip: 'Add a team', onPressed: () => newTeam(null), icon: const Icon(Ic.plus)) : null, children: [
          if (teams.isEmpty) const Empty("You're not in a team yet. Ask your head to add you.", icon: Ic.usersRound),
          ...yours,
          if (others.isNotEmpty) Heading(yours.isEmpty ? 'Teams you can see' : 'Other teams you can see', top: yours.isEmpty ? 0 : 16),
          ...others,
        ]);
      });
}

const kindNames = {'domain': 'Domain', 'committee': 'Committee', 'team': 'Team', 'division': 'Division', 'event': 'Event crew'};

Future<void> newTeam(Team? parent) => sheet((_) => _NewTeam(parent));

class _NewTeam extends StatefulWidget {
  const _NewTeam(this.parent);
  final Team? parent;
  @override
  State<_NewTeam> createState() => _NewTeamState();
}

class _NewTeamState extends State<_NewTeam> {
  final name = TextEditingController();
  late final kinds = widget.parent == null
      ? ['domain', 'committee', 'team', 'event']
      : widget.parent!.role == Role.organiser
          ? ['event', 'division']
          : ['event'];
  late var kind = kinds.first;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SheetTitle(widget.parent == null ? 'Add a team' : 'Add under ${widget.parent!.name}',
            detail: widget.parent == null ? null : 'Event crews are for one event. Divisions share the parent team\'s chat and meetings.'),
        Input(name, hint: 'Name', max: 60, focus: true, last: true, caps: TextCapitalization.words),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [for (final k in kinds) Pill(kindNames[k]!, on: k == kind, onTap: () => setState(() => kind = k))]),
        const SizedBox(height: 20),
        ListenableBuilder(
            listenable: name,
            builder: (_, _) => ActionButton('Add ${kindNames[kind]!.toLowerCase()}', name.text.trim().isEmpty
                ? null
                : () async {
                    final n = name.text.trim();
                    if (await attempt(() => session.createTeam(n, kind, widget.parent?.id))) {
                      close();
                      say('$n added', icon: Ic.check);
                    }
                  })),
      ]);
}

class TeamScreen extends StatefulWidget {
  const TeamScreen(this.id, {super.key, this.tab = 0});
  final String id;
  final int tab;
  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> with SingleTickerProviderStateMixin {
  late final tabs = TabController(length: 4, initialIndex: widget.tab, vsync: this);
  final people = GlobalKey<PeopleViewState>();

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  Future<void> add(Team team) async {
    switch (tabs.index) {
      case 1:
        await open(MeetingForm(team: team));
      case 2:
        await open(TaskForm(team: team));
      case 3:
        await open(AddPersonScreen(team: team));
        people.currentState?.reload();
    }
  }

  @override
  Widget build(BuildContext context) => Obx(() {
        final team = session.team(widget.id), c = context.colors;
        if (team == null) return const Screen(child: Centered("You're no longer in this team.", icon: Ic.usersRound));
        final meetings = session.meetings.where((m) => m.teamId == team.id).toList();
        final tasks = session.tasks.where((t) => t.teamId == team.id).toList();
        final todo = tasks.where((t) => !t.done).toList(), done = tasks.where((t) => t.done).toList();
        return Scaffold(
          appBar: AppBar(
            leading: const BackKey(),
            title: Text(team.name, maxLines: 2, softWrap: true, style: T.heading.copyWith(fontSize: team.name.length > 24 ? 15.5 : 18, height: 1.2)),
            actions: [
              if (team.role.leads)
                IconButton(
                    tooltip: 'More',
                    onPressed: () => actions(team.name, [
                          Line(team.role == Role.organiser ? 'Add an event crew or division' : 'Add an event crew', icon: Ic.gitBranch, onTap: () {
                            close();
                            newTeam(team);
                          }),
                        ]),
                    icon: const Icon(Ic.ellipsis, size: 22)),
              const SizedBox(width: 8),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(60),
              child: Container(
                margin: EdgeInsets.fromLTRB(Body.side(context), 4, Body.side(context), 10),
                padding: const EdgeInsets.all(4),
                height: 46,
                decoration: BoxDecoration(color: context.tones.card, borderRadius: BorderRadius.circular(16)),
                child: TabBar(
                  controller: tabs,
                  dividerHeight: 0,
                  indicatorSize: TabBarIndicatorSize.tab,
                  indicatorAnimation: TabIndicatorAnimation.linear,
                  splashBorderRadius: BorderRadius.circular(12),
                  indicator: BoxDecoration(
                      color: context.dark ? c.surfaceContainerHighest : Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: context.dark ? .3 : .08), blurRadius: 8, offset: const Offset(0, 2))]),
                  labelPadding: EdgeInsets.zero,
                  labelStyle: T.small.copyWith(fontFamily: 'Montserrat', fontWeight: FontWeight.w700),
                  unselectedLabelStyle: T.small.copyWith(fontFamily: 'Montserrat', fontWeight: FontWeight.w600),
                  labelColor: c.onSurface,
                  unselectedLabelColor: c.onSurfaceVariant,
                  tabs: const [Tab(text: 'Chat'), Tab(text: 'Meetings'), Tab(text: 'Tasks'), Tab(text: 'People')],
                ),
              ),
            ),
          ),
          floatingActionButton: !team.role.leads
              ? null
              : AnimatedBuilder(
                  animation: tabs.animation!,
                  builder: (context, _) {
                    final at = tabs.animation!.value.round(), away = (tabs.animation!.value - at).abs();
                    return at == 0 ? const SizedBox.shrink() : Transform.scale(scale: (1 - away * 1.6).clamp(0, 1), child: AddButton(const ['', 'New meeting', 'New task', 'Add person'][at], () => add(team)));
                  }),
          body: TabBarView(controller: tabs, children: [
            ChatView(team.id, team.role.leads),
            Body(bottom: 110, children: [
              MeetingList(meetings, showTeam: false, action: team.role.leads ? 'Schedule one' : null, onAction: () => open(MeetingForm(team: team))),
            ]),
            Body(bottom: 110, children: [
              if (todo.isEmpty)
                Empty(done.isEmpty ? 'No tasks yet.' : 'Every task is done.', icon: Ic.listChecks, action: team.role.leads ? 'Assign one' : null, onAction: () => open(TaskForm(team: team))),
              Folding(items: todo, id: (t) => t.id, builder: (t) => TaskTile(t, showTeam: false)),
              if (done.isNotEmpty) const Heading('Done'),
              Folding(items: done, id: (t) => t.id, builder: (t) => TaskTile(t, showTeam: false)),
            ]),
            PeopleView(team, key: people),
          ]),
        );
      });
}

/// The floating button for adding things.
class AddButton extends StatelessWidget {
  const AddButton(this.label, this.onTap, {super.key, this.icon = Ic.plus});
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: ShapeDecoration(
            shape: const StadiumBorder(), shadows: [BoxShadow(color: orange.withValues(alpha: context.dark ? .35 : .3), blurRadius: 24, offset: const Offset(0, 8))]),
        child: Tap(
          radius: 40,
          color: orange,
          onTap: onTap,
          padding: const EdgeInsets.fromLTRB(20, 17, 24, 17),
          child: Semantics(
            button: true,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 20, color: night),
              const SizedBox(width: 9),
              Text(label, style: T.strong.copyWith(fontWeight: FontWeight.w700, color: night)),
            ]),
          ),
        ),
      );
}
