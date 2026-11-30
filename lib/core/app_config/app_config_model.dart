import '../../shared/models/json_validation.dart';
import '../../shared/models/schema_validation_exception.dart';

export '../../shared/models/schema_validation_exception.dart';

class AppBranding {
  const AppBranding({
    required this.appName,
    this.logoUrl,
    this.accentColor,
  });

  factory AppBranding.fromJson(Map<String, dynamic> json) =>
      _fromJson(json, '');

  static AppBranding _fromJson(Map<String, dynamic> json, String prefix) {
    return AppBranding(
      appName: requireString(json, 'appName', prefix: prefix),
      logoUrl: optionalString(json, 'logoUrl', prefix: prefix),
      accentColor: optionalString(json, 'accentColor', prefix: prefix),
    );
  }

  final String appName;
  final String? logoUrl;
  final String? accentColor;

  Map<String, dynamic> toJson() => {
        'appName': appName,
        if (logoUrl != null) 'logoUrl': logoUrl,
        if (accentColor != null) 'accentColor': accentColor,
      };
}

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.latestVersion,
    required this.minSupportedVersion,
    this.changelog,
    this.downloads = const {},
  });

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) =>
      _fromJson(json, '');

  static AppUpdateInfo _fromJson(Map<String, dynamic> json, String prefix) {
    return AppUpdateInfo(
      latestVersion: requireString(json, 'latestVersion', prefix: prefix),
      minSupportedVersion:
          requireString(json, 'minSupportedVersion', prefix: prefix),
      changelog: optionalString(json, 'changelog', prefix: prefix),
      downloads: optionalStringMap(json, 'downloads', prefix: prefix),
    );
  }

  final String latestVersion;
  final String minSupportedVersion;
  final String? changelog;
  final Map<String, String> downloads;

  Map<String, dynamic> toJson() => {
        'latestVersion': latestVersion,
        'minSupportedVersion': minSupportedVersion,
        if (changelog != null) 'changelog': changelog,
        'downloads': downloads,
      };
}

class AppConfig {
  const AppConfig({
    required this.schemaVersion,
    this.branding,
    this.appUpdate,
  });

  factory AppConfig.fromJson(Map<String, dynamic> json) {
    final schemaVersion = requireInt(json, 'schemaVersion');
    if (schemaVersion != 1) {
      throw SchemaValidationException(
        'schemaVersion',
        'unsupported schemaVersion $schemaVersion (expected 1)',
      );
    }

    final rawBranding = json['branding'];
    final branding = rawBranding == null
        ? null
        : AppBranding._fromJson(asJsonMap(rawBranding, 'branding'), 'branding');

    final rawAppUpdate = json['appUpdate'];
    final appUpdate = rawAppUpdate == null
        ? null
        : AppUpdateInfo._fromJson(
            asJsonMap(rawAppUpdate, 'appUpdate'),
            'appUpdate',
          );

    return AppConfig(
      schemaVersion: schemaVersion,
      branding: branding,
      appUpdate: appUpdate,
    );
  }

  final int schemaVersion;
  final AppBranding? branding;
  final AppUpdateInfo? appUpdate;

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        if (branding != null) 'branding': branding!.toJson(),
        if (appUpdate != null) 'appUpdate': appUpdate!.toJson(),
      };
}
