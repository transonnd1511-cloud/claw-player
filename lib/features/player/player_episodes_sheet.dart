import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:material_ui/material_ui.dart';

/// Shows an in-player episode picker (centered [Dialog] on TV, modal bottom
/// sheet on mobile/desktop) listing [episodes] and returns the selected episode
/// index, or `null` if dismissed.
Future<int?> showPlayerEpisodesSheet(
  BuildContext context, {
  required List<Episode> episodes,
  required int? currentEpisodeIndex,
}) {
  final isTv = DeviceLayout.resolve(context) == DeviceLayoutMode.tv;

  if (isTv) {
    return showDialog<int>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: const Color(0xFF16181D),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 520,
              maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.72,
            ),
            child: _PlayerEpisodesSheet(
              episodes: episodes,
              currentEpisodeIndex: currentEpisodeIndex,
              isDialog: true,
            ),
          ),
        );
      },
    );
  }

  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) {
      return _PlayerEpisodesSheet(
        episodes: episodes,
        currentEpisodeIndex: currentEpisodeIndex,
        isDialog: false,
      );
    },
  );
}

class _PlayerEpisodesSheet extends StatefulWidget {
  const _PlayerEpisodesSheet({
    required this.episodes,
    required this.currentEpisodeIndex,
    required this.isDialog,
  });

  final List<Episode> episodes;
  final int? currentEpisodeIndex;
  final bool isDialog;

  @override
  State<_PlayerEpisodesSheet> createState() => _PlayerEpisodesSheetState();
}

class _PlayerEpisodesSheetState extends State<_PlayerEpisodesSheet> {
  static const double _estimatedTileExtent = 56.0;

  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final idx = widget.currentEpisodeIndex;
    if (idx != null && idx > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        final target = (idx * _estimatedTileExtent).clamp(
          0.0,
          _scrollController.position.maxScrollExtent,
        );
        _scrollController.jumpTo(target);
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final availableHeight = mediaQuery.size.height -
        mediaQuery.viewInsets.bottom -
        mediaQuery.padding.vertical;
    final maxHeight = widget.isDialog
        ? double.infinity
        : (availableHeight * 0.78).clamp(160.0, mediaQuery.size.height * 0.78);
    final colorScheme = Theme.of(context).colorScheme;
    final query = _searchController.text.trim().toLowerCase();
    final filteredIndices = query.isEmpty
        ? [for (var i = 0; i < widget.episodes.length; i++) i]
        : [
            for (var i = 0; i < widget.episodes.length; i++)
              if (widget.episodes[i].name.toLowerCase().contains(query) ||
                  '${i + 1}'.contains(query))
                i,
          ];

    return Padding(
      padding: EdgeInsets.only(bottom: mediaQuery.viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Episodes (${widget.episodes.length})',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    color: Colors.white70,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            if (widget.episodes.length > 20)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: TextField(
                  key: const Key('player-episodes-search'),
                  controller: _searchController,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Tìm nhanh tập...',
                    hintStyle: const TextStyle(color: Colors.white54),
                    prefixIcon: const Icon(
                      Icons.search,
                      size: 18,
                      color: Colors.white54,
                    ),
                    suffixIcon: query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(
                              Icons.clear,
                              size: 18,
                              color: Colors.white54,
                            ),
                            onPressed: () =>
                                setState(() => _searchController.clear()),
                          )
                        : null,
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Colors.white24),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: colorScheme.primary),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            const Divider(height: 1, color: Colors.white12),
            Flexible(
              child: filteredIndices.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Không tìm thấy tập phù hợp.',
                        style: TextStyle(color: Colors.white70),
                      ),
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      shrinkWrap: true,
                      itemCount: filteredIndices.length,
                      itemBuilder: (itemContext, listIndex) {
                        final index = filteredIndices[listIndex];
                        final episode = widget.episodes[index];
                        final isCurrent = index == widget.currentEpisodeIndex;
                        final shouldAutofocus = widget.isDialog &&
                            (isCurrent ||
                                (widget.currentEpisodeIndex == null &&
                                    index == 0));
                        return ListTile(
                          key: ValueKey('player-episode-item-$index'),
                          autofocus: shouldAutofocus,
                          selected: isCurrent,
                          selectedTileColor: colorScheme.primary.withValues(
                            alpha: 0.18,
                          ),
                          leading: CircleAvatar(
                            radius: 14,
                            backgroundColor: isCurrent
                                ? colorScheme.primary
                                : Colors.white12,
                            child: isCurrent
                                ? const Icon(
                                    Icons.play_arrow,
                                    size: 16,
                                    color: Colors.white,
                                  )
                                : Text(
                                    '${index + 1}',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                          ),
                          title: Text(
                            episode.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isCurrent ? Colors.white : Colors.white70,
                              fontWeight: isCurrent
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                            ),
                          ),
                          trailing: isCurrent
                              ? Text(
                                  'Playing',
                                  style: TextStyle(
                                    color: colorScheme.primary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                )
                              : null,
                          onTap: () => Navigator.of(context).pop(index),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}
