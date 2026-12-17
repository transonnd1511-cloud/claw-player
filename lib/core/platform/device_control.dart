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
      }
    });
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
}
