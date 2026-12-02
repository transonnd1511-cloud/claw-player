import 'package:flutter_test/flutter_test.dart';
import 'package:claw_media/core/app_config/app_config_model.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/shared/models/media_models.dart';

void main() {
  group('MediaItem & PagedMediaResult', () {
    test('parses valid MediaItem and round-trips toJson', () {
      final json = {
        'id': 'item-1',
        'title': 'Inception',
        'posterUrl': 'https://example.com/poster.jpg',
        'subtitle': '2010 • Sci-Fi',
        'type': 'movie',
      };

      final item = MediaItem.fromJson(json);
      expect(item.id, 'item-1');
      expect(item.title, 'Inception');
      expect(item.posterUrl, 'https://example.com/poster.jpg');
      expect(item.subtitle, '2010 • Sci-Fi');
      expect(item.type, 'movie');

      final roundTripped = MediaItem.fromJson(item.toJson());
      expect(roundTripped.id, item.id);
      expect(roundTripped.title, item.title);
      expect(roundTripped.posterUrl, item.posterUrl);
      expect(roundTripped.subtitle, item.subtitle);
      expect(roundTripped.type, item.type);
      expect(item.rating, isNull);
      expect(item.ratingSource, isNull);
      expect(item.badge, isNull);
      expect(item.toJson().containsKey('rating'), isFalse);
      expect(item.toJson().containsKey('ratingSource'), isFalse);
      expect(item.toJson().containsKey('badge'), isFalse);
    });

    test('parses MediaItem optional rating, ratingSource, and badge', () {
      final item = MediaItem.fromJson({
        'id': 'item-2',
        'title': 'Interstellar',
        'rating': 8.4,
        'ratingSource': 'TMDB',
        'badge': 'FHD',
      });
      expect(item.rating, 8.4);
      expect(item.ratingSource, 'TMDB');
      expect(item.badge, 'FHD');

      final serialized = item.toJson();
      expect(serialized['rating'], 8.4);
      expect(serialized['ratingSource'], 'TMDB');
      expect(serialized['badge'], 'FHD');

      final intRatingItem = MediaItem.fromJson({
        'id': 'item-3',
        'title': 'Dune',
        'rating': 9,
      });
      expect(intRatingItem.rating, 9.0);
    });

    test('throws SchemaValidationException on missing or mistyped MediaItem fields', () {
      expect(
        () => MediaItem.fromJson({'title': 'No ID'}),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => MediaItem.fromJson({'id': 123, 'title': 'Bad ID'}),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => MediaItem.fromJson({'id': '1', 'title': 'Ok', 'posterUrl': 99}),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => MediaItem.fromJson({'id': '1', 'title': 'Ok', 'rating': '8.4'}),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => MediaItem.fromJson({'id': '1', 'title': 'Ok', 'badge': 1080}),
        throwsA(isA<SchemaValidationException>()),
      );
    });

    test('PagedMediaResult defaults hasNext to false and parses items', () {
      final page = PagedMediaResult.fromJson({
        'items': [
          {'id': '1', 'title': 'One'},
        ],
      });
      expect(page.items, hasLength(1));
      expect(page.items.first.id, '1');
      expect(page.hasNext, isFalse);

      final page2 = PagedMediaResult.fromJson({
        'items': <dynamic>[],
        'hasNext': true,
      });
      expect(page2.items, isEmpty);
      expect(page2.hasNext, isTrue);
      expect(page2.toJson()['hasNext'], isTrue);
    });

    test('PagedMediaResult throws on invalid items or hasNext', () {
      expect(
        () => PagedMediaResult.fromJson({'items': 'not-a-list'}),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => PagedMediaResult.fromJson({
          'items': <dynamic>[],
          'hasNext': 'yes',
        }),
        throwsA(isA<SchemaValidationException>()),
      );
    });

    test('MediaCategory parses List, { categories }, null, and round-trips toJson', () {
      final single = MediaCategory.fromJson({
        'id': 'phim-bo',
        'name': 'Phim Bộ',
      });
      expect(single.id, 'phim-bo');
      expect(single.name, 'Phim Bộ');
      expect(MediaCategory.fromJson(single.toJson()).id, 'phim-bo');

      final fromList = MediaCategory.listFromPayload([
        {'id': 'phim-bo', 'name': 'Phim Bộ'},
        {'id': 'phim-le', 'name': 'Phim Lẻ'},
      ]);
      expect(fromList, hasLength(2));
      expect(fromList[1].name, 'Phim Lẻ');

      final fromMap = MediaCategory.listFromPayload({
        'categories': [
          {'id': 'anime', 'name': 'Anime'},
        ],
      });
      expect(fromMap, hasLength(1));
      expect(fromMap.single.id, 'anime');

      expect(MediaCategory.listFromPayload(null), isEmpty);

      expect(
        () => MediaCategory.listFromPayload([{'id': 'only-id'}]),
        throwsA(isA<SchemaValidationException>()),
      );
    });

    test('MediaSection parses List, { sections }, null, defaults layout, and round-trips toJson', () {
      final single = MediaSection.fromJson({
        'id': 'top-phim-le',
        'title': 'Top Phim Lẻ',
        'categoryId': 'phim-le',
        'items': [
          {
            'id': 'm1',
            'title': 'Inception',
            'rating': 8.8,
            'badge': 'FHD',
          },
        ],
      });
      expect(single.id, 'top-phim-le');
      expect(single.title, 'Top Phim Lẻ');
      expect(single.categoryId, 'phim-le');
      expect(single.layout, 'horizontal');
      expect(single.items, hasLength(1));
      expect(single.items.single.title, 'Inception');

      final roundTripped = MediaSection.fromJson(single.toJson());
      expect(roundTripped.id, 'top-phim-le');
      expect(roundTripped.categoryId, 'phim-le');
      expect(roundTripped.layout, 'horizontal');
      expect(roundTripped.items.single.badge, 'FHD');

      final fromList = MediaSection.listFromPayload([
        {
          'id': 'hero',
          'title': 'Nổi bật',
          'layout': 'hero',
          'items': [
            {'id': 'h1', 'title': 'Featured Movie'},
          ],
        },
      ]);
      expect(fromList, hasLength(1));
      expect(fromList.single.layout, 'hero');
      expect(fromList.single.categoryId, isNull);
      expect(fromList.single.toJson().containsKey('categoryId'), isFalse);

      final fromMap = MediaSection.listFromPayload({
        'sections': [
          {
            'id': 'phim-bo',
            'title': 'Phim Bộ',
            'items': <dynamic>[],
          },
        ],
      });
      expect(fromMap, hasLength(1));
      expect(fromMap.single.id, 'phim-bo');
      expect(fromMap.single.items, isEmpty);

      expect(MediaSection.listFromPayload(null), isEmpty);

      expect(
        () => MediaSection.listFromPayload([
          {'id': 'missing-title', 'items': <dynamic>[]},
        ]),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => MediaSection.listFromPayload({
          'sections': [
            {'id': 's1', 'title': 'Missing Items'},
          ],
        }),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => MediaSection.listFromPayload({'items': <dynamic>[]}),
        throwsA(isA<SchemaValidationException>()),
      );
    });
  });

  group('MediaDetail, EpisodeServer, Episode, Chapter', () {
    test('parses movie MediaDetail with servers and omitted chapters', () {
      final detail = MediaDetail.fromJson({
        'id': 'm1',
        'title': 'Movie One',
        'posterUrl': 'https://example.com/m1.jpg',
        'description': 'A great film',
        'tags': ['Action', 'Drama'],
        'servers': [
          {
            'name': 'Server VIP',
            'episodes': [
              {'id': 'ep-1', 'name': 'Episode 1'},
            ],
          },
        ],
      });

      expect(detail.id, 'm1');
      expect(detail.author, isNull);
      expect(detail.tags, ['Action', 'Drama']);
      expect(detail.servers, hasLength(1));
      expect(detail.servers.first.episodes.first.name, 'Episode 1');
      expect(detail.chapters, isEmpty);

      final roundTripped = MediaDetail.fromJson(detail.toJson());
      expect(roundTripped.servers.first.name, 'Server VIP');
      expect(detail.rating, isNull);
      expect(detail.ratingSource, isNull);
      expect(detail.toJson().containsKey('rating'), isFalse);
      expect(detail.toJson().containsKey('ratingSource'), isFalse);
    });

    test('parses MediaDetail optional rating and ratingSource', () {
      final detail = MediaDetail.fromJson({
        'id': 'm2',
        'title': 'Movie Two',
        'rating': 8.4,
        'ratingSource': 'IMDb',
      });

      expect(detail.rating, 8.4);
      expect(detail.ratingSource, 'IMDb');

      final serialized = detail.toJson();
      expect(serialized['rating'], 8.4);
      expect(serialized['ratingSource'], 'IMDb');

      final roundTripped = MediaDetail.fromJson(serialized);
      expect(roundTripped.rating, 8.4);
      expect(roundTripped.ratingSource, 'IMDb');

      final intRated = MediaDetail.fromJson({
        'id': 'm3',
        'title': 'Movie Three',
        'rating': 7,
      });
      expect(intRated.rating, 7.0);
    });

    test('parses comic/novel MediaDetail with chapters and author', () {
      final detail = MediaDetail.fromJson({
        'id': 'c1',
        'title': 'Comic One',
        'author': 'Author A',
        'chapters': [
          {'id': 'ch-1', 'name': 'Chapter 1', 'updatedAt': '2026-01-01'},
        ],
      });

      expect(detail.author, 'Author A');
      expect(detail.servers, isEmpty);
      expect(detail.chapters, hasLength(1));
      expect(detail.chapters.first.updatedAt, '2026-01-01');
    });

    test('throws on invalid tags, rating, or nested episode fields', () {
      expect(
        () => MediaDetail.fromJson({
          'id': '1',
          'title': 'Bad Tags',
          'tags': ['ok', 42],
        }),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => MediaDetail.fromJson({
          'id': '1',
          'title': 'Bad Rating',
          'rating': '8.4',
        }),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => MediaDetail.fromJson({
          'id': '1',
          'title': 'Bad Episode',
          'servers': [
            {
              'name': 'S1',
              'episodes': [
                {'id': 'e1'},
              ],
            },
          ],
        }),
        throwsA(isA<SchemaValidationException>()),
      );
    });
  });

  group('StreamResult, StreamSource, SubtitleTrack', () {
    test('parses valid StreamResult with headers and subtitles', () {
      final result = StreamResult.fromJson({
        'streams': [
          {
            'url': 'https://cdn.example.com/master.m3u8',
            'quality': '1080p',
            'headers': {'Referer': 'https://example.com'},
            'subtitles': [
              {
                'url': 'https://cdn.example.com/vi.vtt',
                'label': 'Vietnamese',
                'lang': 'vi',
              },
            ],
          },
        ],
      });

      expect(result.streams, hasLength(1));
      final stream = result.streams.first;
      expect(stream.url, 'https://cdn.example.com/master.m3u8');
      expect(stream.quality, '1080p');
      expect(stream.headers['Referer'], 'https://example.com');
      expect(stream.subtitles.first.lang, 'vi');

      final roundTripped = StreamResult.fromJson(result.toJson());
      expect(roundTripped.streams.first.subtitles.first.label, 'Vietnamese');
    });

    test('StreamResult.fromJson validates non-empty streams list', () {
      expect(
        () => StreamResult.fromJson({'streams': <dynamic>[]}),
        throwsA(
          isA<SchemaValidationException>().having(
            (e) => e.field,
            'field',
            'streams',
          ),
        ),
      );
      expect(
        () => StreamResult.fromJson({}),
        throwsA(isA<SchemaValidationException>()),
      );
    });

    test('StreamSource.fromJson validates non-empty url and string headers', () {
      expect(
        () => StreamResult.fromJson({
          'streams': [
            {'url': '   '},
          ],
        }),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => StreamSource.fromJson({
          'url': 'https://example.com/v.mp4',
          'headers': {'X-Num': 123},
        }),
        throwsA(isA<SchemaValidationException>()),
      );
    });
  });

  group('ChapterContent & ComicImage', () {
    test('parses valid comic ChapterContent', () {
      final chapter = ChapterContent.fromJson({
        'type': 'comic',
        'images': [
          {
            'url': 'https://img.example.com/1.jpg',
            'headers': {'Referer': 'https://example.com'},
          },
        ],
      });

      expect(chapter.type, 'comic');
      expect(chapter.images, hasLength(1));
      expect(chapter.isHtml, isFalse);
      expect(chapter.content, isNull);

      final roundTripped = ChapterContent.fromJson(chapter.toJson());
      expect(roundTripped.images.first.url, 'https://img.example.com/1.jpg');
    });

    test('parses valid novel ChapterContent', () {
      final chapter = ChapterContent.fromJson({
        'type': 'novel',
        'content': '<p>Once upon a time</p>',
        'isHtml': true,
      });

      expect(chapter.type, 'novel');
      expect(chapter.content, '<p>Once upon a time</p>');
      expect(chapter.isHtml, isTrue);
      expect(chapter.images, isEmpty);

      final roundTripped = ChapterContent.fromJson(chapter.toJson());
      expect(roundTripped.content, '<p>Once upon a time</p>');
    });

    test('validates ChapterContent type and comic/novel constraints', () {
      expect(
        () => ChapterContent.fromJson({'type': 'audio', 'content': 'hi'}),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => ChapterContent.fromJson({
          'type': 'comic',
          'images': <dynamic>[],
        }),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => ChapterContent.fromJson({
          'type': 'novel',
          'content': null,
          'isHtml': false,
        }),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => ComicImage.fromJson({'url': ''}),
        throwsA(isA<SchemaValidationException>()),
      );
    });
  });

  group('IptvChannel', () {
    test('parses valid IptvChannel and round-trips toJson', () {
      final channel = IptvChannel.fromJson({
        'id': 'vtv1',
        'name': 'VTV1 HD',
        'group': 'VTV',
        'logoUrl': 'https://example.com/vtv1.png',
        'streamUrl': 'https://example.com/vtv1.m3u8',
        'headers': {'User-Agent': 'ClawMedia/1.0'},
        'epgUrl': 'https://example.com/epg.xml',
      });

      expect(channel.id, 'vtv1');
      expect(channel.group, 'VTV');
      expect(channel.streamUrl, 'https://example.com/vtv1.m3u8');
      expect(channel.headers['User-Agent'], 'ClawMedia/1.0');

      final roundTripped = IptvChannel.fromJson(channel.toJson());
      expect(roundTripped.epgUrl, 'https://example.com/epg.xml');
    });

    test('throws on empty streamUrl or missing group', () {
      expect(
        () => IptvChannel.fromJson({
          'id': 'c1',
          'name': 'Channel',
          'group': 'News',
          'streamUrl': '',
        }),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => IptvChannel.fromJson({
          'id': 'c1',
          'name': 'Channel',
          'streamUrl': 'https://example.com/live.m3u8',
        }),
        throwsA(isA<SchemaValidationException>()),
      );
    });
  });

  group('AppConfig', () {
    test('parses valid AppConfig with branding and appUpdate', () {
      final config = AppConfig.fromJson({
        'schemaVersion': 1,
        'branding': {
          'appName': 'Claw Media',
          'logoUrl': 'https://example.com/logo.png',
          'accentColor': '#E50914',
        },
        'appUpdate': {
          'latestVersion': '1.2.0',
          'minSupportedVersion': '1.0.0',
          'changelog': 'Improved TV D-pad focus.',
          'downloads': {
            'android': 'https://example.com/app.apk',
            'androidTv': 'https://example.com/app-tv.apk',
            'macos': 'https://example.com/app.dmg',
            'ios': 'https://apps.apple.com/app/id1',
          },
        },
      });

      expect(config.schemaVersion, 1);
      expect(config.branding?.appName, 'Claw Media');
      expect(config.branding?.accentColor, '#E50914');
      expect(config.appUpdate?.latestVersion, '1.2.0');
      expect(config.appUpdate?.downloads['androidTv'],
          'https://example.com/app-tv.apk');

      final roundTripped = AppConfig.fromJson(config.toJson());
      expect(roundTripped.appUpdate?.minSupportedVersion, '1.0.0');
    });

    test('parses minimal AppConfig without branding or appUpdate', () {
      final config = AppConfig.fromJson({'schemaVersion': 1});
      expect(config.schemaVersion, 1);
      expect(config.branding, isNull);
      expect(config.appUpdate, isNull);
    });

    test('throws SchemaValidationException on invalid AppConfig schemaVersion', () {
      expect(
        () => AppConfig.fromJson({'schemaVersion': 2}),
        throwsA(
          isA<SchemaValidationException>().having(
            (e) => e.field,
            'field',
            'schemaVersion',
          ),
        ),
      );
      expect(
        () => AppConfig.fromJson({}),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => AppConfig.fromJson({
          'schemaVersion': 1,
          'appUpdate': {
            'latestVersion': '1.2.0',
            'minSupportedVersion': '1.0.0',
            'downloads': {'android': 123},
          },
        }),
        throwsA(isA<SchemaValidationException>()),
      );
    });
  });

  group('SourceRepo & PluginManifest', () {
    test('SourceRepo.fromJson parses valid movie, default js, and m3u/json iptv plugins', () {
      final json = {
        'schemaVersion': 1,
        'repoId': 'community',
        'repoName': 'Community',
        'author': 'dev',
        'plugins': [
          {
            'id': 'ophim',
            'name': 'OPhim',
            'type': 'movie',
            'version': '1.0.0',
            'entryUrl': 'https://example.com/ophim.js',
            'config': {'baseUrl': 'https://ophim1.com'},
          },
          {
            'id': 'vn-tv',
            'name': 'VN TV',
            'type': 'iptv',
            'version': '1.0.0',
            'format': 'm3u',
            'entryUrl': 'https://example.com/vn.m3u',
          },
          {
            'id': 'vn-tv-json',
            'name': 'VN TV JSON',
            'type': 'iptv',
            'version': '1.0.0',
            'format': 'json',
            'entryUrl': 'https://example.com/vn.json',
          },
        ],
      };

      final repo = SourceRepo.fromJson(
        json,
        sourceUrl: 'https://example.com/repo.json',
      );
      expect(repo.schemaVersion, 1);
      expect(repo.sourceUrl, 'https://example.com/repo.json');
      expect(repo.plugins, hasLength(3));
      expect(repo.plugins[0].type, PluginType.movie);
      expect(repo.plugins[0].format, PluginFormat.js);
      expect(repo.plugins[0].config['baseUrl'], 'https://ophim1.com');
      expect(repo.plugins[1].format, PluginFormat.m3u);
      expect(repo.plugins[2].format, PluginFormat.json);

      final roundTripped = SourceRepo.fromJson(repo.toJson());
      expect(roundTripped.sourceUrl, 'https://example.com/repo.json');
      expect(roundTripped.plugins[1].type, PluginType.iptv);
    });

    test('SourceRepo.fromJson throws SchemaValidationException on invalid plugin type', () {
      final json = {
        'schemaVersion': 1,
        'repoId': 'bad',
        'repoName': 'Bad',
        'plugins': [
          {
            'id': 'x',
            'name': 'X',
            'type': 'music',
            'version': '1.0.0',
            'format': 'js',
            'entryUrl': 'https://example.com/x.js',
          },
        ],
      };

      expect(
        () => SourceRepo.fromJson(
          json,
          sourceUrl: 'https://example.com/repo.json',
        ),
        throwsA(isA<SchemaValidationException>()),
      );
    });

    test('throws SchemaValidationException when m3u or json format is used on non-iptv plugin', () {
      for (final badCase in [
        {'type': 'movie', 'format': 'm3u'},
        {'type': 'comic', 'format': 'json'},
        {'type': 'novel', 'format': 'm3u'},
      ]) {
        expect(
          () => PluginManifest.fromJson({
            'id': 'bad',
            'name': 'Bad',
            'type': badCase['type'],
            'version': '1.0.0',
            'format': badCase['format'],
            'entryUrl': 'https://example.com/bad.m3u',
          }),
          throwsA(isA<SchemaValidationException>()),
        );
      }
    });

    test('throws SchemaValidationException on invalid SourceRepo schemaVersion or empty entryUrl', () {
      expect(
        () => SourceRepo.fromJson({
          'schemaVersion': 99,
          'repoId': 'r1',
          'repoName': 'Repo',
          'plugins': <dynamic>[],
        }),
        throwsA(
          isA<SchemaValidationException>().having(
            (e) => e.field,
            'field',
            'schemaVersion',
          ),
        ),
      );
      expect(
        () => PluginManifest.fromJson({
          'id': 'p1',
          'name': 'P1',
          'type': 'comic',
          'version': '1.0.0',
          'entryUrl': '',
        }),
        throwsA(isA<SchemaValidationException>()),
      );
    });
  });
}
