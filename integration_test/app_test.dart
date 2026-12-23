// Drives the real app against the local backend with demo data loaded. See README.
import 'dart:io';

import 'package:aaruush_crew/icons.dart';
import 'package:aaruush_crew/main.dart' as app;
import 'package:aaruush_crew/models.dart';
import 'package:aaruush_crew/screens/meetings.dart';
import 'package:aaruush_crew/screens/passes.dart';
import 'package:aaruush_crew/session.dart';
import 'package:aaruush_crew/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final os = Platform.operatingSystem, run = '${DateTime.now().millisecondsSinceEpoch % 10000000}';

  testWidgets('a head runs a meeting and adds someone, who joins, gets ready and applies for a pass', (t) async {
    // pumpAndSettle never returns while a loader is on screen, so wait for things by name instead.
    Future<void> see(Finder f, [int seconds = 20]) async {
      for (var i = 0; i < seconds * 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
        if (f.evaluate().isNotEmpty) return;
      }
      await binding.takeScreenshot('${os}_failure');
      fail('Never appeared: $f');
    }

    Future<void> rest([int ms = 800]) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> tap(Finder f) async {
      await see(f);
      if (f.hitTestable().evaluate().isEmpty) await t.ensureVisible(f.last);
      await rest(500);
      await t.tap(f.hitTestable().last);
      await rest();
    }

    Future<void> back() async {
      await t.pageBack();
      await rest();
    }

    /// Scrolls the page or sheet in front until [f] shows. Drags its empty margin, because a drag that starts on a text
    /// box may take hold of the cursor instead.
    Future<void> down(Finder f) async {
      final page = find.byWidgetPredicate((w) => w is Scrollable && axisDirectionToAxis(w.axisDirection) == Axis.vertical).hitTestable().first;
      for (var i = 0; i < 30 && f.evaluate().isEmpty; i++) {
        await t.dragFrom(t.getRect(page).centerRight - const Offset(8, 0), const Offset(0, -160));
        await rest(100);
      }
      await see(f, 1);
      await t.ensureVisible(f);
      await rest(500);
    }

    Future<void> shot(String name) async {
      await rest();
      await binding.takeScreenshot('${os}_$name');
    }

    Finder button(String label) => find.widgetWithText(ActionButton, label);
    Finder box(String label) => find.descendant(of: find.widgetWithText(Labelled, label), matching: find.byType(TextField));
    Future<void> type(Finder f, String text) async {
      if (f.evaluate().isEmpty) await down(f); // lists only build what is near the screen, and a keyboard leaves less of it
      await t.ensureVisible(f);
      await t.enterText(f, text);
      await rest(300);
    }

    Future<void> hideKeyboard() async {
      FocusManager.instance.primaryFocus?.unfocus();
      await rest(500);
    }

    Future<void> signIn(String email, [String password = 'password123']) async {
      await see(button('Sign in'));
      await type(box('Email'), email);
      await type(box('Password'), password);
      await hideKeyboard();
      await tap(button('Sign in'));
      await see(find.textContaining('Good '));
      await rest(1600);
    }

    Future<void> signOut() async {
      await tap(find.text('You'));
      await down(button('Sign out'));
      await tap(button('Sign out'));
      await see(find.text('Sign out?'));
      await tap(button('Sign out'));
      await see(find.text('I have a join code'));
      expect(session.ready.value, isFalse);
    }

    await app.main();
    await t.pump();
    if (Platform.isAndroid) await binding.convertFlutterSurfaceToImage();
    await see(find.text('I have a join code'));
    await rest(2000);
    await shot('01_sign_in');

    // ───────── the head schedules a meeting with things to bring ─────────
    await signIn('head@demo.local');
    await see(find.text('Sensor board check'));
    await shot('02_today');
    final title = 'Arena check $run', now = DateTime.now(), starts = DateTime(now.year, now.month, now.day + 1, 16, 30);
    await tap(find.byIcon(Ic.plus));
    await tap(find.text('Meeting'));
    await type(box('Title'), title);
    final dynamic form = t.state(find.byType(MeetingForm)); // the pickers are Flutter's own, and app_test covers them
    form.setState(() => form.day = form.time = starts);
    await rest();
    await type(find.widgetWithText(TextField, 'Venue'), 'Mini Hall 2');
    await down(find.widgetWithText(TextField, 'Add a point'));
    await type(find.widgetWithText(TextField, 'Add an item'), 'Laptop');
    await type(find.widgetWithText(TextField, 'Add an item'), 'Spare wires');
    await type(find.widgetWithText(TextField, 'Add a point'), 'Check the arena size');
    await hideKeyboard();
    await shot('03_new_meeting');
    await tap(button('Schedule meeting'));
    await see(find.text('Scheduled for tomorrow, 4:30 PM'));
    final meeting = session.meetings.firstWhere((m) => m.title == title);
    expect(meeting.bring, ['Laptop', 'Spare wires']);
    expect(meeting.agenda, ['Check the arena size']);
    expect(meeting.starts, starts);

    // Their own meeting is in their notifications too, without counting as news.
    await rest(4000);
    final own = session.notes.firstWhere((n) => n.refId == meeting.id);
    expect((own.title, own.read), ('New meeting: $title', true));
    expect(own.body, contains('Bring: Laptop, Spare wires'));
    await tap(find.byIcon(Ic.bell));
    await see(find.text('Coming up'));
    await shot('04_notifications');
    await back();

    // ───────── and adds someone: Copy takes the code alone ─────────
    await tap(find.text('Teams'));
    await shot('05_teams');
    await tap(find.text('Embedded Systems & Mechatronics'));
    await tap(find.text('People'));
    await tap(find.text('Add person'));
    final email = 'new$run@demo.local';
    await type(box('Name'), 'Tara Demo');
    await type(box('Email'), email);
    await hideKeyboard();
    await tap(button('Get join code'));
    await see(find.text('Join code for Tara Demo'));
    await tap(button('Copy code'));
    final code = (await Clipboard.getData('text/plain'))!.text!;
    expect(code, matches(r'^[A-Z0-9]{4}-[A-Z0-9]{4}$'));
    await shot('06_join_code');
    await tap(find.text('Done'));
    await back();
    await down(find.text('Waiting to join'));
    await see(find.text('Volunteer, has a code'));
    await shot('07_people');
    await back();
    await signOut();

    // ───────── the new person joins with it ─────────
    await tap(find.text('I have a join code'));
    await type(box('Email'), email);
    await type(box('Join code'), 'Your Aaruush Crew join code is $code'); // pasted from a message
    await type(box('Choose a password'), 'password123');
    await hideKeyboard();
    await tap(button('Create my login'));
    await see(find.textContaining('Good '));
    await see(find.textContaining('Tara'));
    await rest(1600);
    await shot('08_joined');

    await tap(find.text('All meetings'));
    await tap(find.text(title));
    await see(find.text('0 of 2 ready'));
    await tap(find.text('Laptop'));
    await see(find.text('1 of 2 ready'));
    await tap(find.text("I'm going"));
    await rest(1500);
    await session.refreshAll();
    expect(session.prepared[meeting.id], {'Laptop'}, reason: 'saved on the server');
    expect(session.meetings.firstWhere((m) => m.id == meeting.id).rsvps[session.me]?.going, isTrue);
    await shot('09_meeting');
    await back();
    await back();

    await tap(find.text('Teams'));
    await tap(find.text('Embedded Systems & Mechatronics'));
    await see(find.text('Great, thanks both'));
    await t.enterText(find.byType(TextField), 'Hello from $run');
    await rest(300);
    await tap(find.byTooltip('Send'));
    await see(find.text('Hello from $run'));
    await rest(2000);
    expect(find.text('Sending'), findsNothing);
    await hideKeyboard();
    await shot('10_chat');
    await tap(find.text('People'));
    await see(find.text('Tara Demo (you)'));
    expect(find.text('Add person'), findsNothing, reason: 'volunteers cannot add people');
    await back();

    // ───────── a pass needs their details first ─────────
    await tap(find.byIcon(Ic.plus));
    await tap(find.text('Overnight pass'));
    await tap(find.textContaining('Add your registration number, hostel and room first'));
    await type(box('Name'), 'Tara New');
    await type(box('Registration number'), 'RA0000000000999');
    await type(box('Hostel'), 'Demo Hostel');
    await type(box('Room'), '101');
    await hideKeyboard();
    await tap(button('Save'));
    await see(find.text('Send for approval'));
    expect(session.name.value, 'Tara New');
    final dynamic pass = t.state(find.byType(ApplyScreen));
    pass.setState(() {
      pass.day = pass.from = starts.add(const Duration(days: 9, hours: 4));
      pass.backDay = pass.to = starts.add(const Duration(days: 9, hours: 14));
    });
    await rest();
    await type(box('What for'), 'Overnight build $run');
    await hideKeyboard();
    await shot('11_apply');
    await tap(button('Send for approval'));
    await see(find.text('Sent for approval'));
    final mine = session.passes.single;
    expect((mine.kind, mine.stage), ('overnight', 'head'));
    await tap(find.text('Passes'));
    await rest(4000);
    await tap(find.text('Overnight pass'));
    await see(find.text('Approvals'));
    await shot('12_pass');
    await back();
    await signOut();

    // ───────── the head approves it, then calls the meeting off ─────────
    await signIn('head@demo.local');
    await tap(find.textContaining('your approval'));
    await see(find.text('To approve'));
    await see(find.text('Tara New'));
    await tap(find.text('Tara New'));
    await see(find.text('Approve'));
    await tap(button('Approve'));
    await rest(1500);
    final Pass moved = (await session.pass(mine.id))!;
    expect(moved.stage, 'organiser');
    await shot('13_approved');
    await back();
    await back();
    openMeeting() => open(MeetingScreen(meeting.id));
    openMeeting();
    await rest(1500);
    await down(find.text('1 going'));
    await tap(find.byIcon(Ic.ellipsis));
    await tap(find.text('Cancel meeting'));
    await see(find.text('Cancel this meeting?'));
    await tap(button('Cancel meeting'));
    await see(find.textContaining('Cancelled. '));
    await rest(4000);
    await back();
    await signOut();

    // ───────── and the new person hears about both ─────────
    await signIn(email);
    await tap(find.byIcon(Ic.bell));
    await down(find.text('Cancelled: $title'));
    await shot('14_news');
    await back();
    await signOut();
  }, timeout: const Timeout(Duration(minutes: 6)));
}
