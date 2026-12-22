import 'package:flutter/material.dart' hide Page;
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models.dart';
import '../session.dart';
import '../theme.dart';
import '../ui.dart';

class MeetingTile extends StatelessWidget {
  const MeetingTile(this.m, {super.key, this.showTeam = true});
  final Meeting m;
  final bool showTeam;
  @override
  Widget build(BuildContext context) => Panel(
        onTap: () => Get.to(() => MeetingScreen(m.id)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 46,
            child: Column(children: [
              Text('${m.starts.day}', style: const TextStyle(fontSize: 24, height: 1.1, fontWeight: FontWeight.w800)),
              Muted(DateFormat('MMM').format(m.starts), size: 12),
            ]),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(m.title,
                  style: TextStyle(fontWeight: FontWeight.w600, decoration: m.cancelled ? TextDecoration.lineThrough : null)),
              Muted('${fmtDay(m.starts)}, ${fmtTime(m.starts)} to ${fmtTime(m.ends)}'),
              Muted([m.cancelled ? 'Cancelled' : m.online ? 'Online' : m.place, if (showTeam) session.team(m.teamId)?.name ?? ''].join(', '),
                  lines: 1),
            ]),
          ),
        ]),
      );
}

class MeetingScreen extends StatelessWidget {
  const MeetingScreen(this.id, {super.key});
  final String id;

  Future<void> join(Meeting m) async {
    final link = Uri.tryParse(m.place.contains('://') ? m.place : 'https://${m.place}');
    if (link == null || !{'https', 'http'}.contains(link.scheme) || !await launchUrl(link, mode: LaunchMode.externalApplication)) {
      say("That link won't open. Ask whoever set up the meeting.");
    }
  }

  @override
  Widget build(BuildContext context) => Obx(() {
        final m = session.meetings.firstWhereOrNull((m) => m.id == id);
        if (m == null) return Scaffold(appBar: AppBar(), body: const Center(child: Text('This meeting is no longer available.')));
        final team = session.team(m.teamId);
        final open = !m.cancelled && m.ends.isAfter(DateTime.now());
        final leads = team?.role.leads ?? false;
        final mine = m.rsvps[session.me];
        Future<void> rsvp(bool going) =>
            attempt(() => db.from('rsvps').upsert({'meeting_id': m.id, 'profile_id': session.me, 'going': going}));
        return Scaffold(
          appBar: AppBar(actions: [
            if (leads && open) ...[
              IconButton(tooltip: 'Edit', onPressed: () => Get.to(() => MeetingForm(team!, existing: m)), icon: const Icon(Icons.edit_outlined)),
              IconButton(
                  tooltip: 'Cancel meeting',
                  onPressed: () async {
                    if (await confirm('Cancel this meeting?', 'Cancel meeting')) {
                      await attempt(() => db.from('meetings').update({'cancelled': true}).eq('id', m.id), done: 'Everyone has been told');
                    }
                  },
                  icon: const Icon(Icons.event_busy_outlined)),
            ],
          ]),
          body: Page(children: [
            Text(m.title, style: const TextStyle(fontSize: 26, height: 1.2, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Muted(team?.name ?? ''),
            const SizedBox(height: 18),
            if (m.cancelled) Text('Cancelled', style: TextStyle(color: accentText(context), fontWeight: FontWeight.w700)),
            Text('${fmtDay(m.starts)}, ${fmtTime(m.starts)} to ${fmtTime(m.ends)}', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(m.online ? 'Online' : m.place),
            if (m.online && open && m.place.isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 14), child: ActionButton('Join meeting', () => join(m))),
            const Heading('Agenda'),
            if (m.agenda.isEmpty) const Empty('No agenda yet.'),
            for (final (i, a) in m.agenda.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 28, child: Text('${i + 1}', style: TextStyle(color: accentText(context), fontWeight: FontWeight.w800))),
                  Expanded(child: Text(a, style: const TextStyle(height: 1.4))),
                ]),
              ),
            Heading('${m.going} going'),
            if (open)
              SegmentedButton<bool>(
                emptySelectionAllowed: true,
                segments: const [ButtonSegment(value: true, label: Text("I'm going")), ButtonSegment(value: false, label: Text("Can't make it"))],
                selected: {?mine},
                onSelectionChanged: (s) => s.isEmpty ? null : rsvp(s.first),
              ),
          ]),
        );
      });
}

class MeetingForm extends StatefulWidget {
  const MeetingForm(this.team, {super.key, this.existing});
  final Team team;
  final Meeting? existing;
  @override
  State<MeetingForm> createState() => _MeetingFormState();
}

class _MeetingFormState extends State<MeetingForm> {
  late final e = widget.existing;
  late final title = TextEditingController(text: e?.title), place = TextEditingController(text: e?.place);
  late final agenda = TextEditingController(text: e?.agenda.join('\n'));
  late bool online = e?.online ?? false;
  late DateTime? starts = e?.starts;
  late int minutes = e?.ends.difference(e!.starts).inMinutes ?? 60;

  @override
  void dispose() {
    for (final c in [title, place, agenda]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (title.text.trim().isEmpty) return say('Give the meeting a title.');
    if (starts == null) return say('Choose when it starts.');
    if (place.text.trim().isEmpty) return say(online ? 'Add the joining link.' : 'Add the venue.');
    final row = {
      'title': title.text.trim(),
      'online': online,
      'place': place.text.trim(),
      'starts_at': starts!.toUtc().toIso8601String(),
      'ends_at': starts!.add(Duration(minutes: minutes)).toUtc().toIso8601String(),
      'agenda': [for (final l in agenda.text.split('\n')) if (l.trim().isNotEmpty) l.trim()],
    };
    final ok = await attempt(
        () => e == null ? db.from('meetings').insert({...row, 'team_id': widget.team.id}) : db.from('meetings').update(row).eq('id', e!.id));
    if (!ok) return;
    Get.back();
    say('${widget.team.name} has been told');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(e == null ? 'New meeting' : 'Edit meeting')),
        body: Page(refresh: false, children: [
          Muted(widget.team.name),
          Labelled('Title', TextField(controller: title, maxLength: 120, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(counterText: ''))),
          Labelled(
              'Where',
              SegmentedButton<bool>(
                segments: const [ButtonSegment(value: false, label: Text('Offline')), ButtonSegment(value: true, label: Text('Online'))],
                selected: {online},
                onSelectionChanged: (s) => setState(() => online = s.first),
              )),
          Labelled(online ? 'Joining link' : 'Venue', TextField(controller: place, keyboardType: online ? TextInputType.url : TextInputType.text, autocorrect: !online)),
          Labelled('Starts', WhenField(value: starts, onChanged: (v) => setState(() => starts = v))),
          Labelled(
              'How long',
              DropdownButtonFormField<int>(
                initialValue: minutes,
                items: [
                  for (final m in {15, 30, 45, 60, 90, 120, 180, minutes}.toList()..sort())
                    DropdownMenuItem(value: m, child: Text(m < 60 ? '$m min' : m % 60 == 0 ? '${m ~/ 60} hr' : '${m ~/ 60} hr ${m % 60} min')),
                ],
                onChanged: (v) => minutes = v!,
              )),
          Labelled('Agenda, one point per line', TextField(controller: agenda, minLines: 4, maxLines: 10, textCapitalization: TextCapitalization.sentences)),
          const SizedBox(height: 28),
          ActionButton(e == null ? 'Schedule meeting' : 'Save changes', save),
        ]),
      );
}
