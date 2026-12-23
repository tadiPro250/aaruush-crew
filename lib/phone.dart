import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'config.dart';
import 'models.dart';

/// Talks to the phone itself: meeting countdowns in the notification shade, tapped notifications, sharing.
/// Android side: android/app/src/main/kotlin/…/Countdown.kt. iPhone side: ios/Runner/Phone.swift.
abstract final class Phone {
  static const _channel = MethodChannel('crew/phone');

  static Future<R?> _call<R>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<R>(method, args);
    } on MissingPluginException {
      return null; // tests and desktop
    } on PlatformException {
      return null; // the phone said no; nothing in the app depends on it
    }
  }

  /// Android keeps a live countdown in its notifications. An iPhone gives a reminder instead. See README.
  static bool get countsDown => defaultTargetPlatform != TargetPlatform.iOS;

  static Future<String?> version() => _call('version');
  static Future<void> share(String text) => _call('share', text);

  /// 'granted', 'ask' (never decided) or 'denied'.
  static Future<String> permission() async => await _call<String>('permission') ?? 'granted';
  static Future<String> askPermission() async => await _call<String>('askPermission') ?? 'granted';
  static Future<void> openSettings() => _call('openSettings');

  /// Hands over what is coming up. The phone then counts down on its own, even with the app closed,
  /// and uses [token] to check for new meetings in the background.
  static Future<void> sync({
    required List<Meeting> meetings,
    required String Function(Meeting) teamName,
    required List<String> Function(Meeting) toBring,
    required int lead,
    required int lastNote,
    required int unread,
    String? token,
  }) =>
      _call('sync', jsonEncode({
        'lead': lead,
        'lastNote': lastNote,
        'unread': unread,
        'token': token,
        'url': supabaseUrl,
        'key': supabaseKey,
        'meetings': [
          for (final m in meetings)
            {
              'id': m.id,
              'title': m.title,
              'team': teamName(m),
              'where': m.where,
              'link': m.link?.toString(),
              'starts': m.starts.millisecondsSinceEpoch,
              'ends': m.ends.millisecondsSinceEpoch,
              'bring': toBring(m),
            },
        ],
      }));

  /// Check for news right now, for when the app is running but not on screen.
  static Future<void> pull() => _call('pull');

  /// Signed out: stop every reminder and forget the token.
  static Future<void> clear() => _call('clear');

  /// Calls [open] for each notification the person taps, including the one that launched the app.
  static Future<void> onTap(void Function(String kind, String ref) open) async {
    void handle(dynamic a) {
      if (a is Map && a['kind'] is String && a['ref'] is String) open(a['kind'], a['ref']);
    }

    _channel.setMethodCallHandler((c) async {
      if (c.method == 'tapped') handle(c.arguments);
    });
    handle(await _call<Object>('launchedBy'));
  }
}
