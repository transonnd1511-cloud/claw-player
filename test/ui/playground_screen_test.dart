import 'dart:convert';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/app/router.dart';
import 'package:claw_media/core/plugin_engine/host_bridge.dart';
import 'package:claw_media/core/plugin_engine/js_plugin_runtime.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/features/playground/playground_screen.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

typedef _ExecuteHandler = Future<PluginCallResult<dynamic>> Function({
  required String script,
  required Map<String, dynamic> config,
  required String functionName,
  required List<dynamic> args,
  required Duration timeout,
});

class _FakeJsPluginRuntime implements JsPluginRuntime {
  _ExecuteHandler? onExecute;

  final List<
      ({
        String script,
        Map<String, dynamic> config,
        String functionName,
        List<dynamic> args,
        Duration timeout,
      })> calls = [];

  @override
  Future<PluginCallResult<dynamic>> execute({
    required String script,
    required Map<String, dynamic> config,
    required String functionName,
    List<dynamic> args = const [],
    Duration timeout = const Duration(seconds: 15),
  }) {
    calls.add((
      script: script,
      config: config,
      functionName: functionName,
      args: args,
      timeout: timeout,
    ));
    final handler = onExecute;
    if (handler == null) {
      throw UnimplementedError('onExecute not stubbed');
    }
    return handler(
      script: script,
      config: config,
      functionName: functionName,
      args: args,
      timeout: timeout,
    );
  }
}

typedef _MockHttpHandler = Future<ResponseBody> Function(RequestOptions options);

class _MockHttpClientAdapter implements HttpClientAdapter {
  _MockHttpClientAdapter(this._handler);

  _MockHttpHandler _handler;

  set handler(_MockHttpHandler value) => _handler = value;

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

void main() {
  late AppDatabase db;
  late Dio dio;
  late _MockHttpClientAdapter httpAdapter;
  late _FakeJsPluginRuntime fakeRuntime;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    dio = Dio();
    httpAdapter = _MockHttpClientAdapter((options) async {
      throw UnimplementedError('Unexpected HTTP request: ${options.uri}');
    });
    dio.httpClientAdapter = httpAdapter;
    fakeRuntime = _FakeJsPluginRuntime();
  });

  tearDown(() async {
    await db.close();
  });

  Widget buildPlayground({
    String? initialPluginId,
    LocalFilePickerCallback? pickLocalFile,
    LocalFileReaderCallback? readLocalFile,
  }) {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        dioProvider.overrideWithValue(dio),
        jsPluginRuntimeProvider.overrideWithValue(fakeRuntime),
      ],
      child: MaterialApp(
        home: PlaygroundScreen(
          initialPluginId: initialPluginId,
          pickLocalFile: pickLocalFile,
          readLocalFile: readLocalFile,
        ),
      ),
    );
  }

  testWidgets(
    'displays green Schema Valid banner, pretty JSON, Claw.log entries, and HTTP traces on valid output',
    (tester) async {
      final logTime = DateTime.utc(2026, 11, 30, 12, 34, 56, 789);
      fakeRuntime.onExecute = ({
        required script,
        required config,
        required functionName,
        required args,
        required timeout,
      }) async {
        expect(functionName, 'getHome');
        expect(args, [2]);
        expect(config, {'baseUrl': 'https://api.example.com'});
        return PluginCallResult<dynamic>(
          data: {
            'items': [
              {
                'id': 'movie-101',
                'title': 'Neon Horizon',
                'posterUrl': 'https://cdn.example.com/neon.jpg',
              },
            ],
            'hasNext': true,
          },
          logs: [
            PluginLogEntry(
              level: 'info',
              message: 'Fetched page 2 successfully',
              timestamp: logTime,
            ),
          ],
          httpTraces: const [
            HttpTraceEntry(
              method: 'GET',
              url: 'https://api.example.com/home?page=2',
              statusCode: 200,
              durationMs: 145,
            ),
            HttpTraceEntry(
              method: 'POST',
              url: 'https://api.example.com/telemetry',
              statusCode: 502,
              durationMs: 320,
              error: 'Bad Gateway',
            ),
          ],
          durationMs: 180,
        );
      };

      await tester.pumpWidget(buildPlayground());
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('playground-script-field')),
        'module.exports = { getHome: (page) => ({ items: [], hasNext: false }) };',
      );
      await tester.enterText(
        find.byKey(const Key('playground-config-field')),
        '{"baseUrl": "https://api.example.com"}',
      );
      await tester.enterText(
        find.byKey(const Key('playground-arg-page')),
        '2',
      );

      await tester.ensureVisible(find.byKey(const Key('playground-run-button')));
      await tester.tap(find.byKey(const Key('playground-run-button')));
      await tester.pumpAndSettle();

      // Green Schema Valid banner.
      expect(find.byKey(const Key('playground-schema-valid-banner')), findsOneWidget);
      expect(find.text('Schema Valid'), findsOneWidget);
      expect(find.textContaining('PagedMediaResult'), findsOneWidget);

      // Pretty-printed JSON output tab.
      expect(find.textContaining('"id": "movie-101"'), findsOneWidget);
      expect(find.textContaining('"title": "Neon Horizon"'), findsOneWidget);

      // Switch to Claw.log console tab.
      await tester.ensureVisible(find.textContaining('Claw.log'));
      await tester.tap(find.textContaining('Claw.log'));
      await tester.pumpAndSettle();

      expect(find.textContaining('INFO'), findsOneWidget);
      expect(find.textContaining('Fetched page 2 successfully'), findsOneWidget);
      expect(find.textContaining('12:34:56'), findsOneWidget);

      // Switch to HTTP inspector tab.
      await tester.tap(find.textContaining('HTTP'));
      await tester.pumpAndSettle();

      expect(find.text('GET'), findsOneWidget);
      expect(find.text('https://api.example.com/home?page=2'), findsOneWidget);
      expect(find.textContaining('200'), findsOneWidget);
      expect(find.textContaining('145 ms'), findsOneWidget);
      expect(find.text('POST'), findsOneWidget);
      expect(find.text('https://api.example.com/telemetry'), findsOneWidget);
      expect(find.textContaining('502'), findsOneWidget);
      expect(find.textContaining('320 ms'), findsOneWidget);
      expect(find.textContaining('Bad Gateway'), findsOneWidget);
    },
  );

  testWidgets(
    'displays red Schema Validation Failed banner with exact field and message when streams is empty',
    (tester) async {
      fakeRuntime.onExecute = ({
        required script,
        required config,
        required functionName,
        required args,
        required timeout,
      }) async {
        expect(functionName, 'getStream');
        expect(args, ['ep-42']);
        return PluginCallResult<dynamic>(
          data: const {'streams': []},
          logs: [
            PluginLogEntry(
              level: 'warn',
              message: 'No streams extracted',
              timestamp: DateTime.utc(2026, 11, 30, 10, 0, 0),
            ),
          ],
          httpTraces: const [],
          durationMs: 65,
        );
      };

      await tester.pumpWidget(buildPlayground());
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('playground-script-field')),
        'module.exports = { getStream: (id) => ({ streams: [] }) };',
      );

      // Select getStream function.
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'getStream'));
      await tester.tap(find.widgetWithText(ChoiceChip, 'getStream'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('playground-arg-episodeId')),
        'ep-42',
      );

      await tester.ensureVisible(find.byKey(const Key('playground-run-button')));
      await tester.tap(find.byKey(const Key('playground-run-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('playground-schema-error-banner')), findsOneWidget);
      expect(
        find.text('Schema Validation Failed: streams — must contain at least one stream'),
        findsOneWidget,
      );
      expect(find.textContaining('"streams": []'), findsOneWidget);
    },
  );

  testWidgets('loads local JS file and hot reloads changes from disk', (
    tester,
  ) async {
    const filePath = '/tmp/sample_plugin.js';
    final diskFiles = <String, String>{
      filePath: '// version 1\nmodule.exports = {};',
    };

    await tester.pumpWidget(
      buildPlayground(
        pickLocalFile: () async => filePath,
        readLocalFile: (path) async => diskFiles[path]!,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Load Local .js'));
    await tester.pumpAndSettle();

    final scriptField = tester.widget<TextField>(
      find.byKey(const Key('playground-script-field')),
    );
    expect(scriptField.controller?.text, '// version 1\nmodule.exports = {};');

    // Update file contents and click Hot Reload.
    diskFiles[filePath] =
        '// version 2\nmodule.exports = { getChannels: () => ({ channels: [] }) };';
    await tester.tap(find.byKey(const Key('playground-hot-reload-button')));
    await tester.pumpAndSettle();

    expect(
      scriptField.controller?.text,
      '// version 2\nmodule.exports = { getChannels: () => ({ channels: [] }) };',
    );
  });

  testWidgets('loads raw URL via Dio and hot reloads updated remote script', (
    tester,
  ) async {
    const rawUrl = 'https://raw.example.com/plugin.js';
    var fetchCount = 0;
    httpAdapter.handler = (options) async {
      expect(options.uri.toString(), rawUrl);
      fetchCount++;
      final body = fetchCount == 1 ? '// remote v1' : '// remote v2';
      return ResponseBody.fromString(
        body,
        200,
        headers: {
          Headers.contentTypeHeader: ['text/plain'],
        },
      );
    };

    await tester.pumpWidget(buildPlayground());
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('playground-url-field')),
      rawUrl,
    );
    await tester.tap(find.text('Load URL'));
    await tester.pumpAndSettle();

    final scriptField = tester.widget<TextField>(
      find.byKey(const Key('playground-script-field')),
    );
    expect(scriptField.controller?.text, '// remote v1');

    await tester.tap(find.byKey(const Key('playground-hot-reload-button')));
    await tester.pumpAndSettle();

    expect(fetchCount, 2);
    expect(scriptField.controller?.text, '// remote v2');
  });

  testWidgets(
    'displays runtime and timeout error banners cleanly',
    (tester) async {
      fakeRuntime.onExecute = ({
        required script,
        required config,
        required functionName,
        required args,
        required timeout,
      }) async {
        throw PluginTimeoutException(
          'Plugin function "$functionName" timed out after 15000ms',
          const Duration(seconds: 15),
        );
      };

      await tester.pumpWidget(buildPlayground());
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('playground-script-field')),
        'module.exports = { getChannels: () => ({ channels: [] }) };',
      );
      await tester.ensureVisible(
        find.widgetWithText(ChoiceChip, 'getChannels'),
      );
      await tester.tap(find.widgetWithText(ChoiceChip, 'getChannels'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('playground-run-button')));
      await tester.tap(find.byKey(const Key('playground-run-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('playground-schema-error-banner')), findsOneWidget);
      expect(find.text('Plugin Timeout'), findsOneWidget);
      expect(find.textContaining('timed out after 15000ms'), findsOneWidget);

      fakeRuntime.onExecute = ({
        required script,
        required config,
        required functionName,
        required args,
        required timeout,
      }) async {
        throw const PluginRuntimeException('ReferenceError: foo is not defined');
      };

      await tester.tap(find.byKey(const Key('playground-run-button')));
      await tester.pumpAndSettle();

      expect(find.text('Plugin Runtime Error'), findsOneWidget);
      expect(
        find.text('ReferenceError: foo is not defined'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'copies error banner, Claw.log entries, and HTTP traces to clipboard',
    (tester) async {
      final copiedTexts = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<dynamic, dynamic>;
            copiedTexts.add(args['text'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      fakeRuntime.onExecute = ({
        required script,
        required config,
        required functionName,
        required args,
        required timeout,
      }) async {
        return PluginCallResult<dynamic>(
          data: const {'streams': <dynamic>[]},
          logs: [
            PluginLogEntry(
              level: 'error',
              message: 'Failed to parse m3u8',
              timestamp: DateTime.utc(2026, 12, 1, 7, 30, 5),
            ),
          ],
          httpTraces: const [
            HttpTraceEntry(
              method: 'GET',
              url: 'https://phimapi.com/phim/broken',
              statusCode: 500,
              durationMs: 88,
              error: 'Internal Server Error',
            ),
          ],
          durationMs: 90,
        );
      };

      await tester.pumpWidget(buildPlayground());
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('playground-script-field')),
        'module.exports = { getStream: () => ({ streams: [] }) };',
      );
      await tester.ensureVisible(
        find.widgetWithText(ChoiceChip, 'getStream'),
      );
      await tester.tap(find.widgetWithText(ChoiceChip, 'getStream'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('playground-run-button')));
      await tester.tap(find.byKey(const Key('playground-run-button')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('playground-copy-banner-button')),
      );
      await tester.tap(find.byKey(const Key('playground-copy-banner-button')));
      await tester.pumpAndSettle();

      expect(copiedTexts.last, contains('Schema Validation Failed: streams'));

      await tester.ensureVisible(find.text('Claw.log (1)'));
      await tester.tap(find.text('Claw.log (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('playground-copy-logs-button')));
      await tester.pumpAndSettle();

      expect(copiedTexts.last, contains('[ERROR]'));
      expect(copiedTexts.last, contains('Failed to parse m3u8'));

      await tester.tap(find.text('HTTP (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('playground-copy-http-button')));
      await tester.pumpAndSettle();

      expect(
        copiedTexts.last,
        contains('GET 500 (88 ms) https://phimapi.com/phim/broken'),
      );
      expect(copiedTexts.last, contains('Error: Internal Server Error'));
    },
  );

  testWidgets(
    'router /playground?pluginId= pre-loads cached script and effective config',
    (tester) async {
      await db.into(db.repositories).insert(
            RepositoriesCompanion.insert(
              url: 'https://example.com/repo.json',
              repoId: 'repo-1',
              repoName: 'Test Repo',
              rawManifestJson: '{}',
            ),
          );
      await db.into(db.pluginsCache).insert(
            PluginsCacheCompanion.insert(
              repoUrl: 'https://example.com/repo.json',
              pluginId: 'demo-movie',
              name: 'Demo Movie',
              type: 'movie',
              format: 'js',
              version: '1.0.0',
              entryUrl: 'https://example.com/demo.js',
              scriptPayload:
                  'module.exports = { getDetail: (id) => ({ id, title: "Demo" }) };',
              defaultConfigJson: jsonEncode({
                'baseUrl': 'https://default.example.com',
                'timeoutSeconds': 10,
              }),
              overrideConfigJson: Value(
                jsonEncode({'baseUrl': 'https://override.example.com'}),
              ),
            ),
          );

      final router = createAppRouter(
        initialLocation: '/playground?pluginId=demo-movie',
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            dioProvider.overrideWithValue(dio),
            jsPluginRuntimeProvider.overrideWithValue(fakeRuntime),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PlaygroundScreen), findsOneWidget);

      final scriptField = tester.widget<TextField>(
        find.byKey(const Key('playground-script-field')),
      );
      expect(
        scriptField.controller?.text,
        'module.exports = { getDetail: (id) => ({ id, title: "Demo" }) };',
      );

      final configField = tester.widget<TextField>(
        find.byKey(const Key('playground-config-field')),
      );
      final decodedConfig = jsonDecode(configField.controller!.text) as Map;
      expect(decodedConfig['baseUrl'], 'https://override.example.com');
      expect(decodedConfig['timeoutSeconds'], 10);
    },
  );
}
