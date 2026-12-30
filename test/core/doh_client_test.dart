import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:claw_media/core/network/doh_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _MockDohAdapter implements HttpClientAdapter {
  _MockDohAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);
}

void main() {
  test('DohProviderMode.fromId maps known ids and defaults to system', () {
    expect(DohProviderMode.fromId('cloudflare'), DohProviderMode.cloudflare);
    expect(DohProviderMode.fromId('GOOGLE'), DohProviderMode.google);
    expect(DohProviderMode.fromId('adguard'), DohProviderMode.adguard);
    expect(DohProviderMode.fromId('unknown'), DohProviderMode.system);
    expect(DohProviderMode.fromId(null), DohProviderMode.system);
  });

  test('DohResolver.parseDnsJsonResponse filters loopback and picks IPv4 A record', () {
    final loopback = DohResolver.parseDnsJsonResponse({
      'Answer': [
        {'type': 1, 'TTL': 60, 'data': '127.0.0.1'},
        {'type': 1, 'TTL': 90, 'data': '104.21.10.20'},
      ],
    });
    expect(loopback, isNotNull);
    expect(loopback!.address.address, '104.21.10.20');
    expect(loopback.ttlSeconds, 90);
  });

  test('DohResolver.resolveHost caches results and skips system/local hosts', () async {
    var calls = 0;
    final dio = Dio()
      ..httpClientAdapter = _MockDohAdapter((options) async {
        calls++;
        return ResponseBody.fromString(
          jsonEncode({
            'Status': 0,
            'Answer': [
              {'type': 1, 'TTL': 120, 'data': '172.67.1.2'},
            ],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/dns-json'],
          },
        );
      });
    final resolver = DohResolver(dio: dio);

    expect(
      await resolver.resolveHost('example.com', DohProviderMode.system),
      isNull,
    );
    expect(
      await resolver.resolveHost('127.0.0.1', DohProviderMode.cloudflare),
      isNull,
    );
    expect(calls, 0);

    final first =
        await resolver.resolveHost('example.com', DohProviderMode.cloudflare);
    final second =
        await resolver.resolveHost('example.com', DohProviderMode.cloudflare);
    expect(first?.address, '172.67.1.2');
    expect(second?.address, '172.67.1.2');
    expect(calls, 1);
  });

  test('configureDioWithDoh initiates TLS handshake for HTTPS in system mode',
      () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final firstByteCompleter = Completer<int>();
    final sub = server.listen((client) {
      client.listen(
        (chunk) {
          if (chunk.isNotEmpty && !firstByteCompleter.isCompleted) {
            firstByteCompleter.complete(chunk.first);
          }
          client.destroy();
        },
        onError: (_) {},
      );
    });

    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 2),
        receiveTimeout: const Duration(seconds: 2),
      ),
    );
    configureDioWithDoh(
      dio,
      () => DohProviderMode.system,
      DohResolver(),
    );

    try {
      await dio.get('https://127.0.0.1:${server.port}/test');
    } catch (_) {
      // Expected: server destroys socket after capturing ClientHello byte.
    }

    final firstByte =
        await firstByteCompleter.future.timeout(const Duration(seconds: 2));
    // 0x16 = TLS Handshake record (ClientHello), whereas plain HTTP starts with 'G' (0x47).
    expect(firstByte, 0x16);

    await sub.cancel();
    await server.close();
  });
}
