import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart' show Obx, ever, Worker;

import '../brand.dart';
import '../icons.dart';
import '../models.dart';
import '../session.dart';
import '../theme.dart';
import '../ui.dart';
import 'profile.dart';

const kindIcons = {'late': Ic.moonStar, 'overnight': Ic.bedDouble, 'od': Ic.graduationCap};

String passWhen(Pass p) => sameDay(p.starts, p.ends) ? '${fmtDay(p.starts)}, ${fmtRange(p.starts, p.ends)}' : '${fmtWhen(p.starts)}\nto ${inline(fmtWhen(p.ends))}';

String statusText(Pass p, DateTime now) => switch (p.status) {
      'pending' => p.over ? 'Ran out before it was approved' : 'Waiting for ${stageLabels[p.stage]}',
      'approved' => p.over
          ? 'Approved, now over'
          : p.inUse
              ? 'Approved, ${fmtSpan(p.ends.difference(now))} left'
              : 'Approved, starts in ${fmtSpan(p.starts.difference(now))}',
      'rejected' => 'Rejected',
      _ => 'Cancelled',
    };

/// Each approval this request has had, is waiting on, or still needs. Steps that were not needed are left out.
List<({String stage, PassEvent? event, bool now})> journey(Pass p) {
  final flow = session.flows[p.kind] ?? const <String>[], at = p.stage == null ? flow.length : flow.indexOf(p.stage!);
  final acted = {for (final e in p.events) if (e.stage != null) e.stage!: e};
  return [
    for (final (i, s) in flow.indexed)
      if (acted.containsKey(s) || (p.pending && i >= at)) (stage: s, event: acted[s], now: p.pending && i == at),
  ];
}

/// One half of a ticket, with a bite taken out of each corner along the tear line.
class _Half extends CustomClipper<Path> {
  const _Half(this.top);
  final bool top;
  @override
  Path getClip(Size s) {
    const r = Radius.circular(22), bite = Radius.circular(9);
    final p = Path();
    if (top) {
      p
        ..moveTo(0, 22)
        ..arcToPoint(const Offset(22, 0), radius: r)
        ..lineTo(s.width - 22, 0)
        ..arcToPoint(Offset(s.width, 22), radius: r)
        ..lineTo(s.width, s.height - 9)
        ..arcToPoint(Offset(s.width - 9, s.height), radius: bite, clockwise: false)
        ..lineTo(9, s.height)
        ..arcToPoint(Offset(0, s.height - 9), radius: bite, clockwise: false);
    } else {
      p
        ..moveTo(9, 0)
        ..lineTo(s.width - 9, 0)
        ..arcToPoint(Offset(s.width, 9), radius: bite, clockwise: false)
        ..lineTo(s.width, s.height - 22)
        ..arcToPoint(Offset(s.width - 22, s.height), radius: r)
        ..lineTo(22, s.height)
        ..arcToPoint(Offset(0, s.height - 22), radius: r)
        ..lineTo(0, 9)
        ..arcToPoint(const Offset(9, 0), radius: bite, clockwise: false);
    }
    return p..close();
  }

  @override
  bool shouldReclip(_Half old) => old.top != top;
}

/// The tear line. On a pass in use it is also the time bar: the lit part is time already used.
class _Tear extends CustomPainter {
  _Tear(this.color, this.used);
  final Color color;
  final double? used;
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()..strokeWidth = 1.5..strokeCap = StrokeCap.round;
    const from = 18.0;
    final to = s.width - 18, sun = used == null ? null : from + (to - from) * used!;
    for (double x = from; x < to; x += 9) {
      canvas.drawLine(Offset(x, 0), Offset(x + 4, 0), p..color = sun != null && x < sun ? orange : color);
    }
    if (sun != null) {
      canvas
        ..drawLine(const Offset(from, 0), Offset(sun, 0), p..strokeWidth = 3..color = const Color(0xFFFFB41F))
        ..save()
        ..translate(sun - 15, -17)
        ..scale(30 / 200);
      paintMark(canvas, tint: cream);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Tear o) => o.color != color || o.used != used;
}

/// A request drawn as a ticket. While it waits it is plain; once approved, its sky lights up.
class PassTicket extends StatelessWidget {
  const PassTicket(this.p, {super.key, this.showName = false, this.picked, this.onPick, this.tappable = true});
  final Pass p;
  final bool showName, tappable;
  final bool? picked;
  final ValueChanged<bool>? onPick;

  @override
  Widget build(BuildContext context) => Live(
        builder: (context, now) => Obx(() {
          final c = context.colors, lit = p.valid, dim = !lit && !(p.pending && !p.over), fg = lit ? cream : dim ? c.onSurfaceVariant : c.onSurface;
          final steps = journey(p), done = steps.where((s) => s.event != null).length;
          final sky = Grade.at(p.starts), used = p.inUse ? now.difference(p.starts).inSeconds / p.ends.difference(p.starts).inSeconds : null;
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Semantics(
              button: tappable,
              child: _TapScale(
                onTap: tappable ? () => open(PassScreen(p.id)) : null,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  ClipPath(
                    clipper: const _Half(true),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                          color: context.tones.card,
                          gradient: lit ? LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [sky.top, sky.mid, sky.low]) : null),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(20, 18, onPick == null ? 20 : 8, used == null ? 20 : 28), // room for the sun
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(showName ? p.name : p.label, style: T.heading.copyWith(fontSize: 19, color: fg)),
                              const SizedBox(height: 3),
                              if (showName) Text(p.label, style: T.strong.copyWith(color: fg)),
                              Text(passWhen(p), style: T.small.copyWith(fontSize: 14, color: fg)),
                              const SizedBox(height: 6),
                              Text(p.reason, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: lit ? cream.withValues(alpha: .82) : c.onSurfaceVariant)),
                            ]),
                          ),
                          if (onPick != null)
                            Tick(on: picked ?? false, label: 'Select ${p.name}', onChanged: onPick)
                          else
                            Icon(kindIcons[p.kind], size: 22, color: lit ? cream.withValues(alpha: .85) : c.outline),
                        ]),
                      ),
                    ),
                  ),
                  CustomPaint(
                    foregroundPainter: _Tear(c.outline.withValues(alpha: .55), used),
                    child: ClipPath(
                    clipper: const _Half(false),
                    child: ColoredBox(
                      color: context.tones.card,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 15, 20, 16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Row(children: [
                            if (lit) Padding(padding: const EdgeInsets.only(right: 7), child: Icon(Ic.circleCheck, size: 17, color: context.tones.good)),
                            Expanded(
                                child: Text(statusText(p, now),
                                    style: T.small.copyWith(
                                        fontWeight: FontWeight.w700, color: p.status == 'rejected' ? context.tones.bad : dim ? c.onSurfaceVariant : c.onSurface))),
                            if (p.pending && steps.length > 1) Muted('$done of ${steps.length}'),
                          ]),
                          if (p.pending && steps.isNotEmpty) ...[
                            const SizedBox(height: 11),
                            ExcludeSemantics(
                              child: Row(children: [
                                for (final (i, s) in steps.indexed)
                                  Expanded(
                                    child: AnimatedContainer(
                                      duration: context.motion(400),
                                      height: 5,
                                      margin: EdgeInsets.only(right: i == steps.length - 1 ? 0 : 4),
                                      decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(3),
                                          color: s.event != null ? orange : s.now ? orange.withValues(alpha: .4) : c.surfaceContainerHighest),
                                    ),
                                  ),
                              ]),
                            ),
                          ],
                        ]),
                      ),
                    ),
                  )),
                ]),
              ),
            ),
          );
        }),
      );
}

/// The same give as [Tap], without a box: a ticket has its own outline.
class _TapScale extends StatefulWidget {
  const _TapScale({required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;
  @override
  State<_TapScale> createState() => _TapScaleState();
}

class _TapScaleState extends State<_TapScale> {
  bool down = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: widget.onTap,
        onTapDown: widget.onTap == null ? null : (_) => setState(() => down = true),
        onTapUp: (_) => setState(() => down = false),
        onTapCancel: () => setState(() => down = false),
        child: AnimatedScale(scale: down ? .975 : 1, duration: context.motion(down ? 90 : 260), curve: Curves.easeOutCubic, child: widget.child),
      );
}

class PassesTab extends StatelessWidget {
  const PassesTab({super.key});
  @override
  Widget build(BuildContext context) => Live(
        builder: (context, now) => Obx(() {
          final live = session.passes.where((p) => p.active).toList(), past = session.passes.where((p) => !p.active).toList();
          return TabPage('Passes and OD', children: [
            if (session.toApprove.isNotEmpty)
              Tile(
                color: context.colors.secondaryContainer,
                onTap: () => open(const ApprovalsScreen()),
                child: Row(children: [
                  Icon(Ic.stamp, size: 20, color: context.colors.onSecondaryContainer),
                  const SizedBox(width: 14),
                  Expanded(child: Text('Waiting for your approval', style: T.strong.copyWith(color: context.colors.onSecondaryContainer))),
                  CountBadge(session.toApprove.length),
                ]),
              ),
            if (live.isEmpty)
              Empty(past.isEmpty ? 'Apply for a late permit, an overnight pass or OD, and follow each approval here.' : 'Nothing active right now.', icon: Ic.ticket)
            else
              Folding(items: live, id: (p) => p.id, builder: PassTicket.new),
            if (past.isNotEmpty) ...[
              const Heading('Earlier'),
              Group(children: [
                for (final p in past) Line(p.label, icon: kindIcons[p.kind], detail: '${passWhen(p).replaceAll('\n', ' ')}\n${statusText(p, now)}', onTap: () => open(PassScreen(p.id))),
              ]),
            ],
          ]);
        }),
      );
}

Future<bool> decide(List<String> ids, bool approve) async {
  var note = '';
  if (!approve) {
    final why = await ask(ids.length == 1 ? 'Why are you rejecting it?' : 'Why are you rejecting these ${ids.length}?', ids.length == 1 ? 'Reject' : 'Reject ${ids.length}',
        detail: 'They see this reason.', long: true);
    if (why == null) return false;
    note = why;
  }
  return attempt(() => session.decide(ids, approve, note), done: '${ids.length == 1 ? '' : '${ids.length} '}${approve ? 'approved' : 'rejected'}'._cap);
}

extension on String {
  String get _cap => isEmpty ? this : this[0].toUpperCase() + substring(1);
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
        final list = session.toApprove.toList();
        picked.retainAll(list.map((p) => p.id)); // someone else may have dealt with it meanwhile
        final n = picked.length;
        return Screen(
          title: 'To approve',
          actions: [
            if (list.length > 1)
              TextButton(
                  onPressed: () => setState(() => n == list.length ? picked.clear() : picked.addAll(list.map((p) => p.id))),
                  child: Text(n == list.length ? 'Clear' : 'Select all')),
          ],
          action: list.isEmpty
              ? null
              : Row(children: [
                  Expanded(child: ActionButton(n < 2 ? 'Reject' : 'Reject $n', n == 0 ? null : () => act(false), tonal: true)),
                  const SizedBox(width: 12),
                  Expanded(child: ActionButton(n < 2 ? 'Approve' : 'Approve $n', n == 0 ? null : () => act(true))),
                ]),
          child: Body(children: [
            if (list.isEmpty) const Empty('Nothing is waiting on you.', icon: Ic.circleCheck) else const Padding(padding: EdgeInsets.only(bottom: 14), child: Muted('Tick the ones to approve or reject. Tap a ticket for its details.')),
            Folding(
                items: list,
                id: (p) => p.id,
                builder: (p) => PassTicket(p, showName: true, picked: picked.contains(p.id), onPick: (v) => setState(() => v ? picked.add(p.id) : picked.remove(p.id)))),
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
  final _loaded = GlobalKey<LoadedState>();
  late final Worker _watch = ever(session.notes, (_) => reload());
  void reload() => _loaded.currentState?.reload();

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

  @override
  Widget build(BuildContext context) => Loaded<Pass?>(
        key: _loaded,
        load: () => session.pass(widget.id),
        waiting: const Screen(child: Center(child: SunLoader())),
        builder: (context, p) {
          if (p == null) return const Screen(child: Centered("You can't see this request.", icon: Ic.ticket));
          return Obx(() {
            final team = session.team(p.teamId), canDecide = session.toApprove.any((x) => x.id == p.id);
            final canCancel = p.applicantId == session.me && p.active;
            return Screen(
              title: p.applicantId == session.me ? p.label : p.name,
              action: canDecide
                  ? Row(children: [
                      Expanded(child: ActionButton('Reject', () async => await decide([p.id], false) ? reload() : null, tonal: true)),
                      const SizedBox(width: 12),
                      Expanded(child: ActionButton('Approve', () async => await decide([p.id], true) ? reload() : null)),
                    ])
                  : canCancel
                      ? ActionButton('Cancel request', () async {
                          if (await confirm('Cancel this ${p.kind == 'od' ? 'OD' : p.label.toLowerCase()}?', 'Cancel request') && await attempt(() => session.cancelPass(p.id), done: 'Request cancelled')) reload();
                        }, tonal: true)
                      : null,
              child: Body(children: [
                PassTicket(p, tappable: false),
                const SizedBox(height: 4),
                Group(children: [
                  Line(p.name, leading: Avatar(p.name, size: 26), detail: p.regNo),
                  if (p.kind != 'od') Line('${p.hostel}, room ${p.room}', icon: Ic.building2),
                  if (team != null) Line(team.name, icon: TeamMark.icons[team.kind]),
                  if (p.reason.length > 70) Line(p.reason, icon: Ic.flag),
                ]),
                if (p.classes.isNotEmpty) ...[
                  const Heading('Classes missed'),
                  Group(children: [for (final k in p.classes) Line(k['name'] ?? '', icon: Ic.graduationCap, detail: (k['faculty'] ?? '').isEmpty ? null : k['faculty'])]),
                ],
                const Heading('Approvals'),
                _Journey(p),
              ]),
            );
          });
        },
      );
}

/// Every step from applying to the final signature, with the light reaching as far as it has got.
class _Journey extends StatelessWidget {
  const _Journey(this.p);
  final Pass p;
  @override
  Widget build(BuildContext context) {
    final applied = p.events.firstWhereOrNull((e) => e.action == 'applied'), cancelled = p.events.firstWhereOrNull((e) => e.action == 'cancelled');
    final rows = <(String, String?, String?, int)>[
      if (applied != null) ('Applied', null, fmtWhen(applied.at), 1),
      for (final s in journey(p))
        s.event != null
            ? (
                '${s.event!.action == 'approved' ? 'Approved' : 'Rejected'} by ${s.event!.actor}',
                s.event!.note,
                '${stageLabels[s.stage]}, ${inline(fmtWhen(s.event!.at))}',
                s.event!.action == 'approved' ? 1 : 3
              )
            : (stageLabels[s.stage]!, null, s.now ? 'Waiting for their decision' : 'Comes next', s.now ? 2 : 0),
      if (cancelled != null) ('Cancelled', null, fmtWhen(cancelled.at), 3),
    ];
    final c = context.colors;
    return Column(children: [
      for (final (i, (title, note, detail, state)) in rows.indexed)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              width: 38,
              child: Column(children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: switch (state) { 1 => orange, 3 => context.tones.bad, _ => null },
                      border: Border.all(width: 2, color: switch (state) { 0 => c.outlineVariant, 3 => context.tones.bad, _ => orange })),
                  child: state == 1
                      ? const Icon(Ic.check, size: 14, color: night)
                      : state == 3
                          ? Icon(Ic.x, size: 14, color: c.surface)
                          : null,
                ),
                if (i < rows.length - 1)
                  Expanded(
                      child: Container(
                          width: 2.5,
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          decoration: BoxDecoration(color: rows[i + 1].$4 == 0 ? c.outlineVariant : orange, borderRadius: BorderRadius.circular(2)))),
              ]),
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(left: 6, top: 2, bottom: i < rows.length - 1 ? 20 : 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: T.strong.copyWith(color: state == 0 ? c.onSurfaceVariant : null)),
                  if (note?.isNotEmpty ?? false) Text(note!, style: T.body),
                  if (detail != null) Muted(detail),
                ]),
              ),
            ),
          ]),
        ),
    ]);
  }
}

class ApplyScreen extends StatefulWidget {
  const ApplyScreen({super.key, this.kind = 'late'});
  final String kind;
  @override
  State<ApplyScreen> createState() => _ApplyScreenState();
}

class _ApplyScreenState extends State<ApplyScreen> {
  late final teams = () {
    final own = session.teams.where((t) => t.direct).toList();
    return own.isEmpty ? session.teams.toList() : own;
  }();
  late String team = teams.first.id;
  late String kind = widget.kind;
  DateTime? day, from, backDay, to;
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

  DateTime _on(DateTime d, DateTime t, [int plus = 0]) => DateTime(d.year, d.month, d.day + plus, t.hour, t.minute);

  /// Start and end, once enough is filled in.
  (DateTime, DateTime)? get span {
    if (day == null || from == null || to == null || (kind == 'overnight' && backDay == null)) return null;
    final start = _on(day!, from!);
    var end = _on(kind == 'overnight' ? backDay! : day!, to!);
    // Coming back at 12:30 AM means the next day.
    if (kind == 'late' && !end.isAfter(start)) end = _on(day!, to!, 1);
    return (start, end);
  }

  /// What the pass needs from the profile that is not there yet.
  List<String> get missing => [
        for (final (k, name) in [('reg_no', 'registration number'), if (kind != 'od') ...[('hostel', 'hostel'), ('room', 'room')]])
          if ((session.details[k] ?? '').isEmpty) name,
      ];

  Future<void> submit() async {
    if (span == null) return say('Fill in the date and times.', icon: Ic.circleAlert);
    final (start, end) = span!;
    if (!end.isAfter(start)) return say('The end must be after the start.', icon: Ic.circleAlert);
    if (reason.text.trim().length < 3) return say('Say what it is for.', icon: Ic.circleAlert);
    final missed = [
      for (final (n, f) in classes)
        if (n.text.trim().isNotEmpty) {'name': n.text.trim(), 'faculty': f.text.trim()},
    ];
    if (kind == 'od' && missed.isEmpty) return say('Add the classes you will miss.', icon: Ic.circleAlert);
    String? id;
    if (await attempt(() async => id = await session.apply(kind, team, start, end, reason.text, kind == 'od' ? missed : []))) {
      close();
      final p = session.passes.firstWhereOrNull((p) => p.id == id);
      say('Sent for approval', detail: p?.stage == null ? null : '${stageLabels[p!.stage]} sees it first.', icon: Ic.ticket);
    }
  }

  @override
  Widget build(BuildContext context) => Obx(() {
        final need = missing, s = span;
        return Screen(
          title: 'Apply',
          action: ActionButton('Send for approval', need.isEmpty ? submit : null),
          child: Body(refresh: false, children: [
            Segments<String>(
                options: const {'late': 'Late permit', 'overnight': 'Overnight', 'od': 'OD'},
                value: kind,
                onChanged: (k) => setState(() {
                      kind = k;
                      day = from = backDay = to = null;
                    })),
            if (need.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Tile(
                  color: context.colors.secondaryContainer,
                  onTap: () => open(const DetailsForm()),
                  child: Row(children: [
                    Expanded(
                        child: Text('Add your ${need.length == 1 ? need.first : '${need.sublist(0, need.length - 1).join(', ')} and ${need.last}'} first. It goes on the ${kind == 'od' ? 'form' : 'pass'}.',
                            style: T.strong.copyWith(color: context.colors.onSecondaryContainer))),
                    Icon(Ic.chevronRight, size: 18, color: context.colors.onSecondaryContainer),
                  ]),
                ),
              ),
            if (teams.length > 1)
              Labelled('For which team',
                  Choose<String>(title: 'Which team is it for?', options: {for (final t in teams) t.id: t.name}, value: team, onChanged: (v) => setState(() => team = v)))
            else
              Padding(padding: const EdgeInsets.only(top: 18), child: Muted('For ${teams.first.name}', style: T.body)),
            if (kind == 'overnight') ...[
              Labelled('Leaving', _pair(day, from, (v) => day = v, (v) => from = v)),
              Labelled('Back by', _pair(backDay, to, (v) => backDay = v, (v) => to = v, start: day)),
            ] else ...[
              Labelled('Date', WhenField(value: day, past: kind == 'od', onChanged: (v) => setState(() => day = v))),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Labelled(kind == 'od' ? 'From' : 'Out from', WhenField(value: from, time: true, onChanged: (v) => setState(() => from = v)))),
                const SizedBox(width: 10),
                Expanded(child: Labelled(kind == 'od' ? 'Until' : 'Back by', WhenField(value: to, time: true, onChanged: (v) => setState(() => to = v)))),
              ]),
            ],
            AnimatedSize(
              duration: context.motion(240),
              alignment: Alignment.topCenter,
              child: s == null || !s.$2.isAfter(s.$1)
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Row(children: [
                        Icon(kindIcons[kind], size: 17, color: context.tones.accentText),
                        const SizedBox(width: 10),
                        Expanded(child: Muted('${fmtSpan(s.$2.difference(s.$1))}${kind == 'late' && !sameDay(s.$1, s.$2) ? ', back ${inline(fmtWhen(s.$2))}' : ''}')),
                      ]),
                    ),
            ),
            Labelled('What for', Input(reason, lines: 4, max: 500, caps: TextCapitalization.sentences, hint: 'What you are doing for Aaruush')),
            if (kind == 'od') ...[
              const Heading('Classes you will miss'),
              for (final (n, f) in classes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(children: [
                    Expanded(child: Input(n, hint: 'Subject', caps: TextCapitalization.words)),
                    const SizedBox(width: 10),
                    Expanded(child: Input(f, hint: 'Faculty', caps: TextCapitalization.words)),
                  ]),
                ),
              Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        setState(() => classes.add((TextEditingController(), TextEditingController())));
                      },
                      icon: const Icon(Ic.plus, size: 18),
                      label: const Text('Add another class'))),
            ],
          ]),
        );
      });

  Widget _pair(DateTime? d, DateTime? t, ValueChanged<DateTime> onDay, ValueChanged<DateTime> onTime, {DateTime? start}) => Row(children: [
        Expanded(child: WhenField(value: d, from: start?.add(const Duration(days: 1)), onChanged: (v) => setState(() => onDay(v)))),
        const SizedBox(width: 10),
        Expanded(child: WhenField(value: t, time: true, onChanged: (v) => setState(() => onTime(v)))),
      ]);
}
