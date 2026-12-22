import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart' show Obx;

import '../icons.dart';
import '../models.dart';
import '../session.dart';
import '../theme.dart';
import '../ui.dart';

const statuses = {'todo': 'To do', 'doing': 'Doing', 'done': 'Done'};

String dueText(CrewTask t) => t.due == null
    ? 'No due date'
    : t.done
        ? 'Was due ${inline(fmtDay(t.due!))}'
        : t.overdue
            ? 'Overdue since ${sameDay(t.due!, clock()) ? fmtTime(t.due!) : inline(fmtDay(t.due!))}'
            : 'Due ${inline(fmtWhen(t.due!))}';

class TaskTile extends StatefulWidget {
  const TaskTile(this.t, {super.key, this.showTeam = true});
  final CrewTask t;
  final bool showTeam;
  @override
  State<TaskTile> createState() => _TaskTileState();
}

class _TaskTileState extends State<TaskTile> {
  bool? ahead; // what was just tapped, shown before it is saved

  Future<void> set(bool done) async {
    final t = widget.t;
    setState(() => ahead = done);
    await Future.delayed(context.motion(done ? 480 : 0)); // let the tick land before the row folds away
    final ok = await attempt(() => session.setTask(t, done ? 'done' : 'todo'), refresh: false);
    if (mounted) setState(() => ahead = null);
    if (ok && done) say('Marked as done', detail: t.title, icon: Ic.check, action: 'Undo', onAction: () => attempt(() => session.setTask(t.withStatus('done'), t.status), refresh: false));
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t, done = ahead ?? t.done, c = context.colors;
    return Tile(
      padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
      onTap: () => showTask(t.id),
      child: Row(children: [
        Tick(on: done, label: '${t.title}, done', onChanged: session.canUpdate(t) ? set : null),
        const SizedBox(width: 4),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AnimatedDefaultTextStyle(
                duration: context.motion(240),
                style: T.strong.copyWith(
                    fontFamily: 'Montserrat',
                    color: done ? c.onSurfaceVariant : c.onSurface,
                    decoration: done ? TextDecoration.lineThrough : TextDecoration.none,
                    decorationColor: c.onSurfaceVariant),
                child: Text(t.title),
              ),
              if (t.due != null) Text(dueText(t), style: T.small.copyWith(color: t.overdue && !done ? context.tones.bad : c.onSurfaceVariant)),
              Muted(widget.showTeam ? session.team(t.teamId)?.name ?? '' : t.assignees.values.join(', '), lines: 1),
            ]),
          ),
        ),
        if (t.status == 'doing' && !done)
          Padding(padding: const EdgeInsets.only(left: 10), child: Text('Doing', style: T.small.copyWith(fontWeight: FontWeight.w700, color: context.tones.accentText))),
      ]),
    );
  }
}

void showTask(String id) => sheet((context) => Obx(() {
      final t = session.tasks.firstWhereOrNull((t) => t.id == id);
      if (t == null) return const Centered('This task was removed.', icon: Ic.listChecks);
      final team = session.team(t.teamId), names = t.assignees.values.toList();
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SheetTitle(t.title),
        if (session.canUpdate(t))
          Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Segments<String>(options: statuses, value: t.status, onChanged: (s) => attempt(() => session.setTask(t, s), refresh: false))),
        if (t.details.isNotEmpty)
          Padding(padding: const EdgeInsets.only(bottom: 18), child: Linked(t.details, style: T.body, link: context.tones.accentText)),
        Group(children: [
          Line(dueText(t), icon: Ic.clock, color: t.overdue ? context.tones.bad : null),
          Line(names.join(', '), leading: names.length == 1 ? Avatar(names.first, size: 26) : const Icon(Ic.usersRound, size: 20), detail: 'Assigned to'),
          if (team != null) Line(team.name, icon: TeamMark.icons[team.kind]),
        ]),
        if (team?.role.leads ?? false)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: context.tones.bad),
                onPressed: () async {
                  close();
                  if (await confirm('Delete this task?', 'Delete task', detail: '"${t.title}" goes away for everyone it was given to.')) {
                    await attempt(() => session.deleteTask(t.id), done: 'Task deleted');
                  }
                },
                icon: const Icon(Ic.trash2, size: 17),
                label: const Text('Delete task')),
          ),
      ]);
    }));

class TaskForm extends StatefulWidget {
  const TaskForm({super.key, this.team});
  final Team? team;
  @override
  State<TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends State<TaskForm> {
  late final led = session.teams.where((t) => t.role.leads).sorted((a, b) => (b.direct ? 1 : 0) - (a.direct ? 1 : 0));
  late Team team = widget.team ?? led.first;
  final title = TextEditingController(), details = TextEditingController();
  final picked = <String>{};
  DateTime? day, time;

  @override
  void dispose() {
    title.dispose();
    details.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (title.text.trim().isEmpty) return say('Say what needs doing.', icon: Ic.circleAlert);
    if (picked.isEmpty) return say('Pick at least one person.', icon: Ic.circleAlert);
    if (day == null && time != null) return say('Choose the day too.', icon: Ic.circleAlert);
    // A day without a time means by the end of it.
    final due = day == null ? null : DateTime(day!.year, day!.month, day!.day, time?.hour ?? 23, time?.minute ?? 59);
    final n = picked.length;
    if (await attempt(() => session.createTask(team.id, title.text, details.text.trim(), due, picked.toList()))) {
      close();
      say('Task assigned', detail: n == 1 ? 'They have been told.' : '$n people have been told.', icon: Ic.check);
    }
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'New task',
        action: ActionButton('Assign task', save),
        child: Body(refresh: false, children: [
          if (widget.team == null && led.length > 1)
            Labelled('Team', Choose<String>(
                title: 'Which team is it for?',
                options: {for (final t in led) t.id: t.name},
                value: team.id,
                onChanged: (id) => setState(() {
                      team = led.firstWhere((t) => t.id == id);
                      picked.clear();
                    })))
          else
            Muted('For ${team.name}', style: T.body),
          Labelled('What needs doing', Input(title, max: 160, lines: 2, caps: TextCapitalization.sentences)),
          Labelled('Details', Input(details, lines: 6, caps: TextCapitalization.sentences, hint: 'Links, measurements, who to talk to')),
          Labelled(
              'Due',
              Row(children: [
                Expanded(child: WhenField(value: day, hint: 'No date', onChanged: (v) => setState(() => day = v))),
                const SizedBox(width: 10),
                Expanded(child: WhenField(value: time, time: true, hint: 'End of day', onChanged: (v) => setState(() => time = v))),
              ])),
          Labelled(
            'Who',
            Loaded(
              key: ValueKey(team.id),
              load: () => session.people(team.id),
              waiting: const Skeleton(rows: 1, height: 40),
              builder: (context, people) => people.isEmpty
                  ? const Empty('Nobody is in this team yet. Add people first.', icon: Ic.usersRound)
                  : SizedBox(
                      width: double.infinity,
                      child: Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final p in people)
                          Pill(p.id == session.me ? 'You' : p.name,
                              on: picked.contains(p.id),
                              leading: Avatar(p.name, size: 28),
                              onTap: () => setState(() => picked.contains(p.id) ? picked.remove(p.id) : picked.add(p.id))),
                      ]),
                    ),
            ),
          ),
        ]),
      );
}
