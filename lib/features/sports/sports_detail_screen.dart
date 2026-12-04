import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/features/player/video_player_screen.dart';
import 'package:claw_media/features/sports/sports_matches_view.dart';
import 'package:claw_media/shared/adaptive_ui/tv_focus_card.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Dedicated Sports match detail screen showing scoreboard metadata and
/// selectable commentator/stream rooms (`servers`), launching [VideoPlayerScreen].
class SportsDetailScreen extends ConsumerStatefulWidget {
  const SportsDetailScreen({
    super.key,
    required this.pluginId,
    required this.itemId,
    this.title,
    this.posterUrl,
  });

  final String pluginId;
  final String itemId;
  final String? title;
  final String? posterUrl;

  @override
  ConsumerState<SportsDetailScreen> createState() => _SportsDetailScreenState();
}

class _SportsDetailScreenState extends ConsumerState<SportsDetailScreen> {
  bool _isLoading = true;
  Object? _error;
  MediaDetail? _detail;
  String? _resolvingEpisodeId;

  @override
  void initState() {
    super.initState();
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final detail = await ref
          .read(pluginRepositoryProvider)
          .getDetail(widget.pluginId, widget.itemId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _isLoading = false;
      });
    }
  }

  Future<void> _playStream(
    Episode episode,
    int episodeIndex,
    List<Episode> allEpisodes,
  ) async {
    if (_resolvingEpisodeId != null) return;
    final detail = _detail;
    if (detail == null) return;

    setState(() => _resolvingEpisodeId = episode.id);
    try {
      final result = await ref
          .read(pluginRepositoryProvider)
          .getStream(widget.pluginId, episode.id);
      if (!mounted) return;
      setState(() => _resolvingEpisodeId = null);

      final args = VideoPlayerArgs(
        title: detail.title,
        streams: result.streams,
        pluginId: widget.pluginId,
        itemId: widget.itemId,
        mediaType: 'sports',
        posterUrl: detail.posterUrl ?? widget.posterUrl,
        episodes: allEpisodes,
        initialEpisodeIndex: episodeIndex,
      );

      final router = GoRouter.maybeOf(context);
      if (router != null) {
        await router.push('/player', extra: args);
      } else {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => VideoPlayerScreen.fromArgs(args),
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _resolvingEpisodeId = null);
      final msg = error is PluginExecutionException
          ? error.message
          : error.toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không mở được luồng phát: $msg')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final headerTitle = detail?.title ?? widget.title ?? 'Chi tiết trận đấu';

    return Scaffold(
      appBar: AppBar(
        title: Text(headerTitle),
        actions: [
          IconButton(
            tooltip: 'Tải lại',
            onPressed: _isLoading ? null : _loadDetail,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 42),
              const SizedBox(height: 10),
              Text('$_error', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _loadDetail,
                icon: const Icon(Icons.refresh),
                label: const Text('Thử lại'),
              ),
            ],
          ),
        ),
      );
    }

    final detail = _detail;
    if (detail == null) {
      return const Center(child: Text('Không có thông tin trận đấu.'));
    }

    final (homeTeam, awayTeam) = parseMatchTeams(detail.title);
    final episodes = [
      for (final server in detail.servers) ...server.episodes,
    ];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text(
                  homeTeam,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                if (awayTeam.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      'VS',
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ),
                  Text(
                    awayTeam,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ],
                if (detail.description != null &&
                    detail.description!.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    detail.description!,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Phòng phát sóng (${episodes.length})',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (episodes.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Trận đấu chưa bắt đầu hoặc chưa có bình luận viên trực tiếp.',
              ),
            ),
          )
        else
          for (var i = 0; i < episodes.length; i++) ...[
            TvFocusCard(
              autofocus: i == 0,
              onTap: _resolvingEpisodeId != null
                  ? null
                  : () => _playStream(episodes[i], i, episodes),
              child: Card(
                child: ListTile(
                  leading: _resolvingEpisodeId == episodes[i].id
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.live_tv),
                  title: Text(episodes[i].name),
                  trailing: const Icon(Icons.play_arrow_rounded),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }
}
