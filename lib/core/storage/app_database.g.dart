// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $RepositoriesTable extends Repositories
    with TableInfo<$RepositoriesTable, Repository> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RepositoriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _urlMeta = const VerificationMeta('url');
  @override
  late final GeneratedColumn<String> url = GeneratedColumn<String>(
    'url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _repoIdMeta = const VerificationMeta('repoId');
  @override
  late final GeneratedColumn<String> repoId = GeneratedColumn<String>(
    'repo_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _repoNameMeta = const VerificationMeta(
    'repoName',
  );
  @override
  late final GeneratedColumn<String> repoName = GeneratedColumn<String>(
    'repo_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authorMeta = const VerificationMeta('author');
  @override
  late final GeneratedColumn<String> author = GeneratedColumn<String>(
    'author',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _etagMeta = const VerificationMeta('etag');
  @override
  late final GeneratedColumn<String> etag = GeneratedColumn<String>(
    'etag',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _enabledMeta = const VerificationMeta(
    'enabled',
  );
  @override
  late final GeneratedColumn<bool> enabled = GeneratedColumn<bool>(
    'enabled',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("enabled" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _lastSyncedAtMeta = const VerificationMeta(
    'lastSyncedAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastSyncedAt = GeneratedColumn<DateTime>(
    'last_synced_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _rawManifestJsonMeta = const VerificationMeta(
    'rawManifestJson',
  );
  @override
  late final GeneratedColumn<String> rawManifestJson = GeneratedColumn<String>(
    'raw_manifest_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    url,
    repoId,
    repoName,
    author,
    etag,
    enabled,
    lastSyncedAt,
    rawManifestJson,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'repositories';
  @override
  VerificationContext validateIntegrity(
    Insertable<Repository> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('url')) {
      context.handle(
        _urlMeta,
        url.isAcceptableOrUnknown(data['url']!, _urlMeta),
      );
    } else if (isInserting) {
      context.missing(_urlMeta);
    }
    if (data.containsKey('repo_id')) {
      context.handle(
        _repoIdMeta,
        repoId.isAcceptableOrUnknown(data['repo_id']!, _repoIdMeta),
      );
    } else if (isInserting) {
      context.missing(_repoIdMeta);
    }
    if (data.containsKey('repo_name')) {
      context.handle(
        _repoNameMeta,
        repoName.isAcceptableOrUnknown(data['repo_name']!, _repoNameMeta),
      );
    } else if (isInserting) {
      context.missing(_repoNameMeta);
    }
    if (data.containsKey('author')) {
      context.handle(
        _authorMeta,
        author.isAcceptableOrUnknown(data['author']!, _authorMeta),
      );
    }
    if (data.containsKey('etag')) {
      context.handle(
        _etagMeta,
        etag.isAcceptableOrUnknown(data['etag']!, _etagMeta),
      );
    }
    if (data.containsKey('enabled')) {
      context.handle(
        _enabledMeta,
        enabled.isAcceptableOrUnknown(data['enabled']!, _enabledMeta),
      );
    }
    if (data.containsKey('last_synced_at')) {
      context.handle(
        _lastSyncedAtMeta,
        lastSyncedAt.isAcceptableOrUnknown(
          data['last_synced_at']!,
          _lastSyncedAtMeta,
        ),
      );
    }
    if (data.containsKey('raw_manifest_json')) {
      context.handle(
        _rawManifestJsonMeta,
        rawManifestJson.isAcceptableOrUnknown(
          data['raw_manifest_json']!,
          _rawManifestJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_rawManifestJsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {url};
  @override
  Repository map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Repository(
      url: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}url'],
      )!,
      repoId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}repo_id'],
      )!,
      repoName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}repo_name'],
      )!,
      author: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author'],
      ),
      etag: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}etag'],
      ),
      enabled: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}enabled'],
      )!,
      lastSyncedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_synced_at'],
      ),
      rawManifestJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}raw_manifest_json'],
      )!,
    );
  }

  @override
  $RepositoriesTable createAlias(String alias) {
    return $RepositoriesTable(attachedDatabase, alias);
  }
}

class Repository extends DataClass implements Insertable<Repository> {
  final String url;
  final String repoId;
  final String repoName;
  final String? author;
  final String? etag;
  final bool enabled;
  final DateTime? lastSyncedAt;
  final String rawManifestJson;
  const Repository({
    required this.url,
    required this.repoId,
    required this.repoName,
    this.author,
    this.etag,
    required this.enabled,
    this.lastSyncedAt,
    required this.rawManifestJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['url'] = Variable<String>(url);
    map['repo_id'] = Variable<String>(repoId);
    map['repo_name'] = Variable<String>(repoName);
    if (!nullToAbsent || author != null) {
      map['author'] = Variable<String>(author);
    }
    if (!nullToAbsent || etag != null) {
      map['etag'] = Variable<String>(etag);
    }
    map['enabled'] = Variable<bool>(enabled);
    if (!nullToAbsent || lastSyncedAt != null) {
      map['last_synced_at'] = Variable<DateTime>(lastSyncedAt);
    }
    map['raw_manifest_json'] = Variable<String>(rawManifestJson);
    return map;
  }

  RepositoriesCompanion toCompanion(bool nullToAbsent) {
    return RepositoriesCompanion(
      url: Value(url),
      repoId: Value(repoId),
      repoName: Value(repoName),
      author: author == null && nullToAbsent
          ? const Value.absent()
          : Value(author),
      etag: etag == null && nullToAbsent ? const Value.absent() : Value(etag),
      enabled: Value(enabled),
      lastSyncedAt: lastSyncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastSyncedAt),
      rawManifestJson: Value(rawManifestJson),
    );
  }

  factory Repository.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Repository(
      url: serializer.fromJson<String>(json['url']),
      repoId: serializer.fromJson<String>(json['repoId']),
      repoName: serializer.fromJson<String>(json['repoName']),
      author: serializer.fromJson<String?>(json['author']),
      etag: serializer.fromJson<String?>(json['etag']),
      enabled: serializer.fromJson<bool>(json['enabled']),
      lastSyncedAt: serializer.fromJson<DateTime?>(json['lastSyncedAt']),
      rawManifestJson: serializer.fromJson<String>(json['rawManifestJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'url': serializer.toJson<String>(url),
      'repoId': serializer.toJson<String>(repoId),
      'repoName': serializer.toJson<String>(repoName),
      'author': serializer.toJson<String?>(author),
      'etag': serializer.toJson<String?>(etag),
      'enabled': serializer.toJson<bool>(enabled),
      'lastSyncedAt': serializer.toJson<DateTime?>(lastSyncedAt),
      'rawManifestJson': serializer.toJson<String>(rawManifestJson),
    };
  }

  Repository copyWith({
    String? url,
    String? repoId,
    String? repoName,
    Value<String?> author = const Value.absent(),
    Value<String?> etag = const Value.absent(),
    bool? enabled,
    Value<DateTime?> lastSyncedAt = const Value.absent(),
    String? rawManifestJson,
  }) => Repository(
    url: url ?? this.url,
    repoId: repoId ?? this.repoId,
    repoName: repoName ?? this.repoName,
    author: author.present ? author.value : this.author,
    etag: etag.present ? etag.value : this.etag,
    enabled: enabled ?? this.enabled,
    lastSyncedAt: lastSyncedAt.present ? lastSyncedAt.value : this.lastSyncedAt,
    rawManifestJson: rawManifestJson ?? this.rawManifestJson,
  );
  Repository copyWithCompanion(RepositoriesCompanion data) {
    return Repository(
      url: data.url.present ? data.url.value : this.url,
      repoId: data.repoId.present ? data.repoId.value : this.repoId,
      repoName: data.repoName.present ? data.repoName.value : this.repoName,
      author: data.author.present ? data.author.value : this.author,
      etag: data.etag.present ? data.etag.value : this.etag,
      enabled: data.enabled.present ? data.enabled.value : this.enabled,
      lastSyncedAt: data.lastSyncedAt.present
          ? data.lastSyncedAt.value
          : this.lastSyncedAt,
      rawManifestJson: data.rawManifestJson.present
          ? data.rawManifestJson.value
          : this.rawManifestJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Repository(')
          ..write('url: $url, ')
          ..write('repoId: $repoId, ')
          ..write('repoName: $repoName, ')
          ..write('author: $author, ')
          ..write('etag: $etag, ')
          ..write('enabled: $enabled, ')
          ..write('lastSyncedAt: $lastSyncedAt, ')
          ..write('rawManifestJson: $rawManifestJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    url,
    repoId,
    repoName,
    author,
    etag,
    enabled,
    lastSyncedAt,
    rawManifestJson,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Repository &&
          other.url == this.url &&
          other.repoId == this.repoId &&
          other.repoName == this.repoName &&
          other.author == this.author &&
          other.etag == this.etag &&
          other.enabled == this.enabled &&
          other.lastSyncedAt == this.lastSyncedAt &&
          other.rawManifestJson == this.rawManifestJson);
}

class RepositoriesCompanion extends UpdateCompanion<Repository> {
  final Value<String> url;
  final Value<String> repoId;
  final Value<String> repoName;
  final Value<String?> author;
  final Value<String?> etag;
  final Value<bool> enabled;
  final Value<DateTime?> lastSyncedAt;
  final Value<String> rawManifestJson;
  final Value<int> rowid;
  const RepositoriesCompanion({
    this.url = const Value.absent(),
    this.repoId = const Value.absent(),
    this.repoName = const Value.absent(),
    this.author = const Value.absent(),
    this.etag = const Value.absent(),
    this.enabled = const Value.absent(),
    this.lastSyncedAt = const Value.absent(),
    this.rawManifestJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RepositoriesCompanion.insert({
    required String url,
    required String repoId,
    required String repoName,
    this.author = const Value.absent(),
    this.etag = const Value.absent(),
    this.enabled = const Value.absent(),
    this.lastSyncedAt = const Value.absent(),
    required String rawManifestJson,
    this.rowid = const Value.absent(),
  }) : url = Value(url),
       repoId = Value(repoId),
       repoName = Value(repoName),
       rawManifestJson = Value(rawManifestJson);
  static Insertable<Repository> custom({
    Expression<String>? url,
    Expression<String>? repoId,
    Expression<String>? repoName,
    Expression<String>? author,
    Expression<String>? etag,
    Expression<bool>? enabled,
    Expression<DateTime>? lastSyncedAt,
    Expression<String>? rawManifestJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (url != null) 'url': url,
      if (repoId != null) 'repo_id': repoId,
      if (repoName != null) 'repo_name': repoName,
      if (author != null) 'author': author,
      if (etag != null) 'etag': etag,
      if (enabled != null) 'enabled': enabled,
      if (lastSyncedAt != null) 'last_synced_at': lastSyncedAt,
      if (rawManifestJson != null) 'raw_manifest_json': rawManifestJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RepositoriesCompanion copyWith({
    Value<String>? url,
    Value<String>? repoId,
    Value<String>? repoName,
    Value<String?>? author,
    Value<String?>? etag,
    Value<bool>? enabled,
    Value<DateTime?>? lastSyncedAt,
    Value<String>? rawManifestJson,
    Value<int>? rowid,
  }) {
    return RepositoriesCompanion(
      url: url ?? this.url,
      repoId: repoId ?? this.repoId,
      repoName: repoName ?? this.repoName,
      author: author ?? this.author,
      etag: etag ?? this.etag,
      enabled: enabled ?? this.enabled,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      rawManifestJson: rawManifestJson ?? this.rawManifestJson,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (url.present) {
      map['url'] = Variable<String>(url.value);
    }
    if (repoId.present) {
      map['repo_id'] = Variable<String>(repoId.value);
    }
    if (repoName.present) {
      map['repo_name'] = Variable<String>(repoName.value);
    }
    if (author.present) {
      map['author'] = Variable<String>(author.value);
    }
    if (etag.present) {
      map['etag'] = Variable<String>(etag.value);
    }
    if (enabled.present) {
      map['enabled'] = Variable<bool>(enabled.value);
    }
    if (lastSyncedAt.present) {
      map['last_synced_at'] = Variable<DateTime>(lastSyncedAt.value);
    }
    if (rawManifestJson.present) {
      map['raw_manifest_json'] = Variable<String>(rawManifestJson.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RepositoriesCompanion(')
          ..write('url: $url, ')
          ..write('repoId: $repoId, ')
          ..write('repoName: $repoName, ')
          ..write('author: $author, ')
          ..write('etag: $etag, ')
          ..write('enabled: $enabled, ')
          ..write('lastSyncedAt: $lastSyncedAt, ')
          ..write('rawManifestJson: $rawManifestJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PluginsCacheTable extends PluginsCache
    with TableInfo<$PluginsCacheTable, PluginsCacheData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PluginsCacheTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _repoUrlMeta = const VerificationMeta(
    'repoUrl',
  );
  @override
  late final GeneratedColumn<String> repoUrl = GeneratedColumn<String>(
    'repo_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pluginIdMeta = const VerificationMeta(
    'pluginId',
  );
  @override
  late final GeneratedColumn<String> pluginId = GeneratedColumn<String>(
    'plugin_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _formatMeta = const VerificationMeta('format');
  @override
  late final GeneratedColumn<String> format = GeneratedColumn<String>(
    'format',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<String> version = GeneratedColumn<String>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _iconUrlMeta = const VerificationMeta(
    'iconUrl',
  );
  @override
  late final GeneratedColumn<String> iconUrl = GeneratedColumn<String>(
    'icon_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _entryUrlMeta = const VerificationMeta(
    'entryUrl',
  );
  @override
  late final GeneratedColumn<String> entryUrl = GeneratedColumn<String>(
    'entry_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _scriptPayloadMeta = const VerificationMeta(
    'scriptPayload',
  );
  @override
  late final GeneratedColumn<String> scriptPayload = GeneratedColumn<String>(
    'script_payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _defaultConfigJsonMeta = const VerificationMeta(
    'defaultConfigJson',
  );
  @override
  late final GeneratedColumn<String> defaultConfigJson =
      GeneratedColumn<String>(
        'default_config_json',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _overrideConfigJsonMeta =
      const VerificationMeta('overrideConfigJson');
  @override
  late final GeneratedColumn<String> overrideConfigJson =
      GeneratedColumn<String>(
        'override_config_json',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _enabledMeta = const VerificationMeta(
    'enabled',
  );
  @override
  late final GeneratedColumn<bool> enabled = GeneratedColumn<bool>(
    'enabled',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("enabled" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  @override
  List<GeneratedColumn> get $columns => [
    repoUrl,
    pluginId,
    name,
    type,
    format,
    version,
    iconUrl,
    entryUrl,
    scriptPayload,
    defaultConfigJson,
    overrideConfigJson,
    enabled,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'plugins_cache';
  @override
  VerificationContext validateIntegrity(
    Insertable<PluginsCacheData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('repo_url')) {
      context.handle(
        _repoUrlMeta,
        repoUrl.isAcceptableOrUnknown(data['repo_url']!, _repoUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_repoUrlMeta);
    }
    if (data.containsKey('plugin_id')) {
      context.handle(
        _pluginIdMeta,
        pluginId.isAcceptableOrUnknown(data['plugin_id']!, _pluginIdMeta),
      );
    } else if (isInserting) {
      context.missing(_pluginIdMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    if (data.containsKey('format')) {
      context.handle(
        _formatMeta,
        format.isAcceptableOrUnknown(data['format']!, _formatMeta),
      );
    } else if (isInserting) {
      context.missing(_formatMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    if (data.containsKey('icon_url')) {
      context.handle(
        _iconUrlMeta,
        iconUrl.isAcceptableOrUnknown(data['icon_url']!, _iconUrlMeta),
      );
    }
    if (data.containsKey('entry_url')) {
      context.handle(
        _entryUrlMeta,
        entryUrl.isAcceptableOrUnknown(data['entry_url']!, _entryUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_entryUrlMeta);
    }
    if (data.containsKey('script_payload')) {
      context.handle(
        _scriptPayloadMeta,
        scriptPayload.isAcceptableOrUnknown(
          data['script_payload']!,
          _scriptPayloadMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_scriptPayloadMeta);
    }
    if (data.containsKey('default_config_json')) {
      context.handle(
        _defaultConfigJsonMeta,
        defaultConfigJson.isAcceptableOrUnknown(
          data['default_config_json']!,
          _defaultConfigJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_defaultConfigJsonMeta);
    }
    if (data.containsKey('override_config_json')) {
      context.handle(
        _overrideConfigJsonMeta,
        overrideConfigJson.isAcceptableOrUnknown(
          data['override_config_json']!,
          _overrideConfigJsonMeta,
        ),
      );
    }
    if (data.containsKey('enabled')) {
      context.handle(
        _enabledMeta,
        enabled.isAcceptableOrUnknown(data['enabled']!, _enabledMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {repoUrl, pluginId};
  @override
  PluginsCacheData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PluginsCacheData(
      repoUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}repo_url'],
      )!,
      pluginId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}plugin_id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      format: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}format'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}version'],
      )!,
      iconUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}icon_url'],
      ),
      entryUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entry_url'],
      )!,
      scriptPayload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}script_payload'],
      )!,
      defaultConfigJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}default_config_json'],
      )!,
      overrideConfigJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}override_config_json'],
      ),
      enabled: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}enabled'],
      )!,
    );
  }

  @override
  $PluginsCacheTable createAlias(String alias) {
    return $PluginsCacheTable(attachedDatabase, alias);
  }
}

class PluginsCacheData extends DataClass
    implements Insertable<PluginsCacheData> {
  final String repoUrl;
  final String pluginId;
  final String name;
  final String type;
  final String format;
  final String version;
  final String? iconUrl;
  final String entryUrl;
  final String scriptPayload;
  final String defaultConfigJson;
  final String? overrideConfigJson;
  final bool enabled;
  const PluginsCacheData({
    required this.repoUrl,
    required this.pluginId,
    required this.name,
    required this.type,
    required this.format,
    required this.version,
    this.iconUrl,
    required this.entryUrl,
    required this.scriptPayload,
    required this.defaultConfigJson,
    this.overrideConfigJson,
    required this.enabled,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['repo_url'] = Variable<String>(repoUrl);
    map['plugin_id'] = Variable<String>(pluginId);
    map['name'] = Variable<String>(name);
    map['type'] = Variable<String>(type);
    map['format'] = Variable<String>(format);
    map['version'] = Variable<String>(version);
    if (!nullToAbsent || iconUrl != null) {
      map['icon_url'] = Variable<String>(iconUrl);
    }
    map['entry_url'] = Variable<String>(entryUrl);
    map['script_payload'] = Variable<String>(scriptPayload);
    map['default_config_json'] = Variable<String>(defaultConfigJson);
    if (!nullToAbsent || overrideConfigJson != null) {
      map['override_config_json'] = Variable<String>(overrideConfigJson);
    }
    map['enabled'] = Variable<bool>(enabled);
    return map;
  }

  PluginsCacheCompanion toCompanion(bool nullToAbsent) {
    return PluginsCacheCompanion(
      repoUrl: Value(repoUrl),
      pluginId: Value(pluginId),
      name: Value(name),
      type: Value(type),
      format: Value(format),
      version: Value(version),
      iconUrl: iconUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(iconUrl),
      entryUrl: Value(entryUrl),
      scriptPayload: Value(scriptPayload),
      defaultConfigJson: Value(defaultConfigJson),
      overrideConfigJson: overrideConfigJson == null && nullToAbsent
          ? const Value.absent()
          : Value(overrideConfigJson),
      enabled: Value(enabled),
    );
  }

  factory PluginsCacheData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PluginsCacheData(
      repoUrl: serializer.fromJson<String>(json['repoUrl']),
      pluginId: serializer.fromJson<String>(json['pluginId']),
      name: serializer.fromJson<String>(json['name']),
      type: serializer.fromJson<String>(json['type']),
      format: serializer.fromJson<String>(json['format']),
      version: serializer.fromJson<String>(json['version']),
      iconUrl: serializer.fromJson<String?>(json['iconUrl']),
      entryUrl: serializer.fromJson<String>(json['entryUrl']),
      scriptPayload: serializer.fromJson<String>(json['scriptPayload']),
      defaultConfigJson: serializer.fromJson<String>(json['defaultConfigJson']),
      overrideConfigJson: serializer.fromJson<String?>(
        json['overrideConfigJson'],
      ),
      enabled: serializer.fromJson<bool>(json['enabled']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'repoUrl': serializer.toJson<String>(repoUrl),
      'pluginId': serializer.toJson<String>(pluginId),
      'name': serializer.toJson<String>(name),
      'type': serializer.toJson<String>(type),
      'format': serializer.toJson<String>(format),
      'version': serializer.toJson<String>(version),
      'iconUrl': serializer.toJson<String?>(iconUrl),
      'entryUrl': serializer.toJson<String>(entryUrl),
      'scriptPayload': serializer.toJson<String>(scriptPayload),
      'defaultConfigJson': serializer.toJson<String>(defaultConfigJson),
      'overrideConfigJson': serializer.toJson<String?>(overrideConfigJson),
      'enabled': serializer.toJson<bool>(enabled),
    };
  }

  PluginsCacheData copyWith({
    String? repoUrl,
    String? pluginId,
    String? name,
    String? type,
    String? format,
    String? version,
    Value<String?> iconUrl = const Value.absent(),
    String? entryUrl,
    String? scriptPayload,
    String? defaultConfigJson,
    Value<String?> overrideConfigJson = const Value.absent(),
    bool? enabled,
  }) => PluginsCacheData(
    repoUrl: repoUrl ?? this.repoUrl,
    pluginId: pluginId ?? this.pluginId,
    name: name ?? this.name,
    type: type ?? this.type,
    format: format ?? this.format,
    version: version ?? this.version,
    iconUrl: iconUrl.present ? iconUrl.value : this.iconUrl,
    entryUrl: entryUrl ?? this.entryUrl,
    scriptPayload: scriptPayload ?? this.scriptPayload,
    defaultConfigJson: defaultConfigJson ?? this.defaultConfigJson,
    overrideConfigJson: overrideConfigJson.present
        ? overrideConfigJson.value
        : this.overrideConfigJson,
    enabled: enabled ?? this.enabled,
  );
  PluginsCacheData copyWithCompanion(PluginsCacheCompanion data) {
    return PluginsCacheData(
      repoUrl: data.repoUrl.present ? data.repoUrl.value : this.repoUrl,
      pluginId: data.pluginId.present ? data.pluginId.value : this.pluginId,
      name: data.name.present ? data.name.value : this.name,
      type: data.type.present ? data.type.value : this.type,
      format: data.format.present ? data.format.value : this.format,
      version: data.version.present ? data.version.value : this.version,
      iconUrl: data.iconUrl.present ? data.iconUrl.value : this.iconUrl,
      entryUrl: data.entryUrl.present ? data.entryUrl.value : this.entryUrl,
      scriptPayload: data.scriptPayload.present
          ? data.scriptPayload.value
          : this.scriptPayload,
      defaultConfigJson: data.defaultConfigJson.present
          ? data.defaultConfigJson.value
          : this.defaultConfigJson,
      overrideConfigJson: data.overrideConfigJson.present
          ? data.overrideConfigJson.value
          : this.overrideConfigJson,
      enabled: data.enabled.present ? data.enabled.value : this.enabled,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PluginsCacheData(')
          ..write('repoUrl: $repoUrl, ')
          ..write('pluginId: $pluginId, ')
          ..write('name: $name, ')
          ..write('type: $type, ')
          ..write('format: $format, ')
          ..write('version: $version, ')
          ..write('iconUrl: $iconUrl, ')
          ..write('entryUrl: $entryUrl, ')
          ..write('scriptPayload: $scriptPayload, ')
          ..write('defaultConfigJson: $defaultConfigJson, ')
          ..write('overrideConfigJson: $overrideConfigJson, ')
          ..write('enabled: $enabled')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    repoUrl,
    pluginId,
    name,
    type,
    format,
    version,
    iconUrl,
    entryUrl,
    scriptPayload,
    defaultConfigJson,
    overrideConfigJson,
    enabled,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PluginsCacheData &&
          other.repoUrl == this.repoUrl &&
          other.pluginId == this.pluginId &&
          other.name == this.name &&
          other.type == this.type &&
          other.format == this.format &&
          other.version == this.version &&
          other.iconUrl == this.iconUrl &&
          other.entryUrl == this.entryUrl &&
          other.scriptPayload == this.scriptPayload &&
          other.defaultConfigJson == this.defaultConfigJson &&
          other.overrideConfigJson == this.overrideConfigJson &&
          other.enabled == this.enabled);
}

class PluginsCacheCompanion extends UpdateCompanion<PluginsCacheData> {
  final Value<String> repoUrl;
  final Value<String> pluginId;
  final Value<String> name;
  final Value<String> type;
  final Value<String> format;
  final Value<String> version;
  final Value<String?> iconUrl;
  final Value<String> entryUrl;
  final Value<String> scriptPayload;
  final Value<String> defaultConfigJson;
  final Value<String?> overrideConfigJson;
  final Value<bool> enabled;
  final Value<int> rowid;
  const PluginsCacheCompanion({
    this.repoUrl = const Value.absent(),
    this.pluginId = const Value.absent(),
    this.name = const Value.absent(),
    this.type = const Value.absent(),
    this.format = const Value.absent(),
    this.version = const Value.absent(),
    this.iconUrl = const Value.absent(),
    this.entryUrl = const Value.absent(),
    this.scriptPayload = const Value.absent(),
    this.defaultConfigJson = const Value.absent(),
    this.overrideConfigJson = const Value.absent(),
    this.enabled = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PluginsCacheCompanion.insert({
    required String repoUrl,
    required String pluginId,
    required String name,
    required String type,
    required String format,
    required String version,
    this.iconUrl = const Value.absent(),
    required String entryUrl,
    required String scriptPayload,
    required String defaultConfigJson,
    this.overrideConfigJson = const Value.absent(),
    this.enabled = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : repoUrl = Value(repoUrl),
       pluginId = Value(pluginId),
       name = Value(name),
       type = Value(type),
       format = Value(format),
       version = Value(version),
       entryUrl = Value(entryUrl),
       scriptPayload = Value(scriptPayload),
       defaultConfigJson = Value(defaultConfigJson);
  static Insertable<PluginsCacheData> custom({
    Expression<String>? repoUrl,
    Expression<String>? pluginId,
    Expression<String>? name,
    Expression<String>? type,
    Expression<String>? format,
    Expression<String>? version,
    Expression<String>? iconUrl,
    Expression<String>? entryUrl,
    Expression<String>? scriptPayload,
    Expression<String>? defaultConfigJson,
    Expression<String>? overrideConfigJson,
    Expression<bool>? enabled,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (repoUrl != null) 'repo_url': repoUrl,
      if (pluginId != null) 'plugin_id': pluginId,
      if (name != null) 'name': name,
      if (type != null) 'type': type,
      if (format != null) 'format': format,
      if (version != null) 'version': version,
      if (iconUrl != null) 'icon_url': iconUrl,
      if (entryUrl != null) 'entry_url': entryUrl,
      if (scriptPayload != null) 'script_payload': scriptPayload,
      if (defaultConfigJson != null) 'default_config_json': defaultConfigJson,
      if (overrideConfigJson != null)
        'override_config_json': overrideConfigJson,
      if (enabled != null) 'enabled': enabled,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PluginsCacheCompanion copyWith({
    Value<String>? repoUrl,
    Value<String>? pluginId,
    Value<String>? name,
    Value<String>? type,
    Value<String>? format,
    Value<String>? version,
    Value<String?>? iconUrl,
    Value<String>? entryUrl,
    Value<String>? scriptPayload,
    Value<String>? defaultConfigJson,
    Value<String?>? overrideConfigJson,
    Value<bool>? enabled,
    Value<int>? rowid,
  }) {
    return PluginsCacheCompanion(
      repoUrl: repoUrl ?? this.repoUrl,
      pluginId: pluginId ?? this.pluginId,
      name: name ?? this.name,
      type: type ?? this.type,
      format: format ?? this.format,
      version: version ?? this.version,
      iconUrl: iconUrl ?? this.iconUrl,
      entryUrl: entryUrl ?? this.entryUrl,
      scriptPayload: scriptPayload ?? this.scriptPayload,
      defaultConfigJson: defaultConfigJson ?? this.defaultConfigJson,
      overrideConfigJson: overrideConfigJson ?? this.overrideConfigJson,
      enabled: enabled ?? this.enabled,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (repoUrl.present) {
      map['repo_url'] = Variable<String>(repoUrl.value);
    }
    if (pluginId.present) {
      map['plugin_id'] = Variable<String>(pluginId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (format.present) {
      map['format'] = Variable<String>(format.value);
    }
    if (version.present) {
      map['version'] = Variable<String>(version.value);
    }
    if (iconUrl.present) {
      map['icon_url'] = Variable<String>(iconUrl.value);
    }
    if (entryUrl.present) {
      map['entry_url'] = Variable<String>(entryUrl.value);
    }
    if (scriptPayload.present) {
      map['script_payload'] = Variable<String>(scriptPayload.value);
    }
    if (defaultConfigJson.present) {
      map['default_config_json'] = Variable<String>(defaultConfigJson.value);
    }
    if (overrideConfigJson.present) {
      map['override_config_json'] = Variable<String>(overrideConfigJson.value);
    }
    if (enabled.present) {
      map['enabled'] = Variable<bool>(enabled.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PluginsCacheCompanion(')
          ..write('repoUrl: $repoUrl, ')
          ..write('pluginId: $pluginId, ')
          ..write('name: $name, ')
          ..write('type: $type, ')
          ..write('format: $format, ')
          ..write('version: $version, ')
          ..write('iconUrl: $iconUrl, ')
          ..write('entryUrl: $entryUrl, ')
          ..write('scriptPayload: $scriptPayload, ')
          ..write('defaultConfigJson: $defaultConfigJson, ')
          ..write('overrideConfigJson: $overrideConfigJson, ')
          ..write('enabled: $enabled, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $HistoryEntriesTable extends HistoryEntries
    with TableInfo<$HistoryEntriesTable, HistoryEntry> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $HistoryEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _pluginIdMeta = const VerificationMeta(
    'pluginId',
  );
  @override
  late final GeneratedColumn<String> pluginId = GeneratedColumn<String>(
    'plugin_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _itemIdMeta = const VerificationMeta('itemId');
  @override
  late final GeneratedColumn<String> itemId = GeneratedColumn<String>(
    'item_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _posterUrlMeta = const VerificationMeta(
    'posterUrl',
  );
  @override
  late final GeneratedColumn<String> posterUrl = GeneratedColumn<String>(
    'poster_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastEpisodeOrChapterIdMeta =
      const VerificationMeta('lastEpisodeOrChapterId');
  @override
  late final GeneratedColumn<String> lastEpisodeOrChapterId =
      GeneratedColumn<String>(
        'last_episode_or_chapter_id',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _lastEpisodeOrChapterNameMeta =
      const VerificationMeta('lastEpisodeOrChapterName');
  @override
  late final GeneratedColumn<String> lastEpisodeOrChapterName =
      GeneratedColumn<String>(
        'last_episode_or_chapter_name',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _positionSecondsMeta = const VerificationMeta(
    'positionSeconds',
  );
  @override
  late final GeneratedColumn<int> positionSeconds = GeneratedColumn<int>(
    'position_seconds',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    pluginId,
    itemId,
    type,
    title,
    posterUrl,
    lastEpisodeOrChapterId,
    lastEpisodeOrChapterName,
    positionSeconds,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'history_entries';
  @override
  VerificationContext validateIntegrity(
    Insertable<HistoryEntry> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('plugin_id')) {
      context.handle(
        _pluginIdMeta,
        pluginId.isAcceptableOrUnknown(data['plugin_id']!, _pluginIdMeta),
      );
    } else if (isInserting) {
      context.missing(_pluginIdMeta);
    }
    if (data.containsKey('item_id')) {
      context.handle(
        _itemIdMeta,
        itemId.isAcceptableOrUnknown(data['item_id']!, _itemIdMeta),
      );
    } else if (isInserting) {
      context.missing(_itemIdMeta);
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('poster_url')) {
      context.handle(
        _posterUrlMeta,
        posterUrl.isAcceptableOrUnknown(data['poster_url']!, _posterUrlMeta),
      );
    }
    if (data.containsKey('last_episode_or_chapter_id')) {
      context.handle(
        _lastEpisodeOrChapterIdMeta,
        lastEpisodeOrChapterId.isAcceptableOrUnknown(
          data['last_episode_or_chapter_id']!,
          _lastEpisodeOrChapterIdMeta,
        ),
      );
    }
    if (data.containsKey('last_episode_or_chapter_name')) {
      context.handle(
        _lastEpisodeOrChapterNameMeta,
        lastEpisodeOrChapterName.isAcceptableOrUnknown(
          data['last_episode_or_chapter_name']!,
          _lastEpisodeOrChapterNameMeta,
        ),
      );
    }
    if (data.containsKey('position_seconds')) {
      context.handle(
        _positionSecondsMeta,
        positionSeconds.isAcceptableOrUnknown(
          data['position_seconds']!,
          _positionSecondsMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {pluginId, itemId};
  @override
  HistoryEntry map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return HistoryEntry(
      pluginId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}plugin_id'],
      )!,
      itemId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}item_id'],
      )!,
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      posterUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}poster_url'],
      ),
      lastEpisodeOrChapterId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_episode_or_chapter_id'],
      ),
      lastEpisodeOrChapterName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_episode_or_chapter_name'],
      ),
      positionSeconds: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position_seconds'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $HistoryEntriesTable createAlias(String alias) {
    return $HistoryEntriesTable(attachedDatabase, alias);
  }
}

class HistoryEntry extends DataClass implements Insertable<HistoryEntry> {
  final String pluginId;
  final String itemId;
  final String type;
  final String title;
  final String? posterUrl;
  final String? lastEpisodeOrChapterId;
  final String? lastEpisodeOrChapterName;
  final int positionSeconds;
  final DateTime updatedAt;
  const HistoryEntry({
    required this.pluginId,
    required this.itemId,
    required this.type,
    required this.title,
    this.posterUrl,
    this.lastEpisodeOrChapterId,
    this.lastEpisodeOrChapterName,
    required this.positionSeconds,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['plugin_id'] = Variable<String>(pluginId);
    map['item_id'] = Variable<String>(itemId);
    map['type'] = Variable<String>(type);
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || posterUrl != null) {
      map['poster_url'] = Variable<String>(posterUrl);
    }
    if (!nullToAbsent || lastEpisodeOrChapterId != null) {
      map['last_episode_or_chapter_id'] = Variable<String>(
        lastEpisodeOrChapterId,
      );
    }
    if (!nullToAbsent || lastEpisodeOrChapterName != null) {
      map['last_episode_or_chapter_name'] = Variable<String>(
        lastEpisodeOrChapterName,
      );
    }
    map['position_seconds'] = Variable<int>(positionSeconds);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  HistoryEntriesCompanion toCompanion(bool nullToAbsent) {
    return HistoryEntriesCompanion(
      pluginId: Value(pluginId),
      itemId: Value(itemId),
      type: Value(type),
      title: Value(title),
      posterUrl: posterUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(posterUrl),
      lastEpisodeOrChapterId: lastEpisodeOrChapterId == null && nullToAbsent
          ? const Value.absent()
          : Value(lastEpisodeOrChapterId),
      lastEpisodeOrChapterName: lastEpisodeOrChapterName == null && nullToAbsent
          ? const Value.absent()
          : Value(lastEpisodeOrChapterName),
      positionSeconds: Value(positionSeconds),
      updatedAt: Value(updatedAt),
    );
  }

  factory HistoryEntry.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return HistoryEntry(
      pluginId: serializer.fromJson<String>(json['pluginId']),
      itemId: serializer.fromJson<String>(json['itemId']),
      type: serializer.fromJson<String>(json['type']),
      title: serializer.fromJson<String>(json['title']),
      posterUrl: serializer.fromJson<String?>(json['posterUrl']),
      lastEpisodeOrChapterId: serializer.fromJson<String?>(
        json['lastEpisodeOrChapterId'],
      ),
      lastEpisodeOrChapterName: serializer.fromJson<String?>(
        json['lastEpisodeOrChapterName'],
      ),
      positionSeconds: serializer.fromJson<int>(json['positionSeconds']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'pluginId': serializer.toJson<String>(pluginId),
      'itemId': serializer.toJson<String>(itemId),
      'type': serializer.toJson<String>(type),
      'title': serializer.toJson<String>(title),
      'posterUrl': serializer.toJson<String?>(posterUrl),
      'lastEpisodeOrChapterId': serializer.toJson<String?>(
        lastEpisodeOrChapterId,
      ),
      'lastEpisodeOrChapterName': serializer.toJson<String?>(
        lastEpisodeOrChapterName,
      ),
      'positionSeconds': serializer.toJson<int>(positionSeconds),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  HistoryEntry copyWith({
    String? pluginId,
    String? itemId,
    String? type,
    String? title,
    Value<String?> posterUrl = const Value.absent(),
    Value<String?> lastEpisodeOrChapterId = const Value.absent(),
    Value<String?> lastEpisodeOrChapterName = const Value.absent(),
    int? positionSeconds,
    DateTime? updatedAt,
  }) => HistoryEntry(
    pluginId: pluginId ?? this.pluginId,
    itemId: itemId ?? this.itemId,
    type: type ?? this.type,
    title: title ?? this.title,
    posterUrl: posterUrl.present ? posterUrl.value : this.posterUrl,
    lastEpisodeOrChapterId: lastEpisodeOrChapterId.present
        ? lastEpisodeOrChapterId.value
        : this.lastEpisodeOrChapterId,
    lastEpisodeOrChapterName: lastEpisodeOrChapterName.present
        ? lastEpisodeOrChapterName.value
        : this.lastEpisodeOrChapterName,
    positionSeconds: positionSeconds ?? this.positionSeconds,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  HistoryEntry copyWithCompanion(HistoryEntriesCompanion data) {
    return HistoryEntry(
      pluginId: data.pluginId.present ? data.pluginId.value : this.pluginId,
      itemId: data.itemId.present ? data.itemId.value : this.itemId,
      type: data.type.present ? data.type.value : this.type,
      title: data.title.present ? data.title.value : this.title,
      posterUrl: data.posterUrl.present ? data.posterUrl.value : this.posterUrl,
      lastEpisodeOrChapterId: data.lastEpisodeOrChapterId.present
          ? data.lastEpisodeOrChapterId.value
          : this.lastEpisodeOrChapterId,
      lastEpisodeOrChapterName: data.lastEpisodeOrChapterName.present
          ? data.lastEpisodeOrChapterName.value
          : this.lastEpisodeOrChapterName,
      positionSeconds: data.positionSeconds.present
          ? data.positionSeconds.value
          : this.positionSeconds,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('HistoryEntry(')
          ..write('pluginId: $pluginId, ')
          ..write('itemId: $itemId, ')
          ..write('type: $type, ')
          ..write('title: $title, ')
          ..write('posterUrl: $posterUrl, ')
          ..write('lastEpisodeOrChapterId: $lastEpisodeOrChapterId, ')
          ..write('lastEpisodeOrChapterName: $lastEpisodeOrChapterName, ')
          ..write('positionSeconds: $positionSeconds, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    pluginId,
    itemId,
    type,
    title,
    posterUrl,
    lastEpisodeOrChapterId,
    lastEpisodeOrChapterName,
    positionSeconds,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HistoryEntry &&
          other.pluginId == this.pluginId &&
          other.itemId == this.itemId &&
          other.type == this.type &&
          other.title == this.title &&
          other.posterUrl == this.posterUrl &&
          other.lastEpisodeOrChapterId == this.lastEpisodeOrChapterId &&
          other.lastEpisodeOrChapterName == this.lastEpisodeOrChapterName &&
          other.positionSeconds == this.positionSeconds &&
          other.updatedAt == this.updatedAt);
}

class HistoryEntriesCompanion extends UpdateCompanion<HistoryEntry> {
  final Value<String> pluginId;
  final Value<String> itemId;
  final Value<String> type;
  final Value<String> title;
  final Value<String?> posterUrl;
  final Value<String?> lastEpisodeOrChapterId;
  final Value<String?> lastEpisodeOrChapterName;
  final Value<int> positionSeconds;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const HistoryEntriesCompanion({
    this.pluginId = const Value.absent(),
    this.itemId = const Value.absent(),
    this.type = const Value.absent(),
    this.title = const Value.absent(),
    this.posterUrl = const Value.absent(),
    this.lastEpisodeOrChapterId = const Value.absent(),
    this.lastEpisodeOrChapterName = const Value.absent(),
    this.positionSeconds = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  HistoryEntriesCompanion.insert({
    required String pluginId,
    required String itemId,
    required String type,
    required String title,
    this.posterUrl = const Value.absent(),
    this.lastEpisodeOrChapterId = const Value.absent(),
    this.lastEpisodeOrChapterName = const Value.absent(),
    this.positionSeconds = const Value.absent(),
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : pluginId = Value(pluginId),
       itemId = Value(itemId),
       type = Value(type),
       title = Value(title),
       updatedAt = Value(updatedAt);
  static Insertable<HistoryEntry> custom({
    Expression<String>? pluginId,
    Expression<String>? itemId,
    Expression<String>? type,
    Expression<String>? title,
    Expression<String>? posterUrl,
    Expression<String>? lastEpisodeOrChapterId,
    Expression<String>? lastEpisodeOrChapterName,
    Expression<int>? positionSeconds,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (pluginId != null) 'plugin_id': pluginId,
      if (itemId != null) 'item_id': itemId,
      if (type != null) 'type': type,
      if (title != null) 'title': title,
      if (posterUrl != null) 'poster_url': posterUrl,
      if (lastEpisodeOrChapterId != null)
        'last_episode_or_chapter_id': lastEpisodeOrChapterId,
      if (lastEpisodeOrChapterName != null)
        'last_episode_or_chapter_name': lastEpisodeOrChapterName,
      if (positionSeconds != null) 'position_seconds': positionSeconds,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  HistoryEntriesCompanion copyWith({
    Value<String>? pluginId,
    Value<String>? itemId,
    Value<String>? type,
    Value<String>? title,
    Value<String?>? posterUrl,
    Value<String?>? lastEpisodeOrChapterId,
    Value<String?>? lastEpisodeOrChapterName,
    Value<int>? positionSeconds,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return HistoryEntriesCompanion(
      pluginId: pluginId ?? this.pluginId,
      itemId: itemId ?? this.itemId,
      type: type ?? this.type,
      title: title ?? this.title,
      posterUrl: posterUrl ?? this.posterUrl,
      lastEpisodeOrChapterId:
          lastEpisodeOrChapterId ?? this.lastEpisodeOrChapterId,
      lastEpisodeOrChapterName:
          lastEpisodeOrChapterName ?? this.lastEpisodeOrChapterName,
      positionSeconds: positionSeconds ?? this.positionSeconds,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (pluginId.present) {
      map['plugin_id'] = Variable<String>(pluginId.value);
    }
    if (itemId.present) {
      map['item_id'] = Variable<String>(itemId.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (posterUrl.present) {
      map['poster_url'] = Variable<String>(posterUrl.value);
    }
    if (lastEpisodeOrChapterId.present) {
      map['last_episode_or_chapter_id'] = Variable<String>(
        lastEpisodeOrChapterId.value,
      );
    }
    if (lastEpisodeOrChapterName.present) {
      map['last_episode_or_chapter_name'] = Variable<String>(
        lastEpisodeOrChapterName.value,
      );
    }
    if (positionSeconds.present) {
      map['position_seconds'] = Variable<int>(positionSeconds.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('HistoryEntriesCompanion(')
          ..write('pluginId: $pluginId, ')
          ..write('itemId: $itemId, ')
          ..write('type: $type, ')
          ..write('title: $title, ')
          ..write('posterUrl: $posterUrl, ')
          ..write('lastEpisodeOrChapterId: $lastEpisodeOrChapterId, ')
          ..write('lastEpisodeOrChapterName: $lastEpisodeOrChapterName, ')
          ..write('positionSeconds: $positionSeconds, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FavoriteEntriesTable extends FavoriteEntries
    with TableInfo<$FavoriteEntriesTable, FavoriteEntry> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FavoriteEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _pluginIdMeta = const VerificationMeta(
    'pluginId',
  );
  @override
  late final GeneratedColumn<String> pluginId = GeneratedColumn<String>(
    'plugin_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _itemIdMeta = const VerificationMeta('itemId');
  @override
  late final GeneratedColumn<String> itemId = GeneratedColumn<String>(
    'item_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _posterUrlMeta = const VerificationMeta(
    'posterUrl',
  );
  @override
  late final GeneratedColumn<String> posterUrl = GeneratedColumn<String>(
    'poster_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _addedAtMeta = const VerificationMeta(
    'addedAt',
  );
  @override
  late final GeneratedColumn<DateTime> addedAt = GeneratedColumn<DateTime>(
    'added_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    pluginId,
    itemId,
    type,
    title,
    posterUrl,
    addedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'favorite_entries';
  @override
  VerificationContext validateIntegrity(
    Insertable<FavoriteEntry> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('plugin_id')) {
      context.handle(
        _pluginIdMeta,
        pluginId.isAcceptableOrUnknown(data['plugin_id']!, _pluginIdMeta),
      );
    } else if (isInserting) {
      context.missing(_pluginIdMeta);
    }
    if (data.containsKey('item_id')) {
      context.handle(
        _itemIdMeta,
        itemId.isAcceptableOrUnknown(data['item_id']!, _itemIdMeta),
      );
    } else if (isInserting) {
      context.missing(_itemIdMeta);
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('poster_url')) {
      context.handle(
        _posterUrlMeta,
        posterUrl.isAcceptableOrUnknown(data['poster_url']!, _posterUrlMeta),
      );
    }
    if (data.containsKey('added_at')) {
      context.handle(
        _addedAtMeta,
        addedAt.isAcceptableOrUnknown(data['added_at']!, _addedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_addedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {pluginId, itemId};
  @override
  FavoriteEntry map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FavoriteEntry(
      pluginId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}plugin_id'],
      )!,
      itemId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}item_id'],
      )!,
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      posterUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}poster_url'],
      ),
      addedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}added_at'],
      )!,
    );
  }

  @override
  $FavoriteEntriesTable createAlias(String alias) {
    return $FavoriteEntriesTable(attachedDatabase, alias);
  }
}

class FavoriteEntry extends DataClass implements Insertable<FavoriteEntry> {
  final String pluginId;
  final String itemId;
  final String type;
  final String title;
  final String? posterUrl;
  final DateTime addedAt;
  const FavoriteEntry({
    required this.pluginId,
    required this.itemId,
    required this.type,
    required this.title,
    this.posterUrl,
    required this.addedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['plugin_id'] = Variable<String>(pluginId);
    map['item_id'] = Variable<String>(itemId);
    map['type'] = Variable<String>(type);
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || posterUrl != null) {
      map['poster_url'] = Variable<String>(posterUrl);
    }
    map['added_at'] = Variable<DateTime>(addedAt);
    return map;
  }

  FavoriteEntriesCompanion toCompanion(bool nullToAbsent) {
    return FavoriteEntriesCompanion(
      pluginId: Value(pluginId),
      itemId: Value(itemId),
      type: Value(type),
      title: Value(title),
      posterUrl: posterUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(posterUrl),
      addedAt: Value(addedAt),
    );
  }

  factory FavoriteEntry.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FavoriteEntry(
      pluginId: serializer.fromJson<String>(json['pluginId']),
      itemId: serializer.fromJson<String>(json['itemId']),
      type: serializer.fromJson<String>(json['type']),
      title: serializer.fromJson<String>(json['title']),
      posterUrl: serializer.fromJson<String?>(json['posterUrl']),
      addedAt: serializer.fromJson<DateTime>(json['addedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'pluginId': serializer.toJson<String>(pluginId),
      'itemId': serializer.toJson<String>(itemId),
      'type': serializer.toJson<String>(type),
      'title': serializer.toJson<String>(title),
      'posterUrl': serializer.toJson<String?>(posterUrl),
      'addedAt': serializer.toJson<DateTime>(addedAt),
    };
  }

  FavoriteEntry copyWith({
    String? pluginId,
    String? itemId,
    String? type,
    String? title,
    Value<String?> posterUrl = const Value.absent(),
    DateTime? addedAt,
  }) => FavoriteEntry(
    pluginId: pluginId ?? this.pluginId,
    itemId: itemId ?? this.itemId,
    type: type ?? this.type,
    title: title ?? this.title,
    posterUrl: posterUrl.present ? posterUrl.value : this.posterUrl,
    addedAt: addedAt ?? this.addedAt,
  );
  FavoriteEntry copyWithCompanion(FavoriteEntriesCompanion data) {
    return FavoriteEntry(
      pluginId: data.pluginId.present ? data.pluginId.value : this.pluginId,
      itemId: data.itemId.present ? data.itemId.value : this.itemId,
      type: data.type.present ? data.type.value : this.type,
      title: data.title.present ? data.title.value : this.title,
      posterUrl: data.posterUrl.present ? data.posterUrl.value : this.posterUrl,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteEntry(')
          ..write('pluginId: $pluginId, ')
          ..write('itemId: $itemId, ')
          ..write('type: $type, ')
          ..write('title: $title, ')
          ..write('posterUrl: $posterUrl, ')
          ..write('addedAt: $addedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(pluginId, itemId, type, title, posterUrl, addedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FavoriteEntry &&
          other.pluginId == this.pluginId &&
          other.itemId == this.itemId &&
          other.type == this.type &&
          other.title == this.title &&
          other.posterUrl == this.posterUrl &&
          other.addedAt == this.addedAt);
}

class FavoriteEntriesCompanion extends UpdateCompanion<FavoriteEntry> {
  final Value<String> pluginId;
  final Value<String> itemId;
  final Value<String> type;
  final Value<String> title;
  final Value<String?> posterUrl;
  final Value<DateTime> addedAt;
  final Value<int> rowid;
  const FavoriteEntriesCompanion({
    this.pluginId = const Value.absent(),
    this.itemId = const Value.absent(),
    this.type = const Value.absent(),
    this.title = const Value.absent(),
    this.posterUrl = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FavoriteEntriesCompanion.insert({
    required String pluginId,
    required String itemId,
    required String type,
    required String title,
    this.posterUrl = const Value.absent(),
    required DateTime addedAt,
    this.rowid = const Value.absent(),
  }) : pluginId = Value(pluginId),
       itemId = Value(itemId),
       type = Value(type),
       title = Value(title),
       addedAt = Value(addedAt);
  static Insertable<FavoriteEntry> custom({
    Expression<String>? pluginId,
    Expression<String>? itemId,
    Expression<String>? type,
    Expression<String>? title,
    Expression<String>? posterUrl,
    Expression<DateTime>? addedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (pluginId != null) 'plugin_id': pluginId,
      if (itemId != null) 'item_id': itemId,
      if (type != null) 'type': type,
      if (title != null) 'title': title,
      if (posterUrl != null) 'poster_url': posterUrl,
      if (addedAt != null) 'added_at': addedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FavoriteEntriesCompanion copyWith({
    Value<String>? pluginId,
    Value<String>? itemId,
    Value<String>? type,
    Value<String>? title,
    Value<String?>? posterUrl,
    Value<DateTime>? addedAt,
    Value<int>? rowid,
  }) {
    return FavoriteEntriesCompanion(
      pluginId: pluginId ?? this.pluginId,
      itemId: itemId ?? this.itemId,
      type: type ?? this.type,
      title: title ?? this.title,
      posterUrl: posterUrl ?? this.posterUrl,
      addedAt: addedAt ?? this.addedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (pluginId.present) {
      map['plugin_id'] = Variable<String>(pluginId.value);
    }
    if (itemId.present) {
      map['item_id'] = Variable<String>(itemId.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (posterUrl.present) {
      map['poster_url'] = Variable<String>(posterUrl.value);
    }
    if (addedAt.present) {
      map['added_at'] = Variable<DateTime>(addedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteEntriesCompanion(')
          ..write('pluginId: $pluginId, ')
          ..write('itemId: $itemId, ')
          ..write('type: $type, ')
          ..write('title: $title, ')
          ..write('posterUrl: $posterUrl, ')
          ..write('addedAt: $addedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $RepositoriesTable repositories = $RepositoriesTable(this);
  late final $PluginsCacheTable pluginsCache = $PluginsCacheTable(this);
  late final $HistoryEntriesTable historyEntries = $HistoryEntriesTable(this);
  late final $FavoriteEntriesTable favoriteEntries = $FavoriteEntriesTable(
    this,
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    repositories,
    pluginsCache,
    historyEntries,
    favoriteEntries,
  ];
}

typedef $$RepositoriesTableCreateCompanionBuilder =
    RepositoriesCompanion Function({
      required String url,
      required String repoId,
      required String repoName,
      Value<String?> author,
      Value<String?> etag,
      Value<bool> enabled,
      Value<DateTime?> lastSyncedAt,
      required String rawManifestJson,
      Value<int> rowid,
    });
typedef $$RepositoriesTableUpdateCompanionBuilder =
    RepositoriesCompanion Function({
      Value<String> url,
      Value<String> repoId,
      Value<String> repoName,
      Value<String?> author,
      Value<String?> etag,
      Value<bool> enabled,
      Value<DateTime?> lastSyncedAt,
      Value<String> rawManifestJson,
      Value<int> rowid,
    });

class $$RepositoriesTableFilterComposer
    extends Composer<_$AppDatabase, $RepositoriesTable> {
  $$RepositoriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get url => $composableBuilder(
    column: $table.url,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get repoId => $composableBuilder(
    column: $table.repoId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get repoName => $composableBuilder(
    column: $table.repoName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get author => $composableBuilder(
    column: $table.author,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get etag => $composableBuilder(
    column: $table.etag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastSyncedAt => $composableBuilder(
    column: $table.lastSyncedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get rawManifestJson => $composableBuilder(
    column: $table.rawManifestJson,
    builder: (column) => ColumnFilters(column),
  );
}

class $$RepositoriesTableOrderingComposer
    extends Composer<_$AppDatabase, $RepositoriesTable> {
  $$RepositoriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get url => $composableBuilder(
    column: $table.url,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get repoId => $composableBuilder(
    column: $table.repoId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get repoName => $composableBuilder(
    column: $table.repoName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get author => $composableBuilder(
    column: $table.author,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get etag => $composableBuilder(
    column: $table.etag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastSyncedAt => $composableBuilder(
    column: $table.lastSyncedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get rawManifestJson => $composableBuilder(
    column: $table.rawManifestJson,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$RepositoriesTableAnnotationComposer
    extends Composer<_$AppDatabase, $RepositoriesTable> {
  $$RepositoriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get url =>
      $composableBuilder(column: $table.url, builder: (column) => column);

  GeneratedColumn<String> get repoId =>
      $composableBuilder(column: $table.repoId, builder: (column) => column);

  GeneratedColumn<String> get repoName =>
      $composableBuilder(column: $table.repoName, builder: (column) => column);

  GeneratedColumn<String> get author =>
      $composableBuilder(column: $table.author, builder: (column) => column);

  GeneratedColumn<String> get etag =>
      $composableBuilder(column: $table.etag, builder: (column) => column);

  GeneratedColumn<bool> get enabled =>
      $composableBuilder(column: $table.enabled, builder: (column) => column);

  GeneratedColumn<DateTime> get lastSyncedAt => $composableBuilder(
    column: $table.lastSyncedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get rawManifestJson => $composableBuilder(
    column: $table.rawManifestJson,
    builder: (column) => column,
  );
}

class $$RepositoriesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $RepositoriesTable,
          Repository,
          $$RepositoriesTableFilterComposer,
          $$RepositoriesTableOrderingComposer,
          $$RepositoriesTableAnnotationComposer,
          $$RepositoriesTableCreateCompanionBuilder,
          $$RepositoriesTableUpdateCompanionBuilder,
          (
            Repository,
            BaseReferences<_$AppDatabase, $RepositoriesTable, Repository>,
          ),
          Repository,
          PrefetchHooks Function()
        > {
  $$RepositoriesTableTableManager(_$AppDatabase db, $RepositoriesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RepositoriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RepositoriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RepositoriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> url = const Value.absent(),
                Value<String> repoId = const Value.absent(),
                Value<String> repoName = const Value.absent(),
                Value<String?> author = const Value.absent(),
                Value<String?> etag = const Value.absent(),
                Value<bool> enabled = const Value.absent(),
                Value<DateTime?> lastSyncedAt = const Value.absent(),
                Value<String> rawManifestJson = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RepositoriesCompanion(
                url: url,
                repoId: repoId,
                repoName: repoName,
                author: author,
                etag: etag,
                enabled: enabled,
                lastSyncedAt: lastSyncedAt,
                rawManifestJson: rawManifestJson,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String url,
                required String repoId,
                required String repoName,
                Value<String?> author = const Value.absent(),
                Value<String?> etag = const Value.absent(),
                Value<bool> enabled = const Value.absent(),
                Value<DateTime?> lastSyncedAt = const Value.absent(),
                required String rawManifestJson,
                Value<int> rowid = const Value.absent(),
              }) => RepositoriesCompanion.insert(
                url: url,
                repoId: repoId,
                repoName: repoName,
                author: author,
                etag: etag,
                enabled: enabled,
                lastSyncedAt: lastSyncedAt,
                rawManifestJson: rawManifestJson,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$RepositoriesTable, Repository>(table),
                  BaseReferences<_$AppDatabase, $RepositoriesTable, Repository>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RepositoriesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $RepositoriesTable,
      Repository,
      $$RepositoriesTableFilterComposer,
      $$RepositoriesTableOrderingComposer,
      $$RepositoriesTableAnnotationComposer,
      $$RepositoriesTableCreateCompanionBuilder,
      $$RepositoriesTableUpdateCompanionBuilder,
      (
        Repository,
        BaseReferences<_$AppDatabase, $RepositoriesTable, Repository>,
      ),
      Repository,
      PrefetchHooks Function()
    >;
typedef $$PluginsCacheTableCreateCompanionBuilder =
    PluginsCacheCompanion Function({
      required String repoUrl,
      required String pluginId,
      required String name,
      required String type,
      required String format,
      required String version,
      Value<String?> iconUrl,
      required String entryUrl,
      required String scriptPayload,
      required String defaultConfigJson,
      Value<String?> overrideConfigJson,
      Value<bool> enabled,
      Value<int> rowid,
    });
typedef $$PluginsCacheTableUpdateCompanionBuilder =
    PluginsCacheCompanion Function({
      Value<String> repoUrl,
      Value<String> pluginId,
      Value<String> name,
      Value<String> type,
      Value<String> format,
      Value<String> version,
      Value<String?> iconUrl,
      Value<String> entryUrl,
      Value<String> scriptPayload,
      Value<String> defaultConfigJson,
      Value<String?> overrideConfigJson,
      Value<bool> enabled,
      Value<int> rowid,
    });

class $$PluginsCacheTableFilterComposer
    extends Composer<_$AppDatabase, $PluginsCacheTable> {
  $$PluginsCacheTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get repoUrl => $composableBuilder(
    column: $table.repoUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pluginId => $composableBuilder(
    column: $table.pluginId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get format => $composableBuilder(
    column: $table.format,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get iconUrl => $composableBuilder(
    column: $table.iconUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entryUrl => $composableBuilder(
    column: $table.entryUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get scriptPayload => $composableBuilder(
    column: $table.scriptPayload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get defaultConfigJson => $composableBuilder(
    column: $table.defaultConfigJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get overrideConfigJson => $composableBuilder(
    column: $table.overrideConfigJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PluginsCacheTableOrderingComposer
    extends Composer<_$AppDatabase, $PluginsCacheTable> {
  $$PluginsCacheTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get repoUrl => $composableBuilder(
    column: $table.repoUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pluginId => $composableBuilder(
    column: $table.pluginId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get format => $composableBuilder(
    column: $table.format,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get iconUrl => $composableBuilder(
    column: $table.iconUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entryUrl => $composableBuilder(
    column: $table.entryUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get scriptPayload => $composableBuilder(
    column: $table.scriptPayload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get defaultConfigJson => $composableBuilder(
    column: $table.defaultConfigJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get overrideConfigJson => $composableBuilder(
    column: $table.overrideConfigJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PluginsCacheTableAnnotationComposer
    extends Composer<_$AppDatabase, $PluginsCacheTable> {
  $$PluginsCacheTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get repoUrl =>
      $composableBuilder(column: $table.repoUrl, builder: (column) => column);

  GeneratedColumn<String> get pluginId =>
      $composableBuilder(column: $table.pluginId, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<String> get format =>
      $composableBuilder(column: $table.format, builder: (column) => column);

  GeneratedColumn<String> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<String> get iconUrl =>
      $composableBuilder(column: $table.iconUrl, builder: (column) => column);

  GeneratedColumn<String> get entryUrl =>
      $composableBuilder(column: $table.entryUrl, builder: (column) => column);

  GeneratedColumn<String> get scriptPayload => $composableBuilder(
    column: $table.scriptPayload,
    builder: (column) => column,
  );

  GeneratedColumn<String> get defaultConfigJson => $composableBuilder(
    column: $table.defaultConfigJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get overrideConfigJson => $composableBuilder(
    column: $table.overrideConfigJson,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get enabled =>
      $composableBuilder(column: $table.enabled, builder: (column) => column);
}

class $$PluginsCacheTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PluginsCacheTable,
          PluginsCacheData,
          $$PluginsCacheTableFilterComposer,
          $$PluginsCacheTableOrderingComposer,
          $$PluginsCacheTableAnnotationComposer,
          $$PluginsCacheTableCreateCompanionBuilder,
          $$PluginsCacheTableUpdateCompanionBuilder,
          (
            PluginsCacheData,
            BaseReferences<_$AppDatabase, $PluginsCacheTable, PluginsCacheData>,
          ),
          PluginsCacheData,
          PrefetchHooks Function()
        > {
  $$PluginsCacheTableTableManager(_$AppDatabase db, $PluginsCacheTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PluginsCacheTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PluginsCacheTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PluginsCacheTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> repoUrl = const Value.absent(),
                Value<String> pluginId = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<String> format = const Value.absent(),
                Value<String> version = const Value.absent(),
                Value<String?> iconUrl = const Value.absent(),
                Value<String> entryUrl = const Value.absent(),
                Value<String> scriptPayload = const Value.absent(),
                Value<String> defaultConfigJson = const Value.absent(),
                Value<String?> overrideConfigJson = const Value.absent(),
                Value<bool> enabled = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PluginsCacheCompanion(
                repoUrl: repoUrl,
                pluginId: pluginId,
                name: name,
                type: type,
                format: format,
                version: version,
                iconUrl: iconUrl,
                entryUrl: entryUrl,
                scriptPayload: scriptPayload,
                defaultConfigJson: defaultConfigJson,
                overrideConfigJson: overrideConfigJson,
                enabled: enabled,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String repoUrl,
                required String pluginId,
                required String name,
                required String type,
                required String format,
                required String version,
                Value<String?> iconUrl = const Value.absent(),
                required String entryUrl,
                required String scriptPayload,
                required String defaultConfigJson,
                Value<String?> overrideConfigJson = const Value.absent(),
                Value<bool> enabled = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PluginsCacheCompanion.insert(
                repoUrl: repoUrl,
                pluginId: pluginId,
                name: name,
                type: type,
                format: format,
                version: version,
                iconUrl: iconUrl,
                entryUrl: entryUrl,
                scriptPayload: scriptPayload,
                defaultConfigJson: defaultConfigJson,
                overrideConfigJson: overrideConfigJson,
                enabled: enabled,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PluginsCacheTable, PluginsCacheData>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $PluginsCacheTable,
                    PluginsCacheData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PluginsCacheTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PluginsCacheTable,
      PluginsCacheData,
      $$PluginsCacheTableFilterComposer,
      $$PluginsCacheTableOrderingComposer,
      $$PluginsCacheTableAnnotationComposer,
      $$PluginsCacheTableCreateCompanionBuilder,
      $$PluginsCacheTableUpdateCompanionBuilder,
      (
        PluginsCacheData,
        BaseReferences<_$AppDatabase, $PluginsCacheTable, PluginsCacheData>,
      ),
      PluginsCacheData,
      PrefetchHooks Function()
    >;
typedef $$HistoryEntriesTableCreateCompanionBuilder =
    HistoryEntriesCompanion Function({
      required String pluginId,
      required String itemId,
      required String type,
      required String title,
      Value<String?> posterUrl,
      Value<String?> lastEpisodeOrChapterId,
      Value<String?> lastEpisodeOrChapterName,
      Value<int> positionSeconds,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$HistoryEntriesTableUpdateCompanionBuilder =
    HistoryEntriesCompanion Function({
      Value<String> pluginId,
      Value<String> itemId,
      Value<String> type,
      Value<String> title,
      Value<String?> posterUrl,
      Value<String?> lastEpisodeOrChapterId,
      Value<String?> lastEpisodeOrChapterName,
      Value<int> positionSeconds,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$HistoryEntriesTableFilterComposer
    extends Composer<_$AppDatabase, $HistoryEntriesTable> {
  $$HistoryEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get pluginId => $composableBuilder(
    column: $table.pluginId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get posterUrl => $composableBuilder(
    column: $table.posterUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastEpisodeOrChapterId => $composableBuilder(
    column: $table.lastEpisodeOrChapterId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastEpisodeOrChapterName => $composableBuilder(
    column: $table.lastEpisodeOrChapterName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get positionSeconds => $composableBuilder(
    column: $table.positionSeconds,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$HistoryEntriesTableOrderingComposer
    extends Composer<_$AppDatabase, $HistoryEntriesTable> {
  $$HistoryEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get pluginId => $composableBuilder(
    column: $table.pluginId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get posterUrl => $composableBuilder(
    column: $table.posterUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastEpisodeOrChapterId => $composableBuilder(
    column: $table.lastEpisodeOrChapterId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastEpisodeOrChapterName => $composableBuilder(
    column: $table.lastEpisodeOrChapterName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get positionSeconds => $composableBuilder(
    column: $table.positionSeconds,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$HistoryEntriesTableAnnotationComposer
    extends Composer<_$AppDatabase, $HistoryEntriesTable> {
  $$HistoryEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get pluginId =>
      $composableBuilder(column: $table.pluginId, builder: (column) => column);

  GeneratedColumn<String> get itemId =>
      $composableBuilder(column: $table.itemId, builder: (column) => column);

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get posterUrl =>
      $composableBuilder(column: $table.posterUrl, builder: (column) => column);

  GeneratedColumn<String> get lastEpisodeOrChapterId => $composableBuilder(
    column: $table.lastEpisodeOrChapterId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastEpisodeOrChapterName => $composableBuilder(
    column: $table.lastEpisodeOrChapterName,
    builder: (column) => column,
  );

  GeneratedColumn<int> get positionSeconds => $composableBuilder(
    column: $table.positionSeconds,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$HistoryEntriesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $HistoryEntriesTable,
          HistoryEntry,
          $$HistoryEntriesTableFilterComposer,
          $$HistoryEntriesTableOrderingComposer,
          $$HistoryEntriesTableAnnotationComposer,
          $$HistoryEntriesTableCreateCompanionBuilder,
          $$HistoryEntriesTableUpdateCompanionBuilder,
          (
            HistoryEntry,
            BaseReferences<_$AppDatabase, $HistoryEntriesTable, HistoryEntry>,
          ),
          HistoryEntry,
          PrefetchHooks Function()
        > {
  $$HistoryEntriesTableTableManager(
    _$AppDatabase db,
    $HistoryEntriesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$HistoryEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$HistoryEntriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$HistoryEntriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> pluginId = const Value.absent(),
                Value<String> itemId = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String?> posterUrl = const Value.absent(),
                Value<String?> lastEpisodeOrChapterId = const Value.absent(),
                Value<String?> lastEpisodeOrChapterName = const Value.absent(),
                Value<int> positionSeconds = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => HistoryEntriesCompanion(
                pluginId: pluginId,
                itemId: itemId,
                type: type,
                title: title,
                posterUrl: posterUrl,
                lastEpisodeOrChapterId: lastEpisodeOrChapterId,
                lastEpisodeOrChapterName: lastEpisodeOrChapterName,
                positionSeconds: positionSeconds,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String pluginId,
                required String itemId,
                required String type,
                required String title,
                Value<String?> posterUrl = const Value.absent(),
                Value<String?> lastEpisodeOrChapterId = const Value.absent(),
                Value<String?> lastEpisodeOrChapterName = const Value.absent(),
                Value<int> positionSeconds = const Value.absent(),
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => HistoryEntriesCompanion.insert(
                pluginId: pluginId,
                itemId: itemId,
                type: type,
                title: title,
                posterUrl: posterUrl,
                lastEpisodeOrChapterId: lastEpisodeOrChapterId,
                lastEpisodeOrChapterName: lastEpisodeOrChapterName,
                positionSeconds: positionSeconds,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$HistoryEntriesTable, HistoryEntry>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $HistoryEntriesTable,
                    HistoryEntry
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$HistoryEntriesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $HistoryEntriesTable,
      HistoryEntry,
      $$HistoryEntriesTableFilterComposer,
      $$HistoryEntriesTableOrderingComposer,
      $$HistoryEntriesTableAnnotationComposer,
      $$HistoryEntriesTableCreateCompanionBuilder,
      $$HistoryEntriesTableUpdateCompanionBuilder,
      (
        HistoryEntry,
        BaseReferences<_$AppDatabase, $HistoryEntriesTable, HistoryEntry>,
      ),
      HistoryEntry,
      PrefetchHooks Function()
    >;
typedef $$FavoriteEntriesTableCreateCompanionBuilder =
    FavoriteEntriesCompanion Function({
      required String pluginId,
      required String itemId,
      required String type,
      required String title,
      Value<String?> posterUrl,
      required DateTime addedAt,
      Value<int> rowid,
    });
typedef $$FavoriteEntriesTableUpdateCompanionBuilder =
    FavoriteEntriesCompanion Function({
      Value<String> pluginId,
      Value<String> itemId,
      Value<String> type,
      Value<String> title,
      Value<String?> posterUrl,
      Value<DateTime> addedAt,
      Value<int> rowid,
    });

class $$FavoriteEntriesTableFilterComposer
    extends Composer<_$AppDatabase, $FavoriteEntriesTable> {
  $$FavoriteEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get pluginId => $composableBuilder(
    column: $table.pluginId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get posterUrl => $composableBuilder(
    column: $table.posterUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FavoriteEntriesTableOrderingComposer
    extends Composer<_$AppDatabase, $FavoriteEntriesTable> {
  $$FavoriteEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get pluginId => $composableBuilder(
    column: $table.pluginId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get posterUrl => $composableBuilder(
    column: $table.posterUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FavoriteEntriesTableAnnotationComposer
    extends Composer<_$AppDatabase, $FavoriteEntriesTable> {
  $$FavoriteEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get pluginId =>
      $composableBuilder(column: $table.pluginId, builder: (column) => column);

  GeneratedColumn<String> get itemId =>
      $composableBuilder(column: $table.itemId, builder: (column) => column);

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get posterUrl =>
      $composableBuilder(column: $table.posterUrl, builder: (column) => column);

  GeneratedColumn<DateTime> get addedAt =>
      $composableBuilder(column: $table.addedAt, builder: (column) => column);
}

class $$FavoriteEntriesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FavoriteEntriesTable,
          FavoriteEntry,
          $$FavoriteEntriesTableFilterComposer,
          $$FavoriteEntriesTableOrderingComposer,
          $$FavoriteEntriesTableAnnotationComposer,
          $$FavoriteEntriesTableCreateCompanionBuilder,
          $$FavoriteEntriesTableUpdateCompanionBuilder,
          (
            FavoriteEntry,
            BaseReferences<_$AppDatabase, $FavoriteEntriesTable, FavoriteEntry>,
          ),
          FavoriteEntry,
          PrefetchHooks Function()
        > {
  $$FavoriteEntriesTableTableManager(
    _$AppDatabase db,
    $FavoriteEntriesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FavoriteEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FavoriteEntriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FavoriteEntriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> pluginId = const Value.absent(),
                Value<String> itemId = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String?> posterUrl = const Value.absent(),
                Value<DateTime> addedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FavoriteEntriesCompanion(
                pluginId: pluginId,
                itemId: itemId,
                type: type,
                title: title,
                posterUrl: posterUrl,
                addedAt: addedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String pluginId,
                required String itemId,
                required String type,
                required String title,
                Value<String?> posterUrl = const Value.absent(),
                required DateTime addedAt,
                Value<int> rowid = const Value.absent(),
              }) => FavoriteEntriesCompanion.insert(
                pluginId: pluginId,
                itemId: itemId,
                type: type,
                title: title,
                posterUrl: posterUrl,
                addedAt: addedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FavoriteEntriesTable, FavoriteEntry>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $FavoriteEntriesTable,
                    FavoriteEntry
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FavoriteEntriesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FavoriteEntriesTable,
      FavoriteEntry,
      $$FavoriteEntriesTableFilterComposer,
      $$FavoriteEntriesTableOrderingComposer,
      $$FavoriteEntriesTableAnnotationComposer,
      $$FavoriteEntriesTableCreateCompanionBuilder,
      $$FavoriteEntriesTableUpdateCompanionBuilder,
      (
        FavoriteEntry,
        BaseReferences<_$AppDatabase, $FavoriteEntriesTable, FavoriteEntry>,
      ),
      FavoriteEntry,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$RepositoriesTableTableManager get repositories =>
      $$RepositoriesTableTableManager(_db, _db.repositories);
  $$PluginsCacheTableTableManager get pluginsCache =>
      $$PluginsCacheTableTableManager(_db, _db.pluginsCache);
  $$HistoryEntriesTableTableManager get historyEntries =>
      $$HistoryEntriesTableTableManager(_db, _db.historyEntries);
  $$FavoriteEntriesTableTableManager get favoriteEntries =>
      $$FavoriteEntriesTableTableManager(_db, _db.favoriteEntries);
}
