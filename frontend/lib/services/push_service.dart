import 'dart:async';
import 'dart:ui' show Color;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'notification_api.dart';

/// Must be a top-level function. Runs when a push arrives while the app is in
/// the background / killed. The system tray shows the notification by itself
/// (the server sends a `notification` payload), so nothing else is needed here.
@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
}

/// System (swipe-down tray) notifications.
///
///  * Firebase configured (google-services.json present)  -> real push: works
///    when the app is open, in the background AND closed.
///  * Firebase not configured / token could not be saved   -> fallback: the app
///    polls /api/notifications every 20s and shows new items in the tray while
///    the app process is alive.
class PushService {
  static final FlutterLocalNotificationsPlugin _local = FlutterLocalNotificationsPlugin();

  // Must match channelId used by the server in notify.js and the manifest.
  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'alerts',
    'Alerts',
    description: 'Attendance, leave and timetable alerts',
    importance: Importance.high,
  );

  // Status-bar icon (res/drawable-*/ic_stat_notification.png) and accent color.
  static const String _statusIcon = 'ic_stat_notification';
  static const Color _accent = Color(0xFFC99A6B);

  // User preference (App Preferences -> Push Notifications). Stored on this device.
  static const String _prefKey = 'pref_notifications';
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  static bool _firebaseOk = false;
  static bool _localReady = false;
  static bool _ready = false;
  static String? _token;
  static void Function()? _onTap;

  static StreamSubscription<RemoteMessage>? _onMessageSub;
  static StreamSubscription<RemoteMessage>? _onOpenedSub;
  static StreamSubscription<String>? _tokenSub;
  static Timer? _pollTimer;
  static final Set<String> _seen = {};

  static bool get _isMobile =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  /// Call once from main() before runApp. Never throws.
  static Future<void> bootstrap() async {
    if (!_isMobile) return;
    try {
      await Firebase.initializeApp();
      _firebaseOk = true;
      FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);
    } catch (e) {
      debugPrint('PushService: Firebase unavailable ($e) -> using in-app polling fallback');
    }
    await _initLocal();
  }

  static Future<void> _initLocal() async {
    if (_localReady) return;
    try {
      await _local.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings(_statusIcon),
          iOS: DarwinInitializationSettings(),
        ),
        onDidReceiveNotificationResponse: (_) => _onTap?.call(),
      );
      final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(_channel);
      // Android 13+: the user must allow notifications or nothing is shown.
      await android?.requestNotificationsPermission();
      _localReady = true;
    } catch (e) {
      debugPrint('PushService: local notifications init failed: $e');
    }
  }

  /// Whether the user has push notifications switched on (default: on).
  static Future<bool> isEnabled() async {
    try {
      return await _storage.read(key: _prefKey) != 'false';
    } catch (_) {
      return true;
    }
  }

  /// Called from App Preferences. Off  -> this device's token is removed from the
  /// server (so nothing is sent to it) and in-app polling stops.
  /// On -> the device registers again and notifications resume.
  static Future<void> setEnabled(bool enabled) async {
    await _storage.write(key: _prefKey, value: enabled.toString());
    if (enabled) {
      await init(onTap: _onTap);
    } else {
      await unregister();
    }
  }

  /// Call after login (PortalShell.initState). Safe to call more than once.
  static Future<void> init({void Function()? onTap}) async {
    _onTap = onTap;
    if (!_isMobile || _ready) return;
    if (!await isEnabled()) return; // user turned notifications off
    _ready = true;
    if (!_localReady) await _initLocal();

    if (_firebaseOk) {
      final ok = await _startFcm();
      if (ok) return;
    }
    await _startPolling();
  }

  // ---------------------------------------------------------------- FCM
  /// Returns true only when the device token was saved on the server.
  static Future<bool> _startFcm() async {
    try {
      final fm = FirebaseMessaging.instance;
      await fm.requestPermission(); // iOS / Android 13+ prompt
      await fm.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);

      // App is open on Android: FCM does not draw a tray notification by itself.
      _onMessageSub ??= FirebaseMessaging.onMessage.listen((m) {
        final n = m.notification;
        if (n != null && defaultTargetPlatform == TargetPlatform.android) {
          _show(n.title, n.body, id: n.hashCode);
        }
      });
      // User tapped a tray notification while the app was in the background.
      _onOpenedSub ??= FirebaseMessaging.onMessageOpenedApp.listen((_) => _onTap?.call());
      // App was launched by tapping a tray notification.
      final initial = await fm.getInitialMessage();
      if (initial != null) _onTap?.call();

      _token = await fm.getToken();
      if (_token == null) return false;
      await NotificationApi.registerToken(_token!);
      _tokenSub ??= fm.onTokenRefresh.listen((t) {
        _token = t;
        NotificationApi.registerToken(t).catchError((_) {});
      });
      return true;
    } catch (e) {
      debugPrint('PushService: FCM setup failed ($e) -> using in-app polling fallback');
      return false;
    }
  }

  // ------------------------------------------------------------ fallback
  static Future<void> _startPolling() async {
    // Seed with what is already unread so old items don't pop up as new.
    try {
      final list = await NotificationApi.getMine(limit: 50);
      for (final n in list) {
        if (n['read'] != true) _seen.add('${n['_id']}');
      }
    } catch (_) {}
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 20), (_) => _pollNew());
  }

  static Future<void> _pollNew() async {
    try {
      final list = await NotificationApi.getMine(limit: 20);
      final fresh = list.where((n) => n['read'] != true && !_seen.contains('${n['_id']}')).toList();
      for (final n in fresh) {
        _seen.add('${n['_id']}');
      }
      // oldest first, and never flood the tray
      for (final n in fresh.reversed.take(5)) {
        await _show('${n['title'] ?? 'Notification'}', '${n['message'] ?? ''}', id: '${n['_id']}'.hashCode);
      }
    } catch (_) {}
  }

  // --------------------------------------------------------------- show
  static Future<void> _show(String? title, String? body, {required int id}) async {
    if (!_localReady) return;
    try {
      await _local.show(
        id & 0x7fffffff,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            _channel.id,
            _channel.name,
            channelDescription: _channel.description,
            importance: Importance.high,
            priority: Priority.high,
            largeIcon: const DrawableResourceAndroidBitmap('ic_notif_large'), 
            icon: _statusIcon,
            color: _accent,
            styleInformation: BigTextStyleInformation(body ?? ''),
          ),
          iOS: const DarwinNotificationDetails(),
        ),
      );
    } catch (e) {
      debugPrint('PushService: show failed: $e');
    }
  }

  /// Call on logout BEFORE clearing the auth token.
  static Future<void> unregister() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    _seen.clear();
    // Stop listeners so a refreshed token can't silently re-register this device.
    await _tokenSub?.cancel();
    _tokenSub = null;
    await _onMessageSub?.cancel();
    _onMessageSub = null;
    await _onOpenedSub?.cancel();
    _onOpenedSub = null;
    try {
      if (_firebaseOk && _token != null) {
        await NotificationApi.unregisterToken(_token!);
        await FirebaseMessaging.instance.deleteToken();
      }
    } catch (_) {}
    _token = null;
    _ready = false;
  }
}