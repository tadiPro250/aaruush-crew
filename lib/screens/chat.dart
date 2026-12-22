import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../brand.dart';
import '../icons.dart';
import '../models.dart';
import '../session.dart';
import '../theme.dart';
import '../ui.dart';

/// Written here but not yet seen coming back from the server.
class _Sending {
  _Sending(this.body);
  final String body;
  final at = DateTime.now();
  String? id;
  bool failed = false;
}

class ChatView extends StatefulWidget {
  const ChatView(this.teamId, this.leads, {super.key});
  final String teamId;
  final bool leads;
  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> with AutomaticKeepAliveClientMixin {
  final input = TextEditingController();
  final sending = <_Sending>[];
  List<Message>? messages;
  bool offline = false;
  StreamSubscription? sub;
  Timer? retry;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    listen();
  }

  void listen() {
    sub?.cancel();
    sub = session.chat(widget.teamId).listen((all) {
      if (!mounted) return;
      final ids = {for (final m in all) m.id};
      setState(() {
        messages = all;
        offline = false;
        sending.removeWhere((s) => ids.contains(s.id));
      });
      session.markRead(widget.teamId).catchError((_) {});
    }, onError: (_) {
      if (!mounted) return;
      setState(() => offline = true);
      retry?.cancel();
      retry = Timer(const Duration(seconds: 5), listen);
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    retry?.cancel();
    input.dispose();
    super.dispose();
  }

  Future<void> send([_Sending? again]) async {
    final s = again ?? _Sending(input.text.trim());
    if (s.body.isEmpty) return;
    HapticFeedback.lightImpact();
    setState(() {
      if (again == null) {
        sending.insert(0, s);
        input.clear();
      }
      s.failed = false;
    });
    try {
      s.id = await session.send(widget.teamId, s.body);
      if (mounted && (messages?.any((m) => m.id == s.id) ?? false)) setState(() => sending.remove(s));
    } catch (e) {
      if (mounted) setState(() => s.failed = true);
    }
  }

  void unsent(_Sending s) {
    HapticFeedback.mediumImpact();
    actions('Not sent', detail: s.body, [
      Line('Copy text', icon: Ic.copy, onTap: () {
        close();
        copy(s.body, 'Message');
      }),
      Line('Remove', icon: Ic.trash2, color: context.tones.bad, onTap: () {
        close();
        setState(() => sending.remove(s));
      }),
    ]);
  }

  void menu(Message m) {
    HapticFeedback.mediumImpact();
    actions(m.sender, detail: m.body.length > 120 ? '${m.body.substring(0, 120)}…' : m.body, [
      Line('Copy text', icon: Ic.copy, onTap: () {
        close();
        copy(m.body, 'Message');
      }),
      if (m.senderId == session.me || widget.leads)
        Line('Delete for everyone', icon: Ic.trash2, color: context.tones.bad, onTap: () async {
          close();
          if (await confirm('Delete this message for everyone?', 'Delete message') && await attempt(refresh: false, () => session.unsend(m.id)) && mounted) {
            setState(() => messages?.removeWhere((x) => x.id == m.id));
          }
        }),
    ]);
  }

  Widget _bubble(String body, DateTime at, {required bool mine, required bool first, required bool last, _Sending? s}) {
    final c = context.colors, fg = mine ? night : c.onSurface;
    const r = Radius.circular(20), tight = Radius.circular(6);
    return AnimatedOpacity(
      duration: context.motion(200),
      opacity: s != null && !s.failed ? .6 : 1,
      child: Container(
        constraints: BoxConstraints(maxWidth: (MediaQuery.sizeOf(context).width * .76).clamp(0, 480)),
        padding: const EdgeInsets.fromLTRB(14, 9, 14, 8),
        decoration: BoxDecoration(
          color: mine ? orange : context.tones.card,
          borderRadius: BorderRadius.only(topLeft: mine || first ? r : tight, bottomLeft: mine || last ? r : tight, topRight: !mine || first ? r : tight, bottomRight: !mine || last ? r : tight),
        ),
        child: Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.end, spacing: 10, children: [
          Linked(body, style: T.body.copyWith(color: fg, height: 1.38), link: mine ? night : context.tones.accentText),
          Text(s == null ? fmtTime(at) : s.failed ? 'Not sent. Tap to try again' : 'Sending', style: T.tiny.copyWith(fontWeight: FontWeight.w500, height: 1.7, color: fg.withValues(alpha: mine ? .78 : .62))),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final list = messages, side = Body.side(context) - 6;
    return Column(children: [
      AnimatedSize(
        duration: context.motion(220),
        child: offline
            ? Container(width: double.infinity, color: context.tones.card, padding: const EdgeInsets.all(8), child: const Muted('Reconnecting', align: TextAlign.center))
            : const SizedBox(width: double.infinity),
      ),
      Expanded(
        child: list == null
            ? const Center(child: SunLoader())
            : list.isEmpty && sending.isEmpty
                ? const Centered('No messages yet. Say hello to the team.', icon: Ic.messageCircle)
                : ListView.builder(
                    reverse: true,
                    padding: EdgeInsets.fromLTRB(side, 16, side, 10),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: sending.length + list.length,
                    itemBuilder: (_, n) {
                      if (n < sending.length) {
                        final s = sending[n];
                        return _Arrive(
                          key: ObjectKey(s),
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: GestureDetector(
                                  onTap: s.failed ? () => send(s) : null, onLongPress: s.failed ? () => unsent(s) : null, child: _bubble(s.body, s.at, mine: true, first: true, last: true, s: s)),
                            ),
                          ),
                        );
                      }
                      final i = n - sending.length, m = list[i];
                      final older = i + 1 < list.length ? list[i + 1] : null, newer = i > 0 ? list[i - 1] : null;
                      bool together(Message? a, Message? b) =>
                          a != null && b != null && a.senderId == b.senderId && sameDay(a.at, b.at) && a.at.difference(b.at).inMinutes.abs() < 10;
                      final mine = m.senderId == session.me, first = !together(m, older), last = !together(m, newer);
                      return Column(key: ValueKey(m.id), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (older == null || !sameDay(older.at, m.at))
                          Padding(padding: const EdgeInsets.only(top: 18, bottom: 6), child: Muted(fmtDay(m.at), style: T.tiny, align: TextAlign.center)),
                        Padding(
                          padding: EdgeInsets.only(top: first ? 12 : 3),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start, children: [
                            if (!mine) SizedBox(width: 38, child: last ? Align(alignment: Alignment.centerLeft, child: Avatar(m.sender, size: 30)) : null),
                            Flexible(
                              child: Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
                                if (first && !mine) Padding(padding: const EdgeInsets.only(left: 4, bottom: 4), child: Text(m.sender, style: T.tiny.copyWith(fontWeight: FontWeight.w700))),
                                GestureDetector(onLongPress: () => menu(m), child: _bubble(m.body, m.at, mine: mine, first: first, last: last)),
                              ]),
                            ),
                          ]),
                        ),
                      ]);
                    }),
      ),
      DecoratedBox(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: context.tones.line))),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.only(bottom: 8),
          child: Padding(
            padding: EdgeInsets.fromLTRB(side, 8, side, 0),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: TextField(
                  controller: input,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: 2000,
                  style: T.body,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                      hintText: 'Message',
                      counterText: '',
                      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none)),
                ),
              ),
              const SizedBox(width: 8),
              ListenableBuilder(
                listenable: input,
                builder: (context, _) {
                  final some = input.text.trim().isNotEmpty;
                  return AnimatedScale(
                    scale: some ? 1 : .86,
                    duration: context.motion(220),
                    curve: Curves.easeOutBack,
                    child: IconButton.filled(
                        tooltip: 'Send',
                        onPressed: some ? send : null,
                        style: IconButton.styleFrom(
                            backgroundColor: orange, foregroundColor: night, disabledBackgroundColor: context.tones.card, fixedSize: const Size.square(48)),
                        icon: const Icon(Ic.arrowUp, size: 22)),
                  );
                },
              ),
            ]),
          ),
        ),
      ),
    ]);
  }
}

/// A message rising into place as it is sent.
class _Arrive extends StatelessWidget {
  const _Arrive({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
        tween: Tween(begin: 0.0, end: 1.0),
        duration: context.motion(260),
        curve: Curves.easeOutCubic,
        child: child,
        builder: (context, t, child) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 18 * (1 - t)), child: child)),
      );
}
