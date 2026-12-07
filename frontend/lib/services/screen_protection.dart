import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Blocks screenshots and screen recording while a protected screen is open.
///
/// Android: sets FLAG_SECURE on the window — screenshots are blocked,
///   screen recordings capture a black frame, and the app is hidden in Recents.
/// iOS: apps cannot block screenshots. We detect screen recording / mirroring
///   (UIScreen.isCaptured) and cover the content, and we are notified when a
///   screenshot is taken so the UI can warn the user.
///
/// No-op on web / desktop (the platform channel is simply missing there).
class ScreenProtection {
  static const MethodChannel _ch = MethodChannel('r06/secure_screen');
  static int _depth = 0;
  static bool _wired = false;

  /// True while the OS reports the screen is being recorded or mirrored (iOS).
  static final ValueNotifier<bool> recording = ValueNotifier<bool>(false);

  /// Increments every time a screenshot is taken (iOS only; cannot be blocked there).
  static final ValueNotifier<int> screenshotCount = ValueNotifier<int>(0);

  static void _wire() {
    if (_wired) return;
    _wired = true;
    _ch.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'captureChanged':
          recording.value = call.arguments == true;
          break;
        case 'screenshotTaken':
          screenshotCount.value++;
          break;
      }
      return null;
    });
  }

  /// Call when a protected screen opens. Reference-counted.
  static Future<void> enable() async {
    _wire();
    _depth++;
    if (_depth == 1) {
      try {
        await _ch.invokeMethod<void>('enable');
        final captured = await _ch.invokeMethod<bool>('isCaptured');
        recording.value = captured == true;
      } catch (_) {
        // Unsupported platform — nothing to protect.
      }
    }
  }

  /// Call when the protected screen closes.
  static Future<void> disable() async {
    if (_depth == 0) return;
    _depth--;
    if (_depth == 0) {
      try {
        await _ch.invokeMethod<void>('disable');
      } catch (_) {}
      recording.value = false;
    }
  }
}
