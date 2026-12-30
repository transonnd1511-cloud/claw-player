import 'dart:convert';
import 'dart:io';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/app_config/app_updater.dart';
import 'package:claw_media/core/network/doh_client.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Application settings screen for extended source visibility and debug tools.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  CachedApkSummary? _apkSummary;
  bool _isCleaningApks = false;
  bool _isSyncBusy = false;

  @override
  void initState() {
    super.initState();
    _refreshApkSummary();
  }

  Future<void> _refreshApkSummary() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final summary = await ref.read(appUpdaterProvider).getCachedApkSummary();
    if (!mounted) return;
    setState(() => _apkSummary = summary);
  }

  Future<void> _cleanupCachedApks() async {
    if (_isCleaningApks) return;
    setState(() => _isCleaningApks = true);
    try {
      final deleted = await ref
          .read(appUpdaterProvider)
          .cleanupCachedApks(deleteAll: true);
      await _refreshApkSummary();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            deleted > 0
                ? 'Đã dọn dẹp $deleted file cài đặt APK dư thừa.'
                : 'Không có file APK dư thừa nào cần dọn dẹp.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isCleaningApks = false);
      }
    }
  }

  String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _handleExportLocalJson() async {
    if (_isSyncBusy) return;
    setState(() => _isSyncBusy = true);
    try {
      final backupService = ref.read(fullBackupServiceProvider);
      final bundle = await backupService.exportBundle();
      final jsonStr = backupService.encodeBundle(bundle);
      final bytes = Uint8List.fromList(utf8.encode(jsonStr));
      final now = DateTime.now();
      final fileName =
          'claw_media_backup_${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}.json';
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Lưu file sao lưu Claw Media',
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: const ['json'],
        bytes: bytes,
      );
      if (savedPath == null && kIsWeb) return;
      if (savedPath != null && !kIsWeb) {
        final file = File(savedPath);
        if (!await file.exists()) {
          await file.writeAsBytes(bytes, flush: true);
        }
      }
      if (savedPath != null) {
        _showMessage('Đã xuất file sao lưu thành công.');
      }
    } catch (e) {
      _showMessage('Không thể xuất file sao lưu: $e');
    } finally {
      if (mounted) setState(() => _isSyncBusy = false);
    }
  }

  Future<void> _handleImportLocalJson() async {
    if (_isSyncBusy) return;
    setState(() => _isSyncBusy = true);
    try {
      final picked = await FilePicker.platform.pickFiles(
        dialogTitle: 'Chọn file sao lưu Claw Media (.json)',
        type: FileType.custom,
        allowedExtensions: const ['json'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;
      final file = picked.files.first;
      String rawJson;
      if (file.bytes != null) {
        rawJson = utf8.decode(file.bytes!);
      } else if (file.path != null) {
        rawJson = await File(file.path!).readAsString();
      } else {
        _showMessage('Không đọc được nội dung file đã chọn.');
        return;
      }
      final backupService = ref.read(fullBackupServiceProvider);
      final bundle = backupService.decodeBundle(rawJson);
      final result = await backupService.importBundle(bundle, merge: true);
      _showMessage(
        'Đã nhập sao lưu: ${result.syncResult.addedRepos} nguồn mới, '
        '${result.restoredHistory} lịch sử, ${result.restoredFavorites} yêu thích.',
      );
    } catch (e) {
      _showMessage('File sao lưu không hợp lệ: $e');
    } finally {
      if (mounted) setState(() => _isSyncBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final showExtended = ref.watch(showExtendedSourcesProvider);
    final debugMode = ref.watch(debugModeProvider);
    final controlsAlignment = ref.watch(playerControlsAlignmentProvider);
    final backgroundAudio = ref.watch(playerBackgroundAudioProvider);
    final appMute = ref.watch(appMuteProvider);
    final dnsMode = DohProviderMode.fromId(ref.watch(dnsModeProvider));
    final appVersion =
        ref.watch(appVersionProvider).valueOrNull ?? fallbackAppVersion;
    final isAndroid =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final apkSummary = _apkSummary;
    final apkSubtitle = apkSummary == null
        ? 'Xóa các file APK cập nhật đã tải nhưng chưa cài đặt.'
        : apkSummary.isEmpty
            ? 'Không có file APK dư thừa trong bộ nhớ tạm.'
            : 'Đang lưu ${apkSummary.fileCount} file (${_formatBytes(apkSummary.totalBytes)}) trong bộ nhớ tạm.';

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
                  key: const Key('setting-background-audio'),
                  secondary: const Icon(Icons.headphones_outlined),
                  title: const Text('Phát âm thanh nền khi tắt màn hình'),
                  subtitle: const Text(
                    'Giữ âm thanh video tiếp tục phát và hiện điều khiển ở màn hình khóa.',
                  ),
                  value: backgroundAudio,
                  onChanged: (value) {
                    ref
                        .read(playerBackgroundAudioProvider.notifier)
                        .setEnabled(value);
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const Key('setting-app-mute'),
                  secondary: Icon(
                    appMute
                        ? Icons.volume_off_outlined
                        : Icons.volume_up_outlined,
                  ),
                  title: const Text('Tắt âm thanh ứng dụng'),
                  subtitle: const Text(
                    'Mặc định tắt tiếng khi phát video trên toàn ứng dụng.',
                  ),
                  value: appMute,
                  onChanged: (value) {
                    ref.read(appMuteProvider.notifier).setEnabled(value);
                  },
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
                if (isAndroid) ...[
                  const Divider(height: 1),
                  ListTile(
                    key: const Key('setting-cleanup-apks'),
                    leading: const Icon(Icons.cleaning_services_outlined),
                    title: const Text('Dọn dẹp file cài đặt APK'),
                    subtitle: Text(apkSubtitle),
                    trailing: _isCleaningApks
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : TextButton(
                            onPressed: _cleanupCachedApks,
                            child: const Text('Dọn ngay'),
                          ),
                    onTap: _isCleaningApks ? null : _cleanupCachedApks,
                  ),
                ],
                const Divider(height: 1),
                ListTile(
                  key: const Key('setting-dns-mode'),
                  leading: const Icon(Icons.dns_outlined),
                  title: const Text('DNS-over-HTTPS (Vượt chặn tên miền)'),
                  subtitle: Text(
                    'Đang dùng: ${dnsMode.label}. Bật Cloudflare / Google nếu nguồn phim hoặc thể thao bị nhà mạng chặn.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _showDnsSelector(context, dnsMode),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                  child: Row(
                    children: [
                      const Icon(Icons.backup_outlined),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Sao lưu dữ liệu',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      if (_isSyncBusy)
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.file_upload_outlined),
                  title: const Text('Xuất file sao lưu (.json)'),
                  subtitle: const Text(
                    'Lưu toàn bộ nguồn, lịch sử, yêu thích và cài đặt ra thiết bị.',
                  ),
                  onTap: _isSyncBusy ? null : _handleExportLocalJson,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.file_download_outlined),
                  title: const Text('Nhập từ file sao lưu (.json)'),
                  subtitle: const Text(
                    'Gộp dữ liệu từ file sao lưu vào thư viện hiện tại.',
                  ),
                  onTap: _isSyncBusy ? null : _handleImportLocalJson,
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

  Future<void> _showDnsSelector(
    BuildContext context,
    DohProviderMode current,
  ) async {
    final chosen = await showDialog<DohProviderMode>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: const Text('Chọn DNS-over-HTTPS'),
          children: DohProviderMode.values.map((mode) {
            final selected = mode == current;
            return SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(mode),
              child: Row(
                children: [
                  Icon(
                    selected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 20,
                    color: selected
                        ? Theme.of(dialogContext).colorScheme.primary
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(mode.label)),
                ],
              ),
            );
          }).toList(growable: false),
        );
      },
    );
    if (chosen == null || !mounted) return;
    ref.read(dohResolverProvider).clearCache();
    await ref.read(dnsModeProvider.notifier).setValue(chosen.id);
  }
}
