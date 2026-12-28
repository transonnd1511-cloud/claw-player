import '../../shared/models/json_validation.dart';
import '../../shared/models/schema_validation_exception.dart';

export '../../shared/models/schema_validation_exception.dart';

enum PluginType { movie, comic, novel, iptv, bilingual, sports, short, audiobook }

enum PluginFormat { js, m3u, json }

/// Display grouping metadata declared in `source_repo.json`.
class SourceGroup {
  const SourceGroup({
    required this.id,
    required this.name,
  });

  factory SourceGroup.fromJson(Map<String, dynamic> json) =>
      _fromJson(json, '');

  static SourceGroup _fromJson(Map<String, dynamic> json, String prefix) {
    return SourceGroup(
      id: requireString(json, 'id', prefix: prefix, nonEmpty: true),
      name: requireString(json, 'name', prefix: prefix, nonEmpty: true),
    );
  }

  final String id;
  final String name;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
      };
}

class PluginManifest {
  const PluginManifest({
    required this.id,
    required this.name,
    required this.type,
    this.group,
    this.isExtended = false,
    this.showInContinueWatching = true,
    required this.version,
    this.iconUrl,
    this.format = PluginFormat.js,
    required this.entryUrl,
    this.config = const {},
  });

  factory PluginManifest.fromJson(Map<String, dynamic> json) =>
      _fromJson(json, '');

  static PluginManifest _fromJson(Map<String, dynamic> json, String prefix) {
    final typeRaw = requireString(json, 'type', prefix: prefix);
    final type = _parseEnum(
      PluginType.values,
      typeRaw,
      joinFieldPath(prefix, 'type'),
    );

    final formatRaw = optionalString(json, 'format', prefix: prefix);
    final format = formatRaw == null
        ? PluginFormat.js
        : _parseEnum(
            PluginFormat.values,
            formatRaw,
            joinFieldPath(prefix, 'format'),
          );

    if ((format == PluginFormat.m3u || format == PluginFormat.json) &&
        type != PluginType.iptv) {
      throw SchemaValidationException(
        joinFieldPath(prefix, 'format'),
        'format "${format.name}" is only supported for "iptv" plugins',
      );
    }

    final rawConfig = json['config'];
    final config = rawConfig == null
        ? const <String, dynamic>{}
        : Map<String, dynamic>.unmodifiable(
            asJsonMap(rawConfig, joinFieldPath(prefix, 'config')),
          );

    return PluginManifest(
      id: requireString(json, 'id', prefix: prefix),
      name: requireString(json, 'name', prefix: prefix),
      type: type,
      group: optionalString(json, 'group', prefix: prefix),
      isExtended: optionalBool(json, 'isExtended', prefix: prefix) ||
          optionalBool(json, 'isAdult', prefix: prefix) ||
          optionalBool(json, 'nsfw', prefix: prefix),
      showInContinueWatching: json['showInContinueWatching'] is bool
          ? json['showInContinueWatching'] as bool
          : true,
      version: requireString(json, 'version', prefix: prefix),
      iconUrl: optionalString(json, 'iconUrl', prefix: prefix),
      format: format,
      entryUrl: requireString(json, 'entryUrl', prefix: prefix, nonEmpty: true),
      config: config,
    );
  }

  static T _parseEnum<T extends Enum>(List<T> values, String raw, String field) {
    for (final value in values) {
      if (value.name == raw) {
        return value;
      }
    }
    final allowed = values.map((v) => '"${v.name}"').join(', ');
    throw SchemaValidationException(field, 'must be one of $allowed, got "$raw"');
  }

  final String id;
  final String name;
  final PluginType type;
  final String? group;
  final bool isExtended;
  final bool showInContinueWatching;
  final String version;
  final String? iconUrl;
  final PluginFormat format;
  final String entryUrl;
  final Map<String, dynamic> config;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type.name,
        if (group != null && group!.isNotEmpty) 'group': group,
        if (isExtended) 'isExtended': isExtended,
        if (!showInContinueWatching)
          'showInContinueWatching': showInContinueWatching,
        'version': version,
        if (iconUrl != null) 'iconUrl': iconUrl,
        'format': format.name,
        'entryUrl': entryUrl,
        'config': config,
      };
}

class SourceRepo {
  const SourceRepo({
    required this.schemaVersion,
    required this.repoId,
    required this.repoName,
    this.author,
    this.lockVersion = false,
    this.isExtended = false,
    this.showInContinueWatching = true,
    required this.sourceUrl,
    this.groups = const [],
    required this.plugins,
  });

  factory SourceRepo.fromJson(
    Map<String, dynamic> json, {
    String? sourceUrl,
  }) {
    final schemaVersion = requireInt(json, 'schemaVersion');
    if (schemaVersion != 1) {
      throw SchemaValidationException(
        'schemaVersion',
        'unsupported schemaVersion $schemaVersion (expected 1)',
      );
    }

    final resolvedSourceUrl =
        sourceUrl ?? optionalString(json, 'sourceUrl') ?? '';

    final rawGroups = json['groups'];
    final groups = rawGroups == null
        ? const <SourceGroup>[]
        : parseModelList(json, 'groups', SourceGroup._fromJson);

    return SourceRepo(
      schemaVersion: schemaVersion,
      repoId: requireString(json, 'repoId'),
      repoName: requireString(json, 'repoName'),
      author: optionalString(json, 'author'),
      lockVersion: optionalBool(json, 'lockVersion'),
      isExtended: optionalBool(json, 'isExtended') ||
          optionalBool(json, 'isAdult') ||
          optionalBool(json, 'nsfw'),
      showInContinueWatching: json['showInContinueWatching'] is bool
          ? json['showInContinueWatching'] as bool
          : true,
      sourceUrl: resolvedSourceUrl,
      groups: groups,
      plugins: parseModelList(json, 'plugins', PluginManifest._fromJson),
    );
  }

  final int schemaVersion;
  final String repoId;
  final String repoName;
  final String? author;
  final bool lockVersion;
  final bool isExtended;
  final bool showInContinueWatching;
  final String sourceUrl;
  final List<SourceGroup> groups;
  final List<PluginManifest> plugins;

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        'repoId': repoId,
        'repoName': repoName,
        if (author != null) 'author': author,
        if (lockVersion) 'lockVersion': lockVersion,
        if (isExtended) 'isExtended': isExtended,
        if (!showInContinueWatching)
          'showInContinueWatching': showInContinueWatching,
        if (sourceUrl.isNotEmpty) 'sourceUrl': sourceUrl,
        if (groups.isNotEmpty) 'groups': groups.map((g) => g.toJson()).toList(),
        'plugins': plugins.map((p) => p.toJson()).toList(),
      };
}
