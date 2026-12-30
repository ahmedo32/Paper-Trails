import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The alerts the app can send, each with its own switch in Settings.
enum NotificationKind {
  ocrComplete('notify_ocr_complete', 'OCR complete'),
  export('notify_export', 'Export ready');

  const NotificationKind(this.prefKey, this.title);

  final String prefKey;
  final String title;
}

class NotificationService {
  static final _plugin = FlutterLocalNotificationsPlugin();

  /// Call this once in main()
  static Future<void> init() async {
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings();
    await _plugin.initialize(const InitializationSettings(
      android: android,
      iOS: ios,
    ));
  }

  /// Asks the OS to allow notifications, if it hasn't already.
  /// Returns false if they are blocked.
  static Future<bool> requestPermission() async {
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) return await android.requestPermission() ?? false;
      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) {
        return await ios.requestPermissions(alert: true, sound: true) ?? false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Sends a notification if the user's settings allow this [kind].
  /// Never throws, so it can't break the scan or export that triggered it.
  static Future<void> notify(NotificationKind kind, String body) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool('notifications_enabled') ?? true) ||
          !(prefs.getBool(kind.prefKey) ?? true)) {
        return;
      }
      if (!await requestPermission()) return;

      final sound = prefs.getBool('notification_sound') ?? true;
      final vibrate = prefs.getBool('notification_vibrate') ?? true;
      await _plugin.show(
        kind.index,
        kind.title,
        body,
        NotificationDetails(
          // Android 8+ fixes sound and vibration when a channel is created,
          // so every combination needs its own channel.
          android: AndroidNotificationDetails(
            'alerts_sound_${sound}_vibrate_$vibrate',
            'Alerts (sound ${sound ? 'on' : 'off'}, '
                'vibration ${vibrate ? 'on' : 'off'})',
            channelDescription: 'OCR and export alerts',
            importance: Importance.max,
            priority: Priority.high,
            playSound: sound,
            enableVibration: vibrate,
          ),
          iOS: DarwinNotificationDetails(presentSound: sound),
        ),
      );
    } catch (_) {}
  }
}
