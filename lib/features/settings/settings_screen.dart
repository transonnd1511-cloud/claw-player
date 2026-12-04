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
