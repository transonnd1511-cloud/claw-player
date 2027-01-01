import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' as mk;

/// Applies native `libmpv` / FFmpeg tuning to improve stream startup,
/// in-cache backward/forward seeking, and network resilience across native
/// platforms (auto-reconnect, seekable demuxer cache, back-buffer retention,
/// and framedrop-assisted exact seeking).
Future<void> configureAndroidMpvPlayer(
  mk.Player player, {
  int cacheSecs = 45,
  String demuxerMaxBytes = '96MiB',
  String demuxerMaxBackBytes = '48MiB',
  int readaheadSecs = 30,
}) async {
  if (kIsWeb) return;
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
    await platform.setProperty('cache-pause-initial', 'yes');
    await platform.setProperty('cache-pause-wait', '1');
    await platform.setProperty('demuxer-seekable-cache', 'yes');
    await platform.setProperty('demuxer-max-bytes', demuxerMaxBytes);
    await platform.setProperty('demuxer-max-back-bytes', demuxerMaxBackBytes);
    await platform.setProperty('demuxer-readahead-secs', '$readaheadSecs');
    await platform.setProperty('hr-seek-framedrop', 'yes');
  } catch (_) {
    // Ignore property errors on unsupported or mocked player backends.
  }
}
