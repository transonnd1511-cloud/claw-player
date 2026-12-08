import 'package:claw_media/app/providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Application settings screen for extended source visibility and debug tools.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showExtended = ref.watch(showExtendedSourcesProvider);
    final debugMode = ref.watch(debugModeProvider);
    final controlsAlignment = ref.watch(playerControlsAlignmentProvider);
    final appVersion =
        ref.watch(appVersionProvider).valueOrNull ?? fallbackAppVersion;

    return Scaffold(
      appBar: AppBar(title: const Text('Cài đặt')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.pan_tool_alt_outlined,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Vị trí nút phát & tua',
                                  style: Theme.of(context).textTheme.bodyLarge,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Đặt cụm nút tua/phát bên trái, giữa hoặc phải theo tay thuận khi xem video.',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<String>(
                          key: const Key('setting-player-alignment'),
                          segments: const [
                            ButtonSegment<String>(
                              value: 'left',
                              label: Text('Trái'),
                              icon: Icon(Icons.align_horizontal_left, size: 16),
                            ),
                            ButtonSegment<String>(
                              value: 'center',
                              label: Text('Giữa'),
                              icon: Icon(
                                Icons.align_horizontal_center,
                                size: 16,
                              ),
                            ),
                            ButtonSegment<String>(
                              value: 'right',
                              label: Text('Phải'),
                              icon: Icon(
                                Icons.align_horizontal_right,
                                size: 16,
                              ),
                            ),
                          ],
                          selected: {controlsAlignment},
                          onSelectionChanged: (selection) {
                            if (selection.isNotEmpty) {
                              ref
                                  .read(
                                    playerControlsAlignmentProvider.notifier,
                                  )
                                  .setValue(selection.first);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const Key('setting-extended-sources'),
                  secondary: const Icon(Icons.layers_outlined),
                  title: const Text('Hiển thị nguồn mở rộng'),
                  subtitle: const Text(
                    'Cho phép hiển thị các nguồn cộng đồng bổ sung ngoài danh sách tiêu chuẩn.',
                  ),
                  value: showExtended,
                  onChanged: (value) {
                    ref
                        .read(showExtendedSourcesProvider.notifier)
                        .setEnabled(value);
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const Key('setting-debug-mode'),
                  secondary: const Icon(Icons.bug_report_outlined),
                  title: const Text('Chế độ Debug'),
                  subtitle: const Text(
                    'Ghi nhận log hệ thống và tự động bật bảng theo dõi API đang chạy trên trang.',
                  ),
                  value: debugMode,
                  onChanged: (value) {
                    ref.read(debugModeProvider.notifier).setEnabled(value);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Center(
            child: Text(
              'Claw Media v$appVersion',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
