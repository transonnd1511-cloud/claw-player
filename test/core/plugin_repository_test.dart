import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:claw_media/core/plugin_engine/js_plugin_runtime.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/repo_manager/repo_manager_service.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_js/flutter_js.dart';
import 'package:flutter_test/flutter_test.dart';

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

class _RecordedJsCall {
  const _RecordedJsCall({
    required this.script,
    required this.config,
    required this.functionName,
    required this.args,
  });

  final String script;
  final Map<String, dynamic> config;
  final String functionName;
  final List<dynamic> args;
}

typedef _JsCallHandler = FutureOr<dynamic> Function(
  _RecordedJsCall call,
  _FakeJavascriptRuntime runtime,
);

class _FakeJavascriptRuntime extends JavascriptRuntime {
  _FakeJavascriptRuntime(this._onCall, this._recordedCalls);

  final _JsCallHandler _onCall;
  final List<_RecordedJsCall> _recordedCalls;
  final Map<String, dynamic Function(dynamic args)> channels = {};

  Map<String, dynamic> _config = const {};
  String _script = '';
  bool disposed = false;

  @override
  void dispose() {
    disposed = true;
  }

  @override
  JsEvalResult evaluate(String code, {String? sourceUrl}) {
    if (code.contains('globalThis.Claw =')) {
      final match = RegExp(r'config:\s*(\{.*?\}),\n', dotAll: true).firstMatch(code);
      if (match != null) {
        _config = Map<String, dynamic>.from(jsonDecode(match.group(1)!) as Map);
      }
      return JsEvalResult('undefined', null);
    }

    if (code.contains('__clawOk')) {
      final fnMatch = RegExp(r'__target\[(".*?")\]').firstMatch(code);
      final argsMatch = RegExp(r'__fn\.apply\(__target,\s*(\[.*?\])\);', dotAll: true)
          .firstMatch(code);
      final functionName =
          fnMatch != null ? jsonDecode(fnMatch.group(1)!) as String : '';
      final args =
          argsMatch != null ? jsonDecode(argsMatch.group(1)!) as List<dynamic> : const [];

      final call = _RecordedJsCall(
        script: _script,
        config: _config,
        functionName: functionName,
        args: args,
      );
      _recordedCalls.add(call);

      final outcome = _onCall(call, this);
      if (outcome is Future<dynamic>) {
        final wrapped = outcome.then<dynamic>(
          (value) => jsonEncode({'__clawOk': true, 'data': value}),
        );
        return JsEvalResult("Instance of 'Future<dynamic>'", wrapped);
      }
      if (outcome is JsEvalResult) {
        return outcome;
      }
      return JsEvalResult(
        jsonEncode({'__clawOk': true, 'data': outcome}),
        null,
      );
    }

    _script = code;
    return JsEvalResult('undefined', null);
  }

  @override
  Future<JsEvalResult> evaluateAsync(String code, {String? sourceUrl}) async {
    return evaluate(code, sourceUrl: sourceUrl);
  }

  @override
  bool setupBridge(String channelName, void Function(dynamic args) fn) {
    channels[channelName] = fn as dynamic Function(dynamic args);
    return true;
  }

  @override
  int executePendingJob() => 0;

  @override
  String getEngineInstanceId() => 'fake-${identityHashCode(this)}';

  @override
  void initChannelFunctions() {}

  @override
  JsEvalResult callFunction(Pointer<NativeType> fn, Pointer<NativeType> obj) {
    throw UnimplementedError();
  }

  @override
  T? convertValue<T>(JsEvalResult jsValue) => jsValue.rawResult as T?;

  @override
  String jsonStringify(JsEvalResult jsValue) => jsonEncode(jsValue.rawResult);

  @override
  void setInspectable(bool inspectable) {}
}

ResponseBody _jsonResponse(Object body) {
  return ResponseBody.fromString(
    jsonEncode(body),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

ResponseBody _textResponse(String body) {
  return ResponseBody.fromString(
    body,
    200,
    headers: {
      Headers.contentTypeHeader: ['text/plain'],
    },
  );
}

void main() {
  late AppDatabase db;
  late Dio dio;
  late _MockHttpClientAdapter httpAdapter;
  late RepoManagerService repoManager;
  late List<_RecordedJsCall> jsCalls;
  late _JsCallHandler jsHandler;
  late JsPluginRuntime jsRuntime;
  late PluginRepository repository;

  const repoUrl = 'https://example.com/repo.json';
  const movieUrl = 'https://example.com/plugins/movie.js';
  const comicUrl = 'https://example.com/plugins/comic.js';
  const novelUrl = 'https://example.com/plugins/novel.js';
  const iptvJsUrl = 'https://example.com/plugins/iptv.js';
  const iptvM3uUrl = 'https://example.com/plugins/iptv.m3u';
  const iptvJsonUrl = 'https://example.com/plugins/iptv.json';
  const badIptvJsonUrl = 'https://example.com/plugins/bad_iptv.json';

  const sampleM3u = '''
#EXTM3U
#EXTINF:-1 tvg-id="vtv1" tvg-logo="https://img.example/vtv1.png" group-title="VTV",VTV1 HD
#EXTVLCOPT:http-user-agent=ClawTV/1.0
https://stream.example/vtv1.m3u8
''';

  const sampleIptvJson = '''
{
  "channels": [
    {
      "id": "htv7",
      "name": "HTV7 HD",
      "group": "HTV",
      "streamUrl": "https://stream.example/htv7.m3u8"
    }
  ]
}
''';

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    dio = Dio();
    httpAdapter = _MockHttpClientAdapter((options) async {
      switch (options.uri.toString()) {
        case repoUrl:
          return _jsonResponse({
            'schemaVersion': 1,
            'repoId': 'test-repo',
            'repoName': 'Test Repo',
            'plugins': [
              {
                'id': 'movie-js',
                'name': 'Movie JS',
                'type': 'movie',
                'version': '1.0.0',
                'format': 'js',
                'entryUrl': movieUrl,
                'config': {
                  'baseUrl': 'https://movie.default.example',
                  'timeoutMs': 2000,
                },
              },
              {
                'id': 'comic-js',
                'name': 'Comic JS',
                'type': 'comic',
                'version': '1.0.0',
                'format': 'js',
                'entryUrl': comicUrl,
              },
              {
                'id': 'novel-js',
                'name': 'Novel JS',
                'type': 'novel',
                'version': '1.0.0',
                'format': 'js',
                'entryUrl': novelUrl,
              },
              {
                'id': 'iptv-js',
                'name': 'IPTV JS',
                'type': 'iptv',
                'version': '1.0.0',
                'format': 'js',
                'entryUrl': iptvJsUrl,
              },
              {
                'id': 'iptv-m3u',
                'name': 'IPTV M3U',
                'type': 'iptv',
                'version': '1.0.0',
                'format': 'm3u',
                'entryUrl': iptvM3uUrl,
              },
              {
                'id': 'iptv-json',
                'name': 'IPTV JSON',
                'type': 'iptv',
                'version': '1.0.0',
                'format': 'json',
                'entryUrl': iptvJsonUrl,
              },
              {
                'id': 'bad-iptv-json',
                'name': 'Bad IPTV JSON',
                'type': 'iptv',
                'version': '1.0.0',
                'format': 'json',
                'entryUrl': badIptvJsonUrl,
              },
            ],
          });
        case movieUrl:
          return _textResponse('// movie-plugin-script');
        case comicUrl:
          return _textResponse('// comic-plugin-script');
        case novelUrl:
          return _textResponse('// novel-plugin-script');
        case iptvJsUrl:
          return _textResponse('// iptv-js-plugin-script');
        case iptvM3uUrl:
          return _textResponse(sampleM3u);
        case iptvJsonUrl:
          return _textResponse(sampleIptvJson);
        case badIptvJsonUrl:
          return _textResponse('{"channels": [{"id": "c1", "name": "Broken"}]}');
        case 'https://plugin-api.example/data':
          return _jsonResponse({'ok': true});
        default:
          throw UnimplementedError('Unexpected URL: ${options.uri}');
      }
    });
    dio.httpClientAdapter = httpAdapter;

    repoManager = RepoManagerService(db, dio);
    await repoManager.addRepository(repoUrl);
    await repoManager.saveConfigOverride(
      repoUrl,
      'movie-js',
      {'baseUrl': 'https://movie.override.example', 'apiKey': 'secret'},
    );

    jsCalls = [];
    jsHandler = (call, rt) => throw UnimplementedError('No JS handler configured');
    jsRuntime = JsPluginRuntime(
      dio: dio,
      runtimeFactory: () => _FakeJavascriptRuntime(
        (call, rt) => jsHandler(call, rt),
        jsCalls,
      ),
    );
    repository = PluginRepository(repoManager, jsRuntime);
  });

  tearDown(() async {
    await db.close();
  });

  group('Movie JS plugin dispatch', () {
    test('getHome, search, getDetail, and getStream validate models and pass effective config', () async {
      jsHandler = (call, rt) {
        switch (call.functionName) {
          case 'getHome':
            return {
              'items': [
                {
                  'id': 'm1',
                  'title': 'Inception',
                  'posterUrl': 'https://img.example/m1.jpg',
                  'subtitle': '2010',
                  'type': 'movie',
                },
              ],
              'hasNext': true,
            };
          case 'search':
            return {
              'items': [
                {'id': 'm2', 'title': 'Interstellar'},
              ],
              'hasNext': false,
            };
          case 'getDetail':
            return {
              'id': 'm1',
              'title': 'Inception',
              'description': 'Dream heist',
              'tags': ['Sci-Fi', 'Thriller'],
              'servers': [
                {
                  'name': 'VIP',
                  'episodes': [
                    {'id': 'ep-1', 'name': 'Full'},
                  ],
                },
              ],
            };
          case 'getStream':
            return {
              'streams': [
                {
                  'url': 'https://cdn.example/inception.m3u8',
                  'quality': '1080p',
                  'headers': {'Referer': 'https://movie.override.example/'},
                  'subtitles': [
                    {
                      'url': 'https://cdn.example/en.vtt',
                      'label': 'English',
                      'lang': 'en',
                    },
                  ],
                },
              ],
            };
          default:
            throw StateError('Unexpected function: ${call.functionName}');
        }
      };

      final home = await repository.getHome('movie-js', page: 2);
      expect(home.items, hasLength(1));
      expect(home.items.single.id, 'm1');
      expect(home.items.single.title, 'Inception');
      expect(home.hasNext, isTrue);

      final searchResult = await repository.search('movie-js', 'inter', page: 3);
      expect(searchResult.items.single.title, 'Interstellar');
      expect(searchResult.hasNext, isFalse);

      final detail = await repository.getDetail('movie-js', 'm1');
      expect(detail.id, 'm1');
      expect(detail.tags, ['Sci-Fi', 'Thriller']);
      expect(detail.servers.single.name, 'VIP');
      expect(detail.servers.single.episodes.single.id, 'ep-1');

      final streamResult = await repository.getStream('movie-js', 'ep-1');
      expect(streamResult.streams.single.url, 'https://cdn.example/inception.m3u8');
      expect(streamResult.streams.single.quality, '1080p');
      expect(
        streamResult.streams.single.headers,
        {'Referer': 'https://movie.override.example/'},
      );
      expect(streamResult.streams.single.subtitles.single.lang, 'en');

      expect(jsCalls, hasLength(4));
      expect(jsCalls[0].script, '// movie-plugin-script');
      expect(jsCalls[0].config, {
        'baseUrl': 'https://movie.override.example',
        'timeoutMs': 2000,
        'apiKey': 'secret',
      });
      expect(jsCalls[0].functionName, 'getHome');
      expect(jsCalls[0].args, [2]);
      expect(jsCalls[1].functionName, 'search');
      expect(jsCalls[1].args, ['inter', 3]);
      expect(jsCalls[2].functionName, 'getDetail');
      expect(jsCalls[2].args, ['m1']);
      expect(jsCalls[3].functionName, 'getStream');
      expect(jsCalls[3].args, ['ep-1']);
    });

    test('getCategories returns parsed categories when exported (List or Map) and getHome passes categoryId', () async {
      jsHandler = (call, rt) {
        switch (call.functionName) {
          case 'getCategories':
            return [
              {'id': 'phim-bo', 'name': 'Phim Bộ'},
              {'id': 'phim-le', 'name': 'Phim Lẻ'},
            ];
          case 'getHome':
            return {
              'items': [
                {'id': 'm10', 'title': 'Filtered Movie'},
              ],
              'hasNext': false,
            };
          default:
            throw StateError('Unexpected function: ${call.functionName}');
        }
      };

      final listCategories = await repository.getCategories('movie-js');
      expect(listCategories, hasLength(2));
      expect(listCategories[0].id, 'phim-bo');
      expect(listCategories[0].name, 'Phim Bộ');
      expect(listCategories[1].id, 'phim-le');

      jsHandler = (call, rt) => {
            'categories': [
              {'id': 'anime', 'name': 'Anime'},
            ],
          };
      final mapCategories = await repository.getCategories('movie-js');
      expect(mapCategories, hasLength(1));
      expect(mapCategories.single.id, 'anime');
      expect(mapCategories.single.name, 'Anime');

      jsHandler = (call, rt) => {
            'items': [
              {'id': 'm10', 'title': 'Filtered Movie'},
            ],
            'hasNext': false,
          };
      final home = await repository.getHome(
        'movie-js',
        page: 1,
        categoryId: 'phim-bo',
      );
      expect(home.items.single.id, 'm10');
      expect(jsCalls.last.functionName, 'getHome');
      expect(jsCalls.last.args, [1, 'phim-bo']);
    });

    test('getCategories returns empty list when not exported or returns null', () async {
      jsHandler = (call, rt) => JsEvalResult(
            jsonEncode({
              '__clawOk': false,
              'error': 'Plugin function "getCategories" is not exported.',
            }),
            null,
          );
      expect(await repository.getCategories('movie-js'), isEmpty);

      jsHandler = (call, rt) => JsEvalResult(
            jsonEncode({
              '__clawOk': false,
              'error': 'TypeError: target.getCategories is not a function',
            }),
            null,
          );
      expect(await repository.getCategories('movie-js'), isEmpty);

      jsHandler = (call, rt) => JsEvalResult(
            jsonEncode({
              '__clawOk': false,
              'error': 'ReferenceError: getCategories is undefined',
            }),
            null,
          );
      expect(await repository.getCategories('movie-js'), isEmpty);

      jsHandler = (call, rt) => null;
      expect(await repository.getCategories('movie-js'), isEmpty);
    });

    test('getHomeSections returns parsed sections when exported (List or Map)', () async {
      jsHandler = (call, rt) {
        expect(call.functionName, 'getHomeSections');
        expect(call.args, isEmpty);
        return [
          {
            'id': 'hero',
            'title': 'Nổi bật',
            'layout': 'hero',
            'items': [
              {'id': 'h1', 'title': 'Hero Film', 'rating': 9.1, 'badge': '4K'},
            ],
          },
          {
            'id': 'top-phim-le',
            'title': 'Top Phim Lẻ',
            'categoryId': 'phim-le',
            'items': [
              {'id': 'm1', 'title': 'Movie One'},
            ],
          },
        ];
      };

      final listSections = await repository.getHomeSections('movie-js');
      expect(listSections, hasLength(2));
      expect(listSections[0].id, 'hero');
      expect(listSections[0].layout, 'hero');
      expect(listSections[0].items.single.badge, '4K');
      expect(listSections[1].categoryId, 'phim-le');
      expect(listSections[1].layout, 'horizontal');

      jsHandler = (call, rt) => {
            'sections': [
              {
                'id': 'phim-bo',
                'title': 'Phim Bộ',
                'categoryId': 'phim-bo',
                'items': [
                  {'id': 's1', 'title': 'Series One'},
                ],
              },
            ],
          };
      final mapSections = await repository.getHomeSections('movie-js');
      expect(mapSections, hasLength(1));
      expect(mapSections.single.id, 'phim-bo');
      expect(mapSections.single.items.single.title, 'Series One');
    });

    test('getHomeSections returns empty list when not exported, null, or non-JS', () async {
      jsHandler = (call, rt) => JsEvalResult(
            jsonEncode({
              '__clawOk': false,
              'error': 'Plugin function "getHomeSections" is not exported.',
            }),
            null,
          );
      expect(await repository.getHomeSections('movie-js'), isEmpty);

      jsHandler = (call, rt) => JsEvalResult(
            jsonEncode({
              '__clawOk': false,
              'error': 'TypeError: target.getHomeSections is not a function',
            }),
            null,
          );
      expect(await repository.getHomeSections('movie-js'), isEmpty);

      jsHandler = (call, rt) => JsEvalResult(
            jsonEncode({
              '__clawOk': false,
              'error': 'ReferenceError: getHomeSections is undefined',
            }),
            null,
          );
      expect(await repository.getHomeSections('movie-js'), isEmpty);

      jsHandler = (call, rt) => null;
      expect(await repository.getHomeSections('movie-js'), isEmpty);

      expect(await repository.getHomeSections('iptv-m3u'), isEmpty);
    });
  });

  group('Comic & Novel JS plugin dispatch', () {
    test('getDetail and getChapter support comic image chapters and novel text/html chapters', () async {
      jsHandler = (call, rt) {
        if (call.script == '// comic-plugin-script' && call.functionName == 'getDetail') {
          return {
            'id': 'c1',
            'title': 'Solo Leveling',
            'author': 'Chugong',
            'chapters': [
              {'id': 'chap-1', 'name': 'Chapter 1', 'updatedAt': '2026-01-01'},
            ],
          };
        }
        if (call.script == '// comic-plugin-script' && call.functionName == 'getChapter') {
          return {
            'type': 'comic',
            'images': [
              {
                'url': 'https://img.example/p1.jpg',
                'headers': {'Referer': 'https://comic.example/'},
              },
            ],
          };
        }
        if (call.script == '// novel-plugin-script' && call.functionName == 'getChapter') {
          return {
            'type': 'novel',
            'content': '<p>Once upon a time...</p>',
            'isHtml': true,
          };
        }
        throw StateError('Unexpected call: ${call.script} ${call.functionName}');
      };

      final comicDetail = await repository.getDetail('comic-js', 'c1');
      expect(comicDetail.author, 'Chugong');
      expect(comicDetail.chapters.single.id, 'chap-1');

      final comicChapter = await repository.getChapter('comic-js', 'chap-1');
      expect(comicChapter.type, 'comic');
      expect(comicChapter.images.single.url, 'https://img.example/p1.jpg');
      expect(comicChapter.images.single.headers, {'Referer': 'https://comic.example/'});

      final novelChapter = await repository.getChapter('novel-js', 'chap-n1');
      expect(novelChapter.type, 'novel');
      expect(novelChapter.content, '<p>Once upon a time...</p>');
      expect(novelChapter.isHtml, isTrue);

      expect(jsCalls.last.args, ['chap-n1']);
    });
  });

  group('IPTV dispatch (js, m3u, json)', () {
    test('dispatches js IPTV plugin to JsPluginRuntime.getChannels', () async {
      jsHandler = (call, rt) {
        expect(call.functionName, 'getChannels');
        expect(call.args, isEmpty);
        return {
          'channels': [
            {
              'id': 'vtv3',
              'name': 'VTV3 HD',
              'group': 'VTV',
              'streamUrl': 'https://stream.example/vtv3.m3u8',
              'headers': {'User-Agent': 'Claw/1.0'},
            },
          ],
        };
      };

      final channels = await repository.getChannels('iptv-js');
      expect(channels, hasLength(1));
      expect(channels.single.id, 'vtv3');
      expect(channels.single.name, 'VTV3 HD');
      expect(channels.single.headers, {'User-Agent': 'Claw/1.0'});
    });

    test('dispatches m3u IPTV plugin to IptvParser.parseM3u without calling JS runtime', () async {
      final channels = await repository.getChannels('iptv-m3u');

      expect(channels, hasLength(1));
      expect(channels.single.id, 'vtv1');
      expect(channels.single.name, 'VTV1 HD');
      expect(channels.single.group, 'VTV');
      expect(channels.single.logoUrl, 'https://img.example/vtv1.png');
      expect(channels.single.streamUrl, 'https://stream.example/vtv1.m3u8');
      expect(channels.single.headers, {'User-Agent': 'ClawTV/1.0'});
      expect(jsCalls, isEmpty);
    });

    test('dispatches json IPTV plugin to IptvParser.parseJson without calling JS runtime', () async {
      final channels = await repository.getChannels('iptv-json');

      expect(channels, hasLength(1));
      expect(channels.single.id, 'htv7');
      expect(channels.single.name, 'HTV7 HD');
      expect(channels.single.group, 'HTV');
      expect(channels.single.streamUrl, 'https://stream.example/htv7.m3u8');
      expect(jsCalls, isEmpty);
    });

    test('rejects non-channel methods on m3u/json IPTV plugins with PluginExecutionException', () async {
      await expectLater(
        repository.getHome('iptv-m3u'),
        throwsA(
          isA<PluginExecutionException>()
              .having((e) => e.pluginId, 'pluginId', 'iptv-m3u')
              .having((e) => e.functionName, 'functionName', 'getHome'),
        ),
      );
    });
  });

  group('Fault isolation & error wrapping', () {
    test('missing plugin throws PluginExecutionException with pluginId and functionName', () async {
      await expectLater(
        repository.getHome('missing-plugin'),
        throwsA(
          isA<PluginExecutionException>()
              .having((e) => e.pluginId, 'pluginId', 'missing-plugin')
              .having((e) => e.functionName, 'functionName', 'getHome')
              .having((e) => e.message, 'message', contains('missing-plugin')),
        ),
      );

      await expectLater(
        repository.getChannels('missing-iptv'),
        throwsA(
          isA<PluginExecutionException>()
              .having((e) => e.pluginId, 'pluginId', 'missing-iptv')
              .having((e) => e.functionName, 'functionName', 'getChannels'),
        ),
      );
    });

    test('wraps SchemaValidationException and preserves captured logs and HTTP traces', () async {
      jsHandler = (call, rt) {
        return () async {
          rt.channels['__clawLog']!({
            'level': 'warn',
            'message': 'missing items field',
          });
          await (rt.channels['__clawHttp']!({
            'method': 'GET',
            'url': 'https://plugin-api.example/data',
          }) as Future<dynamic>);
          return {'hasNext': false}; // Missing required "items"
        }();
      };

      await expectLater(
        repository.getHome('movie-js'),
        throwsA(
          isA<PluginExecutionException>()
              .having((e) => e.pluginId, 'pluginId', 'movie-js')
              .having((e) => e.functionName, 'functionName', 'getHome')
              .having((e) => e.cause, 'cause', isA<SchemaValidationException>())
              .having((e) => e.logs, 'logs', hasLength(1))
              .having((e) => e.logs.single.message, 'logs.single.message', 'missing items field')
              .having((e) => e.httpTraces, 'httpTraces', hasLength(1))
              .having((e) => e.httpTraces.single.statusCode, 'httpTraces.single.statusCode', 200),
        ),
      );
    });

    test('wraps IPTV JSON schema errors into PluginExecutionException', () async {
      await expectLater(
        repository.getChannels('bad-iptv-json'),
        throwsA(
          isA<PluginExecutionException>()
              .having((e) => e.pluginId, 'pluginId', 'bad-iptv-json')
              .having((e) => e.functionName, 'functionName', 'getChannels')
              .having((e) => e.cause, 'cause', isA<SchemaValidationException>()),
        ),
      );
    });

    test('wraps PluginRuntimeException into PluginExecutionException', () async {
      jsHandler = (call, rt) {
        return JsEvalResult(
          jsonEncode({
            '__clawOk': false,
            'error': 'TypeError: Cannot read properties of undefined',
          }),
          null,
        );
      };

      await expectLater(
        repository.getDetail('movie-js', 'm1'),
        throwsA(
          isA<PluginExecutionException>()
              .having((e) => e.pluginId, 'pluginId', 'movie-js')
              .having((e) => e.functionName, 'functionName', 'getDetail')
              .having((e) => e.cause, 'cause', isA<PluginRuntimeException>())
              .having(
                (e) => e.message,
                'message',
                contains('Cannot read properties of undefined'),
              ),
        ),
      );
    });

    test('wraps PluginTimeoutException into PluginExecutionException', () async {
      await repoManager.saveConfigOverride(
        repoUrl,
        'movie-js',
        {'timeoutMs': 30},
      );

      jsHandler = (call, rt) {
        return Completer<dynamic>().future;
      };

      await expectLater(
        repository.getStream('movie-js', 'ep-1'),
        throwsA(
          isA<PluginExecutionException>()
              .having((e) => e.pluginId, 'pluginId', 'movie-js')
              .having((e) => e.functionName, 'functionName', 'getStream')
              .having((e) => e.cause, 'cause', isA<PluginTimeoutException>()),
        ),
      );
    });

    test('wraps unexpected errors into PluginExecutionException', () async {
      jsHandler = (call, rt) {
        throw StateError('Unexpected JS bridge crash');
      };

      await expectLater(
        repository.search('movie-js', 'test'),
        throwsA(
          isA<PluginExecutionException>()
              .having((e) => e.pluginId, 'pluginId', 'movie-js')
              .having((e) => e.functionName, 'functionName', 'search')
              .having((e) => e.cause, 'cause', isA<StateError>())
              .having(
                (e) => e.message,
                'message',
                contains('Unexpected JS bridge crash'),
              ),
        ),
      );
    });
  });
}
