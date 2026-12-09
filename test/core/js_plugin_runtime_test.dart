import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:claw_media/core/plugin_engine/host_bridge.dart';
import 'package:claw_media/core/plugin_engine/js_plugin_runtime.dart';
import 'package:dio/dio.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_js/flutter_js.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _MockHttpHandler = Future<ResponseBody> Function(RequestOptions options);

class _MockHttpClientAdapter implements HttpClientAdapter {
  _MockHttpClientAdapter(this._handler);

  _MockHttpHandler _handler;
  final List<RequestOptions> requests = [];

  set handler(_MockHttpHandler value) => _handler = value;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return _handler(options);
  }
}

class _MockJavascriptRuntime extends JavascriptRuntime {
  _MockJavascriptRuntime({required this.onEvaluate});

  final FutureOr<JsEvalResult> Function(
    String code,
    _MockJavascriptRuntime runtime,
  ) onEvaluate;

  final List<String> evaluatedScripts = [];
  final Map<String, dynamic Function(dynamic args)> channels = {};
  bool disposed = false;

  @override
  void dispose() {
    disposed = true;
  }

  @override
  JsEvalResult evaluate(String code, {String? sourceUrl}) {
    evaluatedScripts.add(code);
    final res = onEvaluate(code, this);
    if (res is Future<JsEvalResult>) {
      throw StateError('Use Future inside JsEvalResult.rawResult for async mock');
    }
    return res;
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
  String getEngineInstanceId() => 'mock-${identityHashCode(this)}';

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

bool _isQuickJsAvailable() {
  try {
    final rt = getJavascriptRuntime(xhr: false);
    rt.evaluate('1 + 1');
    rt.dispose();
    return true;
  } catch (_) {
    return false;
  }
}

void main() {
  group('HostBridge', () {
    late Dio dio;
    late _MockHttpClientAdapter adapter;
    late HostBridge bridge;

    setUp(() {
      dio = Dio();
      adapter = _MockHttpClientAdapter((options) async {
        throw UnimplementedError('Unexpected request: ${options.uri}');
      });
      dio.httpClientAdapter = adapter;
      bridge = HostBridge(dio, config: const {'baseUrl': 'https://example.com'});
    });

    test('htmlSelect and htmlSelectFirst extract text, html, and attrs', () {
      const sampleHtml = '''
      <html>
        <body>
          <ul class="movies">
            <li class="item" data-id="m1"><a href="/m/1">Movie <b>One</b></a></li>
            <li class="item" data-id="m2"><a href="/m/2">Movie Two</a></li>
          </ul>
        </body>
      </html>
      ''';

      final items = bridge.htmlSelect(sampleHtml, 'ul.movies > li.item');
      expect(items, hasLength(2));
      expect(items[0]['text'], 'Movie One');
      expect(items[0]['html'], '<a href="/m/1">Movie <b>One</b></a>');
      expect(items[0]['attrs'], {'class': 'item', 'data-id': 'm1'});
      expect(items[1]['attrs'], {'class': 'item', 'data-id': 'm2'});

      final firstLink = bridge.htmlSelectFirst(sampleHtml, 'li.item a');
      expect(firstLink, isNotNull);
      expect(firstLink!['text'], 'Movie One');
      expect(firstLink['attrs'], {'href': '/m/1'});

      expect(bridge.htmlSelectFirst(sampleHtml, '.does-not-exist'), isNull);
    });

    test('recordConfigOverride stores discovered overrides and httpGet exposes final url', () async {
      adapter = _MockHttpClientAdapter((options) async {
        return ResponseBody.fromString('ok', 200);
      });
      dio.httpClientAdapter = adapter;
      bridge = HostBridge(dio, config: const {'baseUrl': 'https://example.com'});

      final res = await bridge.httpGet('https://example.com/list');
      expect(res['status'], 200);
      expect(res['url'], 'https://example.com/list');
      expect(bridge.configOverrides, isEmpty);

      bridge.recordConfigOverride({'baseUrl': 'https://new-mirror.com'});
      expect(bridge.configOverrides, {'baseUrl': 'https://new-mirror.com'});
    });

    test('md5Hex, base64EncodeStr, base64DecodeStr work with UTF-8', () {
      expect(bridge.md5Hex('hello'), '5d41402abc4b2a76b9719d911017c592');

      const original = 'Claw Media / Xin chào 🎬';
      final encoded = bridge.base64EncodeStr(original);
      expect(encoded, base64Encode(utf8.encode(original)));
      expect(bridge.base64DecodeStr(encoded), original);
    });

    test('aesDecrypt decrypts AES-CBC and AES-ECB Base64 payloads', () {
      const keyStr = '1234567890123456'; // 16-byte AES-128 key
      const ivStr = 'abcdefghijklmnop'; // 16-byte IV
      const plainText = 'https://cdn.example.com/master.m3u8?token=abc';

      final key = enc.Key.fromUtf8(keyStr);
      final iv = enc.IV.fromUtf8(ivStr);

      final cbcEncrypted = enc.Encrypter(
        enc.AES(key, mode: enc.AESMode.cbc),
      ).encrypt(plainText, iv: iv);

      expect(
        bridge.aesDecrypt(cbcEncrypted.base64, keyStr, ivStr, mode: 'cbc'),
        plainText,
      );

      final ecbEncrypted = enc.Encrypter(
        enc.AES(key, mode: enc.AESMode.ecb),
      ).encrypt(plainText);

      expect(
        bridge.aesDecrypt(ecbEncrypted.base64, keyStr, '', mode: 'ecb'),
        plainText,
      );
    });

    test('httpGet and httpPost record traces and return status, headers, body', () async {
      adapter.handler = (options) async {
        if (options.method == 'GET') {
          return ResponseBody.fromString(
            '{"ok":true,"item":"movie"}',
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
              'x-custom': ['val1', 'val2'],
            },
          );
        }
        return ResponseBody.fromString(
          'created:${options.data}',
          201,
          headers: {
            Headers.contentTypeHeader: ['text/plain'],
          },
        );
      };

      final getRes = await bridge.httpGet(
        'https://example.com/api/home',
        headers: {'Authorization': 'Bearer token'},
      );
      expect(getRes['status'], 200);
      expect(getRes['body'], '{"ok":true,"item":"movie"}');
      expect((getRes['headers'] as Map)['x-custom'], 'val1, val2');
      expect(adapter.requests.first.headers['Authorization'], 'Bearer token');

      final postRes = await bridge.httpPost(
        'https://example.com/api/search',
        body: {'q': 'claw'},
        headers: {'X-Test': '1'},
      );
      expect(postRes['status'], 201);
      expect(postRes['body'], 'created:{q: claw}');

      expect(bridge.httpTraces, hasLength(2));
      expect(bridge.httpTraces[0].method, 'GET');
      expect(bridge.httpTraces[0].statusCode, 200);
      expect(bridge.httpTraces[0].error, isNull);
      expect(bridge.httpTraces[1].method, 'POST');
      expect(bridge.httpTraces[1].statusCode, 201);
    });

    test('httpGet records error trace and rethrows on transport failure', () async {
      adapter.handler = (options) async {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          message: 'Connection refused',
        );
      };

      await expectLater(
        bridge.httpGet('https://example.com/fail'),
        throwsA(isA<DioException>()),
      );

      expect(bridge.httpTraces, hasLength(1));
      expect(bridge.httpTraces.single.method, 'GET');
      expect(bridge.httpTraces.single.url, 'https://example.com/fail');
      expect(bridge.httpTraces.single.error, contains('Connection refused'));
    });

    test('log records level, message, and timestamp', () {
      bridge.log('info', 'Fetching page 1');
      bridge.log('error', 'Selector matched 0 items');

      expect(bridge.logs, hasLength(2));
      expect(bridge.logs[0].level, 'info');
      expect(bridge.logs[0].message, 'Fetching page 1');
      expect(bridge.logs[0].timestamp, isA<DateTime>());
      expect(bridge.logs[1].level, 'error');
      expect(bridge.logs[1].message, 'Selector matched 0 items');
    });
  });

  group('JsPluginRuntime (mock runtimeFactory)', () {
    late Dio dio;
    late _MockHttpClientAdapter adapter;

    setUp(() {
      dio = Dio();
      adapter = _MockHttpClientAdapter((options) async {
        return ResponseBody.fromString(
          '<div class="card"><a href="/v/1">Hero</a></div>',
          200,
          headers: {Headers.contentTypeHeader: ['text/html']},
        );
      });
      dio.httpClientAdapter = adapter;
    });

    test('injects Claw bootstrap, executes async channel calls, and disposes', () async {
      late _MockJavascriptRuntime createdRuntime;

      final runtime = JsPluginRuntime(
        dio: dio,
        runtimeFactory: () {
          createdRuntime = _MockJavascriptRuntime(
            onEvaluate: (code, rt) {
              if (code.contains('__clawOk')) {
                // Simulate JS invoking all 4 Host Bridge channels asynchronously.
                final future = () async {
                  rt.channels['__clawLog']!({
                    'level': 'info',
                    'message': 'start',
                  });
                  final httpRes = await (rt.channels['__clawHttp']!({
                    'method': 'GET',
                    'url': 'https://example.com/list',
                  }) as Future<dynamic>);
                  final items = rt.channels['__clawHtmlSelect']!({
                    'html': httpRes['body'],
                    'selector': '.card a',
                    'first': false,
                  }) as List<Map<String, dynamic>>;
                  final digest = rt.channels['__clawCrypto']!({
                    'op': 'md5',
                    'input': items.first['text'],
                  });
                  return jsonEncode({
                    '__clawOk': true,
                    'data': {
                      'title': items.first['text'],
                      'href': (items.first['attrs'] as Map)['href'],
                      'hash': digest,
                    },
                  });
                }();
                return JsEvalResult("Instance of 'Future<dynamic>'", future);
              }
              return JsEvalResult('undefined', null);
            },
          );
          return createdRuntime;
        },
      );

      final result = await runtime.execute(
        script: 'module.exports = { getHome: async () => ({}) };',
        config: {'baseUrl': 'https://example.com'},
        functionName: 'getHome',
        args: [1],
      );

      expect(createdRuntime.disposed, isTrue);
      expect(
        createdRuntime.evaluatedScripts.first,
        contains('globalThis.Claw ='),
      );
      expect(
        createdRuntime.evaluatedScripts.first,
        contains('"baseUrl":"https://example.com"'),
      );
      expect(
        createdRuntime.evaluatedScripts.first,
        contains('var module = { exports: {} };'),
      );

      expect(result.data, {
        'title': 'Hero',
        'href': '/v/1',
        'hash': 'e0a67c8c63f8f7362917abef6ca24c6b',
      });
      expect(result.logs.single.message, 'start');
      expect(result.httpTraces.single.statusCode, 200);
      expect(result.durationMs, greaterThanOrEqualTo(0));
    });

    test('supports httpPost, htmlSelectFirst, and aesDecrypt channels', () async {
      const keyStr = '1234567890123456';
      const ivStr = 'abcdefghijklmnop';
      const plainUrl = 'https://cdn.example.com/video.m3u8';
      final encrypted = enc.Encrypter(
        enc.AES(enc.Key.fromUtf8(keyStr), mode: enc.AESMode.cbc),
      ).encrypt(plainUrl, iv: enc.IV.fromUtf8(ivStr));

      adapter.handler = (options) async {
        expect(options.method, 'POST');
        return ResponseBody.fromString(
          '<div class="stream" data-cipher="${encrypted.base64}">ok</div>',
          200,
        );
      };

      late _MockJavascriptRuntime createdRuntime;
      final syncRuntime = JsPluginRuntime(
        dio: dio,
        runtimeFactory: () {
          createdRuntime = _MockJavascriptRuntime(
            onEvaluate: (code, rt) {
              if (code.contains('__clawOk')) {
                final future = () async {
                  final postRes = await (rt.channels['__clawHttp']!({
                    'method': 'POST',
                    'url': 'https://example.com/decrypt',
                    'body': {'id': 9},
                  }) as Future<dynamic>);
                  final first = rt.channels['__clawHtmlSelect']!({
                    'html': postRes['body'],
                    'selector': '.stream',
                    'first': true,
                  }) as Map<String, dynamic>?;
                  final cipher = (first!['attrs'] as Map)['data-cipher'];
                  final decrypted = rt.channels['__clawCrypto']!({
                    'op': 'aesDecrypt',
                    'cipherText': cipher,
                    'key': keyStr,
                    'iv': ivStr,
                    'mode': 'cbc',
                  });
                  return jsonEncode({
                    '__clawOk': true,
                    'data': {'url': decrypted},
                  });
                }();
                return JsEvalResult("Instance of 'Future<dynamic>'", future);
              }
              return JsEvalResult('undefined', null);
            },
          );
          return createdRuntime;
        },
      );

      final result = await syncRuntime.execute(
        script: 'module.exports = { getStream: async () => ({}) };',
        config: const {},
        functionName: 'getStream',
        args: ['ep-9'],
      );

      expect(result.data, {'url': plainUrl});
      expect(result.httpTraces.single.method, 'POST');
      expect(createdRuntime.disposed, isTrue);
    });

    test('enforces timeout, throws PluginTimeoutException, and disposes', () async {
      late _MockJavascriptRuntime createdRuntime;

      final runtime = JsPluginRuntime(
        dio: dio,
        runtimeFactory: () {
          createdRuntime = _MockJavascriptRuntime(
            onEvaluate: (code, rt) {
              if (code.contains('__clawOk')) {
                final neverResolves = Completer<String>().future;
                return JsEvalResult(
                  "Instance of 'Future<dynamic>'",
                  neverResolves,
                );
              }
              return JsEvalResult('undefined', null);
            },
          );
          return createdRuntime;
        },
      );

      await expectLater(
        runtime.execute(
          script: 'module.exports = { getHome: () => new Promise(() => {}) };',
          config: const {},
          functionName: 'getHome',
          timeout: const Duration(milliseconds: 30),
        ),
        throwsA(
          allOf(
            isA<TimeoutException>(),
            isA<PluginTimeoutException>(),
          ),
        ),
      );

      expect(createdRuntime.disposed, isTrue);
    });

    test('wraps JS errors into PluginRuntimeException and disposes', () async {
      late _MockJavascriptRuntime createdRuntime;

      final runtime = JsPluginRuntime(
        dio: dio,
        runtimeFactory: () {
          createdRuntime = _MockJavascriptRuntime(
            onEvaluate: (code, rt) {
              if (code.contains('__clawOk')) {
                return JsEvalResult(
                  jsonEncode({
                    '__clawOk': false,
                    'error': 'ReferenceError: boom is not defined',
                  }),
                  null,
                );
              }
              return JsEvalResult('undefined', null);
            },
          );
          return createdRuntime;
        },
      );

      await expectLater(
        runtime.execute(
          script: 'module.exports = { getHome: () => boom() };',
          config: const {},
          functionName: 'getHome',
        ),
        throwsA(
          isA<PluginRuntimeException>().having(
            (e) => e.message,
            'message',
            contains('ReferenceError: boom'),
          ),
        ),
      );

      expect(createdRuntime.disposed, isTrue);
    });

    test('throws PluginRuntimeException when script evaluation fails', () async {
      late _MockJavascriptRuntime createdRuntime;

      final runtime = JsPluginRuntime(
        dio: dio,
        runtimeFactory: () {
          createdRuntime = _MockJavascriptRuntime(
            onEvaluate: (code, rt) {
              if (code.contains('SYNTAX_ERR')) {
                return JsEvalResult('SyntaxError: unexpected token', null, isError: true);
              }
              return JsEvalResult('undefined', null);
            },
          );
          return createdRuntime;
        },
      );

      await expectLater(
        runtime.execute(
          script: 'SYNTAX_ERR {{{',
          config: const {},
          functionName: 'getHome',
        ),
        throwsA(
          isA<PluginRuntimeException>().having(
            (e) => e.message,
            'message',
            contains('SyntaxError'),
          ),
        ),
      );

      expect(createdRuntime.disposed, isTrue);
    });
  });

  final quickJsAvailable = _isQuickJsAvailable();
  group(
    'JsPluginRuntime (real flutter_js QuickJS)',
    skip: quickJsAvailable
        ? false
        : 'flutter_js native QuickJS .so not available in headless flutter test on Linux',
    () {
      test('executes sync & async JS with Claw.http, Claw.html, Claw.crypto, Claw.log', () async {
        final dio = Dio();
        dio.httpClientAdapter = _MockHttpClientAdapter((options) async {
          return ResponseBody.fromString(
            '<div class="movie" data-id="42"><span>Inception</span></div>',
            200,
            headers: {Headers.contentTypeHeader: ['text/html']},
          );
        });

        final runtime = JsPluginRuntime(dio: dio);
        const script = '''
module.exports = {
  getHome: async function(page) {
    Claw.log('info', 'Loading page ' + page + ' from ' + Claw.config.baseUrl);
    const res = await Claw.http.get(Claw.config.baseUrl + '/page/' + page);
    const card = Claw.html.selectFirst(res.body, '.movie');
    const title = Claw.html.selectFirst(card.html, 'span').text;
    const idHash = Claw.crypto.md5(card.attrs['data-id']);
    const b64 = Claw.crypto.base64Encode(title);
    const decoded = Claw.crypto.base64Decode(b64);
    return {
      items: [{ id: idHash, title: decoded }],
      hasNext: page < 2
    };
  }
};
''';

        final result = await runtime.execute(
          script: script,
          config: const {'baseUrl': 'https://movies.example.com'},
          functionName: 'getHome',
          args: [1],
        );

        expect(result.data, {
          'items': [
            {
              'id': HostBridge(dio).md5Hex('42'),
              'title': 'Inception',
            },
          ],
          'hasNext': true,
        });
        expect(result.logs, hasLength(1));
        expect(
          result.logs.single.message,
          'Loading page 1 from https://movies.example.com',
        );
        expect(result.httpTraces, hasLength(1));
        expect(result.httpTraces.single.statusCode, 200);
      });

      test('enforces timeout on hanging async Promise in real QuickJS', () async {
        final dio = Dio();
        dio.httpClientAdapter = _MockHttpClientAdapter((options) async {
          await Future<void>.delayed(const Duration(seconds: 5));
          return ResponseBody.fromString('ok', 200);
        });

        final runtime = JsPluginRuntime(dio: dio);
        const script = '''
module.exports = {
  getHome: async function() {
    return await Claw.http.get('https://slow.example.com');
  }
};
''';

        await expectLater(
          runtime.execute(
            script: script,
            config: const {},
            functionName: 'getHome',
            timeout: const Duration(milliseconds: 50),
          ),
          throwsA(isA<PluginTimeoutException>()),
        );
      });
    },
  );
}
