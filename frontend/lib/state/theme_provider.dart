import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../theme/app_theme.dart';

class ThemeProvider extends ChangeNotifier {
  static const _storage = FlutterSecureStorage();
  static const _darkModeKey = 'pref_dark_mode';

  bool _isDarkMode = false;

  bool get isDarkMode => _isDarkMode;

  ThemeProvider({bool initialDark = false}) {
    _isDarkMode = initialDark;
    AppTheme.isDark = initialDark;
    _loadThemePreference();
  }

  /// Read the saved choice before runApp so the very first frame already uses the right colors.
  static Future<bool> readSaved() async {
    try {
      return (await _storage.read(key: _darkModeKey)) == 'true';
    } catch (_) {
      return false;
    }
  }

  // Colors resolved through AppTheme.adapt() are baked in when a widget builds, so after a
  // change every widget (including screens lower in the navigation stack) must rebuild.
  void _repaintEverything() {
    AppTheme.isDark = _isDarkMode;
    notifyListeners();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        WidgetsBinding.instance.reassembleApplication();
      } catch (_) {}
    });
  }

  Future<void> _loadThemePreference() async {
    final darkMode = await _storage.read(key: _darkModeKey);
    final saved = darkMode == 'true';
    if (saved == _isDarkMode) return;
    _isDarkMode = saved;
    _repaintEverything();
  }

  Future<void> toggleTheme(bool isDark) async {
    _isDarkMode = isDark;
    await _storage.write(key: _darkModeKey, value: isDark.toString());
    _repaintEverything();
  }
}