import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' as mk;

/// Applies Android-specific `libmpv` / FFmpeg tuning to improve stream
/// resilience on mobile/Wi-Fi networks (auto-reconnect, larger demuxer buffer,
/// and exact high-resolution seeking).
Future<void> configureAndroidMpvPlayer(
  mk.Player player, {
  int cacheSecs = 30,
  String demuxerMaxBytes = '64MiB',
}) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  final platform = player.platform;
  if (platform is! mk.NativePlayer) return;
  try {
    await platform.setProperty(
      'stream-lavf-o',
      'reconnect=1,reconnect_streamed=1,reconnect_delay_max=5,reconnect_on_network_error=1',
    );
    await platform.setProperty('network-timeout', '15');
    await platform.setProperty('cache', 'yes');
    await platform.setProperty('cache-secs', '$cacheSecs');
    await platform.setProperty('demuxer-max-bytes', demuxerMaxBytes);
    await platform.setProperty('demuxer-readahead-secs', '20');
    await platform.setProperty('hr-seek', 'yes');
  } catch (_) {
    // Ignore property errors on unsupported or mocked player backends.
  }
}
