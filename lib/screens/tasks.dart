import 'package:flutter/material.dart' hide Page;
import 'package:get/get.dart';

import '../models.dart';
import '../session.dart';
import '../ui.dart';

const _statuses = {'todo': 'To do', 'doing': 'Doing', 'done': 'Done'};

bool _canUpdate(CrewTask t) => t.assignees.containsKey(session.me) || (session.team(t.teamId)?.role.leads ?? false);
Future<bool> _set(CrewTask t, String s) => attempt(() => db.rpc('set_task_status', params: {'p_task': t.id, 'p_status': s}));

class TaskTile extends StatelessWidget {
  const TaskTile(this.t, {super.key, this.showTeam = true});
  final CrewTask t;
  final bool showTeam;
  @override
  Widget build(BuildContext context) => Panel(
        onTap: () => showTask(t),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox.square(
            dimension: 28,
            child: Checkbox(
                value: t.done,
                semanticLabel: 'Mark ${t.title} done',
                onChanged: _canUpdate(t) ? (v) => _set(t, v! ? 'done' : 'todo') : null),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.title, style: TextStyle(fontWeight: FontWeight.w600, decoration: t.done ? TextDecoration.lineThrough : null)),
              if (t.due != null)
                Text('${t.overdue ? 'Overdue, was due' : 'Due'} ${fmtWhen(t.due!)}',
                    style: TextStyle(
                        fontSize: 13.5,
                        height: 1.4,
                        color: t.overdue ? Theme.of(context).colorScheme.error : Theme.of(context).colorScheme.onSurfaceVariant)),
              Muted(showTeam ? session.team(t.teamId)?.name ?? '' : t.assignees.values.join(', '), lines: 1),
            ]),
          ),
        ]),
      );
}

void showTask(CrewTask t) => Get.bottomSheet(
      Builder(
        builder: (context) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(t.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Muted([session.team(t.teamId)?.name ?? '', if (t.due != null) 'due ${fmtWhen(t.due!)}'].join(', ')),
              if (t.details.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 14), child: SelectableText(t.details)),
              const SizedBox(height: 14),
              Text('Assigned to ${t.assignees.values.join(', ')}'),
              if (_canUpdate(t)) ...[
                const SizedBox(height: 18),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [for (final s in _statuses.entries) ButtonSegment(value: s.key, label: Text(s.value))],
                  selected: {t.status},
                  onSelectionChanged: (s) {
                    Get.back();
                    _set(t, s.first);
                  },
                ),
              ],
              if (session.team(t.teamId)?.role.leads ?? false)
                TextButton(
                    onPressed: () async {
                      Get.back();
                      if (await confirm('Delete this task?', 'Delete')) await attempt(() => db.from('tasks').delete().eq('id', t.id));
                    },
                    child: const Text('Delete task')),
            ]),
          ),
        ),
      ),
      backgroundColor: Theme.of(Get.context!).colorScheme.surface,
      isScrollControlled: true,
    );

class TaskForm extends StatefulWidget {
  const TaskForm(this.team, {super.key});
  final Team team;
  @override
  State<TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends State<TaskForm> {
  final title = TextEditingController(), details = TextEditingController();
  final picked = <String>{};
  DateTime? due;
  late Future<List<Person>> people = session.people(widget.team.id);

  @override
  void dispose() {
    title.dispose();
    details.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (title.text.trim().isEmpty) return say('Say what needs doing.');
    if (picked.isEmpty) return say('Pick at least one person.');
    if (await attempt(() => db.rpc('create_task', params: {
          'p_team': widget.team.id,
          'p_title': title.text,
          'p_details': details.text.trim(),
          'p_due': due?.toUtc().toIso8601String(),
          'p_assignees': picked.toList(),
        }))) {
      Get.back();
      say('Task assigned');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('New task')),
        body: Page(refresh: false, children: [
          Muted(widget.team.name),
          Labelled('What needs doing', TextField(controller: title, maxLength: 160, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(counterText: ''))),
          Labelled('Details', TextField(controller: details, minLines: 2, maxLines: 6, textCapitalization: TextCapitalization.sentences)),
          Labelled('Due', WhenField(value: due, hint: 'No due date', onChanged: (v) => setState(() => due = v))),
          Labelled(
            'Who',
            FutureBuilder(
              future: people,
              builder: (_, s) => s.hasError
                  ? TextButton(onPressed: () => setState(() => people = session.people(widget.team.id)), child: Text('${friendly(s.error!)} Tap to retry.'))
                  : !s.hasData
                      ? const LinearProgressIndicator()
                      : s.data!.isEmpty
                          ? const Empty('Nobody is in this team yet. Add people first.')
                          : Wrap(spacing: 8, runSpacing: 4, children: [
                              for (final p in s.data!)
                                FilterChip(
                                    label: Text(p.name),
                                    selected: picked.contains(p.id),
                                    onSelected: (v) => setState(() => v ? picked.add(p.id) : picked.remove(p.id))),
                            ]),
            ),
          ),
          const SizedBox(height: 28),
          ActionButton('Assign task', save),
        ]),
      );
}
