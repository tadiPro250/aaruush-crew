import 'package:flutter/material.dart' hide Page;
import 'package:get/get.dart';

import '../models.dart';
import '../session.dart';
import '../ui.dart';
import 'meetings.dart';
import 'passes.dart';
import 'profile.dart';
import 'tasks.dart';
import 'teams.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;

  @override
  Widget build(BuildContext context) => Obx(() {
        if (!session.ready.value) {
          return Scaffold(
            body: Center(
              child: session.error.value == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(session.error.value!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        ActionButton('Try again', session.start),
                        TextButton(onPressed: () => attempt(db.auth.signOut, refresh: false), child: const Text('Sign out')),
                      ]),
                    ),
            ),
          );
        }
        final unread = session.teams.where((t) => t.direct).fold(0, (n, t) => n + t.unread);
        final waiting = session.toApprove.length;
        Widget badge(int n, IconData i) => Badge(isLabelVisible: n > 0, label: Text('$n'), child: Icon(i));
        return Scaffold(
          body: IndexedStack(index: tab, children: const [HomeTab(), TeamsTab(), PassesTab(), ProfileTab()]),
          bottomNavigationBar: NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (i) => setState(() => tab = i),
            destinations: [
              const NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
              NavigationDestination(icon: badge(unread, Icons.forum_outlined), selectedIcon: badge(unread, Icons.forum), label: 'Teams'),
              NavigationDestination(
                  icon: badge(waiting, Icons.confirmation_number_outlined),
                  selectedIcon: badge(waiting, Icons.confirmation_number),
                  label: 'Passes'),
              const NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profile'),
            ],
          ),
        );
      });
}

class HomeTab extends StatelessWidget {
  const HomeTab({super.key});
  @override
  Widget build(BuildContext context) => Obx(() {
        final next = session.upcoming, tasks = session.myTasks, waiting = session.toApprove.length;
        final live = session.passes.where((p) => p.status == 'pending' || (p.status == 'approved' && p.ends.isAfter(DateTime.now())));
        return Scaffold(
          appBar: AppBar(title: Text('Hi, ${session.name.value.split(' ').first}'), actions: [
            IconButton(
              tooltip: 'Notifications',
              onPressed: () => Get.to(() => const NotesScreen()),
              icon: Badge(
                  isLabelVisible: session.unreadNotes > 0,
                  label: Text('${session.unreadNotes}'),
                  child: const Icon(Icons.notifications_outlined)),
            ),
            const SizedBox(width: 8),
          ]),
          body: Page(children: [
            if (waiting > 0)
              Panel(
                color: Theme.of(context).colorScheme.secondaryContainer,
                onTap: () => Get.to(() => const ApprovalsScreen()),
                child: Row(children: [
                  Expanded(
                      child: Text('$waiting ${waiting == 1 ? 'request needs' : 'requests need'} your approval',
                          style: const TextStyle(fontWeight: FontWeight.w600))),
                  const Icon(Icons.chevron_right),
                ]),
              ),
            const Heading('Meetings'),
            if (next.isEmpty) const Empty('Nothing scheduled.'),
            for (final m in next.take(5)) MeetingTile(m),
            const Heading('Your tasks'),
            if (tasks.isEmpty) const Empty('No open tasks.'),
            for (final t in tasks) TaskTile(t),
            if (live.isNotEmpty) const Heading('Your passes'),
            for (final p in live) PassTicket(p),
          ]),
        );
      });
}

class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});
  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  // Remember what was new on arrival, so it stays highlighted after being marked read.
  final fresh = {for (final n in session.notes) if (!n.read) n.id};

  @override
  void initState() {
    super.initState();
    session.markNotesRead().catchError((_) {});
  }

  Future<void> open(Note n) async {
    if (n.kind == 'meeting' && session.meetings.any((m) => m.id == n.refId)) {
      Get.to(() => MeetingScreen(n.refId!));
    } else if (n.kind == 'task') {
      final t = session.tasks.firstWhereOrNull((t) => t.id == n.refId);
      t == null ? say('That task was removed.') : showTask(t);
    } else if (n.kind == 'request') {
      Get.to(() => PassScreen(n.refId!));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Notifications')),
        body: Obx(() => Page(children: [
              if (session.notes.isEmpty) const Empty('Meetings, tasks and pass updates will show up here.'),
              for (final n in session.notes)
                Panel(
                  onTap: () => open(n),
                  color: fresh.contains(n.id) ? Theme.of(context).colorScheme.secondaryContainer : null,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(n.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                    if (n.body.isNotEmpty) Muted(n.body),
                    Muted(fmtWhen(n.at), size: 12),
                  ]),
                ),
            ])),
      );
}
