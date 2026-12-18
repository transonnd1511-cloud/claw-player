import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Platform bridge for mobile device controls: Android Picture-in-Picture (PiP)
/// and keeping the screen awake while reading or watching.
class DeviceControl {
  DeviceControl._();

  static const MethodChannel _channel =
      MethodChannel('com.clawmedia.claw_media/device_control');

  /// Notifies listeners when Android enters or exits Picture-in-Picture mode.
  static final ValueNotifier<bool> isInPipMode = ValueNotifier<bool>(false);

  static void Function(String action, int? positionMs)? _mediaActionHandler;
  static bool _initialized = false;

  static void ensureInitialized() {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onPipModeChanged') {
        final active = call.arguments == true;
        if (isInPipMode.value != active) {
          isInPipMode.value = active;
        }
      } else if (call.method == 'onMediaAction') {
        final args = call.arguments;
        if (args is Map) {
          final action = (args['action'] ?? '').toString();
          final rawPos = args['positionMs'];
          final pos = rawPos is num ? rawPos.toInt() : null;
          if (action.isNotEmpty) {
            _mediaActionHandler?.call(action, pos);
          }
        }
      }
    });
  }

  /// Registers a handler for lock-screen / notification media actions.
  static void setMediaActionHandler(
    void Function(String action, int? positionMs)? handler,
  ) {
    ensureInitialized();
    _mediaActionHandler = handler;
  }

  static bool get _isAndroidRuntime =>
      !kIsWeb &&
      Platform.isAndroid &&
      Platform.environment['FLUTTER_TEST'] != 'true';

  /// Returns `true` if the current device supports Picture-in-Picture.
  static Future<bool> isPipSupported() async {
    if (!_isAndroidRuntime) return false;
    ensureInitialized();
    try {
      return await _channel.invokeMethod<bool>('isPipSupported') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Requests Android to enter Picture-in-Picture mode with the given aspect ratio.
  static Future<bool> enterPip({
    int aspectWidth = 16,
    int aspectHeight = 9,
  }) async {
    if (!_isAndroidRuntime) return false;
    ensureInitialized();
    try {
      return await _channel.invokeMethod<bool>('enterPip', {
            'aspectWidth': aspectWidth,
            'aspectHeight': aspectHeight,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Configures whether leaving the app automatically enters PiP mode.
  static Future<void> setAutoPipOnLeave(
    bool enabled, {
    int aspectWidth = 16,
    int aspectHeight = 9,
  }) async {
    if (!_isAndroidRuntime) return;
    ensureInitialized();
    try {
      await _channel.invokeMethod<bool>('setAutoPipOnLeave', {
        'enabled': enabled,
        'aspectWidth': aspectWidth,
        'aspectHeight': aspectHeight,
      });
    } catch (_) {
      // Best-effort platform call.
    }
  }

  /// Enables or clears `FLAG_KEEP_SCREEN_ON` on the active window.
  static Future<void> setKeepScreenOn(bool enabled) async {
    if (!_isAndroidRuntime) return;
    ensureInitialized();
    try {
      await _channel.invokeMethod<bool>('setKeepScreenOn', {
        'enabled': enabled,
      });
    } catch (_) {
      // Best-effort platform call.
    }
  }

  /// Starts or updates the Android MediaSession and lock-screen notification.
  static Future<void> updateMediaSession({
    required String title,
    String subtitle = '',
    required bool isPlaying,
    required int positionMs,
    required int durationMs,
    double speed = 1.0,
  }) async {
    if (!_isAndroidRuntime) return;
    ensureInitialized();
    try {
      await _channel.invokeMethod<bool>('updateMediaSession', {
        'title': title,
        'subtitle': subtitle,
        'isPlaying': isPlaying,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'speed': speed,
      });
    } catch (_) {
      // Best-effort platform call.
    }
  }

  /// Stops the Android MediaSession and removes the playback notification.
  static Future<void> stopMediaSession() async {
    if (!_isAndroidRuntime) return;
    ensureInitialized();
    try {
      await _channel.invokeMethod<bool>('stopMediaSession');
    } catch (_) {
      // Best-effort platform call.
    }
  }
}
