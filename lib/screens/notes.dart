import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart' show Obx;

import '../icons.dart';
import '../models.dart';
import '../session.dart';
import '../theme.dart';
import '../ui.dart';
import 'meetings.dart';
import 'passes.dart';
import 'tasks.dart';
import 'teams.dart';

/// Opens whatever a notification is about, fetching it first if this phone has not seen it yet.
Future<void> openRef(String kind, String? ref) async {
  if (ref == null) return;
  bool known() => switch (kind) {
        'meeting' => session.meetings.any((m) => m.id == ref),
        'task' => session.tasks.any((t) => t.id == ref),
        'team' => session.team(ref) != null,
        _ => true,
      };
  if (!known()) await session.refreshAll().catchError((_) {});
  if (!known()) return say(switch (kind) { 'task' => 'That task was removed.', 'team' => "You're no longer in that team.", _ => 'That meeting is no longer available.' });
  switch (kind) {
    case 'meeting':
      open(MeetingScreen(ref));
    case 'task':
      showTask(ref);
    case 'team':
      open(TeamScreen(ref));
    case 'request':
      open(PassScreen(ref));
  }
}

const noteIcons = {'meeting': Ic.calendar, 'task': Ic.listChecks, 'request': Ic.ticket, 'team': Ic.usersRound};

class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});
  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  // Remember what was new on arrival, so it stays marked after being read.
  final fresh = {for (final n in session.notes) if (!n.read) n.id};

  @override
  void initState() {
    super.initState();
    session.markNotesRead().catchError((_) {});
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Notifications',
        child: Live(
          builder: (context, now) => Obx(() {
            final soon = session.upcoming.where((m) => m.starts.difference(now).inHours < 48).take(3).toList();
            final days = groupBy(session.notes, (Note n) => dayOf(n.at));
            return Body(children: [
              if (session.access.value != 'granted') const AskCard(),
              if (soon.isNotEmpty) ...[
                const Heading('Coming up', top: 6),
                Folding(items: soon, id: (m) => m.id, builder: MeetingCard.new),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Obx(() => Labelled(
                      'Count down on my phone',
                      hint: 'How long before a meeting the reminder appears.',
                      Segments<int>(options: Session.leads, value: session.lead.value, onChanged: session.setLead))),
                ),
              ],
              if (session.notes.isEmpty)
                const Padding(padding: EdgeInsets.only(top: 20), child: Empty('Meetings, tasks and pass updates show up here.', icon: Ic.bell)),
              for (final d in days.entries) ...[
                Heading(fmtDay(d.key)),
                Group(children: [
                  for (final n in d.value)
                    Semantics(
                      label: fresh.contains(n.id) ? 'New' : null,
                      child: InkWell(
                        onTap: () => openRef(n.kind, n.refId),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Icon(noteIcons[n.kind] ?? Ic.bell, size: 19, color: fresh.contains(n.id) ? context.tones.accentText : context.colors.outline),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Expanded(child: Text(n.title, style: T.strong.copyWith(fontWeight: fresh.contains(n.id) ? FontWeight.w700 : FontWeight.w600))),
                                  const SizedBox(width: 10),
                                  Muted(fmtAgo(n.at), style: T.tiny.copyWith(height: 1.75)),
                                  if (fresh.contains(n.id))
                                    Container(width: 8, height: 8, margin: const EdgeInsets.only(left: 7, top: 7), decoration: const BoxDecoration(color: orange, shape: BoxShape.circle)),
                                ]),
                                if (n.body.isNotEmpty) Muted(n.body.replaceAll(RegExp(' (?=[AP]M)'), '\u00A0')), // "4:30 PM" stays in one piece
                              ]),
                            ),
                          ]),
                        ),
                      ),
                    ),
                ]),
              ],
            ]);
          }),
        ),
      );
}

/// Phone notifications are off: say what that costs and how to fix it.
class AskCard extends StatelessWidget {
  const AskCard({super.key});
  @override
  Widget build(BuildContext context) => Tile(
        color: context.colors.secondaryContainer,
        child: Row(children: [
          Icon(Ic.bellRing, size: 20, color: context.colors.onSecondaryContainer),
          const SizedBox(width: 14),
          Expanded(child: Text('Reminders are off on this phone.', style: T.strong.copyWith(color: context.colors.onSecondaryContainer))),
          TextButton(onPressed: session.turnOnNotifications, child: Text(session.access.value == 'denied' ? 'Open settings' : 'Turn on')),
        ]),
      );
}
