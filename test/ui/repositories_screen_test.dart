import 'dart:convert';
import 'dart:typed_data';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/features/repositories/repositories_screen.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

typedef _MockHandler = Future<ResponseBody> Function(RequestOptions options);

class _MockHttpClientAdapter implements HttpClientAdapter {
  _MockHttpClientAdapter(this._handler);

  _MockHandler _handler;

  set handler(_MockHandler value) => _handler = value;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return _handler(options);
  }
}

ResponseBody _jsonResponse(
  Object body, {
  int statusCode = 200,
  Map<String, List<String>>? headers,
}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      ...?headers,
    },
  );
}

ResponseBody _textResponse(
  String body, {
  int statusCode = 200,
}) {
  return ResponseBody.fromString(
    body,
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['text/plain'],
    },
  );
}

void main() {
  const repoUrl = 'https://example.com/source_repo.json';
  const pluginUrl = 'https://example.com/plugins/demo_movie.js';

  late AppDatabase db;
  late Dio dio;
  late _MockHttpClientAdapter adapter;

  Map<String, dynamic> buildManifest({
    String repoName = 'Community Sources',
    String baseUrl = 'https://movie.example.com',
  }) {
    return {
      'schemaVersion': 1,
      'repoId': 'community-sources',
      'repoName': repoName,
      'author': 'claw-dev',
      'plugins': [
        {
          'id': 'demo-movie',
          'name': 'Demo Movie',
          'type': 'movie',
          'version': '1.0.0',
          'format': 'js',
          'entryUrl': pluginUrl,
          'config': {
            'baseUrl': baseUrl,
            'timeoutSeconds': 15,
          },
        },
      ],
    };
  }

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    dio = Dio();
    adapter = _MockHttpClientAdapter((options) async {
      throw UnimplementedError('Unexpected request: ${options.uri}');
    });
    dio.httpClientAdapter = adapter;
  });

  tearDown(() async {
    await db.close();
  });

  Widget buildTestApp() {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        dioProvider.overrideWithValue(dio),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: RepositoriesScreen(),
        ),
      ),
    );
  }

  testWidgets('adds source_repo.json URL, toggles, syncs, edits config, and deletes', (
    tester,
  ) async {
    var syncedRepoName = 'Community Sources';

    adapter.handler = (options) async {
      switch (options.uri.toString()) {
        case repoUrl:
          return _jsonResponse(
            buildManifest(repoName: syncedRepoName),
            headers: {
              'etag': ['"etag-v1"'],
            },
          );
        case pluginUrl:
          return _textResponse('module.exports = { getHome: () => ({ items: [] }) };');
        default:
          return _textResponse('Not Found', statusCode: 404);
      }
    };

    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    expect(find.text('No source repositories added yet'), findsOneWidget);

    // Enter source_repo.json URL and tap Add Repo URL.
    await tester.enterText(find.byType(TextField).first, repoUrl);
    await tester.tap(find.text('Add Repo URL'));
    await tester.pumpAndSettle();

    expect(find.text('Community Sources'), findsOneWidget);
    expect(find.text(repoUrl), findsOneWidget);

    // Toggle repository switch off and verify database state.
    final repoSwitch = find.byType(Switch).first;
    await tester.tap(repoSwitch);
    await tester.pumpAndSettle();

    var storedRepos = await db.select(db.repositories).get();
    expect(storedRepos.single.enabled, isFalse);

    // Sync repository with updated manifest name.
    syncedRepoName = 'Community Sources v2';
    await tester.tap(find.byTooltip('Sync repository'));
    await tester.pumpAndSettle();

    expect(find.text('Community Sources v2'), findsOneWidget);

    // Expand repository to see plugin list and edit config override.
    await tester.tap(find.text('Community Sources v2'));
    await tester.pumpAndSettle();

    expect(find.text('Demo Movie'), findsOneWidget);
    await tester.tap(find.text('Edit Config'));
    await tester.pumpAndSettle();

    final overrideField = find.byKey(const Key('plugin-config-override-field'));
    expect(overrideField, findsOneWidget);
    await tester.enterText(
      overrideField,
      '{"baseUrl": "https://mirror.example.com"}',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final storedPlugin = await (db.select(db.pluginsCache)
          ..where((t) => t.pluginId.equals('demo-movie')))
        .getSingle();
    expect(
      jsonDecode(storedPlugin.overrideConfigJson!),
      {'baseUrl': 'https://mirror.example.com'},
    );

    // Delete repository and verify removal.
    await tester.tap(find.byTooltip('Delete repository'));
    await tester.pumpAndSettle();

    expect(find.text('Community Sources v2'), findsNothing);
    expect(find.text('No source repositories added yet'), findsOneWidget);
  });
}
