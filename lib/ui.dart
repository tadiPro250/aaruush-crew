import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import 'models.dart';
import 'session.dart';
import 'theme.dart';

void say(String text) => ScaffoldMessenger.of(Get.context!)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Runs a write, refreshes, and reports failure. Returns true when it worked.
Future<bool> attempt(Future<void> Function() action, {String? done, bool refresh = true}) async {
  try {
    await action();
  } catch (e) {
    say(friendly(e));
    return false;
  }
  if (refresh) await session.refreshAll().catchError((_) {});
  if (done != null) say(done);
  return true;
}

/// Filled button that shows progress and ignores repeat taps while its action runs.
class ActionButton extends StatefulWidget {
  const ActionButton(this.label, this.onPressed, {super.key, this.tonal = false});
  final String label;
  final Future<void> Function()? onPressed;
  final bool tonal;
  @override
  State<ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<ActionButton> {
  bool busy = false;
  @override
  Widget build(BuildContext context) {
    final press = widget.onPressed == null || busy
        ? null
        : () async {
            setState(() => busy = true);
            try {
              await widget.onPressed!();
            } finally {
              if (mounted) setState(() => busy = false);
            }
          };
    final child = busy
        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
        : Text(widget.label, textAlign: TextAlign.center);
    return widget.tonal ? FilledButton.tonal(onPressed: press, child: child) : FilledButton(onPressed: press, child: child);
  }
}

/// Scrolling page body: pull to refresh, readable width on tablets.
class Page extends StatelessWidget {
  const Page({super.key, required this.children, this.refresh = true});
  final List<Widget> children;
  final bool refresh;
  @override
  Widget build(BuildContext context) {
    final side = ((MediaQuery.sizeOf(context).width - 680) / 2).clamp(20.0, double.infinity);
    final list = ListView(
      padding: EdgeInsets.fromLTRB(side, 8, side, 96),
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: children,
    );
    return refresh ? RefreshIndicator(onRefresh: () => attempt(session.refreshAll, refresh: false), child: list) : list;
  }
}

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 8),
        child: Row(children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
          ?trailing,
        ]),
      );
}

class Muted extends StatelessWidget {
  const Muted(this.text, {super.key, this.size = 13.5, this.lines});
  final String text;
  final double size;
  final int? lines;
  @override
  Widget build(BuildContext context) => Text(text,
      maxLines: lines,
      overflow: lines == null ? null : TextOverflow.ellipsis,
      style: TextStyle(fontSize: size, height: 1.4, fontWeight: FontWeight.w500, color: Theme.of(context).colorScheme.onSurfaceVariant));
}

class Empty extends StatelessWidget {
  const Empty(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Muted(text, size: 14.5));
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.onTap, this.color});
  final Widget child;
  final VoidCallback? onTap;
  final Color? color;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: color ?? Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: onTap, child: Padding(padding: const EdgeInsets.all(16), child: child)),
        ),
      );
}

class Labelled extends StatelessWidget {
  const Labelled(this.label, this.child, {super.key});
  final String label;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
          const SizedBox(height: 6),
          child,
        ]),
      );
}

/// Tappable field showing a date, a time, or both.
class WhenField extends StatelessWidget {
  const WhenField({super.key, required this.value, required this.onChanged, this.date = true, this.time = true, this.past = false, this.hint = 'Choose'});
  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  final bool date, time, past;
  final String hint;

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    var v = value ?? DateTime(now.year, now.month, now.day, now.hour + 1);
    if (date) {
      final first = past ? now.subtract(const Duration(days: 30)) : now;
      final d = await showDatePicker(
          context: context, initialDate: v.isBefore(first) ? first : v, firstDate: first, lastDate: now.add(const Duration(days: 365)));
      if (d == null || !context.mounted) return;
      v = DateTime(d.year, d.month, d.day, v.hour, v.minute);
    }
    if (time) {
      final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(v));
      if (t == null) return;
      v = DateTime(v.year, v.month, v.day, t.hour, t.minute);
    }
    onChanged(v);
  }

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _pick(context),
        child: InputDecorator(
          decoration: InputDecoration(suffixIcon: Icon(date ? Icons.calendar_today_outlined : Icons.schedule, size: 20)),
          child: Text(value == null ? hint : date && time ? fmtWhen(value!) : date ? fmtDay(value!) : fmtTime(value!)),
        ),
      );
}

/// Shows a one-time code with a copy button.
Future<void> showCode(String title, String who, String code, String howTo) => Get.dialog(AlertDialog(
      title: Text(title),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        SelectableText('${code.substring(0, 4)}-${code.substring(4)}',
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: 2)),
        const SizedBox(height: 12),
        Text(howTo),
      ]),
      actions: [
        TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: 'Aaruush Crew code for $who: ${code.substring(0, 4)}-${code.substring(4)}\n$howTo'));
              say('Copied');
            },
            child: const Text('Copy')),
        TextButton(onPressed: Get.back, child: const Text('Done')),
      ],
    ));

Future<bool> confirm(String title, String yes) async =>
    await Get.dialog<bool>(AlertDialog(title: Text(title), actions: [
      TextButton(onPressed: () => Get.back(result: false), child: const Text('Keep')),
      TextButton(onPressed: () => Get.back(result: true), child: Text(yes)),
    ])) ??
    false;

class CountBadge extends StatelessWidget {
  const CountBadge(this.n, {super.key});
  final int n;
  @override
  Widget build(BuildContext context) => n == 0
      ? const SizedBox.shrink()
      : Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: orange, borderRadius: BorderRadius.circular(20)),
          child: Text(n > 99 ? '99+' : '$n', style: const TextStyle(color: ink, fontWeight: FontWeight.w700, fontSize: 12)),
        );
}
