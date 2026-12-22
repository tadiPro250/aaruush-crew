import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart' show Get, Inst, Obx;
import 'package:supabase_flutter/supabase_flutter.dart' hide Session;

import 'config.dart';
import 'phone.dart';
import 'screens/login.dart';
import 'screens/notes.dart';
import 'screens/shell.dart';
import 'session.dart';
import 'theme.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  if (supabaseUrl.isEmpty || supabaseKey.isEmpty) {
    runApp(const MaterialApp(home: Scaffold(body: Center(child: Text('Build with --dart-define-from-file=env/local.json')))));
    return;
  }
  await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
  await Get.put(Session(), permanent: true).loadLook();
  runApp(const CrewApp(home: Gate()));
}

class CrewApp extends StatelessWidget {
  const CrewApp({super.key, required this.home});
  final Widget home;
  @override
  Widget build(BuildContext context) => Obx(() => MaterialApp(
        title: 'Aaruush Crew',
        navigatorKey: navigator,
        debugShowCheckedModeBanner: false,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        themeMode: session.look.value,
        builder: (context, child) => AnnotatedRegion(value: bars(context), child: child!),
        home: home,
      ));
}

/// Shows sign-in or the app, following the auth state.
class Gate extends StatefulWidget {
  const Gate({super.key});
  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> with WidgetsBindingObserver {
  final auth = Supabase.instance.client.auth;
  String? user;
  late final _sub = auth.onAuthStateChange.listen((_) => _sync(), onError: (_) => _sync());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    session.onNews = (n) => say(n.title, detail: n.body, icon: noteIcons[n.kind], onAction: () => openRef(n.kind, n.refId));
    _sub;
    if (auth.currentUser == null) Phone.clear(); // signed out while the app was closed
    _sync();
    Phone.onTap(_tapped);
  }

  /// A notification was tapped. If the app is still opening, wait for its data first.
  Future<void> _tapped(String kind, String ref) async {
    for (var i = 0; i < 100 && user != null && !session.ready.value; i++) {
      await Future.delayed(const Duration(milliseconds: 100));
    }
    if (user != null && session.ready.value) await openRef(kind, ref);
  }

  Future<void> _sync() async {
    final now = auth.currentUser?.id;
    if (now == user) return;
    final had = user != null;
    setState(() => user = now);
    if (had) {
      navigator.currentState?.popUntil((r) => r.isFirst);
      await session.stop();
    }
    if (now != null) {
      await session.start();
      await session.checkAccess();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed || user == null) return;
    // Live updates stop while the phone sleeps, so catch up on return.
    session.refreshAll().catchError((_) {});
    session.checkAccess();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      AnimatedSwitcher(duration: context.motion(500), child: user == null ? const LoginScreen() : const Shell());
}
