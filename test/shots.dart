// Renders every screen to build/shots, so the design can be checked without a phone:
//   flutter test test/shots.dart
// Add --plain-name today to render only what matches.
import 'dart:io';

import 'package:aaruush_crew/main.dart';
import 'package:aaruush_crew/models.dart';
import 'package:aaruush_crew/screens/login.dart';
import 'package:aaruush_crew/screens/meetings.dart';
import 'package:aaruush_crew/screens/notes.dart';
import 'package:aaruush_crew/screens/passes.dart';
import 'package:aaruush_crew/screens/people.dart';
import 'package:aaruush_crew/screens/profile.dart';
import 'package:aaruush_crew/screens/shell.dart';
import 'package:aaruush_crew/screens/tasks.dart';
import 'package:aaruush_crew/screens/teams.dart';
import 'package:aaruush_crew/session.dart';
import 'package:aaruush_crew/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show Get, Inst;
import 'package:shared_preferences/shared_preferences.dart';

import 'demo.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await loadFonts();
  });

  void shot(String name, {Widget? page, Future<void> Function(WidgetTester t)? then, DemoSession Function() make = DemoSession.new, DateTime? now, Size size = const Size(384, 832), double scale = 1}) {
    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      testWidgets('$name ${mode.name}', (t) async {
        debugDisableShadows = false;
        t.view
          ..devicePixelRatio = 2
          ..physicalSize = size * 2
          ..padding = const FakeViewPadding(top: 72, bottom: 40);
        t.platformDispatcher.textScaleFactorTestValue = scale;
        Get.put<Session>(make()..look.value = mode);
        if (now != null) clock = () => now;
        await t.pumpWidget(const CrewApp(home: Shell()));
        await settle(t);
        if (page != null) {
          open(page);
          await settle(t);
        }
        await then?.call(t);
        await settle(t, 1200);
        autoUpdateGoldenFiles = true;
        await expectLater(find.byType(CrewApp), matchesGoldenFile('${Directory.current.path}/build/shots/${name}_${mode.name}.png'));
        autoUpdateGoldenFiles = false;
        debugDisableShadows = true;
        await t.pumpWidget(const SizedBox());
        await Get.delete<Session>(force: true);
        t.view.reset();
        t.platformDispatcher.clearTextScaleFactorTestValue();
      });
    }
  }

  Future<void> down(WidgetTester t, double by) async {
    await t.dragFrom(const Offset(190, 600), Offset(0, -by));
    await settle(t, 600);
  }

  shot('today');
  shot('today_scrolled', then: (t) => down(t, 520));
  shot('today_soon', now: DateTime(2026, 12, 23, 17, 37, 22));
  shot('today_live', now: DateTime(2026, 12, 23, 18, 20));
  shot('today_night', now: DateTime(2026, 12, 23, 23, 30));
  shot('today_tablet', size: const Size(900, 1100));
  shot('today_small', size: const Size(320, 640), scale: 1.5);
  shot('meeting_small', size: const Size(320, 640), scale: 1.5, page: const MeetingScreen('m1'));
  shot('passes_small', size: const Size(320, 640), scale: 1.5, then: (t) => t.tap(find.text('Passes').last));
  shot('today_empty', make: () => DemoSession(empty: true, role: 'volunteer')..access.value = 'ask', now: DateTime(2026, 12, 23, 9, 40));
  shot('add', then: (t) => t.tap(find.bySemanticsLabel('Add')));
  shot('teams', then: (t) => t.tap(find.text('Teams').last));
  shot('passes', then: (t) => t.tap(find.text('Passes').last));
  shot('you', then: (t) => t.tap(find.text('You').last));
  shot('notes', page: const NotesScreen());
  shot('meeting', page: const MeetingScreen('m1'), now: DateTime(2026, 12, 23, 17, 37, 22));
  shot('meeting_scrolled', page: const MeetingScreen('m1'), then: (t) => down(t, 700));
  shot('meeting_cancelled', page: const MeetingScreen('m5'));
  shot('meetings', page: const MeetingsScreen());
  shot('meeting_form', page: const MeetingForm());
  shot('meeting_form_end', page: const MeetingForm(), then: (t) => down(t, 700));
  shot('task', then: (t) async {
    showTask('t1'); // opens a sheet and carries on
  });
  shot('task_form', page: const TaskForm());
  shot('team_chat', page: const TeamScreen('env'));
  shot('team_people', page: const TeamScreen('env', tab: 3));
  shot('team_tasks', page: const TeamScreen('env', tab: 2));
  shot('add_person', page: const AddPersonScreen());
  shot('code', then: (t) async {
    showCode(title: 'Join code for Nikhil Joseph', code: 'K7QMW2XA', note: 'For nikhil@example.com. It works once and lasts 14 days.', message: '');
  });
  shot('approvals', page: const ApprovalsScreen(), then: (t) => t.tap(find.text('Select all')));
  shot('approvers', page: const ApproversScreen());
  shot('pass', page: const PassScreen('r2'));
  shot('pass_approved', page: const PassScreen('r1'));
  shot('apply', page: const ApplyScreen());
  shot('details', page: const DetailsForm());
  shot('login', page: const LoginScreen());
  shot('toast', then: (t) async {
    say('New meeting: Design sync', detail: 'Team Envision, today 9:00 PM. Bring: Poster drafts', icon: noteIcons['meeting'], onAction: () {});
  });
}
