import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final themePreferencesProvider = Provider<SharedPreferences?>((ref) => null);

final themeModeProvider = StateNotifierProvider<ThemeModeController, ThemeMode>(
  (ref) => ThemeModeController(ref.watch(themePreferencesProvider)),
);

class ThemeModeController extends StateNotifier<ThemeMode> {
  ThemeModeController(this._preferences) : super(_read(_preferences));

  static const preferenceKey = 'quan_li_nha_tro.workspace_theme';
  final SharedPreferences? _preferences;
  Future<void> _pendingWrite = Future.value();

  static ThemeMode _read(SharedPreferences? preferences) {
    final saved = preferences?.get(preferenceKey);
    return ThemeMode.values.firstWhere(
      (mode) => mode.name == saved,
      orElse: () => ThemeMode.dark,
    );
  }

  Future<bool> setMode(ThemeMode mode) {
    state = mode;
    // Serialize writes so rapid toggles also restore the final choice on reload.
    final write = _pendingWrite.then((_) async {
      try {
        return await _preferences?.setString(preferenceKey, mode.name) ?? false;
      } catch (_) {
        return false;
      }
    });
    _pendingWrite = write.then((_) {});
    return write;
  }
}
