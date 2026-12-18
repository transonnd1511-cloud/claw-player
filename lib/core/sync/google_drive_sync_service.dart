import 'dart:async';
import 'dart:convert';

import 'package:claw_media/core/repo_manager/full_backup_service.dart';
import 'package:claw_media/core/storage/app_preferences.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Metadata for a backup file stored in Google Drive `appDataFolder`.
class DriveBackupMetadata {
  const DriveBackupMetadata({
    required this.fileId,
    required this.modifiedTime,
    this.sizeBytes,
  });

  final String fileId;
  final DateTime modifiedTime;
  final int? sizeBytes;
}

/// Active Google session (either standard Google Sign-In or OAuth Device Flow).
class GoogleAuthSession {
  const GoogleAuthSession({
    required this.email,
    this.displayName,
    required this.isDeviceFlow,
  });

  final String email;
  final String? displayName;
  final bool isDeviceFlow;
}

/// Device code & verification URL returned by Google's OAuth Device endpoint.
class DeviceAuthPrompt {
  const DeviceAuthPrompt({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUrl,
    required this.expiresIn,
    required this.intervalSeconds,
  });

  final String deviceCode;
  final String userCode;
  final String verificationUrl;
  final int expiresIn;
  final int intervalSeconds;
}

/// Exception thrown when Google Sign-In, Device Auth, or Google Drive sync fails.
class GoogleDriveSyncException implements Exception {
  const GoogleDriveSyncException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Syncs [FullBackupBundle] to the user's hidden Google Drive `appDataFolder`.
///
/// Supports both:
/// - Standard Android/iOS `google_sign_in`
/// - OAuth 2.0 Device Authorization Grant for Smart TV / Android TV / no-GMS devices
class GoogleDriveSyncService {
  GoogleDriveSyncService(
    this._dio,
    this._preferences, {
    GoogleSignIn? googleSignIn,
    this.defaultDeviceClientId = '',
    this.defaultDeviceClientSecret = '',
  }) : _googleSignIn = googleSignIn ??
            GoogleSignIn(
              scopes: const ['https://www.googleapis.com/auth/drive.appdata'],
            );

  static const String backupFileName = 'claw_media_backup.json';
  static const String _driveFilesUrl =
      'https://www.googleapis.com/drive/v3/files';
  static const String _driveUploadUrl =
      'https://www.googleapis.com/upload/drive/v3/files';
  static const String _deviceCodeUrl =
      'https://oauth2.googleapis.com/device/code';
  static const String _oauthTokenUrl = 'https://oauth2.googleapis.com/token';
  static const String _userInfoUrl =
      'https://www.googleapis.com/oauth2/v2/userinfo';
  static const String _deviceScopes =
      'https://www.googleapis.com/auth/drive.appdata '
      'https://www.googleapis.com/auth/userinfo.email';

  final Dio _dio;
  final AppPreferences _preferences;
  final GoogleSignIn _googleSignIn;
  final String defaultDeviceClientId;
  final String defaultDeviceClientSecret;

  String? _deviceAccessToken;
  DateTime? _deviceTokenExpiresAt;
  String? _deviceRefreshToken;
  String? _deviceEmail;

  GoogleSignInAccount? get currentUser => _googleSignIn.currentUser;

  /// Returns the currently active Google session, or `null` if signed out.
  GoogleAuthSession? get currentSession {
    final gmsUser = _googleSignIn.currentUser;
    if (gmsUser != null) {
      return GoogleAuthSession(
        email: gmsUser.email,
        displayName: gmsUser.displayName,
        isDeviceFlow: false,
      );
    }
    final refresh = _deviceRefreshToken;
    if (refresh != null && refresh.isNotEmpty) {
      return GoogleAuthSession(
        email: (_deviceEmail != null && _deviceEmail!.isNotEmpty)
            ? _deviceEmail!
            : 'Google TV Account',
        displayName: 'Google (TV / Device)',
        isDeviceFlow: true,
      );
    }
    return null;
  }

  /// Resolves the configured OAuth Client ID (TV / Limited Input) from
  /// compile-time env/`.env` or saved [AppPreferences].
  Future<String> resolveDeviceClientId() async {
    if (defaultDeviceClientId.trim().isNotEmpty) {
      return defaultDeviceClientId.trim();
    }
    return (await _preferences.readStringSetting(
      AppPreferences.keyGoogleDeviceClientId,
    ))
        .trim();
  }

  /// Resolves the configured OAuth Client Secret (if any).
  Future<String> resolveDeviceClientSecret() async {
    if (defaultDeviceClientSecret.trim().isNotEmpty) {
      return defaultDeviceClientSecret.trim();
    }
    return (await _preferences.readStringSetting(
      AppPreferences.keyGoogleDeviceClientSecret,
    ))
        .trim();
  }

  /// Saves custom OAuth Client ID & Secret in [AppPreferences].
  Future<void> saveDeviceClientCredentials({
    required String clientId,
    String clientSecret = '',
  }) async {
    await _preferences.writeStringSetting(
      AppPreferences.keyGoogleDeviceClientId,
      clientId.trim(),
    );
    await _preferences.writeStringSetting(
      AppPreferences.keyGoogleDeviceClientSecret,
      clientSecret.trim(),
    );
  }

  /// Attempts to restore either a `google_sign_in` session or a persisted
  /// Device Flow refresh token.
  Future<GoogleAuthSession?> restoreSession() async {
    try {
      final gms = await _googleSignIn.signInSilently();
      if (gms != null) {
        return GoogleAuthSession(
          email: gms.email,
          displayName: gms.displayName,
          isDeviceFlow: false,
        );
      }
    } catch (_) {
      // Ignore GMS errors on TV boxes without Google Play Services.
    }

    final savedRefresh = await _preferences.readStringSetting(
      AppPreferences.keyGoogleDeviceRefreshToken,
    );
    if (savedRefresh.isNotEmpty) {
      _deviceRefreshToken = savedRefresh;
      _deviceEmail = await _preferences.readStringSetting(
        AppPreferences.keyGoogleDeviceUserEmail,
      );
      return currentSession;
    }
    return null;
  }

  Future<GoogleAuthSession> signIn() async {
    try {
      final account = await _googleSignIn.signIn();
      if (account == null) {
        throw const GoogleDriveSyncException('Đã hủy đăng nhập Google.');
      }
      return GoogleAuthSession(
        email: account.email,
        displayName: account.displayName,
        isDeviceFlow: false,
      );
    } on PlatformException catch (e) {
      final detail = '${e.code} ${e.message ?? ''}'.toLowerCase();
      if (detail.contains('sign_in_failed') ||
          detail.contains('10:') ||
          detail.contains('apiexception: 10')) {
        throw const GoogleDriveSyncException(
          'Đăng nhập Google thất bại (ApiException: 10). '
          'Trên điện thoại cần cấu hình OAuth Client ID với SHA-1, hoặc dùng '
          '"Đăng nhập TV / QR" cho Smart TV.',
        );
      }
      throw GoogleDriveSyncException(
        'Không thể đăng nhập Google: ${e.message ?? e.code}',
      );
    }
  }

  /// Step 1 of OAuth 2.0 Device Flow: requests a short user code & verification URL.
  Future<DeviceAuthPrompt> startDeviceAuth({String? clientId}) async {
    final resolvedId = (clientId ?? await resolveDeviceClientId()).trim();
    if (resolvedId.isEmpty) {
      throw const GoogleDriveSyncException(
        'Chưa cấu hình Google TV OAuth Client ID.',
      );
    }
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        _deviceCodeUrl,
        data: {
          'client_id': resolvedId,
          'scope': _deviceScopes,
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      final data = response.data;
      if (data == null ||
          data['device_code'] == null ||
          data['user_code'] == null) {
        throw const GoogleDriveSyncException(
          'Google không trả về mã xác thực thiết bị.',
        );
      }
      return DeviceAuthPrompt(
        deviceCode: data['device_code'].toString(),
        userCode: data['user_code'].toString(),
        verificationUrl: (data['verification_url'] ??
                data['verification_uri'] ??
                'https://www.google.com/device')
            .toString(),
        expiresIn: (data['expires_in'] as num?)?.toInt() ?? 1800,
        intervalSeconds: (data['interval'] as num?)?.toInt() ?? 5,
      );
    } on DioException catch (e) {
      throw GoogleDriveSyncException(_formatOAuthDioError(e));
    }
  }

  /// Step 2 of OAuth 2.0 Device Flow: polls until the user approves on another device.
  Future<GoogleAuthSession> pollDeviceAuthToken({
    required DeviceAuthPrompt prompt,
    String? clientId,
    String? clientSecret,
    bool Function()? isCancelled,
  }) async {
    final resolvedId = (clientId ?? await resolveDeviceClientId()).trim();
    final resolvedSecret =
        (clientSecret ?? await resolveDeviceClientSecret()).trim();
    var interval = prompt.intervalSeconds.clamp(2, 30);
    final deadline = DateTime.now().add(Duration(seconds: prompt.expiresIn));

    while (DateTime.now().isBefore(deadline)) {
      if (isCancelled?.call() == true) {
        throw const GoogleDriveSyncException('Đã hủy đăng nhập TV.');
      }
      await Future<void>.delayed(Duration(seconds: interval));
      if (isCancelled?.call() == true) {
        throw const GoogleDriveSyncException('Đã hủy đăng nhập TV.');
      }

      try {
        final response = await _dio.post<Map<String, dynamic>>(
          _oauthTokenUrl,
          data: {
            'client_id': resolvedId,
            if (resolvedSecret.isNotEmpty) 'client_secret': resolvedSecret,
            'device_code': prompt.deviceCode,
            'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
          },
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
            validateStatus: (status) => status != null && status < 500,
          ),
        );
        final data = response.data ?? const <String, dynamic>{};
        final error = data['error']?.toString();
        if (error == null && data['access_token'] != null) {
          final accessToken = data['access_token'].toString();
          final refreshToken = data['refresh_token']?.toString() ?? '';
          final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;

          _deviceAccessToken = accessToken;
          _deviceTokenExpiresAt =
              DateTime.now().add(Duration(seconds: expiresIn - 60));
          if (refreshToken.isNotEmpty) {
            _deviceRefreshToken = refreshToken;
            await _preferences.writeStringSetting(
              AppPreferences.keyGoogleDeviceRefreshToken,
              refreshToken,
            );
          }

          final email = await _fetchDeviceUserEmail(accessToken);
          if (email != null && email.isNotEmpty) {
            _deviceEmail = email;
            await _preferences.writeStringSetting(
              AppPreferences.keyGoogleDeviceUserEmail,
              email,
            );
          }

          return GoogleAuthSession(
            email: _deviceEmail ?? 'Google TV Account',
            displayName: 'Google (TV / Device)',
            isDeviceFlow: true,
          );
        }

        switch (error) {
          case 'authorization_pending':
            continue;
          case 'slow_down':
            interval += 5;
            continue;
          case 'access_denied':
            throw const GoogleDriveSyncException(
              'Bạn đã từ chối quyền truy cập trên điện thoại.',
            );
          case 'expired_token':
            throw const GoogleDriveSyncException(
              'Mã xác nhận đã hết hạn. Vui lòng thử lại.',
            );
          default:
            final desc = data['error_description']?.toString() ?? error ?? '';
            throw GoogleDriveSyncException('Xác thực TV thất bại: $desc');
        }
      } on DioException catch (e) {
        throw GoogleDriveSyncException(_formatOAuthDioError(e));
      }
    }

    throw const GoogleDriveSyncException(
      'Hết thời gian chờ xác nhận. Vui lòng thử lại.',
    );
  }

  Future<String?> _fetchDeviceUserEmail(String accessToken) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        _userInfoUrl,
        options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
      );
      return res.data?['email']?.toString();
    } catch (_) {
      return null;
    }
  }

  Future<String> _refreshDeviceAccessToken() async {
    final refreshToken = _deviceRefreshToken ??
        await _preferences.readStringSetting(
          AppPreferences.keyGoogleDeviceRefreshToken,
        );
    if (refreshToken.isEmpty) {
      throw const GoogleDriveSyncException('Phiên đăng nhập TV đã hết hạn.');
    }
    final clientId = await resolveDeviceClientId();
    if (clientId.isEmpty) {
      throw const GoogleDriveSyncException(
        'Thiếu Google TV OAuth Client ID để làm mới token.',
      );
    }
    final clientSecret = await resolveDeviceClientSecret();

    try {
      final res = await _dio.post<Map<String, dynamic>>(
        _oauthTokenUrl,
        data: {
          'client_id': clientId,
          if (clientSecret.isNotEmpty) 'client_secret': clientSecret,
          'refresh_token': refreshToken,
          'grant_type': 'refresh_token',
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      final token = res.data?['access_token']?.toString() ?? '';
      if (token.isEmpty) {
        throw const GoogleDriveSyncException(
          'Không thể làm mới token Google Drive.',
        );
      }
      final expiresIn = (res.data?['expires_in'] as num?)?.toInt() ?? 3600;
      _deviceAccessToken = token;
      _deviceTokenExpiresAt =
          DateTime.now().add(Duration(seconds: expiresIn - 60));
      return token;
    } on DioException catch (e) {
      throw GoogleDriveSyncException(_formatOAuthDioError(e));
    }
  }

  Future<void> signOut() async {
    try {
      await _googleSignIn.signOut();
    } catch (_) {
      // Ignore on devices without GMS.
    }
    _deviceAccessToken = null;
    _deviceTokenExpiresAt = null;
    _deviceRefreshToken = null;
    _deviceEmail = null;
    await _preferences.writeStringSetting(
      AppPreferences.keyGoogleDeviceRefreshToken,
      '',
    );
    await _preferences.writeStringSetting(
      AppPreferences.keyGoogleDeviceUserEmail,
      '',
    );
  }

  Future<Map<String, String>> _authHeaders() async {
    final gmsUser = _googleSignIn.currentUser;
    if (gmsUser != null) {
      final headers = await gmsUser.authHeaders;
      if (headers.isNotEmpty) return headers;
    }

    if (_deviceRefreshToken != null && _deviceRefreshToken!.isNotEmpty) {
      final validCached = _deviceAccessToken != null &&
          _deviceTokenExpiresAt != null &&
          DateTime.now().isBefore(_deviceTokenExpiresAt!);
      final token = validCached
          ? _deviceAccessToken!
          : await _refreshDeviceAccessToken();
      return {'Authorization': 'Bearer $token'};
    }

    final restored = await restoreSession();
    if (restored != null) {
      return _authHeaders();
    }

    throw const GoogleDriveSyncException(
      'Chưa đăng nhập tài khoản Google.',
    );
  }

  /// Returns metadata of the latest backup in `appDataFolder`, or `null` if none exists.
  Future<DriveBackupMetadata?> getRemoteBackupMetadata() async {
    final headers = await _authHeaders();
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        _driveFilesUrl,
        queryParameters: {
          'spaces': 'appDataFolder',
          'q': "name = '$backupFileName' and trashed = false",
          'fields': 'files(id, name, modifiedTime, size)',
          'orderBy': 'modifiedTime desc',
          'pageSize': 1,
        },
        options: Options(headers: headers),
      );
      final files = response.data?['files'];
      if (files is! List || files.isEmpty) {
        return null;
      }
      final first = files.first;
      if (first is! Map) return null;
      final fileId = (first['id'] ?? '').toString();
      if (fileId.isEmpty) return null;
      final modified =
          DateTime.tryParse((first['modifiedTime'] ?? '').toString()) ??
              DateTime.now();
      final size = int.tryParse((first['size'] ?? '').toString());
      return DriveBackupMetadata(
        fileId: fileId,
        modifiedTime: modified.toLocal(),
        sizeBytes: size,
      );
    } on DioException catch (e) {
      throw GoogleDriveSyncException(_formatDioError(e));
    }
  }

  /// Uploads [bundle] to Google Drive `appDataFolder` (updating existing file if present).
  Future<DateTime> backupToDrive(FullBackupBundle bundle) async {
    final headers = await _authHeaders();
    final jsonPayload = jsonEncode(bundle.toJson());
    final existing = await getRemoteBackupMetadata();

    try {
      if (existing != null) {
        await _dio.patch<dynamic>(
          '$_driveUploadUrl/${existing.fileId}',
          queryParameters: {'uploadType': 'media'},
          data: jsonPayload,
          options: Options(
            headers: {
              ...headers,
              'Content-Type': 'application/json; charset=UTF-8',
            },
          ),
        );
      } else {
        const boundary = 'claw_media_drive_boundary';
        final metadataJson = jsonEncode({
          'name': backupFileName,
          'parents': ['appDataFolder'],
          'mimeType': 'application/json',
        });
        final multipartBody = '--$boundary\r\n'
            'Content-Type: application/json; charset=UTF-8\r\n\r\n'
            '$metadataJson\r\n'
            '--$boundary\r\n'
            'Content-Type: application/json; charset=UTF-8\r\n\r\n'
            '$jsonPayload\r\n'
            '--$boundary--\r\n';
        await _dio.post<dynamic>(
          _driveUploadUrl,
          queryParameters: {'uploadType': 'multipart'},
          data: multipartBody,
          options: Options(
            headers: {
              ...headers,
              'Content-Type': 'multipart/related; boundary=$boundary',
            },
          ),
        );
      }
      return DateTime.now();
    } on DioException catch (e) {
      throw GoogleDriveSyncException(_formatDioError(e));
    }
  }

  /// Downloads and decodes the latest [FullBackupBundle] from Google Drive `appDataFolder`.
  Future<FullBackupBundle?> restoreFromDrive() async {
    final headers = await _authHeaders();
    final existing = await getRemoteBackupMetadata();
    if (existing == null) {
      return null;
    }

    try {
      final response = await _dio.get<String>(
        '$_driveFilesUrl/${existing.fileId}',
        queryParameters: {'alt': 'media'},
        options: Options(
          headers: headers,
          responseType: ResponseType.plain,
        ),
      );
      final raw = response.data;
      if (raw == null || raw.trim().isEmpty) {
        return null;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const GoogleDriveSyncException(
          'Dữ liệu sao lưu trên Google Drive không hợp lệ.',
        );
      }
      return FullBackupBundle.fromJson(
        decoded.map((k, v) => MapEntry(k.toString(), v)),
      );
    } on DioException catch (e) {
      throw GoogleDriveSyncException(_formatDioError(e));
    }
  }

  String _formatDioError(DioException e) {
    final status = e.response?.statusCode;
    if (status == 401 || status == 403) {
      return 'Không có quyền truy cập Google Drive (HTTP $status). '
          'Hãy kiểm tra Google Drive API đã được bật và thử đăng nhập lại.';
    }
    return 'Lỗi kết nối Google Drive: ${e.message ?? 'Không xác định'}';
  }

  String _formatOAuthDioError(DioException e) {
    final data = e.response?.data;
    if (data is Map && data['error_description'] != null) {
      return 'Lỗi OAuth Google: ${data['error_description']}';
    }
    return 'Lỗi kết nối OAuth Google: ${e.message ?? 'Không xác định'}';
  }
}
