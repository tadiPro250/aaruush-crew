import 'package:flutter/material.dart';

import '../session.dart';
import '../theme.dart';
import '../ui.dart';

enum _Mode { signIn, join, reset }

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final email = TextEditingController(), password = TextEditingController(), code = TextEditingController();
  var mode = _Mode.signIn;
  var hide = true;

  @override
  void dispose() {
    for (final c in [email, password, code]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    final e = email.text.trim(), p = password.text;
    if (e.isEmpty || p.isEmpty || (mode != _Mode.signIn && code.text.trim().isEmpty)) return say('Fill in every field.');
    if (mode != _Mode.signIn && p.length < 8) return say('Use at least 8 characters for your password.');
    await attempt(refresh: false, () async {
      switch (mode) {
        case _Mode.signIn:
          break;
        case _Mode.join:
          final r = await db.auth.signUp(email: e, password: p, data: {'code': code.text});
          // Only happens if the server is set to confirm emails, which this app does not need. See README.
          if (r.session == null) say('Check your email to confirm your login, then sign in.');
          return;
        case _Mode.reset:
          await db.rpc('redeem_reset', params: {'p_email': e, 'p_code': code.text, 'p_password': p});
      }
      await db.auth.signInWithPassword(email: e, password: p);
    });
  }

  @override
  Widget build(BuildContext context) {
    final (title, action, help) = switch (mode) {
      _Mode.signIn => ('Sign in', 'Sign in', null),
      _Mode.join => ('Join your team', 'Create my login', 'Your head or organiser gives you a code when they add you.'),
      _Mode.reset => ('Reset password', 'Save new password', 'Ask your head or organiser for a reset code. It lasts one day.'),
    };
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: AutofillGroup(
              child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(24), children: [
                const Text('AARUUSH', style: TextStyle(fontSize: 44, height: 1, fontWeight: FontWeight.w900, letterSpacing: -1)),
                const Text('CREW', style: TextStyle(fontSize: 44, height: 1.05, fontWeight: FontWeight.w900, letterSpacing: -1, color: orange)),
                const SizedBox(height: 40),
                Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                if (help != null) Padding(padding: const EdgeInsets.only(top: 6), child: Muted(help)),
                Labelled('Email', TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.email])),
                if (mode != _Mode.signIn)
                  Labelled(mode == _Mode.join ? 'Join code' : 'Reset code', TextField(
                      controller: code,
                      textCapitalization: TextCapitalization.characters,
                      autocorrect: false,
                      textInputAction: TextInputAction.next)),
                Labelled(mode == _Mode.signIn ? 'Password' : 'Choose a password', TextField(
                    controller: password,
                    obscureText: hide,
                    onSubmitted: (_) => submit(),
                    autofillHints: [mode == _Mode.signIn ? AutofillHints.password : AutofillHints.newPassword],
                    decoration: InputDecoration(
                        suffixIcon: IconButton(
                            tooltip: hide ? 'Show password' : 'Hide password',
                            onPressed: () => setState(() => hide = !hide),
                            icon: Icon(hide ? Icons.visibility_outlined : Icons.visibility_off_outlined))))),
                const SizedBox(height: 24),
                ActionButton(action, submit),
                const SizedBox(height: 12),
                if (mode == _Mode.signIn) ...[
                  TextButton(onPressed: () => setState(() => mode = _Mode.join), child: const Text('I have a join code')),
                  TextButton(onPressed: () => setState(() => mode = _Mode.reset), child: const Text('Forgot password')),
                ] else
                  TextButton(onPressed: () => setState(() => mode = _Mode.signIn), child: const Text('Back to sign in')),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
