// Drives the real app against the local backend with demo data loaded. See README.
import 'dart:io';

import 'package:aaruush_crew/main.dart' as app;
import 'package:aaruush_crew/models.dart';
import 'package:aaruush_crew/screens/passes.dart';
import 'package:aaruush_crew/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final os = Platform.operatingSystem;

  testWidgets('volunteer applies, head approves', (t) async {
    // pumpAndSettle never returns while a spinner is on screen, so wait for things by name instead.
    Future<void> see(Finder f, [int seconds = 20]) async {
      for (var i = 0; i < seconds * 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
        if (f.evaluate().isNotEmpty) return;
      }
      await binding.takeScreenshot('${os}_failure');
      fail('Never appeared: $f');
    }

    Future<void> rest() async {
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> tap(Finder f) async {
      await see(f);
      if (f.hitTestable().evaluate().isEmpty) await t.ensureVisible(f.last);
      await rest();
      await t.tap(f.hitTestable().last);
      await rest();
    }

    Future<void> shot(String name) async {
      await rest();
      await binding.takeScreenshot('${os}_$name');
    }

    Future<void> signIn(String who) async {
      await see(find.widgetWithText(FilledButton, 'Sign in'));
      await t.enterText(find.byType(TextField).at(0), '$who@demo.local');
      await t.enterText(find.byType(TextField).at(1), 'password123');
      await tap(find.widgetWithText(FilledButton, 'Sign in'));
      await see(find.textContaining('Hi, '));
    }

    Future<void> signOut() async {
      await tap(find.text('Profile'));
      await t.dragUntilVisible(find.text('Sign out'), find.byType(ListView).hitTestable().last, const Offset(0, -200));
      await tap(find.widgetWithText(FilledButton, 'Sign out'));
      await see(find.text('I have a join code'));
    }

    Future<void> back() async {
      await t.pageBack();
      await rest();
    }

    await app.main();
    await t.pump();
    if (Platform.isAndroid) await binding.convertFlutterSurfaceToImage();
    await see(find.text('I have a join code'));
    await shot('01_login');

    await signIn('volunteer');
    await see(find.text('Track build review'));
    await shot('02_home');
    await tap(find.text('Track build review'));
    await tap(find.text("I'm going"));
    await see(find.text('1 going'));
    await shot('03_meeting');
    await back();

    await tap(find.text('Teams'));
    await shot('04_teams');
    await tap(find.text('Embedded Systems & Mechatronics'));
    await see(find.text('Great, thanks both'));
    final hello = 'Test message ${DateTime.now().millisecondsSinceEpoch}';
    await t.enterText(find.byType(TextField), hello);
    await tap(find.byTooltip('Send'));
    await see(find.text(hello));
    await shot('05_chat');
    await tap(find.text('People'));
    await see(find.text('Ravi Demo'));
    expect(find.text('Add person'), findsNothing, reason: 'volunteers cannot add people');
    await back();

    await tap(find.text('Passes'));
    await shot('06_passes');
    await tap(find.text('Apply'));
    await shot('07_apply');
    await tap(find.text('Overnight'));
    // The pickers are Flutter's own; set a clear slot far enough out to dodge the demo passes.
    final now = DateTime.now(), days = 20 + now.minute % 30;
    final from = DateTime(now.year, now.month, now.day + days, 20);
    final dynamic form = t.state(find.byType(ApplyScreen));
    form.from = from;
    form.to = from.add(const Duration(hours: 10));
    final reason = 'Overnight build $hello';
    await t.enterText(find.byType(TextField).first, reason);
    FocusManager.instance.primaryFocus?.unfocus();
    await rest();
    await t.dragUntilVisible(find.text('Send for approval'), find.byType(ListView).last, const Offset(0, -200));
    await tap(find.text('Send for approval'));
    await see(find.text('Sent for approval'));
    final mine = session.passes.firstWhere((p) => p.reason == reason);
    expect(mine.stage, 'head');
    await tap(find.text('Overnight pass').hitTestable());
    await see(find.text('History'));
    await shot('08_pass');
    await back();
    await signOut();

    await signIn('head');
    await see(find.textContaining('your approval'));
    await tap(find.textContaining('your approval'));
    await see(find.text('To approve'));
    await tap(find.text('Select all'));
    await shot('09_approvals');
    await tap(find.textContaining('Approve '));
    await see(find.text('Nothing is waiting on you.'));
    final Pass moved = (await session.pass(mine.id))!;
    expect(moved.stage, 'organiser');
    await back();
    await tap(find.text('Teams'));
    await tap(find.text('Embedded Systems & Mechatronics'));
    await tap(find.text('Tasks'));
    await shot('10_tasks');
    await tap(find.text('New task'));
    await see(find.text('Kiran Demo'));
    await shot('11_new_task');
    await back();
    await back();
    await signOut();
  }, timeout: const Timeout(Duration(minutes: 4)));
}
