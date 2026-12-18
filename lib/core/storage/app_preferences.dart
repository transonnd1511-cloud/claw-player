import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Lightweight file-backed preferences store for small app-level selections
/// such as the last active plugin ID and feature toggles.
class AppPreferences {
  AppPreferences({Future<Directory> Function()? directoryProvider})
      : _customDirectoryProvider = directoryProvider;

  static const String _activePluginFileName = 'claw_active_plugin.txt';
  static const String _settingsFileName = 'claw_settings.json';
  static const String keyShowExtendedSources = 'show_extended_sources';
  static const String keyDebugMode = 'debug_mode';
  static const String keyPlayerControlsAlignment = 'player_controls_alignment';
  static const String keySearchHistory = 'search_history';
  static const String keyReaderKeepScreenOn = 'reader_keep_screen_on';
  static const String keyReaderVolumeKeys = 'reader_volume_keys';
  static const String keyPlayerBackgroundAudio = 'player_background_audio';
  static const String keyGoogleDriveAutoSync = 'google_drive_auto_sync';
  static const String keyGoogleDriveLastSyncAt = 'google_drive_last_sync_at';
  static const String keyGoogleDeviceRefreshToken =
      'google_device_refresh_token';
  static const String keyGoogleDeviceUserEmail = 'google_device_user_email';
  static const String keyGoogleDeviceClientId = 'google_device_client_id';
  static const String keyGoogleDeviceClientSecret =
      'google_device_client_secret';

  final Future<Directory> Function()? _customDirectoryProvider;

  Future<File?> _resolveFile(String fileName) async {
    try {
      if (_customDirectoryProvider == null &&
          Platform.environment['FLUTTER_TEST'] == 'true') {
        return null;
      }
      final dir = await (_customDirectoryProvider?.call() ??
          getApplicationDocumentsDirectory());
      return File(p.join(dir.path, fileName));
    } catch (_) {
      return null;
    }
  }

  /// Reads the last selected active plugin ID, or `null` if none was saved.
  Future<String?> readActivePluginId() async {
    try {
      final file = await _resolveFile(_activePluginFileName);
      if (file == null || !await file.exists()) {
        return null;
      }
      final value = (await file.readAsString()).trim();
      return value.isEmpty ? null : value;
    } catch (_) {
      return null;
    }
  }

  /// Persists [pluginId] (or clears the saved value when `null` / empty).
  Future<void> writeActivePluginId(String? pluginId) async {
    try {
      final file = await _resolveFile(_activePluginFileName);
      if (file == null) return;
      final trimmed = pluginId?.trim();
      if (trimmed == null || trimmed.isEmpty) {
        if (await file.exists()) {
          await file.delete();
        }
        return;
      }
      await file.parent.create(recursive: true);
      await file.writeAsString(trimmed, flush: true);
    } catch (_) {
      // Best-effort persistence; ignore I/O errors in restricted environments.
    }
  }

  Future<Map<String, dynamic>> _readSettingsMap() async {
    try {
      final file = await _resolveFile(_settingsFileName);
      if (file == null || !await file.exists()) {
        return <String, dynamic>{};
      }
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
      return <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// Reads a boolean setting by [key], returning [defaultValue] if unset.
  Future<bool> readBoolSetting(String key, {bool defaultValue = false}) async {
    final map = await _readSettingsMap();
    final value = map[key];
    return value is bool ? value : defaultValue;
  }

  /// Persists a boolean setting [value] under [key].
  Future<void> writeBoolSetting(String key, bool value) async {
    try {
      final file = await _resolveFile(_settingsFileName);
      if (file == null) return;
      final map = await _readSettingsMap();
      map[key] = value;
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(map), flush: true);
    } catch (_) {
      // Best-effort persistence.
    }
  }

  /// Reads a string list setting by [key], returning an empty list if unset.
  Future<List<String>> readStringListSetting(String key) async {
    final map = await _readSettingsMap();
    final value = map[key];
    if (value is List) {
      return value.whereType<String>().where((e) => e.isNotEmpty).toList();
    }
    return const [];
  }

  /// Persists a string list [value] under [key].
  Future<void> writeStringListSetting(String key, List<String> value) async {
    try {
      final file = await _resolveFile(_settingsFileName);
      if (file == null) return;
      final map = await _readSettingsMap();
      map[key] = value;
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(map), flush: true);
    } catch (_) {
      // Best-effort persistence.
    }
  }

  /// Reads a string setting by [key], returning [defaultValue] if unset.
  Future<String> readStringSetting(
    String key, {
    String defaultValue = '',
  }) async {
    final map = await _readSettingsMap();
    final value = map[key];
    return value is String && value.isNotEmpty ? value : defaultValue;
  }

  /// Persists a string setting [value] under [key].
  Future<void> writeStringSetting(String key, String value) async {
    try {
      final file = await _resolveFile(_settingsFileName);
      if (file == null) return;
      final map = await _readSettingsMap();
      map[key] = value;
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(map), flush: true);
    } catch (_) {
      // Best-effort persistence.
    }
  }

  /// Exports a copy of all persisted settings for backup/sync.
  Future<Map<String, dynamic>> exportSettingsMap() async {
    final map = await _readSettingsMap();
    map.remove(keyGoogleDeviceRefreshToken);
    map.remove(keyGoogleDeviceClientSecret);
    return map;
  }

  /// Imports settings from [incoming] into the settings store.
  /// When [merge] is `true`, existing keys not present in [incoming] are kept.
  Future<void> importSettingsMap(
    Map<String, dynamic> incoming, {
    bool merge = true,
  }) async {
    try {
      final file = await _resolveFile(_settingsFileName);
      if (file == null) return;
      final base = merge ? await _readSettingsMap() : <String, dynamic>{};
      for (final entry in incoming.entries) {
        if (entry.key == keyGoogleDriveLastSyncAt) continue;
        base[entry.key] = entry.value;
      }
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(base), flush: true);
    } catch (_) {
      // Best-effort persistence.
    }
  }
}
