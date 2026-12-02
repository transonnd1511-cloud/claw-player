import 'package:claw_media/shared/models/media_models.dart';
import 'package:material_ui/material_ui.dart';

/// Shows an in-player modal bottom sheet listing [episodes] and returns the
/// selected episode index, or `null` if dismissed.
Future<int?> showPlayerEpisodesSheet(
  BuildContext context, {
  required List<Episode> episodes,
  required int? currentEpisodeIndex,
}) {
  return showModalBottomSheet<int>(
    context: context,
    backgroundColor: const Color(0xFF16181D),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (sheetContext) {
      return _PlayerEpisodesSheet(
        episodes: episodes,
        currentEpisodeIndex: currentEpisodeIndex,
      );
    },
  );
}

class _PlayerEpisodesSheet extends StatelessWidget {
  const _PlayerEpisodesSheet({
    required this.episodes,
    required this.currentEpisodeIndex,
  });

  final List<Episode> episodes;
  final int? currentEpisodeIndex;

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.65;
    final colorScheme = Theme.of(context).colorScheme;

    return SafeArea(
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
                      'Episodes (${episodes.length})',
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
            const Divider(height: 1, color: Colors.white12),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: episodes.length,
                itemBuilder: (itemContext, index) {
                  final episode = episodes[index];
                  final isCurrent = index == currentEpisodeIndex;
                  return ListTile(
                    key: ValueKey('player-episode-item-$index'),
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
    );
  }
}
