import 'package:flutter/material.dart';

import 'brand.dart';
import 'brand_paths.dart';
import 'models.dart';
import 'theme.dart';
import 'ui.dart';

/// Where a meeting stands: how long until it starts (or ends), on a scale that suits how far off it is.
class Wait {
  Wait._(this.at, this.steps, this.from, this.to, this.short, this.long, this.live, this.close);

  factory Wait(Meeting m, DateTime now) {
    if (m.cancelled) return Wait._(null, 1, '', '', 'Cancelled', 'Cancelled', false, false);
    if (!now.isBefore(m.ends)) return Wait._(null, 1, '', '', 'Finished', 'Finished ${fmtTime(m.ends)}', false, false);
    final left = m.starts.difference(now);
    if (left <= Duration.zero) {
      final whole = m.ends.difference(m.starts), rest = m.ends.difference(now);
      return Wait._(1 - rest.inSeconds / whole.inSeconds, (whole.inMinutes / 15).round().clamp(1, 8), fmtTime(m.starts), fmtTime(m.ends), 'Now',
          '${fmtSpan(rest)} left', true, true);
    }
    final (span, steps, from) = left.inMinutes < 60
        ? (const Duration(hours: 1), 4, '1 hour before')
        : left.inHours < 24
            ? (const Duration(days: 1), 4, '1 day before')
            : (const Duration(days: 7), 7, '1 week before');
    final near = left.inMinutes < 60;
    final short = fmtIn(m.starts, now);
    return Wait._((1 - left.inSeconds / span.inSeconds).clamp(0, 1), steps, from, 'Starts ${fmtTime(m.starts)}', short,
        near ? '${'${left.inMinutes}'.padLeft(2, '0')}:${'${left.inSeconds % 60}'.padLeft(2, '0')}' : short, false, near);
  }

  /// 0 to 1 along the bar. Null when there is nothing to wait for.
  final double? at;
  final int steps;
  final String from, to;

  /// "in 42 min" for a list, and "41:07" or "in 3 h 20 min" for a headline.
  final String short, long;
  final bool live;

  /// In the last hour, or on now: worth redrawing every second.
  final bool close;
  bool get ticking => close && !live;
}

/// The wait for a meeting as a line. The Aaruush sun travels along it to the start; during the meeting, to the end.
class TimeBar extends StatelessWidget {
  const TimeBar(this.w, {super.key});
  final Wait w;
  @override
  Widget build(BuildContext context) => w.at == null
      ? const SizedBox.shrink()
      : Semantics(
          label: w.live ? 'On now, ${w.long}' : '${w.to}, ${w.short}',
          excludeSemantics: true,
          child: Column(children: [
            TweenAnimationBuilder(
              tween: Tween(end: w.at!),
              duration: context.motion(700),
              curve: Curves.easeInOutCubic,
              builder: (context, at, _) => CustomPaint(size: const Size(double.infinity, 24), painter: _BarPainter(at, w.steps, context.colors.surfaceContainerHighest, context.colors.outline)),
            ),
            const SizedBox(height: 7),
            Row(children: [Expanded(child: Muted(w.from, style: T.tiny)), Muted(w.to, style: T.tiny)]),
          ]),
        );
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.at, this.steps, this.track, this.notch);
  final double at;
  final int steps;
  final Color track, notch;
  @override
  void paint(Canvas canvas, Size s) {
    const width = 32.0;
    final y = s.height - 3;
    double x(double t) => width / 2 + t * (s.width - width / 2 - 6);
    Paint line(double w) => Paint()..strokeWidth = w..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(2, y), Offset(s.width - 2, y), line(5)..color = track);
    for (var i = 1; i < steps; i++) {
      canvas.drawCircle(Offset(x(i / steps), y), 1.3, Paint()..color = notch.withValues(alpha: .8));
    }
    canvas
      ..drawLine(Offset(2, y), Offset(x(at), y),
          line(5)..shader = const LinearGradient(colors: [ember, orange, Color(0xFFFFB41F)]).createShader(Rect.fromLTRB(0, 0, x(at) + 1, s.height)))
      ..drawCircle(Offset(s.width - 6, y), 5, Paint()..color = const Color(0xFFFFB41F))
      ..save()
      ..translate(x(at) - width / 2, y - 3 - width * markHeight / 200)
      ..scale(width / 200);
    paintMark(canvas);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BarPainter o) => o.at != at || o.track != track || o.steps != steps;
}
