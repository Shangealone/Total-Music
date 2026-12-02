import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_player_new/screens/youtube_download_screen.dart';
import 'package:music_player_new/services/youtube_search_service.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

String searchPage({
  int count = 1,
  String title = 'Test song',
  String? uploadDate,
  String duration = '3:21',
}) {
  final data = {
    'estimatedResults': '$count',
    'contents': {
      'twoColumnSearchResultsRenderer': {
        'primaryContents': {
          'sectionListRenderer': {
            'contents': [
              {
                'itemSectionRenderer': {
                  'contents': List.generate(
                    count,
                    (index) => {
                      'videoRenderer': {
                        'videoId': 'bEjfvakuDBM',
                        'title': {
                          'runs': [
                            {'text': '$title $index'},
                          ],
                        },
                        'ownerText': {
                          'runs': [
                            {
                              'text': 'Test artist',
                              'navigationEndpoint': {
                                'browseEndpoint': {
                                  'browseId': 'UCabcdefghijklmnopqrstuv',
                                },
                              },
                            },
                          ],
                        },
                        'lengthText': {'simpleText': duration},
                        if (uploadDate != null)
                          'publishedTimeText': {'simpleText': uploadDate},
                        'viewCountText': {'simpleText': '1,234 views'},
                        'thumbnail': {'thumbnails': []},
                      },
                    },
                  ),
                },
              },
            ],
          },
        },
      },
    },
  };
  final encoded = jsonEncode(data).replaceAll('<', r'\u003c');
  return '<html><script>var ytInitialData = $encoded;</script></html>';
}

void main() {
  test(
    'localized and unfamiliar upload dates cannot discard search results',
    () async {
      for (final label in [
        '2 taon nakalipas',
        '3 linggo nakalipas',
        '2 years ago',
        'Streamed 1 day ago',
        'Premiere today',
        '2 months ago (edited)',
      ]) {
        final service = YoutubeSearchService(
          loadPage: (_) async => searchPage(uploadDate: label),
        );
        final results = await service.search('music');
        expect(results, hasLength(1), reason: label);
        expect(results.single.uploadDateRaw, label);
        expect(results.single.uploadDate, isNull);
        expect(
          results.single.duration,
          const Duration(minutes: 3, seconds: 21),
        );
        service.close();
      }
    },
  );

  test('live and unfamiliar duration labels remain usable results', () async {
    for (final label in ['LIVE', 'SHORTS', 'Live now', '']) {
      final service = YoutubeSearchService(
        loadPage: (_) async => searchPage(duration: label),
      );
      final results = await service.search('music');
      expect(results, hasLength(1));
      expect(results.single.duration, isNull);
      service.close();
    }
  });

  testWidgets(
    'submitting a search displays browser results before downloading',
    (tester) async {
      var loads = 0;
      final service = YoutubeSearchService(
        loadPage: (_) async {
          loads++;
          return searchPage();
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: YoutubeDownloadScreen(searchService: service)),
        ),
      );
      await tester.enterText(find.byType(TextField), 'song');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(loads, 1);
      expect(find.text('Test song 0'), findsOneWidget);
      expect(find.text('Test artist'), findsOneWidget);
      expect(find.textContaining('download. Check'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a search failure shows a search message without asking to reconnect',
    (tester) async {
      final service = YoutubeSearchService(
        loadPage: (_) async {
          throw const SocketException('offline');
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: YoutubeDownloadScreen(searchService: service)),
        ),
      );
      await tester.enterText(find.byType(TextField), 'song');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Could not connect to YouTube search'),
        findsOneWidget,
      );
      expect(
        find.textContaining('YouTube rejected this download'),
        findsNothing,
      );
      expect(find.textContaining('Settings'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'search loads the browser page without an exported account session',
    () async {
      final pages = <Uri>[];
      final service = YoutubeSearchService(
        loadPage: (uri) async {
          pages.add(uri);
          return searchPage();
        },
      );
      addTearDown(service.close);
      final results = await service.search('  song & artist + live  ');
      expect(pages, hasLength(1));
      expect(pages.single.host, 'www.youtube.com');
      expect(pages.single.path, '/results');
      expect(
        pages.single.queryParameters['search_query'],
        'song & artist + live',
      );
      expect(pages.single.queryParameters['sp'], TypeFilters.video.value);
      expect(results, hasLength(1));
      expect(results.single.title, 'Test song 0');
      expect(results.single.author, 'Test artist');
      expect(results.single.duration, const Duration(minutes: 3, seconds: 21));
      expect(results.single.id.value, 'bEjfvakuDBM');
    },
  );

  test(
    'titles containing HTML remain intact and results are bounded',
    () async {
      final service = YoutubeSearchService(
        loadPage: (_) async =>
            searchPage(count: 20, title: '</script><script>song & music'),
      );
      addTearDown(service.close);
      final results = await service.search('music');
      expect(results, hasLength(15));
      expect(results.first.title, '</script><script>song & music 0');
      expect(results.last.title, '</script><script>song & music 14');
    },
  );

  test('a query with no results returns an empty list', () async {
    final service = YoutubeSearchService(
      loadPage: (_) async => searchPage(count: 0),
    );
    addTearDown(service.close);
    expect(await service.search('unknown song'), isEmpty);
  });

  test(
    'a rejected browser search is not retried or described as a download',
    () async {
      var loads = 0;
      const error = YoutubeSearchException(
        'YouTube could not open the search page.',
      );
      final service = YoutubeSearchService(
        loadPage: (_) async {
          loads++;
          throw error;
        },
      );
      addTearDown(service.close);
      await expectLater(service.search('song'), throwsA(same(error)));
      expect(loads, 1);
      expect(getYoutubeSearchErrorMessage(error), contains('search page'));
      expect(getYoutubeSearchErrorMessage(error), isNot(contains('download')));
    },
  );

  test(
    'search connection and timeout errors do not send users to sign in',
    () async {
      for (final error in [
        const SocketException('offline'),
        TimeoutException('slow'),
      ]) {
        final service = YoutubeSearchService(
          loadPage: (_) async => throw error,
        );
        await expectLater(
          service.search('song'),
          throwsA(isA<YoutubeSearchException>()),
        );
        service.close();
        expect(getYoutubeSearchErrorMessage(error), contains('search'));
        expect(
          getYoutubeSearchErrorMessage(error),
          isNot(contains('Settings')),
        );
      }
      expect(
        getYoutubeSearchErrorMessage(FatalFailureException('HTTP 403', 403)),
        isNot(contains('download')),
      );
    },
  );

  test('blank queries and a disposed service cannot open a browser', () async {
    var loads = 0;
    final service = YoutubeSearchService(
      loadPage: (_) async {
        loads++;
        return searchPage();
      },
    );
    expect(await service.search('   '), isEmpty);
    service.close();
    await expectLater(
      service.search('song'),
      throwsA(isA<YoutubeSearchCancelled>()),
    );
    expect(loads, 0);
  });
}
