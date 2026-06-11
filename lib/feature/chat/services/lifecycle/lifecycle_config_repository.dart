import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'lifecycle_behavior_config.dart';

/// Lifecycle sozlamalarini SharedPreferences da saqlaydi.
class LifecycleConfigRepository {
  LifecycleConfigRepository(this._preferences);

  static const _configKey = 'lifecycle_behavior_config_v1';
  static const _foregroundNotifyMigrationKey =
      'lifecycle_notify_foreground_migrated_v2';

  final SharedPreferences _preferences;

  Future<LifecycleBehaviorConfig> load() async {
    final raw = _preferences.getString(_configKey);
    if (raw == null || raw.isEmpty) {
      return const LifecycleBehaviorConfig();
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        var config = LifecycleBehaviorConfig.fromJson(decoded);
        if (!(_preferences.getBool(_foregroundNotifyMigrationKey) ?? false)) {
          config = config.copyWith(notifyInForeground: true);
          await _preferences.setBool(_foregroundNotifyMigrationKey, true);
          await save(config);
        }
        return config;
      }
    } catch (_) {
      // Eski yoki buzilgan ma'lumot bo'lsa default qaytaramiz.
    }

    return const LifecycleBehaviorConfig();
  }

  Future<void> save(LifecycleBehaviorConfig config) async {
    await _preferences.setString(_configKey, jsonEncode(config.toJson()));
  }
}
