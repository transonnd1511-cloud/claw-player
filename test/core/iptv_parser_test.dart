import 'dart:convert';

import 'package:claw_media/core/plugin_engine/iptv_parser.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('IptvParser.parseM3u', () {
    test(
      'parses M3U with attributes, EXTVLCOPT headers, and CRLF line endings',
      () {
        const playlist =
            '#EXTM3U\r\n'
            '#EXTINF:-1 tvg-id="vtv1" tvg-logo="https://example.com/vtv1.png" group-title="VTV",VTV1 HD\r\n'
            '#EXTVLCOPT:http-user-agent=CustomUA/1.0\r\n'
            '#EXTVLCOPT:http-referrer=https://ref.example.com/\r\n'
            'https://stream.example.com/vtv1.m3u8\r\n'
            '\r\n'
            '# Comment line to ignore\r\n'
            '#EXTINF:0 tvg-id="htv7" tvg-logo="https://example.com/htv7.png" group-title="HTV",HTV7 HD\r\n'
            'https://stream.example.com/htv7.m3u8\r\n';

        final channels = IptvParser.parseM3u(playlist);

        expect(channels, hasLength(2));

        expect(channels[0].id, 'vtv1');
        expect(channels[0].name, 'VTV1 HD');
        expect(channels[0].group, 'VTV');
        expect(channels[0].logoUrl, 'https://example.com/vtv1.png');
        expect(channels[0].streamUrl, 'https://stream.example.com/vtv1.m3u8');
        expect(channels[0].headers, {
          'User-Agent': 'CustomUA/1.0',
          'Referer': 'https://ref.example.com/',
        });

        expect(channels[1].id, 'htv7');
        expect(channels[1].name, 'HTV7 HD');
        expect(channels[1].group, 'HTV');
        expect(channels[1].logoUrl, 'https://example.com/htv7.png');
        expect(channels[1].streamUrl, 'https://stream.example.com/htv7.m3u8');
        expect(channels[1].headers, isEmpty);
      },
    );

    test('generates deterministic fallback id and defaults group to General when missing or empty', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 tvg-id="" group-title="",Channel Alpha
https://stream.example.com/alpha.m3u8
#EXTINF:-1,Channel Beta
https://stream.example.com/beta.m3u8
''';

      final firstParse = IptvParser.parseM3u(playlist);
      final secondParse = IptvParser.parseM3u(playlist);

      expect(firstParse, hasLength(2));

      expect(firstParse[0].id, isNotEmpty);
      expect(firstParse[0].id, secondParse[0].id);
      expect(firstParse[0].name, 'Channel Alpha');
      expect(firstParse[0].group, 'General');
      expect(firstParse[0].logoUrl, isNull);
      expect(firstParse[0].streamUrl, 'https://stream.example.com/alpha.m3u8');

      expect(firstParse[1].id, isNotEmpty);
      expect(firstParse[1].id, secondParse[1].id);
      expect(firstParse[1].id, isNot(firstParse[0].id));
      expect(firstParse[1].name, 'Channel Beta');
      expect(firstParse[1].group, 'General');
    });

    test('parses generic EXTVLCOPT and KODIPROP directives and preserves commas in display name', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 tvg-id="c1" tvg-name="Ignored, Name" group-title="News",News, World HD
#EXTVLCOPT:http-origin=https://origin.example.com
#EXTVLCOPT:x-custom=val=with=equals
#KODIPROP:inputstream.adaptive.license_type=com.widevine.alpha
https://stream.example.com/news.m3u8
''';

      final channels = IptvParser.parseM3u(playlist);

      expect(channels, hasLength(1));
      expect(channels[0].name, 'News, World HD');
      expect(channels[0].headers, {
        'http-origin': 'https://origin.example.com',
        'x-custom': 'val=with=equals',
        'inputstream.adaptive.license_type': 'com.widevine.alpha',
      });
    });

    test('returns empty list for blank or comment-only M3U content', () {
      expect(IptvParser.parseM3u(''), isEmpty);
      expect(IptvParser.parseM3u('#EXTM3U\n\n# only comments\n'), isEmpty);
    });
  });

  group('IptvParser.parseJson', () {
    test('parses top-level JSON array of channels', () {
      final jsonStr = jsonEncode([
        {
          'id': 'vtv1',
          'name': 'VTV1 HD',
          'group': 'VTV',
          'logoUrl': 'https://example.com/vtv1.png',
          'streamUrl': 'https://example.com/vtv1.m3u8',
          'headers': {'User-Agent': 'ClawMedia/1.0'},
          'epgUrl': 'https://example.com/epg.xml',
        },
        {
          'id': 'vtv3',
          'name': 'VTV3 HD',
          'group': 'Entertainment',
          'streamUrl': 'https://example.com/vtv3.m3u8',
        },
      ]);

      final channels = IptvParser.parseJson(jsonStr);

      expect(channels, hasLength(2));
      expect(channels[0].id, 'vtv1');
      expect(channels[0].headers['User-Agent'], 'ClawMedia/1.0');
      expect(channels[0].epgUrl, 'https://example.com/epg.xml');
      expect(channels[1].id, 'vtv3');
      expect(channels[1].group, 'Entertainment');
      expect(channels[1].headers, isEmpty);
    });

    test('parses object wrapper with channels array', () {
      final jsonStr = jsonEncode({
        'channels': [
          {
            'id': 'htv9',
            'name': 'HTV9',
            'group': 'Local',
            'streamUrl': 'https://example.com/htv9.m3u8',
          },
        ],
      });

      final channels = IptvParser.parseJson(jsonStr);

      expect(channels, hasLength(1));
      expect(channels[0].id, 'htv9');
      expect(channels[0].name, 'HTV9');
      expect(channels[0].group, 'Local');
      expect(channels[0].streamUrl, 'https://example.com/htv9.m3u8');
    });

    test('throws SchemaValidationException on invalid JSON or invalid channel objects', () {
      expect(
        () => IptvParser.parseJson('{not valid json'),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => IptvParser.parseJson('"just a string"'),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => IptvParser.parseJson(jsonEncode({'items': []})),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => IptvParser.parseJson(jsonEncode({'channels': 'not-a-list'})),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => IptvParser.parseJson(jsonEncode(['not-an-object'])),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => IptvParser.parseJson(
          jsonEncode([
            {
              'id': 'c1',
              'name': 'Broken Channel',
              'group': 'General',
              'streamUrl': '',
            },
          ]),
        ),
        throwsA(isA<SchemaValidationException>()),
      );
    });
  });
}
