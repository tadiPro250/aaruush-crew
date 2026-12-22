// The whole app on made-up data, for trying it on a phone or emulator without a server:
//   flutter run -t test/demo_app.dart --dart-define=STARTS=9
// STARTS is how many minutes from now the next meeting begins. Its countdown shows in the phone's notifications.
// Add --profile --dart-define=TIMINGS=true to print how long frames take, one line for each second of movement.
import 'package:aaruush_crew/main.dart';
import 'package:aaruush_crew/models.dart';
import 'package:aaruush_crew/phone.dart';
import 'package:aaruush_crew/screens/notes.dart';
import 'package:aaruush_crew/screens/shell.dart';
import 'package:aaruush_crew/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart' show Get, Inst;

import 'demo.dart';

const _starts = int.fromEnvironment('STARTS', defaultValue: 9);

class LiveDemo extends DemoSession {
  LiveDemo() {
    clock = DateTime.now;
    final now = DateTime.now(), next = now.add(const Duration(minutes: _starts));
    String id(int n) => '00000000-0000-4000-8000-${'$n'.padLeft(12, '0')}';
    meetings.value = [
      Meeting(DemoSession.meetingRow(id(1), 'Track build review', next, next.add(const Duration(hours: 1)),
          agenda: ['Track surface and joints', 'Line sensor test results', 'Who carries what to the venue'],
          bring: ['Laptop with the latest firmware', 'Track drawings', 'Multimeter'],
          rsvps: {'me': true, 'p1': true, 'p2': true, 'p4': false})),
      Meeting(DemoSession.meetingRow(id(2), 'Design sync with Outreach', next.add(const Duration(minutes: 4)), next.add(const Duration(minutes: 50)),
          online: true, place: 'https://meet.google.com/xyz-uvwx-rst', bring: ['Poster drafts'])),
      Meeting(DemoSession.meetingRow(id(3), 'Budget sign-off', now.add(const Duration(hours: 20)), now.add(const Duration(hours: 21)), place: 'Dean office')),
    ];
    prepared.value = {
      id(1): {'Track drawings'}
    };
  }

  @override
  Future<void> syncPhone() => Phone.sync(
      meetings: upcoming, teamName: (m) => team(m.teamId)!.name, toBring: (m) => m.bring.where((b) => !(prepared[m.id]?.contains(b) ?? false)).toList(), lead: lead.value, lastNote: 0, unread: 2);

  @override
  Future<void> setPrepared(Meeting m, String item, bool done) async {
    await super.setPrepared(m, item, done);
    await syncPhone();
  }
}

void _timings(List<FrameTiming> frames) {
  if (frames.length < 5) return;
  String ms(Iterable<Duration> all) {
    final l = [for (final d in all) d.inMicroseconds / 1000]..sort();
    return 'middle ${l[l.length ~/ 2].toStringAsFixed(1)}, slowest ${l.last.toStringAsFixed(1)}';
  }

  // ignore: avoid_print
  print('frames ${frames.length}  build ms: ${ms(frames.map((f) => f.buildDuration))}  draw ms: ${ms(frames.map((f) => f.rasterDuration))}');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  if (const bool.fromEnvironment('TIMINGS')) SchedulerBinding.instance.addTimingsCallback(_timings);
  final s = Get.put<Session>(LiveDemo());
  await s.checkAccess();
  runApp(const CrewApp(home: Shell()));
  await s.syncPhone();
  await Phone.onTap(openRef);
}
