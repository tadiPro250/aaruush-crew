// What people do every day, on made-up data. Run with: flutter test
import 'dart:convert';

import 'package:aaruush_crew/config.dart';
import 'package:aaruush_crew/main.dart';
import 'package:aaruush_crew/models.dart';
import 'package:aaruush_crew/screens/login.dart';
import 'package:aaruush_crew/screens/meetings.dart';
import 'package:aaruush_crew/screens/notes.dart';
import 'package:aaruush_crew/screens/passes.dart';
import 'package:aaruush_crew/screens/people.dart';
import 'package:aaruush_crew/screens/shell.dart';
import 'package:aaruush_crew/screens/tasks.dart';
import 'package:aaruush_crew/screens/teams.dart';
import 'package:aaruush_crew/session.dart';
import 'package:aaruush_crew/timebar.dart';
import 'package:aaruush_crew/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show Get, Inst;
import 'package:shared_preferences/shared_preferences.dart';

import 'demo.dart';

void main() {
  late DemoSession s;
  late List<MethodCall> phone; // what the app asked the phone to do
  String? clipboard;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadFonts();
  });

  /// Runs [body] with the app open as [who], on [page] if given.
  void check(String what, Future<void> Function(WidgetTester t) body, {DemoSession Function() who = DemoSession.new, Widget? page}) => testWidgets(what, (t) async {
        SharedPreferences.setMockInitialValues({});
        phone = [];
        clipboard = null;
        t.binding.defaultBinaryMessenger
          ..setMockMethodCallHandler(const MethodChannel('crew/phone'), (c) async {
            phone.add(c);
            return null;
          })
          ..setMockMethodCallHandler(SystemChannels.platform, (c) async {
            if (c.method == 'Clipboard.setData') clipboard = c.arguments['text'];
            return null;
          });
        t.view
          ..devicePixelRatio = 2
          ..physicalSize = const Size(384, 832) * 2
          ..padding = const FakeViewPadding(top: 72, bottom: 40);
        s = Get.put<Session>(who()) as DemoSession;
        addTearDown(() {
          t.view.reset();
          return Get.delete<Session>(force: true);
        });
        await t.pumpWidget(const CrewApp(home: Shell()));
        await settle(t);
        if (page != null) {
          open(page);
          await settle(t);
        }
        await body(t);
        await settle(t, 8000); // lets messages fade
        await t.pumpWidget(const SizedBox());
      });

  Future<void> tap(WidgetTester t, Finder f) async {
    if (f.hitTestable().evaluate().isEmpty) {
      await t.ensureVisible(f.last);
      await settle(t, 400);
    }
    await t.tap(f.hitTestable().last);
    await settle(t, 1000);
  }

  Finder box(String label) => find.descendant(of: find.widgetWithText(Labelled, label), matching: find.byType(TextField));
  DemoSession volunteer() => DemoSession(role: 'volunteer');

  // ───────── join codes ─────────
  check('Copy takes the code alone, Share sends the whole message', page: AddPersonScreen(team: Team(DemoSession.teamRow('env', 'Team Envision', 'team'))), (t) async {
    await t.enterText(box('Name'), 'Nikhil Joseph');
    await t.enterText(box('Email'), 'nikhil@example.com');
    await tap(t, find.text('Get join code'));
    expect(s.calls, ['add nikhil@example.com Nikhil Joseph volunteer']);

    await tap(t, find.text('Copy code'));
    expect(clipboard, 'K7QM-W2XA');
    expect(find.text('Copied'), findsOneWidget);
    await settle(t);
    expect(find.text('Copy code'), findsOneWidget);

    clipboard = null;
    await tap(t, find.text('K7QM-W2XA')); // the code itself works as a button too
    expect(clipboard, 'K7QM-W2XA');

    await tap(t, find.text('Share as a message'));
    final sent = phone.lastWhere((c) => c.method == 'share').arguments as String;
    expect(sent, allOf(contains('K7QM-W2XA'), contains(downloadPage), contains('nikhil@example.com'), contains('I have a join code'), isNot(contains('{'))));
  });

  check('someone with a login needs no code', page: AddPersonScreen(team: Team(DemoSession.teamRow('env', 'Team Envision', 'team'))), (t) async {
    s.code = null;
    await t.enterText(box('Name'), 'Dev Patel');
    await t.enterText(box('Email'), 'dev@example.com');
    await tap(t, find.text('Get join code'));
    expect(find.text('Dev Patel has been added'), findsOneWidget);
    expect(find.text('Copy code'), findsNothing);
  });

  test('the code box finds the code in whatever is pasted', () {
    String typed(String text) => CodeFormatter().formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: text)).text;
    expect(typed('k7qm'), 'K7QM');
    expect(typed('k7qmw'), 'K7QM-W');
    expect(typed('k7qmw2xa'), 'K7QM-W2XA');
    expect(typed(' K7QM-W2XA '), 'K7QM-W2XA');
    expect(typed('K7QM-W2XA99'), 'K7QM-W2XA');
    expect(typed(inviteText('nikhil@example.com').replaceAll('{code}', 'K7QM-W2XA')), 'K7QM-W2XA');
  });

  check('joining needs a whole code and a long enough password', page: const LoginScreen(), (t) async {
    await tap(t, find.text('I have a join code'));
    await t.enterText(box('Email'), 'nikhil@example.com');
    await t.enterText(box('Join code'), 'k7qm');
    await t.enterText(box('Choose a password'), 'short');
    await tap(t, find.text('Create my login'));
    expect(find.text('The code has 8 letters and numbers.'), findsOneWidget);
    await t.enterText(box('Join code'), 'k7qmw2xa');
    await tap(t, find.text('Create my login'));
    expect(find.text('Use at least 8 characters for your password.'), findsOneWidget);
    await t.enterText(box('Choose a password'), 'long enough');
    await tap(t, find.text('Create my login'));
    expect(s.calls, ['join nikhil@example.com long enough K7QM-W2XA']);
  });

  // ───────── meetings ─────────
  test('a meeting knows how long is left and how to say it', () {
    Meeting m({bool cancelled = false}) => Meeting(DemoSession.meetingRow('x', 'X', at(0, 18), at(0, 19), cancelled: cancelled));
    void says(DateTime now, String short, String long, double? along, {String from = '', String to = ''}) {
      clock = () => now;
      final w = Wait(m(), now);
      expect((w.short, w.long, w.from, w.to), (short, long, from, to));
      along == null ? expect(w.at, isNull) : expect(w.at, closeTo(along, .001));
    }

    says(at(-3, 18), 'in 3 days', 'in 3 days', 4 / 7, from: '1 week before', to: 'Starts 6:00 PM');
    says(at(-2, 23), 'in 2 days', 'in 2 days', 1 - 43 / 168, from: '1 week before', to: 'Starts 6:00 PM');
    says(at(-1, 3), 'in 1 day', 'in 1 day', 1 - 39 / 168, from: '1 week before', to: 'Starts 6:00 PM'); // the page also says "Tomorrow"
    says(at(-1, 19), 'in 23 h', 'in 23 h', 1 / 24, from: '1 day before', to: 'Starts 6:00 PM');
    says(at(0, 12), 'in 6 h', 'in 6 h', .75, from: '1 day before', to: 'Starts 6:00 PM');
    says(at(0, 17), 'in 1 h', 'in 1 h', 23 / 24, from: '1 day before', to: 'Starts 6:00 PM');
    says(at(0, 17, 45), 'in 15 min', '15:00', .75, from: '1 hour before', to: 'Starts 6:00 PM');
    says(DateTime(2026, 12, 23, 17, 59, 51), 'in 1 min', '00:09', .9975, from: '1 hour before', to: 'Starts 6:00 PM');
    says(at(0, 18), 'Now', '1 h left', 0, from: '6:00 PM', to: '7:00 PM');
    says(at(0, 18, 45), 'Now', '15 min left', .75, from: '6:00 PM', to: '7:00 PM');
    says(at(0, 19), 'Finished', 'Finished 7:00 PM', null);
    expect(Wait(m(cancelled: true), at(0, 12)).short, 'Cancelled');
  });

  check('notifications lead with what is coming up: time left, place and what to bring', page: const NotesScreen(), (t) async {
    expect(s.calls, ['read']);
    expect(find.widgetWithText(MeetingCard, 'Track build review'), findsOneWidget);
    expect(find.descendant(of: find.widgetWithText(MeetingCard, 'Track build review'), matching: find.byType(TimeBar)), findsOneWidget);
    expect(find.text('Multimeter'), findsOneWidget);
    await t.scrollUntilVisible(find.text('New meeting: Design sync with Outreach'), 200, scrollable: find.byType(Scrollable).last);
    await tap(t, find.text('New meeting: Design sync with Outreach'));
    expect(find.byType(MeetingScreen), findsOneWidget);
    expect(find.text('Join meeting'), findsOneWidget);
  });

  check('scheduling a meeting sends everything that was filled in', page: const MeetingForm(), (t) async {
    await tap(t, find.text('Schedule meeting'));
    expect(find.text('Give the meeting a title.'), findsOneWidget);
    await t.enterText(box('Title'), 'Arena wiring');
    await tap(t, find.text('Date'));
    await tap(t, find.text('24'));
    await tap(t, find.text('OK'));
    await tap(t, find.text('Time'));
    await tap(t, find.text('OK')); // the next full hour
    await tap(t, find.text('3 h'));
    await t.enterText(find.widgetWithText(TextField, 'Venue'), 'Tech Park, 704');
    for (final (first, items) in [('Add an item', ['Soldering iron', 'Wire']), ('Add a point', ['Power', 'Signals'])]) {
      for (final i in items) {
        await t.ensureVisible(find.widgetWithText(TextField, first));
        await t.enterText(find.widgetWithText(TextField, first), i);
        await settle(t, 400);
      }
    }
    await tap(t, find.text('Schedule meeting'));
    final sent = s.calls.single;
    expect(sent, startsWith('meeting new env {'));
    expect(jsonDecode(sent.substring(sent.indexOf('{'))), {
      'title': 'Arena wiring',
      'online': false,
      'place': 'Tech Park, 704',
      'starts_at': at(1, 18).toUtc().toIso8601String(),
      'ends_at': at(1, 21).toUtc().toIso8601String(),
      'agenda': ['Power', 'Signals'],
      'prerequisites': ['Soldering iron', 'Wire'],
    });
    expect(find.text('Scheduled for tomorrow, 6:00 PM'), findsOneWidget);
  });

  check('ticking off what to bring', (t) async {
    expect(find.text('1 of 3 ready'), findsOneWidget);
    await tap(t, find.text('Multimeter'));
    expect(find.text('2 of 3 ready'), findsOneWidget);
    s.fail = true;
    await tap(t, find.text('Laptop with the latest firmware'));
    expect(find.text('2 of 3 ready'), findsOneWidget);
    expect(find.text("Can't reach the server. Check your connection."), findsOneWidget);
  });

  check('a cancelled meeting says so and nothing more', page: const MeetingScreen('m5'), (t) async {
    expect(find.text('Cancelled'), findsWidgets);
    for (final gone in ['Agenda', "I'm going", 'Join meeting']) {
      expect(find.text(gone), findsNothing);
    }
  });

  check('the phone is told what to count down to', (t) async {
    Json last() => jsonDecode(phone.lastWhere((c) => c.method == 'sync').arguments);
    await s.syncPhone();
    var m = last();
    expect((m['lead'], m['unread'], m['lastNote']), (30, 2, 9));
    expect([for (final x in m['meetings']) x['id']], ['m1', 'm2', 'm3', 'm4'], reason: 'not the finished, the cancelled, or one more than 8 days off');
    expect(m['meetings'][0]['bring'], ['Laptop with the latest firmware', 'Multimeter'], reason: 'the drawings are packed');
    expect(m['meetings'][0]['starts'], at(0, 18).millisecondsSinceEpoch);
    expect((m['meetings'][1]['where'], m['meetings'][1]['link']), ('Online', 'https://meet.google.com/xyz-uvwx-rst'));
    await s.setLead(60);
    expect(last()['lead'], 60);
    s.meetings.value = [for (final x in s.meetings) x.id == 'm1' ? Meeting(DemoSession.meetingRow('m1', x.title, x.starts, x.ends, rsvps: {'me': false})) : x];
    await s.syncPhone();
    m = last();
    expect([for (final x in m['meetings']) x['id']], isNot(contains('m1')), reason: 'no reminder after saying they cannot come');
  });

  check('a tapped notification opens the right thing', (t) async {
    openRef('request', 'r2');
    await settle(t, 1000);
    expect(find.byType(PassScreen), findsOneWidget);
    openRef('team', 'emb');
    await settle(t, 1000);
    expect(find.byType(TeamScreen), findsOneWidget);
    openRef('meeting', 'gone');
    await settle(t, 1000);
    expect(find.text('That meeting is no longer available.'), findsOneWidget);
  });

  // ───────── tasks ─────────
  check('finishing a task, and changing your mind', (t) async {
    final tick = find.bySemanticsLabel('Order 5 mm acrylic for the track walls, done');
    await tap(t, tick);
    expect(s.calls, ['task t1 done']);
    expect(s.myTasks.map((x) => x.id), isNot(contains('t1')));
    await tap(t, find.text('Undo'));
    expect(s.calls.last, 'task t1 todo');
    await settle(t);
    expect(s.myTasks.map((x) => x.id), contains('t1'));
  });

  check('a task that could not be saved stays open', (t) async {
    s.fail = true;
    await tap(t, find.bySemanticsLabel('Order 5 mm acrylic for the track walls, done'));
    expect(find.text("Can't reach the server. Check your connection."), findsOneWidget);
    expect(find.text('Order 5 mm acrylic for the track walls'), findsOneWidget);
    expect(s.myTasks.map((x) => x.id), contains('t1'));
  });

  // ───────── passes ─────────
  check('approving several at once, and rejecting one with a reason', page: const ApprovalsScreen(), (t) async {
    await tap(t, find.text('Select all'));
    await tap(t, find.text('Approve 2'));
    expect(s.calls, ['decide a1,a2 true ']);
    await tap(t, find.bySemanticsLabel('Select Karthik S'));
    await tap(t, find.text('Reject'));
    await t.enterText(find.byType(TextField), 'The lab closes at 8');
    await settle(t, 300);
    await tap(t, find.text('Reject'));
    expect(s.calls.last, 'decide a1 false The lab closes at 8');
  });

  check('back at 12:30 AM means the next day', page: const ApplyScreen(), (t) async {
    await tap(t, find.text('Date'));
    await tap(t, find.text('OK'));
    await tap(t, find.text('Time').first);
    await tap(t, find.text('OK')); // 6:00 PM, the next full hour
    await tap(t, find.text('Time'));
    await tap(t, find.byTooltip('Switch to text input mode'));
    await t.enterText(find.byType(TextField).hitTestable().at(0), '12');
    await t.enterText(find.byType(TextField).hitTestable().at(1), '30');
    await tap(t, find.text('AM'));
    await tap(t, find.text('OK'));
    expect(find.text('6 h 30 min, back tomorrow, 12:30 AM'), findsOneWidget);
    await t.enterText(box('What for'), 'Arena wiring');
    await tap(t, find.text('Send for approval'));
    expect(s.calls.single, 'apply late ${at(0, 18)} ${at(1, 0, 30)} Arena wiring');
  });

  check('a pass needs your details first', who: () => DemoSession(empty: true, role: 'volunteer'), page: const ApplyScreen(), (t) async {
    expect(find.textContaining('Add your registration number, hostel and room first'), findsOneWidget);
    await tap(t, find.text('Send for approval'));
    expect(s.calls, isEmpty);
  });

  // ───────── who sees what ─────────
  check('volunteers can apply but not schedule, assign or add people', who: volunteer, (t) async {
    await tap(t, find.bySemanticsLabel('Add'));
    expect(find.text('Late permit'), findsWidgets);
    expect(find.text('Meeting'), findsNothing);
    expect(find.text('Task'), findsNothing);
    close();
    await settle(t, 600);
    open(const TeamScreen('env', tab: 3));
    await settle(t);
    expect(find.text('Ananya Rao'), findsOneWidget);
    expect(find.text('Add person'), findsNothing);
    expect(find.text('Waiting to join'), findsNothing);
  });

  // ───────── chat ─────────
  check('a message that did not go out can be sent again or thrown away', page: const TeamScreen('env'), (t) async {
    s.fail = true;
    await t.enterText(find.byType(TextField), 'On my way');
    await settle(t, 300);
    await tap(t, find.byTooltip('Send'));
    expect(find.text('Not sent. Tap to try again'), findsOneWidget);
    s.fail = false;
    await tap(t, find.text('On my way'));
    expect(s.calls, ['send On my way', 'send On my way']);
    expect(find.text('Sending'), findsOneWidget); // until the server sends it back
    s.fail = true;
    await t.enterText(find.byType(TextField), 'Wrong chat');
    await settle(t, 300);
    await tap(t, find.byTooltip('Send'));
    await t.longPress(find.text('Wrong chat'));
    await settle(t, 800);
    await tap(t, find.text('Remove'));
    expect(find.text('Wrong chat'), findsNothing);
  });

  // ───────── looks ─────────
  // A cold start can draw its first frame before the phone has told the app how big the screen is.
  for (final (name, home, seen) in [('Today', const Shell(), 'Track build review'), ('the sign-in page', const LoginScreen(), 'I have a join code')]) {
    testWidgets('$name opens even before the screen size is known', (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view
        ..devicePixelRatio = 2
        ..physicalSize = Size.zero;
      Get.put<Session>(DemoSession());
      addTearDown(() {
        t.view.reset();
        return Get.delete<Session>(force: true);
      });
      await t.pumpWidget(CrewApp(home: home));
      await t.pump(const Duration(milliseconds: 100));
      t.view.physicalSize = const Size(220, 480) * 2; // the smallest split screen Android allows
      await settle(t);
      t.view.physicalSize = const Size(384, 832) * 2;
      await settle(t);
      expect(find.text(seen), findsWidgets);
      await t.pumpWidget(const SizedBox());
    });
  }

  // Samsung's pop-up windows go down to about this size.
  for (final (name, page) in <(String, Widget Function()?)>[
    ('Today', null),
    ('Teams', null),
    ('Passes', null),
    ('You', null),
    ('the sign-in page', LoginScreen.new),
    ('notifications', NotesScreen.new),
    ('all meetings', MeetingsScreen.new),
    ('a meeting', () => MeetingScreen(s.meetings.first.id)),
    ('a new meeting', MeetingForm.new),
    ('an overnight pass form', () => const ApplyScreen(kind: 'overnight')),
    ('an OD form', () => const ApplyScreen(kind: 'od')),
    ('approvals', ApprovalsScreen.new),
    ('a pass', () => PassScreen(s.passes.first.id)),
    ('a team', () => TeamScreen(s.teams.first.id)),
    ('a new task', TaskForm.new),
    ('adding a person', () => AddPersonScreen(team: s.teams.first)),
  ]) {
    check('$name fits a tiny window', (t) async {
      t.view.physicalSize = const Size(220, 480) * 2;
      await settle(t);
      page == null ? await t.tap(find.text(name).last) : open(page());
      await settle(t);
      await t.drag(find.byType(Scrollable).hitTestable().first, const Offset(0, -500), warnIfMissed: false);
      await settle(t);
    });
  }

  check('the clock and battery stay readable on every tab in light mode', who: () => DemoSession()..look.value = ThemeMode.light, (t) async {
    Brightness? icons() => SystemChrome.latestStyle?.statusBarIconBrightness;
    expect(icons(), Brightness.light, reason: 'over the sky');
    for (final tab in ['Teams', 'Passes', 'You']) {
      await tap(t, find.text(tab));
      expect(icons(), Brightness.dark, reason: 'on white, in $tab');
    }
    await tap(t, find.text('Today'));
    expect(icons(), Brightness.light);
  });

  test('times read naturally', () {
    clock = () => demoNow;
    expect([for (final m in [1, 59, 60, 90, 125, 600, 1439, 1440, 4000]) fmtSpan(Duration(minutes: m))],
        ['1 min', '59 min', '1 h', '1 h 30 min', '2 h 5 min', '10 h', '24 h', '1 day', '3 days']);
    expect(fmtRange(at(0, 17), at(0, 18)), '5:00 to 6:00 PM');
    expect(fmtRange(at(0, 11, 30), at(0, 13)), '11:30 AM to 1:00 PM');
    expect(fmtRange(at(0, 22), at(1, 1)), '10:00 PM to 1:00 AM');
    expect([fmtDay(at(0, 1)), fmtDay(at(1, 1)), fmtDay(at(-1, 23)), fmtDay(at(5, 1))], ['Today', 'Tomorrow', 'Yesterday', 'Mon 28 Dec']);
    expect((inline('Tomorrow, 6:00 PM'), inline('Thu 24 Dec')), ('tomorrow, 6:00 PM', 'Thu 24 Dec'));
  });
}
