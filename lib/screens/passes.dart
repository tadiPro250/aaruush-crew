import 'package:flutter/material.dart' hide Page;
import 'package:get/get.dart';

import '../models.dart';
import '../session.dart';
import '../theme.dart';
import '../ui.dart';

String statusText(Pass p) => switch (p.status) {
      'pending' => 'Waiting for ${stageLabels[p.stage]}',
      'approved' => p.ends.isAfter(DateTime.now()) ? 'Approved' : 'Approved, now over',
      'rejected' => 'Rejected',
      _ => 'Cancelled',
    };

/// A request drawn as a ticket: what it allows on top, how far approval has got on the stub.
class PassTicket extends StatelessWidget {
  const PassTicket(this.p, {super.key, this.showName = false, this.selected, this.onSelect, this.tappable = true});
  final Pass p;
  final bool showName, tappable;
  final bool? selected;
  final ValueChanged<bool>? onSelect;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final approved = p.status == 'approved' && p.ends.isAfter(DateTime.now());
    final bg = approved ? orange : c.surfaceContainer, fg = approved ? ink : c.onSurface;
    final flow = session.flows[p.kind] ?? const <String>[];
    final reached = p.status == 'approved' ? flow.length : p.stage == null ? 0 : flow.indexOf(p.stage!);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ClipPath(
        clipper: _TicketShape(),
        child: Material(
          color: bg,
          child: InkWell(
            onTap: tappable ? () => Get.to(() => PassScreen(p.id)) : null,
            child: DefaultTextStyle.merge(
              style: TextStyle(color: fg),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 16, 14),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(showName ? p.name : p.label, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        if (showName) Text(p.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(p.when, style: const TextStyle(height: 1.4)),
                        Text(p.reason, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.4, color: fg.withValues(alpha: .8))),
                      ]),
                    ),
                    if (onSelect != null) Checkbox(value: selected, semanticLabel: 'Select ${p.name}', onChanged: (v) => onSelect!(v!)),
                  ]),
                ),
                SizedBox(height: 1, child: CustomPaint(painter: _Perforation(fg.withValues(alpha: .35)))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(statusText(p), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.status == 'rejected' ? c.error : fg)),
                    if (p.status == 'pending')
                      Padding(
                        padding: const EdgeInsets.only(top: 9),
                        child: ExcludeSemantics(
                          child: Row(children: [
                            for (var i = 0; i < flow.length; i++)
                              Expanded(
                                child: Container(
                                  height: 5,
                                  margin: EdgeInsets.only(right: i == flow.length - 1 ? 0 : 4),
                                  decoration: BoxDecoration(color: i < reached ? orange : c.outlineVariant, borderRadius: BorderRadius.circular(3)),
                                ),
                              ),
                          ]),
                        ),
                      ),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Rounded card with a notch bitten out of each side where the stub starts.
class _TicketShape extends CustomClipper<Path> {
  @override
  Path getClip(Size s) {
    return Path.combine(
        PathOperation.difference,
        Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(12))),
        Path()
          ..addOval(Rect.fromCircle(center: const Offset(0, 20), radius: 7))
          ..addOval(Rect.fromCircle(center: Offset(s.width, 20), radius: 7)));
  }

  @override
  bool shouldReclip(_) => false;
}

class _Perforation extends CustomPainter {
  _Perforation(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()..color = color;
    for (double x = 16; x < s.width - 16; x += 8) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 4, 1), p);
    }
  }

  @override
  bool shouldRepaint(_Perforation old) => old.color != color;
}

class PassesTab extends StatelessWidget {
  const PassesTab({super.key});
  @override
  Widget build(BuildContext context) => Obx(() => Scaffold(
        appBar: AppBar(title: const Text('Passes and OD')),
        floatingActionButton: session.teams.isEmpty
            ? null
            : FloatingActionButton.extended(
                heroTag: 'apply', onPressed: () => Get.to(() => const ApplyScreen()), icon: const Icon(Icons.add), label: const Text('Apply')),
        body: Page(children: [
          if (session.toApprove.isNotEmpty)
            Panel(
              color: Theme.of(context).colorScheme.secondaryContainer,
              onTap: () => Get.to(() => const ApprovalsScreen()),
              child: Row(children: [
                const Expanded(child: Text('Waiting for your approval', style: TextStyle(fontWeight: FontWeight.w600))),
                CountBadge(session.toApprove.length),
              ]),
            ),
          const Heading('Your requests'),
          if (session.passes.isEmpty) const Empty('Apply for a late permit, an overnight pass or OD, and follow it here.'),
          for (final p in session.passes) PassTicket(p),
        ]),
      ));
}

Future<bool> decide(List<String> ids, bool approve) async {
  var note = '';
  if (!approve) {
    final text = TextEditingController();
    final go = await Get.dialog<bool>(AlertDialog(
      title: Text(ids.length == 1 ? 'Why are you rejecting it?' : 'Why are you rejecting these ${ids.length}?'),
      content: TextField(controller: text, autofocus: true, maxLines: 3, minLines: 1, textCapitalization: TextCapitalization.sentences),
      actions: [
        TextButton(onPressed: () => Get.back(result: false), child: const Text('Back')),
        TextButton(onPressed: () => Get.back(result: true), child: const Text('Reject')),
      ],
    ));
    if (go != true) return false;
    note = text.text;
  }
  return attempt(() => db.rpc('decide_requests', params: {'p_ids': ids, 'p_approve': approve, 'p_note': note}),
      done: approve ? 'Approved' : 'Rejected');
}

class ApprovalsScreen extends StatefulWidget {
  const ApprovalsScreen({super.key});
  @override
  State<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends State<ApprovalsScreen> {
  final picked = <String>{};

  Future<void> act(bool approve) async {
    if (await decide(picked.toList(), approve) && mounted) setState(picked.clear);
  }

  @override
  Widget build(BuildContext context) => Obx(() {
        final list = session.toApprove;
        picked.retainAll(list.map((p) => p.id)); // someone else may have dealt with it meanwhile
        return Scaffold(
          appBar: AppBar(title: const Text('To approve'), actions: [
            if (list.length > 1)
              TextButton(
                  onPressed: () => setState(() => picked.length == list.length ? picked.clear() : picked.addAll(list.map((p) => p.id))),
                  child: Text(picked.length == list.length ? 'Clear' : 'Select all')),
            const SizedBox(width: 8),
          ]),
          bottomNavigationBar: picked.isEmpty
              ? null
              : SafeArea(
                  minimum: const EdgeInsets.all(16),
                  child: Row(children: [
                    Expanded(child: ActionButton('Reject ${picked.length}', () => act(false), tonal: true)),
                    const SizedBox(width: 12),
                    Expanded(child: ActionButton('Approve ${picked.length}', () => act(true))),
                  ]),
                ),
          body: Page(children: [
            if (list.isEmpty) const Empty('Nothing is waiting on you.'),
            for (final p in list)
              PassTicket(p,
                  showName: true,
                  selected: picked.contains(p.id),
                  onSelect: (v) => setState(() => v ? picked.add(p.id) : picked.remove(p.id))),
          ]),
        );
      });
}

class PassScreen extends StatefulWidget {
  const PassScreen(this.id, {super.key});
  final String id;
  @override
  State<PassScreen> createState() => _PassScreenState();
}

class _PassScreenState extends State<PassScreen> {
  late Future<Pass?> pass = session.pass(widget.id);
  late final Worker _watch = ever(session.notes, (_) => reload());

  @override
  void initState() {
    super.initState();
    _watch;
  }

  @override
  void dispose() {
    _watch.dispose();
    super.dispose();
  }

  void reload() {
    if (mounted) setState(() => pass = session.pass(widget.id));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        body: FutureBuilder(
          future: pass,
          builder: (_, s) {
            if (s.hasError) return Center(child: TextButton(onPressed: reload, child: Text('${friendly(s.error!)} Tap to retry.')));
            if (!s.hasData) {
              return Center(child: s.connectionState == ConnectionState.done ? const Text("You can't see this request.") : const CircularProgressIndicator());
            }
            final p = s.data!, team = session.team(p.teamId);
            final canDecide = session.toApprove.any((x) => x.id == p.id);
            final canCancel = p.applicantId == session.me && {'pending', 'approved'}.contains(p.status) && p.ends.isAfter(DateTime.now());
            Widget row(String a, String b) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 120, child: Muted(a, size: 14)), Expanded(child: Text(b))]),
                );
            return Page(children: [
              PassTicket(p, tappable: false),
              row('Name', p.name),
              row('Reg. number', p.regNo),
              if (p.kind != 'od') row('Hostel', '${p.hostel}, room ${p.room}'),
              if (team != null) row('Team', team.name),
              row('Reason', p.reason),
              if (p.classes.isNotEmpty) ...[
                const Heading('Classes missed'),
                for (final k in p.classes) row(k['name'] ?? '', k['faculty'] ?? ''),
              ],
              const Heading('History'),
              for (final e in p.events)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${e.action.capitalizeFirst} by ${e.actor}${e.stage == null ? '' : ' (${stageLabels[e.stage]})'}',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    if (e.note.isNotEmpty) Text(e.note),
                    Muted(fmtWhen(e.at), size: 12.5),
                  ]),
                ),
              const SizedBox(height: 24),
              if (canDecide)
                Row(children: [
                  Expanded(child: ActionButton('Reject', () async => await decide([p.id], false) ? reload() : null, tonal: true)),
                  const SizedBox(width: 12),
                  Expanded(child: ActionButton('Approve', () async => await decide([p.id], true) ? reload() : null)),
                ]),
              if (canCancel)
                ActionButton('Cancel request', () async {
                  if (await confirm('Cancel this request?', 'Cancel request') &&
                      await attempt(() => db.rpc('cancel_request', params: {'p_id': p.id}))) {
                    reload();
                  }
                }, tonal: true),
            ]);
          },
        ),
      );
}

class ApplyScreen extends StatefulWidget {
  const ApplyScreen({super.key});
  @override
  State<ApplyScreen> createState() => _ApplyScreenState();
}

class _ApplyScreenState extends State<ApplyScreen> {
  final teams = session.teams.where((t) => t.direct).toList().isEmpty ? session.teams.toList() : session.teams.where((t) => t.direct).toList();
  late String team = teams.first.id;
  String kind = 'late';
  DateTime? day, from, to;
  final reason = TextEditingController();
  final classes = [(TextEditingController(), TextEditingController())];

  @override
  void dispose() {
    reason.dispose();
    for (final (a, b) in classes) {
      a.dispose();
      b.dispose();
    }
    super.dispose();
  }

  DateTime _on(DateTime d, DateTime t) => DateTime(d.year, d.month, d.day, t.hour, t.minute);

  Future<void> submit() async {
    if (from == null || to == null || (kind != 'overnight' && day == null)) return say('Fill in the date and times.');
    if (reason.text.trim().length < 3) return say('Say what it is for.');
    var start = from!, end = to!;
    if (kind != 'overnight') {
      start = _on(day!, start);
      end = _on(day!, end);
      // Coming back at 12:30 AM means the next day.
      if (kind == 'late' && !end.isAfter(start)) end = DateTime(end.year, end.month, end.day + 1, end.hour, end.minute);
    }
    if (!end.isAfter(start)) return say('The end must be after the start.');
    final missed = [
      for (final (n, f) in classes)
        if (n.text.trim().isNotEmpty) {'name': n.text.trim(), 'faculty': f.text.trim()},
    ];
    if (kind == 'od' && missed.isEmpty) return say('Add the classes you will miss.');
    if (await attempt(() => db.rpc('apply_request', params: {
          'p_kind': kind,
          'p_team': team,
          'p_starts': start.toUtc().toIso8601String(),
          'p_ends': end.toUtc().toIso8601String(),
          'p_reason': reason.text,
          'p_classes': kind == 'od' ? missed : [],
        }))) {
      Get.back();
      say('Sent for approval');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Apply')),
        body: Page(refresh: false, children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'late', label: Text('Late permit')),
              ButtonSegment(value: 'overnight', label: Text('Overnight')),
              ButtonSegment(value: 'od', label: Text('OD')),
            ],
            selected: {kind},
            onSelectionChanged: (s) => setState(() {
              kind = s.first;
              day = from = to = null;
            }),
          ),
          Labelled(
              'For which team',
              DropdownButtonFormField<String>(
                  initialValue: team,
                  isExpanded: true,
                  items: [for (final t in teams) DropdownMenuItem(value: t.id, child: Text(t.name, overflow: TextOverflow.ellipsis))],
                  onChanged: (v) => team = v!)),
          if (kind == 'overnight') ...[
            Labelled('Leaving', WhenField(value: from, onChanged: (v) => setState(() => from = v))),
            Labelled('Back by', WhenField(value: to, onChanged: (v) => setState(() => to = v))),
          ] else ...[
            Labelled('Date', WhenField(value: day, time: false, past: kind == 'od', onChanged: (v) => setState(() => day = v))),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Labelled(kind == 'od' ? 'From' : 'Out from', WhenField(value: from, date: false, onChanged: (v) => setState(() => from = v)))),
              const SizedBox(width: 12),
              Expanded(child: Labelled(kind == 'od' ? 'Until' : 'Back by', WhenField(value: to, date: false, onChanged: (v) => setState(() => to = v)))),
            ]),
          ],
          Labelled('What for', TextField(controller: reason, minLines: 2, maxLines: 4, maxLength: 500, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(counterText: ''))),
          if (kind == 'od') ...[
            const Heading('Classes you will miss'),
            for (final (n, f) in classes)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(children: [
                  Expanded(child: TextField(controller: n, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Subject'))),
                  const SizedBox(width: 10),
                  Expanded(child: TextField(controller: f, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Faculty'))),
                ]),
              ),
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    onPressed: () => setState(() => classes.add((TextEditingController(), TextEditingController()))),
                    icon: const Icon(Icons.add),
                    label: const Text('Add another class'))),
          ],
          const SizedBox(height: 28),
          ActionButton('Send for approval', submit),
        ]),
      );
}
