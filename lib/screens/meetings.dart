import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart' show Obx;

import '../brand.dart';
import '../icons.dart';
import '../models.dart';
import '../session.dart';
import '../theme.dart';
import '../timebar.dart';
import '../ui.dart';

/// A meeting in a list. In its last hour, and while it is on, it carries its own time bar.
class MeetingTile extends StatelessWidget {
  const MeetingTile(this.m, {super.key, this.showTeam = true, this.showDay = false});
  final Meeting m;
  final bool showTeam, showDay;
  @override
  Widget build(BuildContext context) => Live(
        fast: (now) => m.starts.difference(now).inMinutes < 60 && !m.over,
        builder: (context, now) => Obx(() {
          final w = Wait(m, now), c = context.colors, out = session.declined(m), dim = m.over || out;
          final sky = Grade.at(m.starts), mine = m.rsvps[session.me]?.going;
          final (note, tone) = m.cancelled
              ? ('Cancelled', context.tones.bad)
              : w.live
                  ? ('On now', context.tones.accentText)
                  : out
                      ? ('Not going', c.onSurfaceVariant)
                      : m.over
                          ? ('', c.onSurfaceVariant)
                          : m.starts.difference(now).inHours < 24
                              ? (w.short, context.tones.accentText)
                              : ('', c.onSurfaceVariant);
          return Tile(
            onTap: () => open(MeetingScreen(m.id)),
            child: Column(children: [
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(minWidth: MediaQuery.textScalerOf(context).scale(68)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(fmtTime(m.starts), softWrap: false, style: T.small.copyWith(fontWeight: FontWeight.w700, height: 1.6, color: dim ? c.onSurfaceVariant : null)),
                      Muted(showDay ? fmtDay(m.starts) : fmtTime(m.ends)),
                    ]),
                  ),
                  Container(
                    width: 4,
                    margin: const EdgeInsets.only(left: 6, right: 14),
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(3),
                        gradient: dim ? null : LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [sky.glow, sky.low]),
                        color: dim ? c.outlineVariant : null),
                  ),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(m.title,
                          style: T.strong.copyWith(
                              fontWeight: FontWeight.w700, color: dim ? c.onSurfaceVariant : null, decoration: m.cancelled ? TextDecoration.lineThrough : null)),
                      Muted([m.where, if (showTeam) session.team(m.teamId)?.name ?? ''].where((s) => s.isNotEmpty).join(', '), lines: 1),
                      if (note.isNotEmpty || (mine ?? false))
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Wrap(spacing: 12, children: [
                            if (note.isNotEmpty) Text(note, style: T.small.copyWith(fontWeight: FontWeight.w700, color: tone)),
                            if (mine ?? false)
                              Row(mainAxisSize: MainAxisSize.min, children: [Icon(Ic.check, size: 14, color: context.tones.good), const SizedBox(width: 4), const Flexible(child: Muted("You're going"))]),
                          ]),
                        ),
                    ]),
                  ),
                ]),
              ),
              if (w.close && !m.over && !out) Padding(padding: const EdgeInsets.only(top: 14), child: TimeBar(w)),
            ]),
          );
        }),
      );
}

/// The next few meetings with everything needed to walk in ready: time left, place, and what to bring.
class MeetingCard extends StatelessWidget {
  const MeetingCard(this.m, {super.key});
  final Meeting m;
  @override
  Widget build(BuildContext context) => Tile(
        onTap: () => open(MeetingScreen(m.id)),
        side: BorderSide(color: context.tones.line),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Live(
          fast: (now) => m.starts.difference(now).inMinutes < 60 && !m.over,
          builder: (context, now) {
            final w = Wait(m, now);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Text(m.title, style: T.heading.copyWith(fontSize: 17))),
                const SizedBox(width: 12),
                w.ticking
                    ? Rolling(w.long, style: T.heading.copyWith(color: context.tones.accentText, fontFeatures: T.display.fontFeatures))
                    : Text(w.live ? 'On now' : w.short, style: T.strong.copyWith(height: 1.55, color: context.tones.accentText)),
              ]),
              const SizedBox(height: 2),
              Muted('${sameDay(m.starts, now) ? '' : '${fmtDay(m.starts)}, '}${fmtRange(m.starts, m.ends)}, ${m.where}', lines: 2),
              const SizedBox(height: 16),
              TimeBar(w),
              if (m.bring.isNotEmpty) ...[const SizedBox(height: 14), BringPills(m, color: context.colors.surfaceContainerHigh)],
              if (m.link != null && w.close) ...[const SizedBox(height: 14), ActionButton('Join meeting', () => openLink(m.place), icon: Ic.video)],
            ]);
          },
        ),
      );
}

/// What to bring or prepare, as pills to tick off.
class BringPills extends StatelessWidget {
  const BringPills(this.m, {super.key, this.color});
  final Meeting m;
  final Color? color;
  @override
  Widget build(BuildContext context) => Obx(() {
        final done = session.prepared[m.id] ?? const <String>{};
        return Wrap(spacing: 8, runSpacing: 8, children: [
          for (final b in m.bring)
            Pill(b,
                on: done.contains(b),
                color: color,
                leading: Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Icon(done.contains(b) ? Ic.check : Ic.backpack, size: 16, color: done.contains(b) ? context.tones.accentText : context.colors.outline),
                ),
                onTap: () => attempt(() => session.setPrepared(m, b, !done.contains(b)), refresh: false)),
        ]);
      });
}

class BringList extends StatelessWidget {
  const BringList(this.m, {super.key});
  final Meeting m;
  @override
  Widget build(BuildContext context) => Obx(() {
        final done = session.prepared[m.id] ?? const <String>{};
        return Group(children: [
          for (final b in m.bring)
            InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                attempt(() => session.setPrepared(m, b, !done.contains(b)), refresh: false);
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 16, 4),
                child: Row(children: [
                  IgnorePointer(child: Tick(on: done.contains(b), label: b, onChanged: (_) {})),
                  const SizedBox(width: 4),
                  Expanded(
                    child: AnimatedDefaultTextStyle(
                        duration: context.motion(220),
                        style: T.body.copyWith(fontFamily: 'Montserrat', color: done.contains(b) ? context.colors.onSurfaceVariant : context.colors.onSurface),
                        child: Text(b)),
                  ),
                ]),
              ),
            ),
        ]);
      });
}

class MeetingScreen extends StatelessWidget {
  const MeetingScreen(this.id, {super.key});
  final String id;

  void manage(Meeting m, Team team) => actions(m.title, [
        Line('Edit meeting', icon: Ic.pencil, onTap: () {
          close();
          open(MeetingForm(team: team, existing: m));
        }),
        Line('Cancel meeting', icon: Ic.calendarX2, color: navigator.currentContext!.tones.bad, onTap: () async {
          close();
          if (await confirm('Cancel this meeting?', 'Cancel meeting', detail: 'Everyone in ${team.name} is told straight away.')) {
            await attempt(() => session.cancelMeeting(m.id), done: 'Cancelled. ${team.name} has been told.');
          }
        }),
      ]);

  @override
  Widget build(BuildContext context) => Obx(() {
        final m = session.meetings.firstWhereOrNull((m) => m.id == id);
        if (m == null) {
          return const Screen(child: Centered('This meeting is no longer available.', icon: Ic.calendarX2));
        }
        final team = session.team(m.teamId), mine = m.rsvps[session.me]?.going, leads = team?.role.leads ?? false;
        final going = [for (final r in m.rsvps.values) if (r.going) r.name], cant = [for (final r in m.rsvps.values) if (!r.going) r.name];
        return Scaffold(
          body: AnnotatedRegion(
            value: bars(context, sky: true),
            child: Refresh(
              offset: MediaQuery.paddingOf(context).top,
              child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
                Live(
                  fast: (now) => m.starts.difference(now).inMinutes < 60 && !m.over,
                  builder: (context, now) => _header(context, m, team, now, m.over || !leads || team == null ? null : () => manage(m, team)),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(Body.side(context), 14, Body.side(context), 32 + MediaQuery.paddingOf(context).bottom),
                  sliver: SliverList.list(children: [
                    if (!m.over) ...[
                      if (m.link != null) Padding(padding: const EdgeInsets.only(bottom: 14), child: ActionButton('Join meeting', () => openLink(m.place), icon: Ic.video)),
                      Segments<bool>(
                          options: const {true: "I'm going", false: "Can't make it"}, value: mine, onChanged: (v) => attempt(() => session.rsvp(m, v))),
                    ],
                    if (m.bring.isNotEmpty) ...[
                      Heading('Bring or prepare', trailing: Muted('${session.prepared[m.id]?.where(m.bring.contains).length ?? 0} of ${m.bring.length} ready')),
                      BringList(m),
                    ],
                    if (m.agenda.isNotEmpty || !m.over) const Heading('Agenda'),
                    if (m.agenda.isEmpty && !m.over) const Empty('No agenda yet.', icon: Ic.listChecks),
                    if (m.agenda.isNotEmpty)
                      Group(children: [
                        for (final (i, a) in m.agenda.indexed)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              SizedBox(width: 28, child: Text('${i + 1}', style: T.strong.copyWith(height: 1.45, color: context.tones.accentText))),
                              Expanded(child: Text(a, style: T.body)),
                            ]),
                          ),
                      ]),
                    const Heading('Details'),
                    Group(children: [
                      Line('${fmtDay(m.starts)}, ${fmtRange(m.starts, m.ends)}', icon: Ic.clock, detail: 'Lasts ${fmtSpan(m.ends.difference(m.starts))}'),
                      if (m.place.isNotEmpty)
                        Line(m.place,
                            icon: m.online ? Ic.link : Ic.mapPin,
                            detail: m.online ? 'Joining link' : 'Venue',
                            onTap: () => copy(m.place, m.online ? 'Link' : 'Venue'),
                            trailing: Icon(Ic.copy, size: 17, color: context.colors.outline)),
                      if (team != null) Line(team.name, icon: TeamMark.icons[team.kind]),
                    ]),
                    if (m.rsvps.isNotEmpty) const Heading('Who has answered'),
                    if (going.isNotEmpty) _Answers('${going.length} going', going),
                    if (cant.isNotEmpty) _Answers("${cant.length} can't make it", cant),
                  ]),
                ),
              ]),
            ),
          ),
        );
      });

  Widget _header(BuildContext context, Meeting m, Team? team, DateTime now, VoidCallback? more) {
    final w = Wait(m, now), ground = context.colors.surface, dark = m.over;
    final room = MediaQuery.sizeOf(context).width - 2 * Body.side(context);
    double tall(String s, TextStyle style, [int lines = 1]) => SkyHeader.measure(context, s, style, room, lines);
    final height = [322.0, 172 + tall('A', T.small) * 2 + tall(m.title, T.title, 6) + tall('A', T.display)].max;
    final labels = w.at == null ? const <(double, String)>[] : [(0.0, w.from), (1.0, w.to), for (var i = 1; i < w.steps; i++) (i / w.steps, '')];
    return SliverPersistentHeader(
      pinned: true,
      delegate: SkyHeader(
        safe: MediaQuery.paddingOf(context).top,
        height: height,
        leading: (_) => const BackKey(color: cream),
        trailing: more == null ? null : IconButton(tooltip: 'Edit or cancel', onPressed: more, icon: const Icon(Ic.ellipsis, color: cream)),
        sky: (t) => SkyPainter(
            grade: dark ? Grade.over : Grade.at(m.starts),
            ground: ground,
            at: w.at,
            goal: w.at != null,
            inset: true,
            labels: labels,
            labelColor: context.colors.onSurfaceVariant,
            sag: 26 * t,
            below: 4 + 26 * t,
            markWidth: 22 + 30 * t),
        compact: Row(children: [
          Expanded(child: Text(m.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.strong)),
          Text(w.ticking ? w.long : w.short, style: T.strong.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(width: 6),
        ]),
        full: Padding(
          padding: EdgeInsets.fromLTRB(Body.side(context), 0, Body.side(context), 48),
          child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (team != null) Text(team.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: cream.withValues(alpha: .85))),
            const SizedBox(height: 4),
            Text(m.title, maxLines: 6, overflow: TextOverflow.ellipsis, style: T.title),
            const SizedBox(height: 8),
            FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: w.ticking ? Rolling(w.long, style: T.display) : Text(w.long, style: T.display.copyWith(fontSize: m.over ? 22 : null))),
            if (!m.over)
              Text(w.live ? 'On now, ends ${fmtTime(m.ends)}' : '${fmtDay(m.starts)}, ${fmtRange(m.starts, m.ends)}',
                  style: T.small.copyWith(color: cream.withValues(alpha: .85))),
          ]),
        ),
      ),
    );
  }
}

class _Answers extends StatelessWidget {
  const _Answers(this.title, this.names);
  final String title;
  final List<String> names;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text(title, style: T.strong)), Faces(names)]),
          const SizedBox(height: 6),
          Muted(names.join(', ')),
        ]),
      );
}

/// Every meeting in view, soonest first, then the last 30 days.
class MeetingList extends StatelessWidget {
  const MeetingList(this.all, {super.key, this.showTeam = true, this.empty = 'Nothing scheduled.', this.action, this.onAction});
  final List<Meeting> all;
  final bool showTeam;
  final String empty;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) {
    final next = all.where((m) => !m.over).toList(), past = all.where((m) => m.over).toList().reversed;
    final days = groupBy(next, (Meeting m) => dayOf(m.starts));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (next.isEmpty) Empty(empty, icon: Ic.calendar, action: action, onAction: onAction),
      for (final (i, d) in days.entries.indexed) ...[
        Heading(fmtDay(d.key), top: i == 0 ? 6 : 20),
        for (final m in d.value) MeetingTile(m, showTeam: showTeam),
      ],
      if (past.isNotEmpty) const Heading('Last 30 days'),
      for (final m in past) MeetingTile(m, showTeam: showTeam, showDay: true),
    ]);
  }
}

class MeetingsScreen extends StatelessWidget {
  const MeetingsScreen({super.key});
  @override
  Widget build(BuildContext context) => Screen(
      title: 'Your meetings', child: Obx(() => Body(children: [MeetingList(session.meetings.where(session.concerns).toList(), empty: 'Nothing coming up.')])));
}

class MeetingForm extends StatefulWidget {
  const MeetingForm({super.key, this.team, this.existing, this.day});
  final Team? team;
  final Meeting? existing;
  final DateTime? day;
  @override
  State<MeetingForm> createState() => _MeetingFormState();
}

class _MeetingFormState extends State<MeetingForm> {
  late final e = widget.existing;
  late final led = session.teams.where((t) => t.role.leads).sorted((a, b) => (b.direct ? 1 : 0) - (a.direct ? 1 : 0));
  late Team team = widget.team ?? led.first;
  late final title = TextEditingController(text: e?.title), place = TextEditingController(text: e?.place);
  late List<String> agenda = [...?e?.agenda], bring = [...?e?.bring];
  late bool online = e?.online ?? false;
  late DateTime? day = e?.starts ?? widget.day, time = e?.starts;
  late int minutes = e?.ends.difference(e!.starts).inMinutes ?? 60;

  @override
  void dispose() {
    title.dispose();
    place.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (title.text.trim().isEmpty) return say('Give the meeting a title.', icon: Ic.circleAlert);
    if (day == null || time == null) return say('Choose the day and time.', icon: Ic.circleAlert);
    if (place.text.trim().isEmpty) return say(online ? 'Add the joining link.' : 'Add the venue.', icon: Ic.circleAlert);
    final starts = DateTime(day!.year, day!.month, day!.day, time!.hour, time!.minute);
    if (starts.isBefore(clock()) && starts != e?.starts) return say('That time has already passed.', icon: Ic.circleAlert);
    final ok = await attempt(() => session.saveMeeting(id: e?.id, teamId: team.id, {
          'title': title.text.trim(),
          'online': online,
          'place': place.text.trim(),
          'starts_at': starts.toUtc().toIso8601String(),
          'ends_at': starts.add(Duration(minutes: minutes)).toUtc().toIso8601String(),
          'agenda': agenda,
          'prerequisites': bring,
        }));
    if (!ok) return;
    close();
    say(e == null ? 'Scheduled for ${inline(fmtWhen(starts))}' : 'Changes saved', detail: '${team.name} has been told.', icon: Ic.calendar);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: e == null ? 'New meeting' : 'Edit meeting',
        action: ActionButton(e == null ? 'Schedule meeting' : 'Save changes', save),
        child: Body(refresh: false, children: [
          if (widget.team == null && led.length > 1)
            Labelled('Team', Choose<String>(
                title: 'Which team is it for?',
                options: {for (final t in led) t.id: t.name},
                value: team.id,
                onChanged: (id) => setState(() => team = led.firstWhere((t) => t.id == id))))
          else
            Muted('For ${team.name}', style: T.body),
          Labelled('Title', Input(title, max: 120, caps: TextCapitalization.sentences, hint: 'What is it about?')),
          Labelled(
              'When',
              Row(children: [
                Expanded(child: WhenField(value: day, onChanged: (v) => setState(() => day = v))),
                const SizedBox(width: 10),
                Expanded(child: WhenField(value: time, time: true, onChanged: (v) => setState(() => time = v))),
              ])),
          Labelled(
              'How long',
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final m in {15, 30, 45, 60, 90, 120, 180, 240, minutes}.toList()..sort())
                  Pill(fmtSpan(Duration(minutes: m)), on: m == minutes, onTap: () => setState(() => minutes = m)),
              ])),
          Labelled('Where', Segments<bool>(options: const {false: 'In person', true: 'Online'}, value: online, onChanged: (v) => setState(() => online = v))),
          const SizedBox(height: 10),
          Input(place,
              max: 500,
              hint: online ? 'Joining link' : 'Venue',
              keyboard: online ? TextInputType.url : TextInputType.text,
              correct: !online,
              caps: online ? TextCapitalization.none : TextCapitalization.words,
              last: true),
          Labelled('Bring or prepare', hint: 'A laptop, drawings, a report to read. Everyone sees these in their reminder too.', LinesField(initial: bring, onChanged: (v) => bring = v, hint: 'Add an item')),
          Labelled('Agenda', LinesField(initial: agenda, onChanged: (v) => agenda = v, hint: 'Add a point', numbered: true)),
          const SizedBox(height: 12),
        ]),
      );
}
