import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/app_config/app_updater.dart';
import 'package:claw_media/core/sync/google_drive_sync_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Application settings screen for extended source visibility and debug tools.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  CachedApkSummary? _apkSummary;
  bool _isCleaningApks = false;
  GoogleAuthSession? _googleSession;
  bool _isSyncBusy = false;

  @override
  void initState() {
    super.initState();
    _refreshApkSummary();
    _restoreGoogleSession();
  }

  Future<void> _restoreGoogleSession() async {
    final session =
        await ref.read(googleDriveSyncServiceProvider).restoreSession();
    if (!mounted || session == null) return;
    setState(() => _googleSession = session);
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

  String _formatSyncTime(String rawIso) {
    if (rawIso.trim().isEmpty) return 'Chưa từng đồng bộ';
    final dt = DateTime.tryParse(rawIso)?.toLocal();
    if (dt == null) return 'Chưa từng đồng bộ';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.day)}/${two(dt.month)}/${dt.year} ${two(dt.hour)}:${two(dt.minute)}';
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _handleGoogleSignIn() async {
    if (_isSyncBusy) return;
    setState(() => _isSyncBusy = true);
    try {
      final session = await ref.read(googleDriveSyncServiceProvider).signIn();
      if (!mounted) return;
      setState(() => _googleSession = session);
      _showMessage('Đã kết nối Google: ${session.email}');
    } on GoogleDriveSyncException catch (e) {
      _showMessage(e.message);
    } catch (e) {
      _showMessage('Lỗi đăng nhập Google: $e');
    } finally {
      if (mounted) setState(() => _isSyncBusy = false);
    }
  }

  Future<bool> _promptDeviceClientCredentials() async {
    final drive = ref.read(googleDriveSyncServiceProvider);
    final existingId = await drive.resolveDeviceClientId();
    final existingSecret = await drive.resolveDeviceClientSecret();
    if (!mounted) return false;

    final idController = TextEditingController(text: existingId);
    final secretController = TextEditingController(text: existingSecret);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cấu hình Google TV OAuth'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Nhập OAuth 2.0 Client ID loại "TVs and Limited Input devices" '
                '(Google Cloud Console → Credentials) để đăng nhập bằng mã QR trên TV.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: idController,
                decoration: const InputDecoration(
                  labelText: 'Client ID',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: secretController,
                decoration: const InputDecoration(
                  labelText: 'Client Secret (nếu có)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Lưu & Tiếp tục'),
          ),
        ],
      ),
    );
    final clientId = idController.text.trim();
    final clientSecret = secretController.text.trim();
    idController.dispose();
    secretController.dispose();

    if (saved != true || clientId.isEmpty) {
      return false;
    }
    await drive.saveDeviceClientCredentials(
      clientId: clientId,
      clientSecret: clientSecret,
    );
    return true;
  }

  Future<void> _handleGoogleDeviceSignIn() async {
    if (_isSyncBusy) return;
    final drive = ref.read(googleDriveSyncServiceProvider);
    var clientId = await drive.resolveDeviceClientId();
    if (clientId.isEmpty) {
      final configured = await _promptDeviceClientCredentials();
      if (!configured) return;
      clientId = await drive.resolveDeviceClientId();
    }

    setState(() => _isSyncBusy = true);
    try {
      final prompt = await drive.startDeviceAuth(clientId: clientId);
      if (!mounted) return;

      var cancelled = false;
      final sessionCompleter = Completer<GoogleAuthSession?>();

      unawaited(
        drive
            .pollDeviceAuthToken(
              prompt: prompt,
              clientId: clientId,
              isCancelled: () => cancelled || !mounted,
            )
            .then((session) {
          if (!sessionCompleter.isCompleted) {
            sessionCompleter.complete(session);
          }
          if (mounted && Navigator.of(context, rootNavigator: true).canPop()) {
            Navigator.of(context, rootNavigator: true).pop();
          }
        }).catchError((Object err) {
          if (!sessionCompleter.isCompleted) {
            sessionCompleter.completeError(err);
          }
          if (!cancelled &&
              mounted &&
              Navigator.of(context, rootNavigator: true).canPop()) {
            Navigator.of(context, rootNavigator: true).pop();
          }
        }),
      );

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('Đăng nhập Google trên TV'),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Quét mã QR bằng điện thoại hoặc truy cập:',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 6),
                SelectableText(
                  prompt.verificationUrl,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: QrImageView(
                    data: prompt.verificationUrl,
                    size: 160,
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Nhập mã xác nhận:'),
                const SizedBox(height: 4),
                SelectableText(
                  prompt.userCode,
                  style: Theme.of(ctx).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        letterSpacing: 3,
                      ),
                ),
                const SizedBox(height: 12),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 10),
                    Text('Đang chờ xác nhận trên điện thoại...'),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                cancelled = true;
                Navigator.of(ctx).pop();
              },
              child: const Text('Hủy'),
            ),
          ],
        ),
      );

      final session = await sessionCompleter.future;
      if (!mounted || session == null) return;
      setState(() => _googleSession = session);
      _showMessage('Đã kết nối Google (TV): ${session.email}');
    } on GoogleDriveSyncException catch (e) {
      _showMessage(e.message);
    } catch (e) {
      _showMessage('Lỗi đăng nhập TV: $e');
    } finally {
      if (mounted) setState(() => _isSyncBusy = false);
    }
  }

  Future<void> _handleGoogleSignOut() async {
    if (_isSyncBusy) return;
    setState(() => _isSyncBusy = true);
    try {
      await ref.read(googleDriveSyncServiceProvider).signOut();
      if (!mounted) return;
      setState(() => _googleSession = null);
      _showMessage('Đã đăng xuất tài khoản Google.');
    } finally {
      if (mounted) setState(() => _isSyncBusy = false);
    }
  }

  Future<void> _handleBackupToDrive() async {
    if (_isSyncBusy) return;
    setState(() => _isSyncBusy = true);
    try {
      final drive = ref.read(googleDriveSyncServiceProvider);
      if (_googleSession == null) {
        final session = await drive.signIn();
        if (!mounted) return;
        setState(() => _googleSession = session);
      }
      final bundle = await ref.read(fullBackupServiceProvider).exportBundle();
      final syncedAt = await drive.backupToDrive(bundle);
      await ref
          .read(googleDriveLastSyncProvider.notifier)
          .setValue(syncedAt.toIso8601String());
      _showMessage(
        'Đã sao lưu lên Google Drive (${bundle.history.length} lịch sử, ${bundle.favorites.length} yêu thích).',
      );
    } on GoogleDriveSyncException catch (e) {
      _showMessage(e.message);
    } catch (e) {
      _showMessage('Sao lưu thất bại: $e');
    } finally {
      if (mounted) setState(() => _isSyncBusy = false);
    }
  }

  Future<void> _handleRestoreFromDrive() async {
    if (_isSyncBusy) return;
    setState(() => _isSyncBusy = true);
    try {
      final drive = ref.read(googleDriveSyncServiceProvider);
      if (_googleSession == null) {
        final session = await drive.signIn();
        if (!mounted) return;
        setState(() => _googleSession = session);
      }
      final bundle = await drive.restoreFromDrive();
      if (bundle == null) {
        _showMessage('Chưa có bản sao lưu nào trên Google Drive.');
        return;
      }
      final result = await ref
          .read(fullBackupServiceProvider)
          .importBundle(bundle, merge: true);
      await ref
          .read(googleDriveLastSyncProvider.notifier)
          .setValue(DateTime.now().toIso8601String());
      _showMessage(
        'Đã khôi phục: ${result.syncResult.addedRepos} nguồn mới, '
        '${result.restoredHistory} lịch sử, ${result.restoredFavorites} yêu thích.',
      );
    } on GoogleDriveSyncException catch (e) {
      _showMessage(e.message);
    } catch (e) {
      _showMessage('Khôi phục thất bại: $e');
    } finally {
      if (mounted) setState(() => _isSyncBusy = false);
    }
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
    final driveAutoSync = ref.watch(googleDriveAutoSyncProvider);
    final driveLastSync = ref.watch(googleDriveLastSyncProvider);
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
                      const Icon(Icons.cloud_sync_outlined),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Sao lưu & Đồng bộ dữ liệu',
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
                  leading: CircleAvatar(
                    radius: 18,
                    child: Icon(
                      _googleSession != null
                          ? Icons.account_circle
                          : Icons.login,
                    ),
                  ),
                  title: Text(
                    _googleSession?.displayName ?? 'Tài khoản Google',
                  ),
                  subtitle: Text(
                    _googleSession != null
                        ? '${_googleSession!.email}\nĐồng bộ gần nhất: ${_formatSyncTime(driveLastSync)}'
                        : 'Đăng nhập để đồng bộ nguồn, lịch sử, yêu thích & cài đặt lên Google Drive.',
                  ),
                  trailing: _googleSession != null
                      ? TextButton(
                          onPressed: _isSyncBusy ? null : _handleGoogleSignOut,
                          child: const Text('Đăng xuất'),
                        )
                      : FilledButton.tonal(
                          onPressed: _isSyncBusy ? null : _handleGoogleSignIn,
                          child: const Text('Đăng nhập'),
                        ),
                ),
                if (_googleSession == null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('setting-drive-device-signin'),
                            onPressed: _isSyncBusy
                                ? null
                                : _handleGoogleDeviceSignIn,
                            icon: const Icon(Icons.qr_code_2, size: 18),
                            label: const Text('Đăng nhập TV / QR (Device Flow)'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Cấu hình Client ID cho TV',
                          onPressed: _isSyncBusy
                              ? null
                              : _promptDeviceClientCredentials,
                          icon: const Icon(Icons.tune, size: 20),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isSyncBusy ? null : _handleBackupToDrive,
                          icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                          label: const Text('Sao lưu Drive'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed:
                              _isSyncBusy ? null : _handleRestoreFromDrive,
                          icon:
                              const Icon(Icons.cloud_download_outlined, size: 18),
                          label: const Text('Khôi phục Drive'),
                        ),
                      ),
                    ],
                  ),
                ),
                SwitchListTile(
                  key: const Key('setting-drive-auto-sync'),
                  secondary: const Icon(Icons.sync_outlined),
                  title: const Text('Tự động đồng bộ Google Drive'),
                  subtitle: const Text(
                    'Tự động đồng bộ dữ liệu khi có thay đổi (yêu cầu đã đăng nhập).',
                  ),
                  value: driveAutoSync,
                  onChanged: (value) {
                    ref
                        .read(googleDriveAutoSyncProvider.notifier)
                        .setEnabled(value);
                  },
                ),
                const Divider(height: 1),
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
}
