import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Session;

import 'config.dart';
import 'screens/login.dart';
import 'screens/shell.dart';
import 'session.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (supabaseUrl.isEmpty || supabaseKey.isEmpty) {
    runApp(const MaterialApp(home: Scaffold(body: Center(child: Text('Build with --dart-define-from-file=env/local.json')))));
    return;
  }
  await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
  Get.put(Session(), permanent: true);
  runApp(const CrewApp());
}

class CrewApp extends StatelessWidget {
  const CrewApp({super.key});
  @override
  Widget build(BuildContext context) => GetMaterialApp(
        title: 'Aaruush Crew',
        debugShowCheckedModeBanner: false,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        home: const Gate(),
      );
}

/// Shows sign-in or the app, following the auth state.
class Gate extends StatefulWidget {
  const Gate({super.key});
  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> with WidgetsBindingObserver {
  String? user;
  late final _sub = db.auth.onAuthStateChange.listen((_) => _sync(), onError: (_) => _sync());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sub;
    _sync();
  }

  Future<void> _sync() async {
    final now = db.auth.currentUser?.id;
    if (now == user) return;
    final had = user != null;
    setState(() => user = now);
    if (had) {
      Get.until((r) => r.isFirst);
      await session.stop();
    }
    if (now != null) await session.start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // Live updates stop while the phone sleeps, so catch up on return.
    if (s == AppLifecycleState.resumed && user != null) session.refreshAll().catchError((_) {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => user == null ? const LoginScreen() : const Shell();
}
