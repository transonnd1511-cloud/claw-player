import 'dart:async';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Result returned when the user switches to a different plugin source inside
/// [VideoPlayerScreen].
class SwitchedSourceResult {
  const SwitchedSourceResult({
    required this.pluginId,
    required this.pluginName,
    required this.itemId,
    required this.episodeId,
    required this.episodeName,
    required this.streams,
    required this.episodes,
    required this.episodeIndex,
  });

  final String pluginId;
  final String pluginName;
  final String itemId;
  final String episodeId;
  final String episodeName;
  final List<StreamSource> streams;
  final List<Episode> episodes;
  final int episodeIndex;
}

class _SearchCandidate {
  const _SearchCandidate({
    required this.plugin,
    required this.item,
  });

  final PluginsCacheData plugin;
  final MediaItem item;
}

/// Bottom sheet that searches the current title across other enabled video
/// plugins and lets the user switch streams seamlessly mid-playback.
class PlayerSourceSwitchSheet extends ConsumerStatefulWidget {
  const PlayerSourceSwitchSheet({
    super.key,
    required this.title,
    this.currentPluginId,
    this.currentEpisodeName,
  });

  final String title;
  final String? currentPluginId;
  final String? currentEpisodeName;

  @override
  ConsumerState<PlayerSourceSwitchSheet> createState() =>
      _PlayerSourceSwitchSheetState();
}

class _PlayerSourceSwitchSheetState
    extends ConsumerState<PlayerSourceSwitchSheet> {
  late final TextEditingController _queryController;
  bool _isSearching = true;
  bool _isResolvingStream = false;
  String? _statusMessage;
  List<_SearchCandidate> _candidates = const [];

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController(text: widget.title.trim());
    _runSearch(_queryController.text);
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  bool _isVideoPlugin(PluginsCacheData plugin) {
    final type = plugin.type.trim().toLowerCase();
    return type != 'comic' &&
        type != 'novel' &&
        type != 'iptv' &&
        type != 'sports';
  }

  Future<void> _runSearch(String rawQuery) async {
    final query = rawQuery.trim();
    if (query.isEmpty) {
      setState(() {
        _isSearching = false;
        _candidates = const [];
        _statusMessage = 'Nhập tên phim để tìm ở nguồn khác.';
      });
      return;
    }

    setState(() {
      _isSearching = true;
      _statusMessage = null;
    });

    try {
      final plugins = await ref.read(enabledPluginsProvider(null).future);
      final videoPlugins = plugins.where(_isVideoPlugin).toList();
      final otherFirst = [
        ...videoPlugins.where((p) => p.pluginId != widget.currentPluginId),
        ...videoPlugins.where((p) => p.pluginId == widget.currentPluginId),
      ];

      if (otherFirst.isEmpty) {
        if (!mounted) return;
        setState(() {
          _isSearching = false;
          _candidates = const [];
          _statusMessage = 'Không có nguồn phim nào khác đang bật.';
        });
        return;
      }

      final repo = ref.read(pluginRepositoryProvider);
      final futures = otherFirst.map((plugin) async {
        try {
          final result = await repo
              .search(plugin.pluginId, query, page: 1)
              .timeout(const Duration(seconds: 8));
          return [
            for (final item in result.items.take(4))
              _SearchCandidate(plugin: plugin, item: item),
          ];
        } catch (_) {
          return <_SearchCandidate>[];
        }
      });

      final nested = await Future.wait(futures);
      final merged = nested.expand((e) => e).toList();
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        _candidates = merged;
        if (merged.isEmpty) {
          _statusMessage = 'Không tìm thấy "$query" ở các nguồn khác.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        _statusMessage = 'Lỗi tìm kiếm nguồn khác: $e';
      });
    }
  }

  int _findMatchingEpisodeIndex(List<Episode> episodes) {
    if (episodes.isEmpty) return 0;
    final target = (widget.currentEpisodeName ?? '').trim().toLowerCase();
    if (target.isEmpty) return 0;

    final exactIdx = episodes.indexWhere(
      (e) => e.name.trim().toLowerCase() == target,
    );
    if (exactIdx >= 0) return exactIdx;

    final numMatch = RegExp(r'\d+').firstMatch(target);
    if (numMatch != null) {
      final numStr = numMatch.group(0)!;
      final byNumber = episodes.indexWhere((e) {
        final epMatch = RegExp(r'\d+').firstMatch(e.name);
        return epMatch?.group(0) == numStr;
      });
      if (byNumber >= 0) return byNumber;
    }
    return 0;
  }

  Future<void> _selectCandidate(_SearchCandidate candidate) async {
    if (_isResolvingStream) return;
    setState(() {
      _isResolvingStream = true;
      _statusMessage = null;
    });

    try {
      final repo = ref.read(pluginRepositoryProvider);
      final detail = await repo.getDetail(
        candidate.plugin.pluginId,
        candidate.item.id,
      );
      final episodes = [
        for (final server in detail.servers) ...server.episodes,
      ];
      if (episodes.isEmpty) {
        if (!mounted) return;
        setState(() {
          _isResolvingStream = false;
          _statusMessage = '${candidate.plugin.name} chưa có tập nào.';
        });
        return;
      }

      final epIndex = _findMatchingEpisodeIndex(episodes);
      final episode = episodes[epIndex];
      final streamResult = await repo.getStream(
        candidate.plugin.pluginId,
        episode.id,
      );
      if (streamResult.streams.isEmpty) {
        if (!mounted) return;
        setState(() {
          _isResolvingStream = false;
          _statusMessage = '${candidate.plugin.name} không trả về link phát.';
        });
        return;
      }

      if (!mounted) return;
      Navigator.of(context).pop(
        SwitchedSourceResult(
          pluginId: candidate.plugin.pluginId,
          pluginName: candidate.plugin.name,
          itemId: candidate.item.id,
          episodeId: episode.id,
          episodeName: episode.name,
          streams: streamResult.streams,
          episodes: episodes,
          episodeIndex: epIndex,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isResolvingStream = false;
        _statusMessage = 'Không tải được nguồn ${candidate.plugin.name}: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  const Icon(Icons.swap_horiz_rounded),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Đổi sang nguồn khác',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: TextField(
                controller: _queryController,
                textInputAction: TextInputAction.search,
                onSubmitted: _runSearch,
                decoration: InputDecoration(
                  hintText: 'Tìm theo tên phim...',
                  isDense: true,
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.search),
                    onPressed: () => _runSearch(_queryController.text),
                  ),
                ),
              ),
            ),
            if (_isResolvingStream) const LinearProgressIndicator(),
            if (_statusMessage != null)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text(
                  _statusMessage!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                ),
              ),
            Expanded(
              child: _isSearching
                  ? const Center(child: CircularProgressIndicator())
                  : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: _candidates.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final c = _candidates[index];
                        final isCurrent =
                            c.plugin.pluginId == widget.currentPluginId;
                        return ListTile(
                          leading: c.item.posterUrl != null
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: Image.network(
                                    c.item.posterUrl!,
                                    width: 44,
                                    height: 60,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) =>
                                        const Icon(Icons.movie_outlined),
                                  ),
                                )
                              : const Icon(Icons.movie_outlined),
                          title: Text(
                            c.item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            isCurrent
                                ? '${c.plugin.name} (Nguồn hiện tại)'
                                : c.plugin.name,
                          ),
                          trailing: const Icon(Icons.play_arrow_rounded),
                          onTap: _isResolvingStream
                              ? null
                              : () => _selectCandidate(c),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
