import 'package:claw_media/app/providers.dart';
import 'package:claw_media/app/router.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/features/reader/comic_reader_screen.dart';
import 'package:claw_media/features/reader/media_reader_detail_screen.dart';
import 'package:claw_media/features/reader/novel_reader_screen.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakePluginRepository implements PluginRepository {
  Future<MediaDetail> Function(String pluginId, String id)? onGetDetail;
  Future<ChapterContent> Function(String pluginId, String chapterId)?
      onGetChapter;

  @override
  Future<MediaDetail> getDetail(String pluginId, String id) {
    if (onGetDetail != null) {
      return onGetDetail!(pluginId, id);
    }
    throw UnimplementedError('getDetail not stubbed');
  }

  @override
  Future<ChapterContent> getChapter(String pluginId, String chapterId) {
    if (onGetChapter != null) {
      return onGetChapter!(pluginId, chapterId);
    }
    throw UnimplementedError('getChapter not stubbed');
  }

  @override
  Future<List<IptvChannel>> getChannels(String pluginId) {
    throw UnimplementedError('getChannels not stubbed');
  }

  @override
  Future<PagedMediaResult> getHome(
    String pluginId, {
    int page = 1,
    String? categoryId,
  }) {
    throw UnimplementedError('getHome not stubbed');
  }

  @override
  Future<List<MediaCategory>> getCategories(String pluginId) async => const [];

  @override
  Future<List<MediaSection>> getHomeSections(String pluginId) async =>
      const [];

  @override
  Future<StreamResult> getStream(String pluginId, String episodeId) {
    throw UnimplementedError('getStream not stubbed');
  }

  @override
  Future<PagedMediaResult> search(
    String pluginId,
    String query, {
    int page = 1,
  }) {
    throw UnimplementedError('search not stubbed');
  }
}

void main() {
  late AppDatabase db;
  late _FakePluginRepository fakeRepo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    fakeRepo = _FakePluginRepository();
  });

  tearDown(() async {
    await db.close();
  });

  Widget buildScope(Widget child) {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        pluginRepositoryProvider.overrideWithValue(fakeRepo),
      ],
      child: MaterialApp(home: child),
    );
  }

  group('MediaReaderDetailScreen', () {
    testWidgets(
      'renders chapters, toggles sort & favorite, and opens ComicReaderScreen',
      (tester) async {
        fakeRepo.onGetDetail = (pluginId, itemId) async {
          expect(pluginId, 'comic-plugin');
          expect(itemId, 'comic-1');
          return const MediaDetail(
            id: 'comic-1',
            title: 'Skyward Blade',
            author: 'A. Creator',
            description: 'Martial arts across floating islands.',
            tags: ['Action', 'Fantasy'],
            chapters: [
              Chapter(id: 'ch-1', name: 'Chapter 1', updatedAt: '2026-01-01'),
              Chapter(id: 'ch-2', name: 'Chapter 2', updatedAt: '2026-01-02'),
            ],
          );
        };
        fakeRepo.onGetChapter = (pluginId, chapterId) async {
          expect(pluginId, 'comic-plugin');
          expect(chapterId, 'ch-1');
          return const ChapterContent(
            type: 'comic',
            images: [
              ComicImage(url: 'https://img.example.com/1.jpg'),
              ComicImage(url: 'https://img.example.com/2.jpg'),
            ],
          );
        };

        await tester.pumpWidget(
          buildScope(
            const MediaReaderDetailScreen(
              pluginId: 'comic-plugin',
              itemId: 'comic-1',
              title: 'Skyward Blade',
              mediaType: 'comic',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Skyward Blade'), findsWidgets);
        expect(find.text('A. Creator'), findsOneWidget);
        expect(
          find.text('Martial arts across floating islands.'),
          findsOneWidget,
        );
        expect(find.text('Action'), findsOneWidget);
        expect(find.text('Fantasy'), findsOneWidget);
        expect(find.text('Chapter 1'), findsOneWidget);
        expect(find.text('Chapter 2'), findsOneWidget);

        // Sort order toggle flips Chapter 1 and Chapter 2 order.
        final ch1Before = tester.getTopLeft(find.text('Chapter 1')).dy;
        final ch2Before = tester.getTopLeft(find.text('Chapter 2')).dy;
        expect(ch1Before, lessThan(ch2Before));

        await tester.tap(find.byKey(const Key('chapter-sort-toggle')));
        await tester.pumpAndSettle();

        final ch1After = tester.getTopLeft(find.text('Chapter 1')).dy;
        final ch2After = tester.getTopLeft(find.text('Chapter 2')).dy;
        expect(ch2After, lessThan(ch1After));

        // Toggle favorite on and off.
        expect(await db.isFavorite('comic-plugin', 'comic-1'), isFalse);
        expect(find.byIcon(Icons.favorite_border), findsOneWidget);
        await tester.tap(find.byKey(const Key('reader-favorite-button')));
        await tester.pumpAndSettle();
        expect(await db.isFavorite('comic-plugin', 'comic-1'), isTrue);
        expect(find.byIcon(Icons.favorite), findsOneWidget);

        // Tap Chapter 1 -> saves history and opens ComicReaderScreen.
        await tester.tap(find.text('Chapter 1'));
        await tester.pumpAndSettle();

        final history = await db.getHistory(type: 'comic');
        expect(history, hasLength(1));
        expect(history.single.itemId, 'comic-1');
        expect(history.single.lastEpisodeOrChapterId, 'ch-1');
        expect(history.single.lastEpisodeOrChapterName, 'Chapter 1');
        expect(find.byType(ComicReaderScreen), findsOneWidget);
      },
    );

    testWidgets(
      'opens NovelReaderScreen for novel chapters and shows error retry state',
      (tester) async {
        var detailAttempt = 0;
        fakeRepo.onGetDetail = (_, _) async {
          detailAttempt++;
          if (detailAttempt == 1) {
            throw const PluginExecutionException(
              'novel-plugin',
              'getDetail',
              'Gateway timeout',
            );
          }
          return const MediaDetail(
            id: 'novel-1',
            title: 'Chronicles of Dawn',
            chapters: [
              Chapter(id: 'nch-1', name: 'Prologue'),
            ],
          );
        };
        fakeRepo.onGetChapter = (_, _) async => const ChapterContent(
              type: 'novel',
              content: '<p>It was a bright morning.</p>',
              isHtml: true,
            );

        await tester.pumpWidget(
          buildScope(
            const MediaReaderDetailScreen(
              pluginId: 'novel-plugin',
              itemId: 'novel-1',
              mediaType: 'novel',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Gateway timeout'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(find.text('Open in Playground'), findsOneWidget);

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(detailAttempt, 2);
        expect(find.text('Prologue'), findsOneWidget);

        await tester.tap(find.text('Prologue'));
        await tester.pumpAndSettle();

        final history = await db.getHistory(type: 'novel');
        expect(history, hasLength(1));
        expect(history.single.lastEpisodeOrChapterId, 'nch-1');
        expect(find.byType(NovelReaderScreen), findsOneWidget);
      },
    );
  });

  group('ComicReaderScreen', () {
    testWidgets(
      'toggles between Webtoon (ListView) and Paged (PageView) and navigates chapters with preloading',
      (tester) async {
        final fetchedChapters = <String>[];
        fakeRepo.onGetChapter = (pluginId, chapterId) async {
          fetchedChapters.add(chapterId);
          return ChapterContent(
            type: 'comic',
            images: [
              ComicImage(url: 'https://img.example.com/$chapterId-1.jpg'),
              ComicImage(url: 'https://img.example.com/$chapterId-2.jpg'),
            ],
          );
        };

        await tester.pumpWidget(
          buildScope(
            const ComicReaderScreen(
              pluginId: 'comic-plugin',
              itemId: 'comic-1',
              itemTitle: 'Skyward Blade',
              chapters: [
                Chapter(id: 'ch-1', name: 'Chapter 1'),
                Chapter(id: 'ch-2', name: 'Chapter 2'),
                Chapter(id: 'ch-3', name: 'Chapter 3'),
              ],
              initialChapterIndex: 0,
              initialContent: ChapterContent(
                type: 'comic',
                images: [
                  ComicImage(url: 'https://img.example.com/1.jpg'),
                  ComicImage(url: 'https://img.example.com/2.jpg'),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        // Starts in Webtoon mode with ListView and InteractiveViewer.
        expect(find.byType(ListView), findsOneWidget);
        expect(find.byType(PageView), findsNothing);
        expect(find.byType(InteractiveViewer), findsWidgets);

        // Toggle to Paged mode -> switches to PageView.
        await tester.tap(find.text('Paged'));
        await tester.pumpAndSettle();

        expect(find.byType(PageView), findsOneWidget);
        expect(find.byType(ListView), findsNothing);
        expect(find.byType(InteractiveViewer), findsWidgets);

        // Advancing to last page triggers background preload of Chapter 2.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(fetchedChapters, contains('ch-2'));

        // Toggle back to Webtoon mode -> switches back to ListView.
        await tester.tap(find.text('Webtoon'));
        await tester.pumpAndSettle();

        expect(find.byType(ListView), findsOneWidget);
        expect(find.byType(PageView), findsNothing);

        // Navigate to next chapter via Next button; uses preloaded ch-2 and updates history.
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Chapter 2'), findsWidgets);
        final history = await db.getHistory(type: 'comic');
        expect(history, hasLength(1));
        expect(history.single.lastEpisodeOrChapterId, 'ch-2');
      },
    );
  });

  group('NovelReaderScreen', () {
    testWidgets(
      'strips HTML, switches Light/Dark/Sepia themes, adjusts font size, and navigates chapters',
      (tester) async {
        fakeRepo.onGetChapter = (pluginId, chapterId) async {
          return const ChapterContent(
            type: 'novel',
            content: 'Second chapter plain text paragraph.',
            isHtml: false,
          );
        };

        await tester.pumpWidget(
          buildScope(
            const NovelReaderScreen(
              pluginId: 'novel-plugin',
              itemId: 'novel-1',
              itemTitle: 'Chronicles of Dawn',
              chapters: [
                Chapter(id: 'nch-1', name: 'Chapter 1'),
                Chapter(id: 'nch-2', name: 'Chapter 2'),
              ],
              initialChapterIndex: 0,
              initialContent: ChapterContent(
                type: 'novel',
                content:
                    '<h1>Prologue</h1><p>First <b>bold</b> paragraph.</p><p>Second paragraph.</p>',
                isHtml: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // HTML tags are stripped cleanly while text content renders.
        expect(find.text('Prologue'), findsOneWidget);
        expect(find.text('First bold paragraph.'), findsOneWidget);
        expect(find.text('Second paragraph.'), findsOneWidget);

        // Open settings bar.
        await tester.tap(find.byKey(const Key('novel-settings-toggle')));
        await tester.pumpAndSettle();

        // Default Light theme background.
        Scaffold scaffold = tester.widget(find.byType(Scaffold));
        expect(scaffold.backgroundColor, const Color(0xFFFFFFFF));

        // Switch to Dark theme.
        await tester.tap(find.text('Dark'));
        await tester.pumpAndSettle();
        scaffold = tester.widget(find.byType(Scaffold));
        expect(scaffold.backgroundColor, const Color(0xFF121212));

        // Switch to Sepia theme.
        await tester.tap(find.text('Sepia'));
        await tester.pumpAndSettle();
        scaffold = tester.widget(find.byType(Scaffold));
        expect(scaffold.backgroundColor, const Color(0xFFF4ECD8));

        // Adjust font size up and verify paragraph style updates.
        final beforeText =
            tester.widget<Text>(find.text('First bold paragraph.'));
        final initialFontSize = beforeText.style?.fontSize ?? 18.0;

        await tester.tap(find.byKey(const Key('novel-font-increase')));
        await tester.pumpAndSettle();

        final afterText =
            tester.widget<Text>(find.text('First bold paragraph.'));
        expect(afterText.style?.fontSize, greaterThan(initialFontSize));

        // Switch font family to Serif.
        await tester.tap(find.text('Serif'));
        await tester.pumpAndSettle();
        final serifText =
            tester.widget<Text>(find.text('First bold paragraph.'));
        expect(serifText.style?.fontFamily, 'serif');

        // Navigate to next chapter and verify history saved.
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();

        expect(
          find.text('Second chapter plain text paragraph.'),
          findsOneWidget,
        );
        final history = await db.getHistory(type: 'novel');
        expect(history, hasLength(1));
        expect(history.single.lastEpisodeOrChapterId, 'nch-2');
      },
    );
  });

  group('Reader router wiring', () {
    testWidgets('routes /reader/:pluginId/:itemId to MediaReaderDetailScreen', (
      tester,
    ) async {
      fakeRepo.onGetDetail = (_, _) async => const MediaDetail(
            id: 'r1',
            title: 'Routed Comic',
            chapters: [Chapter(id: 'c1', name: 'Ch 1')],
          );

      final router = createAppRouter(
        initialLocation: '/reader/comic-plugin/r1',
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            pluginRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MediaReaderDetailScreen), findsOneWidget);
      expect(find.text('Routed Comic'), findsWidgets);
    });

    testWidgets(
      'MediaReaderDetailScreen chunks long chapters, auto-selects history range, and filters via search',
      (tester) async {
        final chapters = [
          for (var i = 1; i <= 120; i++)
            Chapter(id: 'ch-$i', name: 'Chapter $i'),
        ];
        await db.upsertHistory(
          pluginId: 'comic-plugin',
          itemId: 'long-comic',
          type: 'comic',
          title: 'Long Comic',
          lastEpisodeOrChapterId: 'ch-75',
          lastEpisodeOrChapterName: 'Chapter 75',
          positionSeconds: 4,
        );
        fakeRepo.onGetDetail = (_, _) async => MediaDetail(
              id: 'long-comic',
              title: 'Long Comic',
              chapters: chapters,
            );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              pluginRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: const MaterialApp(
              home: MediaReaderDetailScreen(
                pluginId: 'comic-plugin',
                itemId: 'long-comic',
                mediaType: 'comic',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final range1 = tester.widget<ChoiceChip>(
          find.byKey(const Key('reader-chapter-range-1')),
        );
        expect(range1.selected, isTrue);

        await tester.enterText(
          find.byKey(const Key('reader-chapter-search')),
          '115',
        );
        await tester.pumpAndSettle();

        expect(find.text('Chapter 115'), findsOneWidget);
      },
    );

    testWidgets(
      'ComicReaderScreen restores initialPageIndex when opening in paged mode',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              pluginRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: const MaterialApp(
              home: ComicReaderScreen(
                pluginId: 'comic-plugin',
                itemId: 'long-comic',
                itemTitle: 'Long Comic',
                chapters: [Chapter(id: 'ch-1', name: 'Chapter 1')],
                initialChapterIndex: 0,
                initialPageIndex: 2,
                initialContent: ChapterContent(
                  type: 'comic',
                  images: [
                    ComicImage(url: 'https://img.example.com/1.jpg'),
                    ComicImage(url: 'https://img.example.com/2.jpg'),
                    ComicImage(url: 'https://img.example.com/3.jpg'),
                    ComicImage(url: 'https://img.example.com/4.jpg'),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        await tester.tap(find.byKey(const Key('comic-mode-toggle')));
        await tester.pumpAndSettle();

        expect(find.text('Page 3/4'), findsOneWidget);
      },
    );

    testWidgets(
      'MediaReaderDetailScreen normalizes descending plugin chapters and labels ranges by actual chapter numbers',
      (tester) async {
        fakeRepo.onGetDetail = (_, _) async => MediaDetail(
              id: 'reverse-comic',
              title: 'Reverse Order Comic',
              chapters: [
                for (var i = 120; i >= 1; i--)
                  Chapter(id: 'ch-$i', name: 'Chương $i'),
              ],
            );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              pluginRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: const MaterialApp(
              home: MediaReaderDetailScreen(
                pluginId: 'comic-plugin',
                itemId: 'reverse-comic',
                mediaType: 'comic',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Asc mode puts Chương 1 first and labels ranges 1–50, 51–100, 101–120.
        expect(find.text('Chương 1'), findsOneWidget);
        expect(find.text('1\u201350'), findsOneWidget);
        expect(find.text('51\u2013100'), findsOneWidget);
        expect(find.text('101\u2013120'), findsOneWidget);

        // Switching to Desc puts Chương 120 first and updates range labels.
        await tester.tap(find.byKey(const Key('chapter-sort-toggle')));
        await tester.pumpAndSettle();

        expect(find.text('Chương 120'), findsOneWidget);
        expect(find.text('120\u201371'), findsOneWidget);
        expect(find.text('70\u201321'), findsOneWidget);
        expect(find.text('20\u20131'), findsOneWidget);
      },
    );

    testWidgets(
      'MediaReaderDetailScreen shows primary Đọc tiếp button and tappable Last chip from history',
      (tester) async {
        await db.upsertHistory(
          pluginId: 'comic-plugin',
          itemId: 'resume-comic',
          type: 'comic',
          title: 'Resume Comic',
          lastEpisodeOrChapterId: 'c2',
          lastEpisodeOrChapterName: 'Chapter 2',
          positionSeconds: 1,
        );

        fakeRepo.onGetDetail = (_, _) async => const MediaDetail(
              id: 'resume-comic',
              title: 'Resume Comic',
              chapters: [
                Chapter(id: 'c1', name: 'Chapter 1'),
                Chapter(id: 'c2', name: 'Chapter 2'),
              ],
            );
        String? openedChapterId;
        fakeRepo.onGetChapter = (_, chapterId) async {
          openedChapterId = chapterId;
          return const ChapterContent(
            type: 'comic',
            images: [ComicImage(url: 'https://img/1.jpg')],
          );
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              pluginRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: const MaterialApp(
              home: MediaReaderDetailScreen(
                pluginId: 'comic-plugin',
                itemId: 'resume-comic',
                mediaType: 'comic',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('reader-primary-button')), findsOneWidget);
        expect(find.text('Đọc tiếp • Chapter 2'), findsOneWidget);
        expect(find.byKey(const Key('reader-resume-chip')), findsOneWidget);

        await tester.tap(find.byKey(const Key('reader-primary-button')));
        await tester.pumpAndSettle();

        expect(openedChapterId, 'c2');
      },
    );

    testWidgets(
      'ComicReaderScreen supports RTL mode, page scrubber, mini status pill, and webtoon chapter footer',
      (tester) async {
        fakeRepo.onGetChapter = (pluginId, chapterId) async {
          return ChapterContent(
            type: 'comic',
            images: [
              ComicImage(url: 'https://img.example.com/$chapterId-1.jpg'),
              ComicImage(url: 'https://img.example.com/$chapterId-2.jpg'),
            ],
          );
        };

        await tester.pumpWidget(
          buildScope(
            const ComicReaderScreen(
              pluginId: 'comic-plugin',
              itemId: 'comic-rtl',
              itemTitle: 'Manga Title',
              chapters: [
                Chapter(id: 'ch-1', name: 'Chapter 1'),
                Chapter(id: 'ch-2', name: 'Chapter 2'),
              ],
              initialChapterIndex: 0,
              initialContent: ChapterContent(
                type: 'comic',
                images: [
                  ComicImage(url: 'https://img.example.com/1.jpg'),
                  ComicImage(url: 'https://img.example.com/2.jpg'),
                  ComicImage(url: 'https://img.example.com/3.jpg'),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byKey(const Key('comic-page-scrubber')), findsOneWidget);
        expect(
          find.byKey(const Key('comic-download-chapter-button')),
          findsOneWidget,
        );

        // Switch to RTL mode -> PageView with reverse=true.
        await tester.tap(find.text('RTL'));
        await tester.pumpAndSettle();
        final pageView = tester.widget<PageView>(find.byType(PageView));
        expect(pageView.reverse, isTrue);

        // Hide chrome by tapping center-top area (outside the retry card) -> mini status pill appears.
        await tester.tapAt(const Offset(400, 150));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('comic-mini-status')), findsOneWidget);
        expect(find.text('Chapter 1 • 1/3'), findsOneWidget);

        // Restore chrome and switch back to Webtoon -> scroll to footer and tap next chapter.
        await tester.tapAt(const Offset(400, 150));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Webtoon'));
        await tester.pumpAndSettle();

        final footerNext =
            find.byKey(const Key('comic-footer-next-chapter-button'));
        await tester.scrollUntilVisible(
          footerNext,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(footerNext, findsOneWidget);
        await tester.tap(footerNext);
        await tester.pumpAndSettle();
        expect(find.textContaining('Chapter 2'), findsWidgets);
      },
    );

    testWidgets(
      'Webtoon mode tracks visible RenderBox page accurately and preserves page across mode switches',
      (tester) async {
        await tester.pumpWidget(
          buildScope(
            ComicReaderScreen(
              pluginId: 'comic-plugin',
              itemId: 'comic-webtoon-pages',
              itemTitle: 'Webtoon Smoothness',
              chapters: const [Chapter(id: 'ch-1', name: 'Chapter 1')],
              initialChapterIndex: 0,
              initialContent: ChapterContent(
                type: 'comic',
                images: [
                  for (var i = 1; i <= 10; i++)
                    ComicImage(url: 'https://img.example.com/strip-$i.jpg'),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Page 1/10'), findsOneWidget);

        // Scroll down in Webtoon mode -> visible page updates monotonically without resetting to 1.
        await tester.timedDrag(
          find.byType(ListView),
          const Offset(0, -550),
          const Duration(milliseconds: 200),
        );
        await tester.pumpAndSettle();
        expect(find.text('Page 1/10'), findsNothing);

        // Switch to Paged mode, jump explicitly to Page 5/10 via scrubber, then switch back to Webtoon -> preserves Page 5/10.
        await tester.tap(find.text('Paged'));
        await tester.pumpAndSettle();

        final slider = find.byKey(const Key('comic-page-scrubber'));
        expect(slider, findsOneWidget);
        final sliderWidget = tester.widget<Slider>(slider);
        sliderWidget.onChanged?.call(5);
        await tester.pumpAndSettle();
        expect(find.text('Page 5/10'), findsOneWidget);

        await tester.tap(find.text('Webtoon'));
        await tester.pumpAndSettle();
        expect(find.text('Page 5/10'), findsOneWidget);
      },
    );
  });
}
