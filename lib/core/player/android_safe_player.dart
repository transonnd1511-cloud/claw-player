import 'package:media_kit/media_kit.dart' as mk;

/// Subclass of [mk.Player] that neutralizes `media_kit_video` 1.3.1's
/// `AndroidVideoController.widListener()` bug on Android devices.
///
/// In `media_kit_video` 1.3.1, every Android `Surface` creation, video
/// resolution resize (`VideoOutputManager.SetSurfaceSize` on first decoded
/// frame), portrait-to-landscape rotation, or background/foreground surface
/// recreation invokes `await player.seek(Duration.zero)`—which dispatches
/// `['seek', '0.0000', 'absolute']` to `libmpv` and resets playback back to
/// `00:00`, wiping out both `Media(start: ...)` resume positions and
/// mid-playback progress.
///
/// All intentional seeks from Claw Media UI/resume logic must go through
/// [seekPlayerTo] (which calls [userSeek]), so legitimate seeks to `00:00`
/// continue to work normally while spurious `widListener` `seek(Duration.zero)`
/// calls are safely converted into a no-op (when playing) or a `0`-second
/// relative frame refresh (when paused).
class AndroidSafePlayer extends mk.Player {
  AndroidSafePlayer({
    super.configuration,
    super.platformPlayer,
    this.onInterceptedZeroSeek,
  });

  /// Invoked whenever an external `player.seek(Duration.zero)` call (e.g. from
  /// `AndroidVideoController.widListener()`) is intercepted.
  void Function()? onInterceptedZeroSeek;

  /// Executes an intentional absolute seek requested by app controls or resume
  /// logic, including legitimate seeks to [Duration.zero].
  Future<void> userSeek(Duration duration) {
    return super.seek(duration);
  }

  @override
  Future<void> seek(Duration duration) async {
    if (duration == Duration.zero) {
      onInterceptedZeroSeek?.call();
      final native = platform;
      if (native is mk.NativePlayer &&
          !state.playing &&
          state.duration > Duration.zero) {
        try {
          await native.command(const ['seek', '0', 'relative']);
        } catch (_) {
          // Ignore relative redraw errors on uninitialized or closing streams.
        }
      }
      return;
    }
    return super.seek(duration);
  }
}

/// Dispatches an intentional absolute seek to [target] on [player], bypassing
/// [AndroidSafePlayer]'s `widListener` zero-seek guard while remaining
/// compatible with plain [mk.Player] instances in tests.
Future<void> seekPlayerTo(mk.Player player, Duration target) {
  if (player is AndroidSafePlayer) {
    return player.userSeek(target);
  }
  return player.seek(target);
}
