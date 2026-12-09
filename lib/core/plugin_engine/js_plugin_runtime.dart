import 'dart:async';
import 'dart:convert';

import 'package:claw_media/core/plugin_engine/host_bridge.dart';
import 'package:dio/dio.dart';
import 'package:flutter_js/flutter_js.dart';

/// Thrown when JS plugin execution exceeds the configured timeout.
class PluginTimeoutException extends TimeoutException {
  PluginTimeoutException(super.message, super.duration);

  @override
  String toString() =>
      duration != null ? 'PluginTimeoutException ($duration): $message' : 'PluginTimeoutException: $message';
}

/// Thrown when a JS plugin fails to compile, throws at runtime, or does not
/// export the requested entry function.
class PluginRuntimeException implements Exception {
  const PluginRuntimeException(this.message);

  final String message;

  @override
  String toString() => 'PluginRuntimeException: $message';
}

/// Result of executing a single plugin function inside [JsPluginRuntime].
class PluginCallResult<T> {
  const PluginCallResult({
    required this.data,
    required this.logs,
    required this.httpTraces,
    required this.durationMs,
    this.configOverrides = const {},
  });

  final T data;
  final List<PluginLogEntry> logs;
  final List<HttpTraceEntry> httpTraces;
  final int durationMs;
  final Map<String, dynamic> configOverrides;
}

/// Executes JavaScript media plugins inside an isolated QuickJS/JSC sandbox
/// with the `globalThis.Claw` Host Bridge injected.
class JsPluginRuntime {
  JsPluginRuntime({
    Dio? dio,
    JavascriptRuntime Function()? runtimeFactory,
  })  : _dio = dio ?? Dio(),
        _runtimeFactory =
            runtimeFactory ?? (() => getJavascriptRuntime(xhr: false));

  final Dio _dio;
  final JavascriptRuntime Function() _runtimeFactory;

  /// Evaluates [script] in a fresh [JavascriptRuntime], injects `Claw` and
  /// CommonJS `module`/`exports`, invokes `module.exports[functionName](...args)`,
  /// awaits any returned Promise up to [timeout], and disposes the runtime.
  Future<PluginCallResult<dynamic>> execute({
    required String script,
    required Map<String, dynamic> config,
    required String functionName,
    List<dynamic> args = const [],
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final stopwatch = Stopwatch()..start();
    final cancelToken = CancelToken();
    final bridge = HostBridge(
      _dio,
      config: config,
      cancelToken: cancelToken,
    );

    JavascriptRuntime? runtime;
    Timer? pumpTimer;
    var disposed = false;

    try {
      runtime = _runtimeFactory();
      final activeRuntime = runtime;
      _registerChannels(
        activeRuntime,
        bridge,
        isDisposed: () => disposed,
      );

      final bootstrapResult = activeRuntime.evaluate(_buildBootstrap(config));
      if (bootstrapResult.isError) {
        throw PluginRuntimeException(bootstrapResult.stringResult);
      }

      final scriptResult = activeRuntime.evaluate(script);
      if (scriptResult.isError) {
        throw PluginRuntimeException(scriptResult.stringResult);
      }

      final evalResult = activeRuntime.evaluate(
        _buildInvocation(functionName, args),
      );
      if (evalResult.isError) {
        throw PluginRuntimeException(evalResult.stringResult);
      }

      final rawOutput = await _resolveEvalResult(
        activeRuntime,
        evalResult,
        functionName: functionName,
        timeout: timeout,
        cancelToken: cancelToken,
        isDisposed: () => disposed,
        onTimerCreated: (timer) => pumpTimer = timer,
      );

      stopwatch.stop();
      final data = _unwrapEnvelope(rawOutput);

      return PluginCallResult<dynamic>(
        data: data,
        logs: bridge.logs,
        httpTraces: bridge.httpTraces,
        durationMs: stopwatch.elapsedMilliseconds,
        configOverrides: bridge.configOverrides,
      );
    } finally {
      pumpTimer?.cancel();
      disposed = true;
      if (!cancelToken.isCancelled) {
        cancelToken.cancel('Runtime disposed');
      }
      if (runtime != null) {
        try {
          JavascriptRuntime.channelFunctionsRegistered.remove(
            runtime.getEngineInstanceId(),
          );
        } catch (_) {
          // Ignore mock runtimes that do not implement getEngineInstanceId.
        }
        try {
          runtime.dispose();
        } catch (_) {
          // Ensure dispose failures do not mask the primary result/error.
        }
      }
    }
  }

  void _registerChannels(
    JavascriptRuntime runtime,
    HostBridge bridge, {
    required bool Function() isDisposed,
  }) {
    runtime.onMessage('__clawHttp', (dynamic rawArgs) {
      final map = _asStringKeyMap(rawArgs);
      final method = (map['method'] as String? ?? 'GET').toUpperCase();
      final url = map['url'] as String;
      final rawHeaders = map['headers'];
      final headers = rawHeaders is Map
          ? rawHeaders.map((k, v) => MapEntry(k.toString(), v.toString()))
          : null;

      final completer = Completer<Map<String, dynamic>>();
      final requestFuture = method == 'POST'
          ? bridge.httpPost(url, body: map['body'], headers: headers)
          : bridge.httpGet(url, headers: headers);

      requestFuture.then(
        (response) {
          if (!isDisposed() && !completer.isCompleted) {
            completer.complete(response);
            Future.microtask(() {
              if (!isDisposed()) {
                runtime.executePendingJob();
              }
            });
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!isDisposed() && !completer.isCompleted) {
            completer.completeError(error, stackTrace);
            Future.microtask(() {
              if (!isDisposed()) {
                runtime.executePendingJob();
              }
            });
          }
        },
      );

      return completer.future;
    });

    runtime.onMessage('__clawHtmlSelect', (dynamic rawArgs) {
      final map = _asStringKeyMap(rawArgs);
      final htmlContent = map['html'] as String? ?? '';
      final selector = map['selector'] as String? ?? '';
      final first = map['first'] == true;
      if (first) {
        return bridge.htmlSelectFirst(htmlContent, selector);
      }
      return bridge.htmlSelect(htmlContent, selector);
    });

    runtime.onMessage('__clawCrypto', (dynamic rawArgs) {
      final map = _asStringKeyMap(rawArgs);
      final op = map['op'] as String? ?? '';
      switch (op) {
        case 'md5':
          return bridge.md5Hex(map['input'] as String? ?? '');
        case 'base64Encode':
          return bridge.base64EncodeStr(map['input'] as String? ?? '');
        case 'base64Decode':
          return bridge.base64DecodeStr(map['input'] as String? ?? '');
        case 'aesDecrypt':
          return bridge.aesDecrypt(
            map['cipherText'] as String? ?? '',
            map['key'] as String? ?? '',
            map['iv'] as String? ?? '',
            mode: map['mode'] as String? ?? 'cbc',
          );
        default:
          throw ArgumentError.value(op, 'op', 'Unsupported crypto operation');
      }
    });

    runtime.onMessage('__clawLog', (dynamic rawArgs) {
      final map = _asStringKeyMap(rawArgs);
      final level = map['level'] as String? ?? 'info';
      final message = map['message'] as String? ?? '';
      bridge.log(level, message);
      return null;
    });

    runtime.onMessage('__clawSaveConfigOverride', (dynamic rawArgs) {
      final map = _asStringKeyMap(rawArgs);
      bridge.recordConfigOverride(map);
      return null;
    });
  }

  Future<dynamic> _resolveEvalResult(
    JavascriptRuntime runtime,
    JsEvalResult evalResult, {
    required String functionName,
    required Duration timeout,
    required CancelToken cancelToken,
    required bool Function() isDisposed,
    required void Function(Timer) onTimerCreated,
  }) async {
    final raw = evalResult.rawResult;
    if (raw is Future<dynamic>) {
      final pump = Timer.periodic(const Duration(milliseconds: 10), (_) {
        if (!isDisposed()) {
          runtime.executePendingJob();
        }
      });
      onTimerCreated(pump);
      try {
        return await raw.timeout(
          timeout,
          onTimeout: () {
            if (!cancelToken.isCancelled) {
              cancelToken.cancel(
                'Plugin execution timed out after ${timeout.inMilliseconds}ms',
              );
            }
            throw PluginTimeoutException(
              'Plugin function "$functionName" timed out after '
              '${timeout.inMilliseconds}ms',
              timeout,
            );
          },
        );
      } finally {
        pump.cancel();
      }
    }

    if (evalResult.isPromise || evalResult.stringResult == '[object Promise]') {
      try {
        final resolved = await runtime.handlePromise(
          evalResult,
          timeout: timeout,
        );
        if (resolved.isError) {
          throw PluginRuntimeException(resolved.stringResult);
        }
        return resolved.rawResult is Future<dynamic>
            ? resolved.stringResult
            : (resolved.rawResult ?? resolved.stringResult);
      } on TimeoutException catch (e) {
        if (!cancelToken.isCancelled) {
          cancelToken.cancel(
            'Plugin execution timed out after ${timeout.inMilliseconds}ms',
          );
        }
        if (e is PluginTimeoutException) {
          rethrow;
        }
        throw PluginTimeoutException(
          'Plugin function "$functionName" timed out after '
          '${timeout.inMilliseconds}ms',
          timeout,
        );
      }
    }

    return raw ?? evalResult.stringResult;
  }

  dynamic _unwrapEnvelope(dynamic rawOutput) {
    dynamic decoded = rawOutput;
    if (decoded is String) {
      decoded = jsonDecode(decoded);
      if (decoded is String) {
        decoded = jsonDecode(decoded);
      }
    }

    if (decoded is Map) {
      if (decoded['__clawOk'] == false) {
        throw PluginRuntimeException(
          decoded['error']?.toString() ?? 'Unknown plugin execution error',
        );
      }
      if (decoded.containsKey('__clawOk')) {
        return decoded['data'];
      }
    }

    return decoded;
  }

  Map<String, dynamic> _asStringKeyMap(dynamic value) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), v));
    }
    throw ArgumentError('Expected Map payload from JS channel, got $value');
  }

  String _buildBootstrap(Map<String, dynamic> config) {
    final encodedConfig = jsonEncode(config);
    return '''
var module = { exports: {} };
var exports = module.exports;
globalThis.Claw = {
  config: $encodedConfig,
  http: {
    get: function(url, headers) {
      return sendMessage('__clawHttp', JSON.stringify({
        method: 'GET',
        url: String(url),
        headers: headers || null
      }));
    },
    post: function(url, body, headers) {
      return sendMessage('__clawHttp', JSON.stringify({
        method: 'POST',
        url: String(url),
        body: body === undefined ? null : body,
        headers: headers || null
      }));
    }
  },
  html: {
    select: function(html, cssSelector) {
      return sendMessage('__clawHtmlSelect', JSON.stringify({
        html: String(html),
        selector: String(cssSelector),
        first: false
      }));
    },
    selectFirst: function(html, cssSelector) {
      return sendMessage('__clawHtmlSelect', JSON.stringify({
        html: String(html),
        selector: String(cssSelector),
        first: true
      }));
    }
  },
  crypto: {
    md5: function(str) {
      return sendMessage('__clawCrypto', JSON.stringify({
        op: 'md5',
        input: String(str)
      }));
    },
    base64Encode: function(str) {
      return sendMessage('__clawCrypto', JSON.stringify({
        op: 'base64Encode',
        input: String(str)
      }));
    },
    base64Decode: function(str) {
      return sendMessage('__clawCrypto', JSON.stringify({
        op: 'base64Decode',
        input: String(str)
      }));
    },
    aesDecrypt: function(cipherText, key, iv, mode) {
      return sendMessage('__clawCrypto', JSON.stringify({
        op: 'aesDecrypt',
        cipherText: String(cipherText),
        key: String(key),
        iv: iv === undefined || iv === null ? '' : String(iv),
        mode: mode === undefined || mode === null ? 'cbc' : String(mode)
      }));
    }
  },
  log: function(level, message) {
    sendMessage('__clawLog', JSON.stringify({
      level: String(level),
      message: message === undefined
        ? 'undefined'
        : (typeof message === 'string' ? message : JSON.stringify(message))
    }));
  },
  saveConfigOverride: function(overrides) {
    if (overrides && typeof overrides === 'object') {
      sendMessage('__clawSaveConfigOverride', JSON.stringify(overrides));
    }
  }
};
''';
  }

  String _buildInvocation(String functionName, List<dynamic> args) {
    final fnJson = jsonEncode(functionName);
    final argsJson = jsonEncode(args);
    return '''
(function() {
  try {
    var __target = (typeof module !== 'undefined' && module && module.exports)
      ? module.exports
      : (typeof exports !== 'undefined' ? exports : {});
    var __fn = __target ? __target[$fnJson] : undefined;
    if (typeof __fn !== 'function') {
      return JSON.stringify({
        __clawOk: false,
        error: 'Plugin function "' + $fnJson + '" is not exported.'
      });
    }
    var __res = __fn.apply(__target, $argsJson);
    if (__res && typeof __res.then === 'function') {
      return __res.then(
        function(val) {
          return JSON.stringify({
            __clawOk: true,
            data: val === undefined ? null : val
          });
        },
        function(err) {
          var msg = err && err.stack
            ? (err.message ? err.message + '\\n' + err.stack : err.stack)
            : String(err);
          return JSON.stringify({ __clawOk: false, error: msg });
        }
      );
    }
    return JSON.stringify({
      __clawOk: true,
      data: __res === undefined ? null : __res
    });
  } catch (err) {
    var msg = err && err.stack
      ? (err.message ? err.message + '\\n' + err.stack : err.stack)
      : String(err);
    return JSON.stringify({ __clawOk: false, error: msg });
  }
})()
''';
  }
}
