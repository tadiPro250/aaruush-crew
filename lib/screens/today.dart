import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart' show Obx;
import 'package:intl/intl.dart';

import '../brand.dart';
import '../icons.dart';
import '../models.dart';
import '../phone.dart';
import '../session.dart';
import '../theme.dart';
import '../timebar.dart';
import '../ui.dart';
import 'meetings.dart';
import 'notes.dart';
import 'passes.dart';
import 'tasks.dart';

/// Everything that is yours, starting with what is next. The horizon is today, midnight to midnight:
/// the sun is now, and the bright stretches are your meetings.
class TodayTab extends StatefulWidget {
  const TodayTab({super.key});
  @override
  State<TodayTab> createState() => _TodayTabState();
}

class _TodayTabState extends State<TodayTab> with SingleTickerProviderStateMixin {
  // Opening the app: the sun travels along the horizon to the present.
  late final dawn = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  DateTime day = dayOf(clock());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (dawn.isDismissed) MediaQuery.disableAnimationsOf(context) ? dawn.value = 1 : dawn.forward();
  }

  @override
  void dispose() {
    dawn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final side = Body.side(context);
    return AnnotatedRegion(
      value: bars(context, sky: true),
      child: Refresh(
        offset: MediaQuery.paddingOf(context).top,
        child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
          Live(
            fast: (now) => session.upcoming.any((m) => m.starts.difference(now).inMinutes < 60),
            builder: (context, now) => Obx(() {
              final next = session.upcoming.firstOrNull, greeting = '${_hello(now)}, ${session.name.value.split(' ').first}';
              final today = session.meetings.where((m) => !m.cancelled && sameDay(m.starts, now) && session.concerns(m) && !session.declined(m)).toList();
              return _hero(context, now, next, greeting, today, session.unreadNotes);
            }),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 6, side, 104 + MediaQuery.paddingOf(context).bottom),
            sliver: SliverToBoxAdapter(child: Live(builder: (context, now) => Obx(() => _body(context, now)))),
          ),
        ]),
      ),
    );
  }

  static String _hello(DateTime t) => t.hour >= 4 && t.hour < 12 ? 'Good morning' : t.hour >= 12 && t.hour < 17 ? 'Good afternoon' : 'Good evening';

  Widget _hero(BuildContext context, DateTime now, Meeting? next, String greeting, List<Meeting> today, int unread) {
    final w = next == null ? null : Wait(next, now), midnight = dayOf(now);
    double at(DateTime t) => (t.difference(midnight).inSeconds / 86400).clamp(0, 1);
    final marks = [for (final m in today) (from: at(m.starts), to: at(m.ends), next: m == next)];
    final soft = cream.withValues(alpha: .86), room = MediaQuery.sizeOf(context).width - 2 * Body.side(context);
    double tall(String s, TextStyle style, [int lines = 1]) => SkyHeader.measure(context, s, style, room, lines);
    // Never shorter than this, so the page below does not jump about from one meeting to the next.
    final height = [326.0, if (next != null) 172 + tall('A', T.body) + tall(next.title, T.title, 2) + tall('A', T.display) + tall('A', T.small)].max;
    return AnimatedBuilder(
      animation: dawn,
      builder: (context, _) {
        final t = Curves.easeInOutCubic.transform(dawn.value), words = Curves.easeOut.transform(((dawn.value - .25) / .5).clamp(0, 1));
        return SliverPersistentHeader(
          pinned: true,
          delegate: SkyHeader(
            safe: MediaQuery.paddingOf(context).top,
            height: height,
            leading: (open) => Padding(
              padding: const EdgeInsets.only(left: 13),
              child: Row(children: [
                const SunMark(width: 38),
                const SizedBox(width: 11),
                Opacity(opacity: open, child: const Wordmark(height: 11.5)),
              ]),
            ),
            trailing: IconButton(
              tooltip: unread == 0 ? 'Notifications' : 'Notifications, $unread new',
              onPressed: () => open(const NotesScreen()),
              icon: Badge(
                  isLabelVisible: unread > 0,
                  backgroundColor: sunYellow,
                  textColor: night,
                  label: Text('$unread', style: T.tiny.copyWith(fontWeight: FontWeight.w700)),
                  child: const Icon(Ic.bell, color: cream, size: 23)),
            ),
            sky: (o) => SkyPainter(
                grade: Grade.at(now),
                ground: context.colors.surface,
                at: at(now) * t,
                rise: dawn.value,
                marks: dawn.value < 1 ? [for (final m in marks) if (m.from <= at(now) * t || m.from > at(now)) m] : marks,
                labels: const [(.25, '6 AM'), (.5, '12 PM'), (.75, '6 PM')],
                labelColor: context.colors.onSurfaceVariant,
                sag: 26 * o,
                below: 4 + 24 * o,
                markWidth: 22 + 28 * o),
            compact: Row(children: [
              Expanded(child: Text(next?.title ?? greeting, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.strong)),
              if (w != null) Text(w.ticking ? w.long : w.short, style: T.strong.copyWith(fontWeight: FontWeight.w700)),
            ]),
            full: Opacity(
              opacity: words,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: next == null ? null : () => open(MeetingScreen(next.id)),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(Body.side(context), 0, Body.side(context), 50),
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (next == null) ...[
                      Text(greeting, style: T.title.copyWith(fontSize: 30)),
                      const SizedBox(height: 6),
                      Text('No meetings coming up.', style: T.body.copyWith(color: soft)),
                    ] else ...[
                      Text(greeting, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.body.copyWith(color: soft)),
                      const SizedBox(height: 8),
                      Text(next.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.title),
                      const SizedBox(height: 4),
                      FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: w!.ticking ? Rolling(w.long, style: T.display) : Text(w.long, style: T.display)),
                      const SizedBox(height: 2),
                      Text('${sameDay(next.starts, now) ? '' : '${fmtDay(next.starts)}, '}${fmtRange(next.starts, next.ends)}, ${next.where}',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: soft)),
                    ],
                  ]),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _body(BuildContext context, DateTime now) {
    final waiting = session.toApprove.length, tasks = session.myTasks, passes = session.passes.where((p) => p.active).toList();
    final mine = session.meetings.where(session.concerns).toList(), first = dayOf(now), next = session.upcoming.firstOrNull;
    if (day.isBefore(first)) day = first;
    final here = mine.where((m) => sameDay(m.starts, day) && !(m.over && !sameDay(day, now))).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (waiting > 0)
        Tile(
          color: context.colors.secondaryContainer,
          onTap: () => open(const ApprovalsScreen()),
          child: Row(children: [
            Icon(Ic.stamp, size: 20, color: context.colors.onSecondaryContainer),
            const SizedBox(width: 14),
            Expanded(
                child: Text('$waiting ${waiting == 1 ? 'request needs' : 'requests need'} your approval',
                    style: T.strong.copyWith(color: context.colors.onSecondaryContainer))),
            Icon(Ic.chevronRight, size: 18, color: context.colors.onSecondaryContainer),
          ]),
        ),
      if (session.access.value != 'granted' && !session.hideAsk.value) const AskForNotifications(),
      if (next != null && next.bring.isNotEmpty) ...[
        Heading('Get ready', top: 16, trailing: Muted('${session.prepared[next.id]?.where(next.bring.contains).length ?? 0} of ${next.bring.length} ready')),
        BringPills(next),
      ],
      Heading('Your week', top: 28, action: 'All meetings', onAction: () => open(const MeetingsScreen())),
      WeekStrip(first: first, day: day, meetings: mine.where((m) => !m.cancelled && !session.declined(m)).toList(), onPick: (d) => setState(() => day = d)),
      const SizedBox(height: 14),
      AnimatedSize(
        duration: context.motion(280),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: AnimatedSwitcher(
          duration: context.motion(240),
          layoutBuilder: (now, old) => Stack(alignment: Alignment.topCenter, children: [for (final o in old) Positioned(left: 0, right: 0, top: 0, child: o), ?now]),
          child: Column(key: ValueKey(day), children: [
            if (here.isEmpty)
              Empty(sameDay(day, now) ? 'No meetings today.' : 'No meetings on ${DateFormat('EEEE').format(day)}.',
                  icon: Ic.calendar,
                  action: session.leadsAny ? 'Schedule one' : null,
                  onAction: () => open(MeetingForm(day: day)))
            else
              Folding(items: here, id: (m) => m.id, builder: MeetingTile.new),
          ]),
        ),
      ),
      Heading('Your tasks', trailing: tasks.length < 2 ? null : Muted('${tasks.length} open')),
      if (tasks.isEmpty) const Empty("You're all caught up.", icon: Ic.circleCheck),
      Folding(items: tasks, id: (t) => t.id, builder: TaskTile.new),
      if (passes.isNotEmpty) const Heading('Your passes'),
      Folding(items: passes, id: (p) => p.id, builder: PassTicket.new),
    ]);
  }
}

/// Seven days from today. Each bar is a meeting, coloured like the sky at that hour.
class WeekStrip extends StatelessWidget {
  const WeekStrip({super.key, required this.first, required this.day, required this.meetings, required this.onPick});
  final DateTime first, day;
  final List<Meeting> meetings;
  final ValueChanged<DateTime> onPick;
  @override
  Widget build(BuildContext context) {
    final at = List.generate(7, (i) => DateTime(first.year, first.month, first.day + i)), on = at.indexWhere((d) => sameDay(d, day)), c = context.colors;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: SizedBox(
        height: 82,
        child: Stack(children: [
          AnimatedAlign(
            duration: context.motion(360),
            curve: Curves.easeOutCubic,
            alignment: Alignment(-1 + on / 3, 0),
            child: FractionallySizedBox(
              widthFactor: 1 / 7,
              heightFactor: 1,
              child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(color: c.secondaryContainer, borderRadius: BorderRadius.circular(16))),
            ),
          ),
          Row(children: [
            for (final (i, d) in at.indexed)
              Expanded(
                child: Builder(builder: (context) {
                  final here = meetings.where((m) => sameDay(m.starts, d)).toList(), fg = i == on ? c.onSecondaryContainer : null;
                  return Semantics(
                    button: true,
                    selected: i == on,
                    label: '${fmtDay(d)}, ${here.isEmpty ? 'no meetings' : here.length == 1 ? '1 meeting' : '${here.length} meetings'}',
                    excludeSemantics: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onPick(d);
                      },
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text(DateFormat('EEE').format(d), style: T.tiny.copyWith(color: fg ?? c.onSurfaceVariant)),
                        const SizedBox(height: 3),
                        Text('${d.day}', style: T.heading.copyWith(height: 1.2, color: fg)),
                        const SizedBox(height: 7),
                        SizedBox(
                          height: 5,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(children: [
                              for (final m in here.take(3))
                                Container(
                                    width: 9,
                                    height: 5,
                                    margin: const EdgeInsets.symmetric(horizontal: 1.2),
                                    decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(3), gradient: LinearGradient(colors: [Grade.at(m.starts).low, Grade.at(m.starts).glow]))),
                            ]),
                          ),
                        ),
                      ]),
                    ),
                  );
                }),
              ),
          ]),
        ]),
      ),
    );
  }
}

/// Offered once, until it is allowed or put away.
class AskForNotifications extends StatelessWidget {
  const AskForNotifications({super.key});
  @override
  Widget build(BuildContext context) => Tile(
        side: BorderSide(color: context.tones.line),
        padding: const EdgeInsets.fromLTRB(16, 14, 6, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Ic.bellRing, size: 20, color: context.tones.accentText),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Get a ${Phone.countsDown ? 'countdown' : 'reminder'} before meetings', style: T.strong),
                const Muted('Your phone shows when it starts and what to bring, even with the app closed.'),
              ]),
            ),
            const SizedBox(width: 10),
          ]),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(onPressed: session.dismissAsk, style: TextButton.styleFrom(foregroundColor: context.colors.onSurfaceVariant), child: const Text('Not now')),
            TextButton(onPressed: session.turnOnNotifications, child: Text(session.access.value == 'denied' ? 'Open settings' : 'Turn on')),
          ]),
        ]),
      );
}
