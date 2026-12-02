import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

class YoutubeSearchException implements Exception {
  const YoutubeSearchException(this.message);
  final String message;
}

class YoutubeSearchCancelled implements Exception {}

/// Search and sign-in use the same native browser cookie store, including after
/// an app restart. No playback proof or exported account cookies are needed.
class YoutubeSearchService {
  YoutubeSearchService({Future<String> Function(Uri)? loadPage}) {
    if (loadPage == null) _browser = _YoutubeSearchBrowser();
    _loadPage = loadPage ?? _browser!.load;
  }

  _YoutubeSearchBrowser? _browser;
  late final Future<String> Function(Uri) _loadPage;
  bool _closed = false;

  Future<List<Video>> search(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return [];
    if (_closed) throw YoutubeSearchCancelled();
    _BrowserSearchHttpClient? client;
    var stage = 'browser';
    try {
      final uri = Uri.https('www.youtube.com', '/results', {
        'search_query': trimmed,
        'sp': TypeFilters.video.value,
      });
      // Load once. The library may retry parsing, but must never repeatedly
      // reopen a blocked page or cancel a newer search during those retries.
      final page = await _loadPage(uri);
      if (_closed) throw YoutubeSearchCancelled();
      stage = 'parser';
      client = _BrowserSearchHttpClient(page);
      // SearchClient.search converts every relative upload-date label using
      // English-only units. A localized label can throw and lose all results.
      // The player only needs title, author, duration and video ID; preserve the
      // label as metadata without guessing an absolute date.
      final results = await SearchClient(
        client,
      ).searchContent(trimmed, filter: TypeFilters.video);
      return results
          .whereType<SearchVideo>()
          .take(15)
          .map(
            (result) => Video(
              result.id,
              result.title,
              result.author,
              ChannelId(result.channelId),
              null,
              result.uploadDate,
              null,
              result.description,
              _duration(result.duration),
              ThumbnailSet(result.id.value),
              null,
              Engagement(result.viewCount, null, null),
              result.isLive,
            ),
          )
          .toList();
    } on YoutubeSearchException {
      rethrow;
    } on YoutubeSearchCancelled {
      rethrow;
    } on TimeoutException {
      throw const YoutubeSearchException(
        'YouTube search took too long. Please try again.',
      );
    } on SocketException {
      throw const YoutubeSearchException(
        'Could not connect to YouTube search. Check your internet connection.',
      );
    } catch (error, stackTrace) {
      debugPrint('YouTube search stage: $stage, ${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
      throw const YoutubeSearchException(
        'Could not read YouTube search results. Please try again.',
      );
    } finally {
      client?.close();
    }
  }

  void close() {
    _closed = true;
    _browser?.close();
  }

  static Duration? _duration(String label) {
    final parts = label.trim().split(':');
    if (parts.isEmpty || parts.length > 3) return null;
    var seconds = 0;
    for (final part in parts) {
      final value = int.tryParse(part);
      if (value == null || value < 0) return null;
      seconds = seconds * 60 + value;
    }
    return Duration(seconds: seconds);
  }
}

/// Reuse the library's result parsing, while replacing its direct HTTP request
/// to /results with a page loaded by Android/iOS WebView.
class _BrowserSearchHttpClient extends YoutubeHttpClient {
  _BrowserSearchHttpClient(this._page);
  final String _page;

  @override
  Future<String> getString(
    dynamic url, {
    Map<String, String> headers = const {},
    bool validate = true,
  }) async {
    if (closed) throw YoutubeSearchCancelled();
    final uri = url is Uri ? url : Uri.parse(url as String);
    if (uri.scheme != 'https' ||
        uri.host != 'www.youtube.com' ||
        uri.path != '/results') {
      throw const YoutubeSearchException('Unsupported YouTube search page.');
    }
    return _page;
  }
}

class _YoutubeSearchBrowser {
  _SearchPageLoad? _active;
  int _request = 0;
  bool _closed = false;

  Future<String> load(Uri uri) async {
    final request = ++_request;
    final previous = _active;
    _active = null;
    await previous?.cancel();
    if (_closed || request != _request) throw YoutubeSearchCancelled();
    final operation = _SearchPageLoad(uri);
    _active = operation;
    try {
      return await operation.load();
    } finally {
      if (identical(_active, operation)) _active = null;
      await operation.cancel();
    }
  }

  void close() {
    _closed = true;
    _request++;
    final active = _active;
    _active = null;
    if (active != null) unawaited(active.cancel());
  }
}

class _SearchPageLoad {
  _SearchPageLoad(this.uri);
  final Uri uri;
  HeadlessInAppWebView? _browser;
  InAppWebViewController? _controller;
  bool _cancelled = false;
  YoutubeSearchException? _error;

  Future<String> load() async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    final browser = HeadlessInAppWebView(
      initialSize: const Size(1024, 768),
      initialUrlRequest: URLRequest(url: WebUri.uri(uri)),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        domStorageEnabled: true,
        sharedCookiesEnabled: true,
        thirdPartyCookiesEnabled: true,
        preferredContentMode: UserPreferredContentMode.DESKTOP,
        loadsImagesAutomatically: false,
        mediaPlaybackRequiresUserGesture: true,
      ),
      onWebViewCreated: (controller) => _controller = controller,
      onReceivedError: (_, request, error) {
        if (request.isForMainFrame == true) {
          _error = const YoutubeSearchException(
            'Could not connect to YouTube search. Check your internet connection.',
          );
        }
      },
      onReceivedHttpError: (_, request, response) {
        if (request.isForMainFrame == true) {
          _error = YoutubeSearchException(
            response.statusCode == 429
                ? 'YouTube is limiting search right now. Please try again later.'
                : 'YouTube could not open the search page. Please try again.',
          );
        }
      },
    );
    _browser = browser;
    try {
      final starting = browser.run();
      // Android's dispose is a no-op while run is still starting. If the user
      // replaces the query then, dispose again once native creation completes.
      unawaited(
        starting.then((_) async {
          if (_cancelled) await _disposeBrowser();
        }, onError: (Object _) {}),
      );
      await starting.timeout(const Duration(seconds: 10));
      final clock = Stopwatch()..start();
      while (clock.elapsed < const Duration(seconds: 25)) {
        if (_cancelled) throw YoutubeSearchCancelled();
        if (_error != null) throw _error!;
        final controller = _controller;
        if (controller != null) {
          final url = await controller.getUrl().timeout(
            const Duration(seconds: 5),
          );
          if (url != null &&
              url.scheme == 'https' &&
              (url.host == 'youtube.com' ||
                  url.host.endsWith('.youtube.com')) &&
              url.path == '/results') {
            // Export result data only; never the full page, cookies, or login
            // forms. Desktop mode matches the library's search result parser.
            final data = await controller
                .evaluateJavascript(
                  source: '''
                (function () {
                  const data = window.ytInitialData;
                  if (!data || !data.contents) return null;
                  return JSON.stringify({contents: data.contents,
                    estimatedResults: data.estimatedResults || '0'});
                })()
              ''',
                )
                .timeout(const Duration(seconds: 5));
            if (data is String) {
              final parsed = jsonDecode(data);
              if (parsed is Map && parsed['contents'] is Map) {
                // Escape '<' to keep titles containing </script> inside JSON.
                final json = jsonEncode(parsed).replaceAll('<', r'\u003c');
                return '<html><script>var ytInitialData = $json;</script></html>';
              }
            }
          } else if (url != null &&
              (url.host == 'accounts.google.com' ||
                  url.host == 'consent.youtube.com' ||
                  url.host == 'consent.google.com' ||
                  url.path.startsWith('/sorry/'))) {
            throw const YoutubeSearchException(
              'YouTube needs browser verification before searching. Open your YouTube account in Settings to complete it.',
            );
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      throw const YoutubeSearchException(
        'YouTube search took too long. Please try again.',
      );
    } finally {
      await cancel();
    }
  }

  Future<void> cancel() async {
    _cancelled = true;
    await _disposeBrowser();
  }

  Future<void> _disposeBrowser() async {
    final browser = _browser;
    if (browser == null || !browser.isRunning()) return;
    _browser = null;
    try {
      await browser.dispose();
    } catch (_) {}
  }
}

String getYoutubeSearchErrorMessage(Object error) {
  if (error is YoutubeSearchException) return error.message;
  if (error is TimeoutException) {
    return 'YouTube search took too long. Please try again.';
  }
  if (error is RequestLimitExceededException) {
    return 'YouTube is limiting search right now. Please try again later.';
  }
  if (error is SocketException) {
    return 'Could not connect to YouTube search. Check your internet connection.';
  }
  return 'Could not load YouTube search results. Please try again.';
}
