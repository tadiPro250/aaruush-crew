import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart' show Obx;

import '../brand.dart';
import '../icons.dart';
import '../session.dart';
import '../theme.dart';
import '../ui.dart';
import 'meetings.dart';
import 'passes.dart';
import 'profile.dart';
import 'tasks.dart';
import 'teams.dart';
import 'today.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;

  void add() => actions('What would you like to add?', [
        if (session.leadsAny) ...[
          _line('Meeting', Ic.calendarPlus, 'With an agenda and what to bring', const MeetingForm()),
          _line('Task', Ic.listChecks, 'For one or more people in your team', const TaskForm()),
        ],
        _line('Late permit', Ic.moonStar, 'Back at the hostel after hours', const ApplyScreen()),
        _line('Overnight pass', Ic.bedDouble, 'Away from the hostel for the night', const ApplyScreen(kind: 'overnight')),
        _line('OD', Ic.graduationCap, 'For classes you miss', const ApplyScreen(kind: 'od')),
      ]);

  Line _line(String title, IconData icon, String detail, Widget screen) => Line(title, icon: icon, detail: detail, onTap: () {
        close();
        open(screen);
      });

  @override
  Widget build(BuildContext context) => Obx(() {
        final ready = session.ready.value, unread = session.teams.where((t) => t.direct).fold(0, (n, t) => n + t.unread), waiting = session.toApprove.length;
        final canAdd = ready && session.teams.isNotEmpty;
        return PopScope(
          canPop: tab == 0,
          onPopInvokedWithResult: (gone, _) => gone ? null : setState(() => tab = 0),
          child: AnimatedSwitcher(
            duration: context.motion(500),
            child: !ready
                ? const _Opening()
                : Scaffold(
                    extendBody: true,
                    body: Stack(children: [
                      for (final (i, w) in const [TodayTab(), TeamsTab(), PassesTab(), ProfileTab()].indexed)
                        Positioned.fill(
                          child: IgnorePointer(
                            ignoring: i != tab,
                            child: ExcludeSemantics(
                              excluding: i != tab,
                              child: ExcludeFocus(
                                excluding: i != tab,
                                child: AnimatedOpacity(
                                  duration: context.motion(i == tab ? 260 : 120),
                                  curve: Curves.easeOut,
                                  opacity: i == tab ? 1 : 0,
                                  child: AnimatedSlide(
                                    duration: context.motion(320),
                                    curve: Curves.easeOutCubic,
                                    offset: Offset(i == tab ? 0 : (i < tab ? -.035 : .035), 0),
                                    child: TickerMode(enabled: i == tab, child: w), // hidden tabs hold still
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ]),
                    bottomNavigationBar: _Bar(tab: tab, onAdd: canAdd ? add : null, onTap: (i) => setState(() => tab = i), items: [
                      (Ic.sunrise, 'Today', 0),
                      (Ic.messageCircle, 'Teams', unread),
                      (Ic.ticket, 'Passes', waiting),
                      (Ic.userRound, 'You', 0),
                    ]),
                  ),
          ),
        );
      });
}

/// The first load: a night sky with the light running round the sun, or what went wrong.
class _Opening extends StatelessWidget {
  const _Opening();
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: night,
        body: AnnotatedRegion(
          value: SystemUiOverlayStyle.light,
          child: Obx(() => session.error.value == null
              ? const Center(child: SunLoader(width: 132))
              : Center(
                  child: Padding(
                    padding: const EdgeInsets.all(36),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const SunMark(width: 96),
                      const SizedBox(height: 26),
                      Text(session.error.value!, textAlign: TextAlign.center, style: T.body.copyWith(color: cream)),
                      const SizedBox(height: 22),
                      ActionButton('Try again', session.start),
                      const SizedBox(height: 6),
                      TextButton(
                          style: TextButton.styleFrom(foregroundColor: const Color(0xFFFF9156)), onPressed: () => attempt(session.signOut, refresh: false), child: const Text('Sign out')),
                    ]),
                  ),
                )),
        ),
      );
}

/// The tab bar. Its top edge is a horizon, and the light on it moves to the tab you are on.
class _Bar extends StatelessWidget {
  const _Bar({required this.tab, required this.items, required this.onTap, required this.onAdd});
  final int tab;
  final List<(IconData, String, int)> items;
  final ValueChanged<int> onTap;
  final VoidCallback? onAdd;

  Widget _item(BuildContext context, int i) {
    final (icon, label, n) = items[i];
    final c = context.colors, on = i == tab;
    return Expanded(
      child: Semantics(
        button: true,
        selected: on,
        label: n > 0 ? '$label, $n new' : label,
        excludeSemantics: true,
        onTap: () => onTap(i),
        child: InkResponse(
          radius: 44,
          onTap: () {
            if (!on) HapticFeedback.selectionClick();
            onTap(i);
          },
          child: SizedBox.expand(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Stack(clipBehavior: Clip.none, children: [
                AnimatedScale(
                    scale: on ? 1.08 : 1,
                    duration: context.motion(260),
                    curve: Curves.easeOutBack,
                    child: Icon(icon, size: 23, color: on ? context.tones.accentText : c.onSurfaceVariant)),
                Positioned(left: 14, top: -7, child: CountBadge(n)),
              ]),
              const SizedBox(height: 4),
              Text(label, style: T.tiny.copyWith(fontWeight: on ? FontWeight.w700 : FontWeight.w600, color: on ? c.onSurface : c.onSurfaceVariant)),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Five equal places: two tabs, the add button, two tabs.
    final place = tab < 2 ? tab : tab + 1;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: DecoratedBox(
          decoration: BoxDecoration(
              color: context.colors.surface.withValues(alpha: context.dark ? .8 : .86), border: Border(top: BorderSide(color: context.tones.line))),
          child: SafeArea(
            top: false,
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.15,
                  child: SizedBox(
                    height: 66,
                    child: Stack(children: [
                      AnimatedAlign(
                        alignment: Alignment(-1 + place / 2, -1),
                        duration: context.motion(420),
                        curve: Curves.easeOutCubic,
                        child: FractionallySizedBox(
                            widthFactor: .2, child: IgnorePointer(child: CustomPaint(size: const Size(double.infinity, 40), painter: _GlowPainter(context.dark)))),
                      ),
                      Row(children: [
                        _item(context, 0),
                        _item(context, 1),
                        Expanded(
                          child: Center(
                            child: onAdd == null
                                ? null
                                : Semantics(
                                    button: true,
                                    label: 'Add',
                                    child: Tap(
                                        radius: 19,
                                        color: orange,
                                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                        onTap: onAdd,
                                        child: const Icon(Ic.plus, size: 23, color: night)),
                                  ),
                          ),
                        ),
                        _item(context, 2),
                        _item(context, 3),
                      ]),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.dark);
  final bool dark;
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, r = w * .42;
    canvas
      ..save()
      ..clipRect(Offset.zero & s)
      ..drawCircle(Offset(w / 2, 0), r,
          Paint()..shader = RadialGradient(colors: [orange.withValues(alpha: dark ? .3 : .16), orange.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: Offset(w / 2, 0), radius: r)))
      ..drawLine(
          Offset(w * .22, 1),
          Offset(w * .78, 1),
          Paint()
            ..strokeWidth = 2.4
            ..strokeCap = StrokeCap.round
            ..shader = LinearGradient(colors: [orange.withValues(alpha: 0), orange, dark ? const Color(0xFFFFD34D) : orange, orange, orange.withValues(alpha: 0)])
                .createShader(Rect.fromLTWH(w * .22, 0, w * .56, 2)))
      ..restore();
  }

  @override
  bool shouldRepaint(_GlowPainter o) => o.dark != dark;
}
