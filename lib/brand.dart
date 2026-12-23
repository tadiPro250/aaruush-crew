import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverScrollHeaderStretchConfiguration;

import 'brand_paths.dart';
import 'theme.dart';

Path _parse(String d) {
  final t = d.split(' '), p = Path()..fillType = PathFillType.evenOdd;
  var i = 0;
  double n() => double.parse(t[i++]);
  while (i < t.length) {
    switch (t[i++]) {
      case 'M':
        if (i > 1) p.close();
        p.moveTo(n(), n());
      case 'L':
        p.lineTo(n(), n());
      case 'C':
        p.cubicTo(n(), n(), n(), n(), n(), n());
    }
  }
  return p..close();
}

final _ring = _parse(markRing), _a = _parse(markA);
final _rays = [for (final r in markRays) _parse(r)];
final _letters = [for (final l in wordLetters) _parse(l)];
const _center = Offset(97, 80); // middle of the sun, where its rays point back to

double _part(double t, double from, double to, [Curve c = Curves.easeOutCubic]) => c.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

/// Draws the Aaruush mark, 200 units wide. [rise] 1 is the exact official mark; below that it is still drawing itself.
/// [pulse] sends a ripple around the rays, for loading.
/// [mix] fades from the brand colours to [tint].
void paintMark(Canvas canvas, {double rise = 1, double? pulse, Color? tint, double mix = 1}) {
  void piece(Path p, double scale, Color color, double alpha) {
    if (scale <= 0 || alpha <= 0) return;
    canvas.save();
    if (scale != 1) {
      canvas
        ..translate(_center.dx, _center.dy)
        ..scale(scale)
        ..translate(-_center.dx, -_center.dy);
    }
    final c = tint == null ? color : Color.lerp(color, tint, mix)!;
    canvas.drawPath(p, Paint()..color = c.withValues(alpha: c.a * alpha));
    canvas.restore();
  }

  for (final (i, ray) in _rays.indexed) {
    var s = .45 + .55 * _part(rise, .3 + i * .08, .68 + i * .08, Curves.easeOutBack);
    if (pulse != null) s *= 1 - .2 * math.pow(math.max(0, math.cos((pulse - i / _rays.length) * 2 * math.pi)), 3);
    piece(ray, s, orange, _part(rise, .3 + i * .08, .45 + i * .08));
  }
  piece(_ring, .7 + .3 * _part(rise, 0, .5), orange, _part(rise, 0, .25));
  piece(_a, .7 + .3 * _part(rise, .15, .6), sunYellow, _part(rise, .15, .4));
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.rise, this.pulse, this.tint);
  final double rise;
  final double? pulse;
  final Color? tint;
  @override
  void paint(Canvas canvas, Size s) {
    canvas.scale(s.width / 200);
    paintMark(canvas, rise: rise, pulse: pulse, tint: tint);
  }

  @override
  bool shouldRepaint(_MarkPainter o) => o.rise != rise || o.pulse != pulse || o.tint != tint;
}

/// The Aaruush sun.
class SunMark extends StatelessWidget {
  const SunMark({super.key, this.width = 40, this.rise = 1, this.pulse, this.tint});
  final double width, rise;
  final double? pulse;
  final Color? tint;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(width, width * markHeight / 200), painter: _MarkPainter(rise, pulse, tint));
}

/// The AARUUSH lettering from the official lockup.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.height = 20, this.color = cream});
  final double height;
  final Color color;
  @override
  Widget build(BuildContext context) => Semantics(
      label: 'Aaruush', child: CustomPaint(size: Size(height * wordWidth / 100, height), painter: _WordPainter(color)));
}

class _WordPainter extends CustomPainter {
  _WordPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size s) {
    canvas.scale(s.height / 100);
    for (final l in _letters) {
      canvas.drawPath(l, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_WordPainter o) => o.color != color;
}

/// Loading: light runs around the sun's rays.
class SunLoader extends StatefulWidget {
  const SunLoader({super.key, this.width = 56, this.tint});
  final double width;
  final Color? tint;
  @override
  State<SunLoader> createState() => _SunLoaderState();
}

class _SunLoaderState extends State<SunLoader> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? c.stop() : c.repeat();
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
      label: 'Loading', child: AnimatedBuilder(animation: c, builder: (_, _) => SunMark(width: widget.width, pulse: c.value, tint: widget.tint)));
}

/// The colour grade of the sky at one moment: top, middle, horizon, and the light around the sun.
class Grade {
  const Grade(this.top, this.mid, this.low, this.glow, this.stars);
  final Color top, mid, low, glow;
  final double stars;

  static Grade _mix(Grade a, Grade b, double t) => Grade(Color.lerp(a.top, b.top, t)!, Color.lerp(a.mid, b.mid, t)!,
      Color.lerp(a.low, b.low, t)!, Color.lerp(a.glow, b.glow, t)!, a.stars + (b.stars - a.stars) * t);

  static const dawn = Grade(Color(0xFF14080C), Color(0xFF5A1A12), Color(0xFFD2500F), Color(0xFFFFB41F), .35);
  /// Deep enough for the logo to stand out in its own colours.
  static const brand = Grade(Color(0xFF07040A), Color(0xFF2B0D0C), Color(0xFFA43A0C), Color(0xFFFFB41F), 1);

  /// For something finished or called off: the light has gone out.
  static const over = Grade(Color(0xFF0C0908), Color(0xFF1A1412), Color(0xFF342821), Color(0xFF8C7466), .5);
  static final _keys = <double, Grade>{
    0: const Grade(Color(0xFF050304), Color(0xFF130706), Color(0xFF3F1308), Color(0xFFD9511B), 1),
    4.5: const Grade(Color(0xFF080405), Color(0xFF1F0A09), Color(0xFF611D0B), Color(0xFFEE6420), .85),
    6.2: dawn,
    8.5: const Grade(Color(0xFF3B1108), Color(0xFF8E2D0C), Color(0xFFE5611A), Color(0xFFFFCB33), 0),
    12.5: const Grade(Color(0xFF571B09), Color(0xFFA2380C), Color(0xFFEE701E), Color(0xFFFFDC45), 0),
    16: const Grade(Color(0xFF47150A), Color(0xFF95300C), Color(0xFFE75D18), Color(0xFFFFC02C), 0),
    18.2: const Grade(Color(0xFF210A0D), Color(0xFF6E1C0D), Color(0xFFD94B11), Color(0xFFFFA01E), .2),
    20.5: const Grade(Color(0xFF0A0506), Color(0xFF290C08), Color(0xFF7C230A), Color(0xFFF26722), .75),
    24: const Grade(Color(0xFF050304), Color(0xFF130706), Color(0xFF3F1308), Color(0xFFD9511B), 1),
  };

  /// The sky right now, blended so it shifts through the day.
  static Grade at(DateTime t) {
    final h = t.hour + t.minute / 60, k = _keys.keys.toList();
    final i = k.lastIndexWhere((x) => x <= h).clamp(0, k.length - 2);
    return _mix(_keys[k[i]]!, _keys[k[i + 1]]!, (h - k[i]) / (k[i + 1] - k[i]));
  }
}

/// A stretch of time on the horizon line, both ends 0..1.
typedef Mark = ({double from, double to, bool next});

/// Sky above, the planet's edge below. The edge is a time line: lit up to [at], where the Aaruush sun sits.
class SkyPainter extends CustomPainter {
  SkyPainter(
      {required this.grade,
      required this.ground,
      this.at,
      this.marks = const [],
      this.labels = const [],
      this.labelColor = cream,
      this.goal = false,
      this.inset = false,
      this.sag = 26,
      this.below = 0,
      this.rise = 1,
      this.pulse,
      this.markWidth = 46,
      this.trueColors = false});
  final Grade grade;
  final Color ground, labelColor;
  final double? at, pulse;
  final List<Mark> marks;

  /// Words under the line, each with a small notch above it.
  final List<(double, String)> labels;

  /// Marks the right-hand end as the place the sun is heading for.
  final bool goal;

  /// Keeps 0 and 1 clear of the screen edges, for a line that runs from one moment to another.
  final bool inset;

  /// How far the horizon curves, and how much ground shows under its highest point besides that.
  final double sag, below;
  final double rise, markWidth;

  /// The mark in its own colours, whatever the sky.
  final bool trueColors;

  static final _stars = () {
    final r = math.Random(26);
    return [for (var i = 0; i < 46; i++) (r.nextDouble(), math.pow(r.nextDouble(), 1.4) * .74, .45 + r.nextDouble() * .75, .25 + r.nextDouble() * .75)];
  }();

  @override
  void paint(Canvas canvas, Size s) {
    if (s.isEmpty) return; // the first frame can come before the screen has a size
    final w = s.width, top = s.height - sag - below, box = Offset.zero & s;
    canvas.clipRect(box);
    canvas.drawRect(
        box,
        Paint()
          ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [grade.top, grade.mid, grade.low], stops: const [0, .6, 1])
              .createShader(Rect.fromLTWH(0, 0, w, top + sag)));
    if (grade.stars > 0) {
      for (final (x, y, r, a) in _stars) {
        canvas.drawCircle(Offset(x * w, y * top), r, Paint()..color = cream.withValues(alpha: a * .7 * grade.stars));
      }
    }

    // Circle through both bottom corners of the sky and [sag] higher in the middle.
    final radius = sag < .5 ? 1e6 : (w * w / 4 + sag * sag) / (2 * sag);
    double place(double t) => inset ? (30 + t * (w - 60)) / w : t;
    Offset rim(double t) {
      final dx = t * w - w / 2;
      return Offset(t * w, top + radius - math.sqrt(radius * radius - dx * dx));
    }

    Path along(double a, double b) {
      final p = Path()..moveTo(rim(a).dx, rim(a).dy), n = math.max(2, ((b - a) * 48).ceil());
      for (var i = 1; i <= n; i++) {
        final o = rim(a + (b - a) * i / n);
        p.lineTo(o.dx, o.dy);
      }
      return p;
    }

    final edge = math.min(.5, markWidth * .62 / w), sun = at == null ? null : place(at!).clamp(edge, 1 - edge);
    if (sun != null) {
      final c = rim(sun);
      void glow(double rx, double ry, List<Color> colors, List<double> stops) => canvas
        ..save()
        ..translate(c.dx, c.dy)
        ..scale(1, ry / rx)
        ..drawCircle(Offset.zero, rx, Paint()..shader = RadialGradient(colors: colors, stops: stops).createShader(Rect.fromCircle(center: Offset.zero, radius: rx)))
        ..restore();
      glow(w * .95, top * .8, [grade.low.withValues(alpha: .7 * rise), grade.low.withValues(alpha: 0)], const [0, 1]);
      glow(w * .42, math.min(w * .2, top * .5), [grade.glow.withValues(alpha: .8 * rise), grade.glow.withValues(alpha: .22 * rise), grade.glow.withValues(alpha: 0)], const [0, .45, 1]);
    }

    canvas.drawPath(
        along(0, 1)
          ..lineTo(w, s.height + 1)
          ..lineTo(0, s.height + 1)
          ..close(),
        Paint()..color = ground);

    Paint stroke(double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width;
    canvas.drawPath(along(0, 1), stroke(1.5)..color = grade.glow.withValues(alpha: .28));
    if (sun != null) {
      Shader lit(double a) => LinearGradient(
          colors: [grade.glow.withValues(alpha: .25 * a), grade.glow.withValues(alpha: a), Color.lerp(grade.glow, Colors.white, .35)!.withValues(alpha: a), grade.glow.withValues(alpha: 0)],
          stops: [0, sun * .7, sun, math.min(1, sun + .16)]).createShader(box);
      final path = along(0, math.min(1, sun + .16));
      canvas
        ..drawPath(path, stroke(7)..shader = lit(.55 * rise)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6))
        ..drawPath(path, stroke(2.4)..shader = lit(rise));
    }
    for (final m in marks) {
      canvas.drawPath(along(place(m.from).clamp(.01, .985), place(m.to).clamp(.015, .99)),
          stroke(m.next ? 7 : 5)..color = m.next ? sunYellow : Color.lerp(grade.glow, cream, .6)!.withValues(alpha: .8));
    }
    final fade = ((sag + below) / 40).clamp(0.0, 1.0); // words go away as the header folds up
    if (goal && fade > .5) {
      canvas
        ..drawCircle(rim(place(1)), 7, Paint()..color = ground)
        ..drawCircle(rim(place(1)), 5, Paint()..color = sunYellow);
    }
    if (fade > .5) {
      for (final (t, words) in labels) {
        final o = rim(place(t));
        if (t > 0 && t < 1) canvas.drawLine(o.translate(0, 4), o.translate(0, 8), stroke(1.5)..color = labelColor.withValues(alpha: .5 * fade));
        final p = TextPainter(text: TextSpan(text: words, style: T.tiny.copyWith(fontFamily: 'Montserrat', color: labelColor.withValues(alpha: fade))), textDirection: TextDirection.ltr)..layout();
        p.paint(canvas, Offset((o.dx - p.width / 2).clamp(20, math.max(20, w - p.width - 20)), math.min(o.dy + 12, s.height - p.height)));
        p.dispose();
      }
    }
    if (sun != null) {
      final c = rim(sun), dx = c.dx - w / 2, k = markWidth / 200;
      canvas
        ..save()
        ..translate(c.dx, c.dy)
        ..rotate(math.asin(dx / radius))
        ..scale(k)
        ..translate(-_center.dx, -markHeight - 1 / k);
      paintMark(canvas, rise: rise, pulse: pulse, tint: cream, mix: trueColors ? 0 : 1 - grade.stars);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(SkyPainter o) =>
      o.grade != grade ||
      o.at != at ||
      o.sag != sag ||
      o.below != below ||
      o.rise != rise ||
      o.pulse != pulse ||
      o.ground != ground ||
      o.markWidth != markWidth ||
      o.labelColor != labelColor ||
      o.labels != labels ||
      o.marks != marks;
}

/// A sky that folds down to a thin bar as the page scrolls. [full] fades out, [compact] fades in.
class SkyHeader extends SliverPersistentHeaderDelegate {
  SkyHeader({required this.safe, required this.sky, required this.full, required this.compact, this.leading, this.trailing, required this.height});
  final double safe, height;
  final SkyPainter Function(double open) sky;
  final Widget full, compact;
  final Widget Function(double open)? leading;
  final Widget? trailing;

  /// The height [text] will take, so a header can make room for a long title or large type.
  static double measure(BuildContext context, String text, TextStyle style, double width, int lines) {
    final p = TextPainter(
        text: TextSpan(text: text, style: style.copyWith(fontFamily: 'Montserrat')),
        maxLines: lines,
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
        textDirection: TextDirection.ltr)
      ..layout(maxWidth: math.max(0, width)); // see paint above
    final h = p.height;
    p.dispose();
    return h;
  }

  @override
  double get maxExtent => safe + height;
  @override
  double get minExtent => safe + 62;
  @override
  OverScrollHeaderStretchConfiguration get stretchConfiguration => OverScrollHeaderStretchConfiguration();
  @override
  bool shouldRebuild(SkyHeader o) => true;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) {
    final open = 1 - (shrink / (maxExtent - minExtent)).clamp(0.0, 1.0), painter = sky(open);
    final big = ((open - .45) / .55).clamp(0.0, 1.0), small = ((.3 - open) / .3).clamp(0.0, 1.0);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: cream),
        child: Stack(fit: StackFit.expand, children: [
          RepaintBoundary(child: CustomPaint(painter: painter)),
          Positioned(
            left: 0,
            right: 0,
            bottom: painter.sag + painter.below,
            top: safe + 54 - shrink * .6,
            // Folding up takes room away faster than the words fade, so let them rise past the top of theirs.
            child: IgnorePointer(ignoring: big < .5, child: Opacity(opacity: big, child: OverflowBox(alignment: Alignment.bottomLeft, maxHeight: double.infinity, child: full))),
          ),
          Positioned(
              left: leading == null ? 20 : 68,
              right: 64,
              top: safe,
              height: 56,
              child: IgnorePointer(ignoring: small < .5, child: ExcludeSemantics(excluding: small < .5, child: Opacity(opacity: small, child: compact)))),
          Positioned(
              left: 0,
              right: 0,
              top: safe,
              height: 56,
              child: Row(children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: leading == null ? null : FittedBox(fit: BoxFit.scaleDown, child: Padding(padding: const EdgeInsets.only(left: 6), child: leading!(big))),
                  ),
                ),
                if (trailing != null) Padding(padding: const EdgeInsets.only(right: 10), child: trailing),
              ])),
        ]),
      ),
    );
  }
}
