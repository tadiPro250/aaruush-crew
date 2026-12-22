import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'brand.dart';
import 'icons.dart';
import 'models.dart';
import 'phone.dart';
import 'session.dart';
import 'theme.dart';

// ───────── getting around ─────────
final navigator = GlobalKey<NavigatorState>();
Future<R?> open<R>(Widget screen) => navigator.currentState!.push<R>(MaterialPageRoute(builder: (_) => screen));
void close<R>([R? result]) => navigator.currentState!.pop(result);

VoidCallback? _dropToast;

/// A short message at the top of the screen, clear of the buttons and the keyboard.
void say(String text, {String? detail, IconData? icon, String? action, VoidCallback? onAction}) {
  final overlay = navigator.currentState?.overlay;
  if (overlay == null) return;
  _dropToast?.call();
  late final OverlayEntry entry;
  late final VoidCallback drop;
  var gone = false;
  drop = () {
    if (gone) return;
    gone = true;
    if (_dropToast == drop) _dropToast = null;
    entry.remove();
  };
  entry = OverlayEntry(builder: (_) => _Toast(text, detail, icon, action, onAction, drop));
  _dropToast = drop;
  overlay.insert(entry);
}

class _Toast extends StatefulWidget {
  const _Toast(this.text, this.detail, this.icon, this.action, this.onAction, this.onGone);
  final String text;
  final String? detail, action;
  final IconData? icon;
  final VoidCallback? onAction;
  final VoidCallback onGone;
  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 380), reverseDuration: const Duration(milliseconds: 220));
  late final timer = Timer(Duration(milliseconds: 2600 + 35 * (widget.text.length + (widget.detail?.length ?? 0)) + (widget.action == null ? 0 : 1800)), leave);

  @override
  void initState() {
    super.initState();
    timer;
    c.forward();
  }

  void leave() => c.reverse().then((_) => widget.onGone());

  @override
  void dispose() {
    timer.cancel();
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final act = widget.action == null && widget.onAction != null
        ? () {
            leave();
            widget.onAction!();
          }
        : null;
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 8,
      left: 14,
      right: 14,
      child: Center(
        child: SlideTransition(
          position: Tween(begin: const Offset(0, -.8), end: Offset.zero).animate(CurvedAnimation(parent: c, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic)),
          child: FadeTransition(
            opacity: c,
            child: GestureDetector(
              onVerticalDragEnd: (d) => (d.primaryVelocity ?? 0) < 0 ? leave() : null,
              child: Semantics(
                liveRegion: true,
                container: true,
                child: Material(
                  color: const Color(0xFF2A1D18),
                  elevation: 10,
                  shadowColor: Colors.black54,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFF4A332A))),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: act,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(16, 13, widget.action == null ? 18 : 6, 13),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (widget.icon != null) Padding(padding: const EdgeInsets.only(right: 12), child: Icon(widget.icon, size: 20, color: const Color(0xFFFF9156))),
                          Flexible(
                            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(widget.text, style: T.strong.copyWith(color: cream)),
                              if (widget.detail?.isNotEmpty ?? false)
                                Text(widget.detail!, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: cream.withValues(alpha: .75))),
                            ]),
                          ),
                          if (widget.action != null)
                            TextButton(
                                style: TextButton.styleFrom(foregroundColor: const Color(0xFFFF9156)),
                                onPressed: () {
                                  leave();
                                  widget.onAction?.call();
                                },
                                child: Text(widget.action!)),
                        ]),
                      ),
                    ),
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

/// Runs a write, refreshes, and reports failure. Returns true when it worked.
Future<bool> attempt(Future<void> Function() action, {String? done, bool refresh = true}) async {
  try {
    await action();
  } catch (e) {
    HapticFeedback.heavyImpact();
    say(friendly(e), icon: Ic.circleAlert);
    return false;
  }
  if (refresh) await session.refreshAll().catchError((_) {});
  if (done != null) say(done, icon: Ic.check);
  return true;
}

// ───────── time ─────────
/// Rebuilds as time passes: each second while [fast] says so, otherwise on the minute.
class Live extends StatefulWidget {
  const Live({super.key, required this.builder, this.fast});
  final bool Function(DateTime now)? fast;
  final Widget Function(BuildContext context, DateTime now) builder;
  @override
  State<Live> createState() => _LiveState();
}

class _LiveState extends State<Live> {
  Timer? timer;
  bool showing = true;

  void plan() {
    timer?.cancel();
    final now = DateTime.now();
    final wait = widget.fast?.call(clock()) ?? false ? 1000 - now.millisecond : 60000 - now.second * 1000 - now.millisecond;
    timer = Timer(Duration(milliseconds: wait + 4), () {
      if (showing) setState(() {});
      plan();
    });
  }

  @override
  void initState() {
    super.initState();
    plan();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    showing = TickerMode.valuesOf(context).enabled; // covered by another screen: no need to redraw
    return widget.builder(context, clock());
  }
}

/// Text whose characters roll over one by one as it counts.
class Rolling extends StatelessWidget {
  const Rolling(this.text, {super.key, required this.style});
  final String text;
  final TextStyle style;
  @override
  Widget build(BuildContext context) => Semantics(
        label: text,
        child: ExcludeSemantics(
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final (i, ch) in text.characters.indexed)
              AnimatedSwitcher(
                key: ValueKey(text.length - i),
                duration: context.motion(280),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (w, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(position: Tween(begin: Offset(0, w.key == ValueKey(ch) ? .45 : -.45), end: Offset.zero).animate(a), child: w)),
                child: Text(ch, key: ValueKey(ch), style: style),
              ),
          ]),
        ),
      );
}

// ───────── surfaces ─────────
/// A tappable surface that gives slightly under the finger.
class Tap extends StatefulWidget {
  const Tap({super.key, required this.child, this.onTap, this.onLongPress, this.color, this.radius = 18, this.side = BorderSide.none, this.padding = EdgeInsets.zero});
  final Widget child;
  final VoidCallback? onTap, onLongPress;
  final Color? color;
  final double radius;
  final BorderSide side;
  final EdgeInsets padding;
  @override
  State<Tap> createState() => _TapState();
}

class _TapState extends State<Tap> {
  bool down = false;
  @override
  Widget build(BuildContext context) => AnimatedScale(
        scale: down ? .975 : 1,
        duration: context.motion(down ? 90 : 260),
        curve: Curves.easeOutCubic,
        child: Material(
          color: widget.color ?? Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(widget.radius), side: widget.side),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              onHighlightChanged: (v) => setState(() => down = v),
              child: Padding(padding: widget.padding, child: widget.child)),
        ),
      );
}

/// A row on its own card.
class Tile extends StatelessWidget {
  const Tile({super.key, required this.child, this.onTap, this.color, this.side = BorderSide.none, this.padding = const EdgeInsets.all(16)});
  final Widget child;
  final VoidCallback? onTap;
  final Color? color;
  final BorderSide side;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(bottom: 10), child: Tap(onTap: onTap, color: color ?? context.tones.card, side: side, padding: padding, child: child));
}

/// Lines that belong together, on one card.
class Group extends StatelessWidget {
  const Group({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Material(
        color: context.tones.card,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (final (i, w) in children.indexed) ...[if (i > 0) const Divider(indent: 16, endIndent: 16), w],
        ]),
      );
}

class Line extends StatelessWidget {
  const Line(this.title, {super.key, this.leading, this.icon, this.detail, this.trailing, this.onTap, this.color});
  final String title;
  final String? detail;
  final Widget? leading, trailing;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color? color;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(children: [
              if (leading != null || icon != null)
                Padding(padding: const EdgeInsets.only(right: 14), child: leading ?? Icon(icon, size: 20, color: color ?? context.colors.onSurfaceVariant)),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: T.strong.copyWith(color: color)),
                  if (detail != null) Muted(detail!),
                ]),
              ),
              if (trailing != null) Padding(padding: const EdgeInsets.only(left: 12), child: trailing),
              if (trailing == null && onTap != null && color == null)
                Icon(Ic.chevronRight, size: 18, color: context.colors.outline),
            ]),
          ),
        ),
      );
}

// ───────── words ─────────
class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.trailing, this.action, this.onAction, this.top = 30});
  final String text;
  final Widget? trailing;
  final String? action;
  final VoidCallback? onAction;
  final double top;
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: top - (action == null ? 0 : 8), bottom: action == null ? 12 : 4),
        child: Row(children: [
          Expanded(child: Semantics(header: true, child: Text(text, style: T.heading))),
          ?trailing,
          if (action != null)
            TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(padding: const EdgeInsets.only(left: 16), minimumSize: const Size(48, 40), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                child: Text(action!)),
        ]),
      );
}

class Muted extends StatelessWidget {
  const Muted(this.text, {super.key, this.lines, this.style = T.small, this.align});
  final String text;
  final int? lines;
  final TextStyle style;
  final TextAlign? align;
  @override
  Widget build(BuildContext context) => Text(text,
      maxLines: lines, textAlign: align, overflow: lines == null ? null : TextOverflow.ellipsis, style: style.copyWith(color: context.colors.onSurfaceVariant));
}

/// What to say, and do, when a list has nothing in it.
class Empty extends StatelessWidget {
  const Empty(this.text, {super.key, required this.icon, this.action, this.onAction});
  final String text;
  final IconData icon;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(icon, size: 22, color: context.colors.outline),
          const SizedBox(width: 14),
          Expanded(child: Muted(text, style: T.body)),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ]),
      );
}

/// Loading failed, or there is nothing to show: said in the middle of the screen.
class Centered extends StatelessWidget {
  const Centered(this.text, {super.key, this.icon, this.action, this.onAction});
  final String text;
  final IconData? icon;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(36),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) Padding(padding: const EdgeInsets.only(bottom: 14), child: Icon(icon, size: 30, color: context.colors.outline)),
            Muted(text, style: T.body, align: TextAlign.center),
            if (action != null) Padding(padding: const EdgeInsets.only(top: 10), child: TextButton(onPressed: onAction, child: Text(action!))),
          ]),
        ),
      );
}

class CountBadge extends StatelessWidget {
  const CountBadge(this.n, {super.key});
  final int n;
  @override
  Widget build(BuildContext context) => AnimatedScale(
        scale: n == 0 ? 0 : 1,
        duration: context.motion(260),
        curve: Curves.easeOutBack,
        child: Container(
          constraints: const BoxConstraints(minWidth: 20),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
          decoration: BoxDecoration(color: orange, borderRadius: BorderRadius.circular(20)),
          child: Text(n > 99 ? '99+' : '$n', textAlign: TextAlign.center, style: T.tiny.copyWith(color: night, fontWeight: FontWeight.w700)),
        ),
      );
}

/// Initials on a colour from the dawn sky, always the same one for the same name.
class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.size = 40, this.ring});
  final String name;
  final double size;
  final Color? ring;
  static const _sky = [Color(0xFF45306E), Color(0xFF74294F), Color(0xFF8E2D0C), Color(0xFFB4420C), Color(0xFF7D4B07), Color(0xFF1D4C5C)];
  @override
  Widget build(BuildContext context) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final initials = words.isEmpty ? '?' : words.length == 1 ? words[0].characters.first : words.first.characters.first + words.last.characters.first;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: _sky[name.codeUnits.fold(7, (a, b) => (a * 31 + b) & 0xffffff) % _sky.length],
            shape: BoxShape.circle,
            border: ring == null ? null : Border.all(color: ring!, width: 2, strokeAlign: BorderSide.strokeAlignOutside)),
        child: Text(initials.toUpperCase(),
            textScaler: TextScaler.noScaling, style: TextStyle(color: cream, fontSize: size * .37, height: 1, fontWeight: FontWeight.w700, letterSpacing: -.2)),
      ),
    );
  }
}

/// A few faces, overlapping, and how many more there are.
class Faces extends StatelessWidget {
  const Faces(this.names, {super.key, this.size = 30, this.max = 5});
  final List<String> names;
  final double size;
  final int max;
  @override
  Widget build(BuildContext context) {
    final shown = names.take(max).toList(), step = size * .84;
    return Semantics(
      label: names.join(', '),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
            width: size + step * (shown.length - 1).clamp(0, max),
            height: size,
            child: Stack(clipBehavior: Clip.none, children: [
              for (final (i, n) in shown.indexed) Positioned(left: i * step, child: Avatar(n, size: size, ring: context.colors.surface)),
            ])),
        if (names.length > max) Padding(padding: const EdgeInsets.only(left: 8), child: Muted('and ${names.length - max} more')),
      ]),
    );
  }
}

/// A team's badge: what kind of team it is.
class TeamMark extends StatelessWidget {
  const TeamMark(this.kind, {super.key, this.size = 44});
  final String kind;
  final double size;
  static const icons = {'team': Ic.usersRound, 'domain': Ic.layers, 'committee': Ic.shieldCheck, 'division': Ic.gitBranch, 'event': Ic.flag};
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: context.colors.secondaryContainer, borderRadius: BorderRadius.circular(size * .32)),
        child: Icon(icons[kind] ?? Ic.usersRound, size: size * .46, color: context.dark ? const Color(0xFFFF9156) : context.colors.onSecondaryContainer),
      );
}

// ───────── buttons and choices ─────────
/// Shows progress and ignores repeat taps while its action runs.
class ActionButton extends StatefulWidget {
  const ActionButton(this.label, this.onPressed, {super.key, this.icon, this.tonal = false, this.danger = false});
  final String label;
  final IconData? icon;
  final FutureOr<void> Function()? onPressed;
  final bool tonal, danger;
  @override
  State<ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<ActionButton> {
  bool busy = false;

  Future<void> run() async {
    if (busy) return;
    HapticFeedback.lightImpact();
    setState(() => busy = true);
    try {
      await widget.onPressed!();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, quiet = widget.tonal || widget.danger, off = widget.onPressed == null;
    final fg = widget.danger ? context.tones.bad : widget.tonal ? c.onSurface : night;
    return DecoratedBox(
      decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          shadows: quiet || off ? null : [BoxShadow(color: orange.withValues(alpha: context.dark ? .28 : .22), blurRadius: 22, offset: const Offset(0, 7))]),
      child: Tap(
        radius: 40,
        color: off ? c.surfaceContainerHigh : quiet ? c.surfaceContainerHigh : orange,
        onTap: off ? null : run,
        child: Semantics(
          button: true,
          enabled: !off,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52, minWidth: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: AnimatedSwitcher(
                  duration: context.motion(200),
                  child: busy
                      ? SunLoader(width: 34, tint: fg)
                      : Row(key: ValueKey(widget.label), mainAxisSize: MainAxisSize.min, children: [
                          if (widget.icon != null) Padding(padding: const EdgeInsets.only(right: 9), child: Icon(widget.icon, size: 19, color: fg)),
                          Flexible(
                              child: Text(widget.label,
                                  textAlign: TextAlign.center, style: T.strong.copyWith(fontWeight: FontWeight.w700, color: off ? c.outline : fg))),
                        ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A round tick box. The tick draws itself.
class Tick extends StatelessWidget {
  const Tick({super.key, required this.on, required this.label, this.onChanged, this.size = 25, this.color = orange});
  final bool on;
  final String label;
  final ValueChanged<bool>? onChanged;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => Semantics(
        checked: on,
        label: label,
        enabled: onChanged != null,
        excludeSemantics: true,
        onTap: onChanged == null ? null : () => onChanged!(!on),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onChanged == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onChanged!(!on);
                },
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: TweenAnimationBuilder(
              tween: Tween(end: on ? 1.0 : 0.0),
              duration: context.motion(on ? 380 : 180),
              curve: on ? Curves.easeOutBack : Curves.easeOut,
              builder: (context, t, _) => CustomPaint(size: Size.square(size), painter: _TickPainter(t, onChanged == null ? context.colors.outlineVariant : context.colors.outline, color)),
            ),
          ),
        ),
      );
}

class _TickPainter extends CustomPainter {
  _TickPainter(this.t, this.line, this.fill);
  final double t;
  final Color line, fill;
  @override
  void paint(Canvas canvas, Size s) {
    final o = s.center(Offset.zero), r = s.width / 2;
    canvas.drawCircle(o, r - 1, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.8..color = Color.lerp(line, fill, t.clamp(0, 1))!);
    if (t <= 0) return;
    canvas.drawCircle(o, r * t, Paint()..color = fill);
    final m = (Path()..moveTo(s.width * .29, s.height * .52)..lineTo(s.width * .44, s.height * .67)..lineTo(s.width * .72, s.height * .36)).computeMetrics().first;
    canvas.drawPath(m.extractPath(0, m.length * ((t - .3) / .7).clamp(0, 1)),
        Paint()..style = PaintingStyle.stroke..strokeWidth = s.width * .095..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round..color = night);
  }

  @override
  bool shouldRepaint(_TickPainter o) => o.t != t || o.line != line || o.fill != fill;
}

/// Two to four choices side by side, with a thumb that slides to the chosen one.
class Segments<V> extends StatelessWidget {
  const Segments({super.key, required this.options, required this.value, required this.onChanged});
  final Map<V, String> options;
  final V? value;
  final ValueChanged<V> onChanged;
  @override
  Widget build(BuildContext context) {
    final c = context.colors, keys = options.keys.toList(), at = value == null ? -1 : keys.indexOf(value as V);
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: context.tones.card, borderRadius: BorderRadius.circular(16)),
      child: Stack(children: [
        AnimatedAlign(
          duration: context.motion(320),
          curve: Curves.easeOutCubic,
          alignment: Alignment(keys.length < 2 ? 0 : -1 + 2 * math.max(at, 0) / (keys.length - 1), 0),
          child: FractionallySizedBox(
            widthFactor: 1 / keys.length,
            heightFactor: 1,
            child: AnimatedOpacity(
              opacity: at < 0 ? 0 : 1,
              duration: context.motion(200),
              child: DecoratedBox(
                decoration: BoxDecoration(
                    color: context.dark ? c.surfaceContainerHighest : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: context.dark ? .3 : .08), blurRadius: 8, offset: const Offset(0, 2))]),
              ),
            ),
          ),
        ),
        Row(children: [
          for (final (i, k) in keys.indexed)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == at,
                inMutuallyExclusiveGroup: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onChanged(k);
                  },
                  child: Center(
                    child: AnimatedDefaultTextStyle(
                      duration: context.motion(220),
                      style: T.small.copyWith(
                          fontFamily: 'Montserrat', fontWeight: i == at ? FontWeight.w700 : FontWeight.w600, color: i == at ? c.onSurface : c.onSurfaceVariant),
                      child: Text(options[k]!, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ]),
    );
  }
}

/// A small choice that is on or off.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.on = false, this.leading, this.color, required this.onTap});
  final String text;
  final bool on;
  final Widget? leading;

  /// Its colour when off, for pills that sit on a card.
  final Color? color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: on,
        child: Tap(
          radius: 24,
          color: on ? context.colors.secondaryContainer : color ?? context.tones.card,
          side: BorderSide(color: on ? orange : Colors.transparent, width: 1.4),
          padding: EdgeInsets.fromLTRB(leading == null ? 15 : 6, 0, 15, 0),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: SizedBox(
            height: 40,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (leading != null) Padding(padding: const EdgeInsets.only(right: 8), child: leading),
              Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(fontWeight: FontWeight.w600, color: on ? context.colors.onSecondaryContainer : null))),
            ]),
          ),
        ),
      );
}

// ───────── lists ─────────
/// Rows that fold in and out as the list changes, instead of jumping.
class Folding<I> extends StatefulWidget {
  const Folding({super.key, required this.items, required this.id, required this.builder});
  final List<I> items;
  final Object Function(I) id;
  final Widget Function(I) builder;
  @override
  State<Folding<I>> createState() => _FoldingState<I>();
}

class _Fold<I> {
  _Fold(this.item, this.id, this.c);
  I item;
  final Object id;
  final AnimationController c;
  bool leaving = false;
}

class _FoldingState<I> extends State<Folding<I>> with TickerProviderStateMixin {
  late var rows = [for (final i in widget.items) _Fold(i, widget.id(i), _controller(1))];
  AnimationController _controller(double value) => AnimationController(vsync: this, value: value, duration: const Duration(milliseconds: 360));

  @override
  void didUpdateWidget(Folding<I> old) {
    super.didUpdateWidget(old);
    final now = {for (final i in widget.items) widget.id(i): i}, had = {for (final r in rows) r.id: r};
    for (final r in rows) {
      if (now[r.id] case final I i) {
        r.item = i;
        if (r.leaving) {
          r.leaving = false;
          r.c.forward();
        }
      } else if (!r.leaving) {
        r.leaving = true;
        r.c.reverse().then((_) {
          if (!mounted || !r.leaving) return;
          setState(() => rows.remove(r));
          r.c.dispose();
        });
      }
    }
    final next = [for (final i in widget.items) had[widget.id(i)] ?? _Fold(i, widget.id(i), _controller(0)..forward())];
    for (final (n, r) in rows.indexed) {
      if (!r.leaving) continue; // keep it where it was, after the row it used to follow
      final before = rows.take(n).lastWhere(next.contains, orElse: () => r);
      next.insert(before == r ? 0 : next.indexOf(before) + 1, r);
    }
    rows = next;
  }

  @override
  void dispose() {
    for (final r in rows) {
      r.c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final r in rows)
          SizeTransition(
            key: ValueKey(r.id),
            sizeFactor: CurvedAnimation(parent: r.c, curve: Curves.easeInOutCubic),
            child: FadeTransition(opacity: r.c, child: widget.builder(r.item)),
          ),
      ]);
}

/// Grey rows that breathe while a list loads.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.rows = 4, this.height = 60});
  final int rows;
  final double height;
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? c.stop() : c.repeat(reverse: true);
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Loading',
        child: FadeTransition(
          opacity: Tween(begin: 1.0, end: .45).animate(CurvedAnimation(parent: c, curve: Curves.easeInOut)),
          child: Column(children: [
            for (var i = 0; i < widget.rows; i++)
              Container(
                  height: widget.height,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(color: context.tones.card, borderRadius: BorderRadius.circular(18))),
          ]),
        ),
      );
}

// ───────── screens and sheets ─────────
/// Scrolling content at a readable width.
class Body extends StatelessWidget {
  const Body({super.key, required this.children, this.refresh = true, this.top = 8, this.bottom = 32});
  final List<Widget> children;
  final bool refresh;
  final double top, bottom;

  static double side(BuildContext context) => math.max(20, (MediaQuery.sizeOf(context).width - 680) / 2);

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context), side = Body.side(context);
    final list = ListView(
      padding: EdgeInsets.fromLTRB(side, top, side, bottom + safe.bottom),
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: children,
    );
    return refresh ? Refresh(child: list) : list;
  }
}

class Refresh extends StatelessWidget {
  const Refresh({super.key, required this.child, this.offset = 0});
  final Widget child;
  final double offset;
  @override
  Widget build(BuildContext context) => RefreshIndicator(
      color: orange, backgroundColor: context.colors.surfaceContainerHigh, edgeOffset: offset, onRefresh: () => attempt(session.refreshAll, refresh: false), child: child);
}

/// One of the main tabs: a large title that scrolls with the content.
class TabPage extends StatelessWidget {
  const TabPage(this.title, {super.key, required this.children, this.trailing});
  final String title;
  final Widget? trailing;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Refresh(
      offset: top,
      child: Body(refresh: false, top: top + 18, bottom: 100, children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(children: [Expanded(child: Semantics(header: true, child: Text(title, style: T.title.copyWith(fontSize: 30)))), ?trailing]),
        ),
        const SizedBox(height: 14),
        ...children,
      ]),
    );
  }
}

/// A pushed screen. [action] stays in reach at the bottom, above the keyboard.
class Screen extends StatelessWidget {
  const Screen({super.key, this.title, this.actions = const [], this.action, required this.child});
  final String? title;
  final List<Widget> actions;
  final Widget? action;
  final Widget child;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            leading: Navigator.canPop(context) ? const BackKey() : null,
            title: title == null ? null : Text(title!, maxLines: 2, softWrap: true),
            actions: [...actions, const SizedBox(width: 8)]),
        body: action == null
            ? child
            : Column(children: [
                Expanded(child: MediaQuery.removePadding(context: context, removeBottom: true, child: child)),
                Pinned(child: action!),
              ]),
      );
}

class BackKey extends StatelessWidget {
  const BackKey({super.key, this.color});
  final Color? color;
  @override
  Widget build(BuildContext context) => IconButton(
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      onPressed: () => Navigator.maybePop(context),
      icon: Icon(Ic.chevronLeft, size: 26, color: color));
}

/// A bar for the main action of a screen.
class Pinned extends StatelessWidget {
  const Pinned({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: context.colors.surface, border: Border(top: BorderSide(color: context.tones.line))),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.only(bottom: 12),
          child: Padding(padding: EdgeInsets.fromLTRB(Body.side(context), 12, Body.side(context), 0), child: SizedBox(width: double.infinity, child: child)),
        ),
      );
}

Future<R?> sheet<R>(WidgetBuilder builder) => showModalBottomSheet<R>(
      context: navigator.currentContext!,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Theme.of(navigator.currentContext!).colorScheme.surface,
      constraints: const BoxConstraints(maxWidth: 640),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.paddingOf(context).bottom),
            child: Builder(builder: builder)),
      ),
    );

class SheetTitle extends StatelessWidget {
  const SheetTitle(this.text, {super.key, this.detail});
  final String text;
  final String? detail;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(header: true, child: Text(text, style: T.title.copyWith(fontSize: 22))),
          if (detail != null) Padding(padding: const EdgeInsets.only(top: 6), child: Muted(detail!, style: T.body)),
        ]),
      );
}

/// A list of things to do about something.
Future<void> actions(String title, List<Widget> lines, {String? detail}) => sheet((_) => Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(width: double.infinity, child: SheetTitle(title, detail: detail)),
      Group(children: lines),
    ]));

Future<bool> confirm(String title, String yes, {String? detail, String no = 'Keep it'}) async =>
    await sheet<bool>((_) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SheetTitle(title, detail: detail),
          ActionButton(yes, () => close(true), danger: true),
          const SizedBox(height: 10),
          ActionButton(no, () => close(false), tonal: true),
        ])) ??
    false;

/// Asks for one piece of text. Null when they back out.
Future<String?> ask(String title, String button, {String? detail, String? hint, bool long = false, bool code = false}) async {
  final text = TextEditingController();
  final r = await sheet<String>((_) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SheetTitle(title, detail: detail),
        Input(text,
            hint: hint,
            lines: long ? 4 : 1,
            focus: true,
            last: true,
            correct: !code,
            formatters: code ? [CodeFormatter()] : null,
            caps: code ? TextCapitalization.characters : TextCapitalization.sentences),
        const SizedBox(height: 16),
        ListenableBuilder(listenable: text, builder: (_, _) => ActionButton(button, text.text.trim().isEmpty ? null : () => close(text.text.trim()))),
      ]));
  WidgetsBinding.instance.addPostFrameCallback((_) => Future.delayed(const Duration(milliseconds: 400), text.dispose)); // the sheet is still sliding away
  return r;
}

// ───────── forms ─────────
class Labelled extends StatelessWidget {
  const Labelled(this.label, this.child, {super.key, this.hint});
  final String label;
  final String? hint;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label, style: T.small.copyWith(fontWeight: FontWeight.w700)),
          if (hint != null) Muted(hint!),
          const SizedBox(height: 8),
          child,
        ]),
      );
}

class Input extends StatelessWidget {
  const Input(this.controller,
      {super.key,
      this.hint,
      this.lines = 1,
      this.max,
      this.keyboard,
      this.caps = TextCapitalization.none,
      this.correct = true,
      this.focus = false,
      this.hide = false,
      this.last = false,
      this.autofill,
      this.formatters,
      this.trailing,
      this.onDone});
  final TextEditingController controller;
  final String? hint;
  final int lines;
  final int? max;
  final TextInputType? keyboard;
  final TextCapitalization caps;
  final bool correct, focus, hide, last;
  final Iterable<String>? autofill;
  final List<TextInputFormatter>? formatters;
  final Widget? trailing;
  final VoidCallback? onDone;
  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        autofocus: focus,
        minLines: hide ? null : math.min(lines, 2),
        maxLines: lines,
        maxLength: max,
        obscureText: hide,
        autocorrect: correct && !hide,
        enableSuggestions: correct && !hide,
        keyboardType: keyboard ?? (lines > 1 ? TextInputType.multiline : null),
        textCapitalization: caps,
        textInputAction: lines > 1 ? TextInputAction.newline : last || onDone != null ? TextInputAction.done : TextInputAction.next,
        autofillHints: autofill,
        inputFormatters: formatters,
        onSubmitted: onDone == null ? null : (_) => onDone!(),
        style: T.body,
        decoration: InputDecoration(hintText: hint, counterText: '', suffixIcon: trailing),
      );
}

/// Looks like an input, opens something when tapped.
class FieldButton extends StatelessWidget {
  const FieldButton(this.text, {super.key, required this.icon, required this.onTap, this.set = true});
  final String text;
  final IconData icon;
  final bool set;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Tap(
        radius: 14,
        color: context.tones.card,
        side: BorderSide(color: context.tones.line),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        onTap: onTap,
        child: Semantics(
          button: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Row(children: [
              Expanded(child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.body.copyWith(color: set ? null : context.colors.onSurfaceVariant))),
              const SizedBox(width: 8),
              Icon(icon, size: 18, color: context.colors.outline),
            ]),
          ),
        ),
      );
}

/// Picks one of many from a sheet.
class Choose<V> extends StatelessWidget {
  const Choose({super.key, required this.title, required this.options, required this.value, required this.onChanged, this.detail});
  final String title;
  final Map<V, String> options;
  final V? value;
  final String Function(V)? detail;
  final ValueChanged<V> onChanged;
  @override
  Widget build(BuildContext context) => FieldButton(options[value] ?? 'Choose', set: value != null, icon: Ic.chevronsUpDown, onTap: () async {
        FocusManager.instance.primaryFocus?.unfocus();
        final v = await sheet<(V,)>((_) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SheetTitle(title),
              Group(children: [
                for (final MapEntry(:key, value: name) in options.entries)
                  Line(name, detail: detail?.call(key), onTap: () => close((key,)), trailing: key == value ? Icon(Ic.check, size: 20, color: context.tones.accentText) : const SizedBox(width: 20)),
              ]),
            ]));
        if (v != null) onChanged(v.$1);
      });
}

/// Shows a date or a time and lets you change it.
class WhenField extends StatelessWidget {
  const WhenField({super.key, required this.value, required this.onChanged, this.time = false, this.past = false, this.hint, this.from});
  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  final bool time, past;
  final String? hint;

  /// Where the pickers start when nothing is chosen yet.
  final DateTime? from;

  Future<void> _pick(BuildContext context) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final now = clock(), v = value ?? from ?? DateTime(now.year, now.month, now.day, now.hour + 1);
    if (time) {
      final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(v));
      if (t != null) onChanged(DateTime(v.year, v.month, v.day, t.hour, t.minute));
      return;
    }
    final first = past ? now.subtract(const Duration(days: 30)) : now;
    final d = await showDatePicker(context: context, initialDate: v.isBefore(first) ? first : v, firstDate: first, lastDate: now.add(const Duration(days: 365)));
    if (d != null) onChanged(DateTime(d.year, d.month, d.day, v.hour, v.minute));
  }

  @override
  Widget build(BuildContext context) => FieldButton(
      value == null ? hint ?? (time ? 'Time' : 'Date') : time ? fmtTime(value!) : fmtDay(value!),
      set: value != null,
      icon: time ? Ic.clock : Ic.calendar,
      onTap: () => _pick(context));
}

/// A list typed one item at a time. Enter starts the next one.
class LinesField extends StatefulWidget {
  const LinesField({super.key, required this.initial, required this.onChanged, required this.hint, this.numbered = false});
  final List<String> initial;
  final ValueChanged<List<String>> onChanged;
  final String hint;
  final bool numbered;
  @override
  State<LinesField> createState() => _LinesFieldState();
}

class _LinesFieldState extends State<LinesField> {
  late final rows = [for (final s in [...widget.initial, '']) (TextEditingController(text: s), FocusNode())];

  void changed() {
    if (rows.last.$1.text.trim().isNotEmpty) setState(() => rows.add((TextEditingController(), FocusNode())));
    widget.onChanged([for (final (c, _) in rows) if (c.text.trim().isNotEmpty) c.text.trim()]);
  }

  void remove(int i) {
    final (c, f) = rows[i];
    setState(() => rows.removeAt(i));
    changed();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      c.dispose();
      f.dispose();
    });
  }

  @override
  void dispose() {
    for (final (c, f) in rows) {
      c.dispose();
      f.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedSize(
        duration: context.motion(220),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Group(children: [
          for (final (i, (c, f)) in rows.indexed)
            Padding(
              key: ObjectKey(c),
              padding: const EdgeInsets.only(left: 16),
              child: Row(children: [
                SizedBox(
                    width: 24,
                    child: widget.numbered && i < rows.length - 1
                        ? Text('${i + 1}', style: T.strong.copyWith(color: context.tones.accentText))
                        : Icon(i == rows.length - 1 ? Ic.plus : Ic.check, size: 17, color: i == rows.length - 1 ? context.colors.outline : context.tones.accentText)),
                Expanded(
                  child: TextField(
                    controller: c,
                    focusNode: f,
                    maxLength: 140,
                    style: T.body,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => changed(),
                    onEditingComplete: () => i + 1 < rows.length ? rows[i + 1].$2.requestFocus() : f.unfocus(),
                    decoration: InputDecoration(hintText: i == rows.length - 1 ? widget.hint : null, counterText: '', filled: false, contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14), enabledBorder: InputBorder.none, focusedBorder: InputBorder.none),
                  ),
                ),
                if (i < rows.length - 1)
                  IconButton(tooltip: 'Remove ${c.text}', onPressed: () => remove(i), icon: Icon(Ic.x, size: 18, color: context.colors.outline))
                else
                  const SizedBox(width: 48),
              ]),
            ),
        ]),
      );
}

// ───────── one-time codes ─────────
/// Types a dash after the fourth character, and picks the code out of a longer pasted message.
class CodeFormatter extends TextInputFormatter {
  static final _inside = RegExp(r'(?<![A-Z0-9])[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}(?![A-Z0-9])');
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue now) {
    final found = _inside.firstMatch(now.text.toUpperCase())?.group(0);
    var s = (found ?? now.text).toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    if (s.length > 8) s = s.substring(0, 8);
    if (s.length > 4) s = '${s.substring(0, 4)}-${s.substring(4)}';
    return TextEditingValue(text: s, selection: TextSelection.collapsed(offset: s.length));
  }
}

/// Shows a one-time code. Copy takes the code alone; Share sends the whole [message].
Future<void> showCode({required String title, required String code, required String note, required String message}) =>
    sheet((_) => _CodeSheet(title, '${code.substring(0, 4)}-${code.substring(4)}', note, message));

class _CodeSheet extends StatefulWidget {
  const _CodeSheet(this.title, this.code, this.note, this.message);
  final String title, code, note, message;
  @override
  State<_CodeSheet> createState() => _CodeSheetState();
}

class _CodeSheetState extends State<_CodeSheet> {
  bool copied = false;
  Timer? again;

  @override
  void dispose() {
    again?.cancel();
    super.dispose();
  }

  Future<void> copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    HapticFeedback.lightImpact();
    if (!mounted) return;
    setState(() => copied = true);
    again?.cancel();
    again = Timer(const Duration(seconds: 2), () => setState(() => copied = false));
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SheetTitle(widget.title, detail: widget.note),
        ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: CustomPaint(
            painter: SkyPainter(grade: Grade.brand, ground: night, at: .5, sag: 14, below: 12, markWidth: 44),
            child: InkWell(
              onTap: copy,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 28, 16, 74),
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(widget.code, semanticsLabel: widget.code.split('').join(' '), style: T.display.copyWith(fontSize: 40, letterSpacing: 3, color: cream))),
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        ActionButton(copied ? 'Copied' : 'Copy code', copy, icon: copied ? Ic.check : Ic.copy),
        const SizedBox(height: 10),
        ActionButton('Share as a message', () => Phone.share(widget.message.replaceAll('{code}', widget.code)), icon: Ic.share2, tonal: true),
        const SizedBox(height: 4),
        TextButton(onPressed: close, child: const Text('Done')),
      ]);
}

/// Loads something, shows it, and offers to try again when that fails. Keeps the old data on screen while reloading.
class Loaded<D> extends StatefulWidget {
  const Loaded({super.key, required this.load, required this.builder, this.waiting});
  final Future<D> Function() load;
  final Widget Function(BuildContext context, D data) builder;
  final Widget? waiting;
  @override
  State<Loaded<D>> createState() => LoadedState<D>();
}

class LoadedState<D> extends State<Loaded<D>> {
  (D,)? data;
  Object? error;
  int run = 0;

  Future<void> reload() async {
    final mine = ++run;
    try {
      final d = await widget.load();
      if (!mounted || mine != run) return;
      setState(() {
        data = (d,);
        error = null;
      });
    } catch (e) {
      if (mounted && mine == run) setState(() => error = e);
    }
  }

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: context.motion(260),
        layoutBuilder: (now, old) => Stack(alignment: Alignment.topCenter, children: [...old, ?now]),
        child: switch (data) {
          (final D d,) => KeyedSubtree(key: const ValueKey(1), child: widget.builder(context, d)),
          _ => error == null
              ? KeyedSubtree(key: const ValueKey(2), child: widget.waiting ?? const Center(child: SunLoader()))
              : Centered(friendly(error!), key: const ValueKey(3), icon: Ic.wifiOff, action: 'Try again', onAction: () {
                  setState(() => error = null);
                  reload();
                }),
        },
      );
}

/// Words with any web links in them made tappable.
class Linked extends StatefulWidget {
  const Linked(this.text, {super.key, required this.style, required this.link});
  final String text;
  final TextStyle style;
  final Color link;
  @override
  State<Linked> createState() => _LinkedState();
}

class _LinkedState extends State<Linked> {
  static final _url = RegExp(r'(?:https?://|www\.)\S+|\b[a-z0-9][a-z0-9-]*(?:\.[a-z0-9-]+)+/\S*', caseSensitive: false);
  final taps = <TapGestureRecognizer>[];

  void clear() {
    for (final t in taps) {
      t.dispose();
    }
    taps.clear();
  }

  @override
  void dispose() {
    clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    clear();
    final spans = <TextSpan>[];
    var end = 0;
    for (final m in _url.allMatches(widget.text)) {
      final link = m[0]!.replaceFirst(RegExp(r'[).,!?;:]+$'), '');
      final tap = TapGestureRecognizer()..onTap = () => openLink(link);
      taps.add(tap);
      spans
        ..add(TextSpan(text: widget.text.substring(end, m.start)))
        ..add(TextSpan(text: link, recognizer: tap, style: TextStyle(color: widget.link, decoration: TextDecoration.underline, decorationColor: widget.link)));
      end = m.start + link.length;
    }
    return Text.rich(TextSpan(children: [...spans, TextSpan(text: widget.text.substring(end))]), style: widget.style);
  }
}

Future<void> openLink(String text) async {
  final link = Uri.tryParse(text.contains('://') ? text : 'https://$text');
  if (link == null || !{'https', 'http'}.contains(link.scheme) || !await launchUrl(link, mode: LaunchMode.externalApplication)) {
    say("That link won't open.", icon: Ic.circleAlert);
  }
}

Future<void> copy(String text, String what) async {
  await Clipboard.setData(ClipboardData(text: text));
  HapticFeedback.lightImpact();
  say('$what copied', icon: Ic.copy);
}
