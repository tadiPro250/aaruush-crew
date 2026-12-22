import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../brand.dart';
import '../icons.dart';
import '../session.dart';
import '../theme.dart';
import '../ui.dart';

enum _Mode { signIn, join, reset }

/// Sign-in under a dawn sky. The sun rises once, as the screen opens.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with SingleTickerProviderStateMixin {
  late final dawn = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900));
  final email = TextEditingController(), password = TextEditingController(), code = TextEditingController();
  var mode = _Mode.signIn;
  var hide = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (dawn.isDismissed) MediaQuery.disableAnimationsOf(context) ? dawn.value = 1 : dawn.forward();
  }

  @override
  void dispose() {
    dawn.dispose();
    for (final c in [email, password, code]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    final e = email.text.trim(), p = password.text, c = code.text.trim();
    if (e.isEmpty || p.isEmpty || (mode != _Mode.signIn && c.isEmpty)) return say('Fill in every field.', icon: Ic.circleAlert);
    if (mode != _Mode.signIn && c.length < 9) return say('The code has 8 letters and numbers.', icon: Ic.circleAlert);
    if (mode != _Mode.signIn && p.length < 8) return say('Use at least 8 characters for your password.', icon: Ic.circleAlert);
    await attempt(refresh: false, () async {
      switch (mode) {
        case _Mode.signIn:
          await session.signIn(e, p);
        case _Mode.join:
          if (!await session.join(e, p, c)) say('Check your email to confirm your login, then sign in.', icon: Ic.mail);
        case _Mode.reset:
          await session.resetPassword(e, p, c);
      }
    });
  }

  void go(_Mode m) => setState(() => mode = m);

  @override
  Widget build(BuildContext context) {
    final (title, button, help) = switch (mode) {
      _Mode.signIn => ('Sign in', 'Sign in', 'Your meetings, tasks, passes and team, in one place.'),
      _Mode.join => ('Join your team', 'Create my login', 'Your head or organiser gives you a code when they add you.'),
      _Mode.reset => ('Reset your password', 'Save new password', 'Ask your head or organiser for a reset code. It lasts one day.'),
    };
    final size = MediaQuery.sizeOf(context), typing = MediaQuery.viewInsetsOf(context).bottom > 0, safe = MediaQuery.paddingOf(context).top;
    final side = ((size.width - 440) / 2).clamp(24.0, double.infinity);
    return Scaffold(
      body: AnnotatedRegion(
        value: SystemUiOverlayStyle.light,
        child: Column(children: [
          AnimatedContainer(
            duration: context.motion(360),
            curve: Curves.easeOutCubic,
            height: safe + (typing ? 104 : (size.height * .4).roundToDouble()),
            width: double.infinity,
            child: AnimatedBuilder(
              animation: dawn,
              builder: (context, _) {
                final up = Curves.easeOutCubic.transform((dawn.value / .85).clamp(0, 1)), words = Curves.easeOut.transform(((dawn.value - .55) / .45).clamp(0, 1));
                return CustomPaint(
                  painter: SkyPainter(
                      grade: Grade.brand, ground: context.colors.surface, at: .5, rise: up, sag: typing ? 14 : 34, below: typing ? 0 : 4, markWidth: typing ? 74 : 164),
                  child: typing
                      ? null
                      : Align(
                          alignment: const Alignment(0, -.42),
                          child: Opacity(
                            opacity: words,
                            child: Padding(
                              padding: EdgeInsets.only(top: safe),
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                const Wordmark(height: 25),
                                const SizedBox(height: 10),
                                Text('Crew', style: T.body.copyWith(color: cream.withValues(alpha: .9), letterSpacing: .2)),
                              ]),
                            ),
                          ),
                        ),
                );
              },
            ),
          ),
          Expanded(
            child: AutofillGroup(
              child: ListView(padding: EdgeInsets.fromLTRB(side, 14, side, 16), children: [
                AnimatedSwitcher(
                  duration: context.motion(260),
                  layoutBuilder: (now, old) => Stack(children: [...old, ?now]),
                  child: Column(key: ValueKey(mode), crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Semantics(header: true, child: Text(title, style: T.title)),
                    const SizedBox(height: 6),
                    Muted(help, style: T.body),
                  ]),
                ),
                Labelled('Email',
                    Input(email, keyboard: TextInputType.emailAddress, correct: false, autofill: const [AutofillHints.username, AutofillHints.email])),
                AnimatedSize(
                  duration: context.motion(280),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: mode == _Mode.signIn
                      ? const SizedBox(width: double.infinity)
                      : Labelled(mode == _Mode.join ? 'Join code' : 'Reset code',
                          Input(code, hint: 'ABCD-EFGH', caps: TextCapitalization.characters, correct: false, formatters: [CodeFormatter()])),
                ),
                Labelled(
                    mode == _Mode.signIn ? 'Password' : 'Choose a password',
                    Input(password,
                        hide: hide,
                        onDone: submit,
                        autofill: [mode == _Mode.signIn ? AutofillHints.password : AutofillHints.newPassword],
                        trailing: IconButton(
                            tooltip: hide ? 'Show password' : 'Hide password',
                            onPressed: () => setState(() => hide = !hide),
                            icon: Icon(hide ? Ic.eye : Ic.eyeOff, size: 20, color: context.colors.outline)))),
                const SizedBox(height: 26),
                ActionButton(button, submit),
                const SizedBox(height: 10),
                if (mode == _Mode.signIn)
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    TextButton(onPressed: () => go(_Mode.join), child: const Text('I have a join code')),
                    TextButton(onPressed: () => go(_Mode.reset), child: const Text('Forgot password')),
                  ])
                else
                  TextButton(onPressed: () => go(_Mode.signIn), child: const Text('Back to sign in')),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
