import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'youtube_session.dart';
import 'youtube_browser_media_client.dart';
import 'youtube_sabr_browser.dart';
import 'youtube_sabr_playback.dart';

class YoutubeBrowserSession {
  static Future<String>? _bridge;

  static Future<String> get playbackBridge =>
      _bridge ??= rootBundle.loadString('assets/youtube_playback_bridge.js');

  static void attachPlaybackBridge(
    InAppWebViewController controller, {
    required String videoId,
    required void Function(String token) onToken,
  }) {
    controller.addJavaScriptHandler(
      handlerName: 'totalMusicPlaybackToken',
      callback: (arguments) {
        if (arguments.isEmpty || arguments.first is! Map) return null;
        final message = arguments.first as Map;
        final token = message['token'];
        if (message['videoId'] == videoId &&
            token is String &&
            token.isNotEmpty &&
            token.length <= 16384) {
          onToken(token);
        }
        return null;
      },
    );
  }

  static Future<Map<String, dynamic>> readMetadata(
    InAppWebViewController controller,
  ) async {
    final value = await controller.evaluateJavascript(
      source: '''
      JSON.stringify({
        context: window.ytcfg && window.ytcfg.get('INNERTUBE_CONTEXT'),
        userAgent: navigator.userAgent,
        loggedIn: !!(window.ytcfg && window.ytcfg.get('LOGGED_IN')),
        authUser: window.ytcfg && window.ytcfg.get('SESSION_INDEX'),
        delegatedSessionId: window.ytcfg && window.ytcfg.get('DELEGATED_SESSION_ID'),
        visitorData: window.ytcfg && window.ytcfg.get('VISITOR_DATA'),
        clientNumber: window.ytcfg && window.ytcfg.get('INNERTUBE_CONTEXT_CLIENT_NAME'),
        signatureTimestamp: window.ytcfg && window.ytcfg.get('STS'),
        playerResponse: window.ytInitialPlayerResponse,
        sabrUrl: window.__totalMusicSabrContext && window.__totalMusicSabrContext.url,
        sabrContextReady: !!(window.__totalMusicSabrContext && window.__totalMusicSabrContext.ustreamerBytes),
        playerScript: (window.ytcfg && window.ytcfg.get('PLAYER_JS_URL')) ||
          Array.from(document.scripts).map(s => s.src).find(s => s.includes('/s/player/') && s.endsWith('.js')),
        videoId: (window.ytInitialPlayerResponse || {}).videoDetails?.videoId
      })
    ''',
    );
    if (value is! String) return {};
    return Map<String, dynamic>.from(jsonDecode(value));
  }

  static Future<void> connect(
    YoutubeSession session,
    InAppWebViewController controller, {
    String? videoId,
    String? mediaToken,
    bool requireSignIn = false,
  }) async {
    final url = await controller.getUrl();
    if (url == null ||
        url.scheme != 'https' ||
        !(url.host == 'youtube.com' || url.host.endsWith('.youtube.com'))) {
      throw const YoutubeAccountException(
        'Return to YouTube before saving your account.',
      );
    }
    final data = await readMetadata(controller);
    final context = data['context'];
    if (context is! Map) {
      throw const YoutubeAccountException(
        'Let YouTube finish loading, then try again.',
      );
    }
    if (requireSignIn && data['loggedIn'] != true) {
      throw const YoutubeAccountException(
        'Sign in to YouTube before saving your account.',
        needsSignIn: true,
      );
    }
    if (videoId != null &&
        (url.queryParameters['v'] != videoId ||
            (data['videoId'] != null && data['videoId'] != videoId))) {
      throw const YoutubeAccountException(
        'Open the selected YouTube video before connecting.',
      );
    }
    final cookies = await CookieManager.instance().getCookies(
      url: WebUri('https://www.youtube.com'),
    );
    if (cookies.isEmpty) {
      throw const YoutubeAccountException(
        'Complete YouTube sign-in or verification before saving.',
      );
    }
    final browserContext = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(context)),
    );
    if (data['visitorData'] is String && browserContext['client'] is Map) {
      browserContext['client']['visitorData'] = data['visitorData'];
    }
    session.connect(
      cookies: {for (final cookie in cookies) cookie.name: cookie.value},
      context: browserContext,
      userAgent: data['userAgent'] as String,
      videoId: videoId,
      mediaToken: mediaToken,
      watchPage: videoId == null
          ? null
          : buildWatchPage(data, browserContext, videoId),
      sabrPlayback: videoId == null || mediaToken == null
          ? null
          : YoutubeSabrPlayback.fromBrowser(
              data,
              browserContext,
              videoId,
              mediaToken,
            ),
      authUser: data['authUser']?.toString() ?? '0',
      delegatedSessionId: data['delegatedSessionId']?.toString(),
    );
  }

  /// A minimal watch-page snapshot from the page that was actually verified.
  /// Never export the full DOM or cookie headers; the extractor needs only its
  /// player configuration, response and decoder script URL.
  static String? buildWatchPage(
    Map<String, dynamic> data,
    Map<String, dynamic> context,
    String videoId,
  ) {
    final rawScript = data['playerScript'];
    final response = data['playerResponse'];
    if (rawScript is! String ||
        response is! Map ||
        response['videoDetails'] is! Map ||
        response['videoDetails']['videoId'] != videoId) {
      return null;
    }
    final script = Uri.parse('https://www.youtube.com').resolve(rawScript);
    if (script.scheme != 'https' ||
        !(script.host == 'youtube.com' ||
            script.host.endsWith('.youtube.com')) ||
        !script.path.startsWith('/s/player/') ||
        !script.path.endsWith('.js')) {
      return null;
    }
    String encoded(Object value) =>
        jsonEncode(value).replaceAll('<', r'\u003c');
    final config = {
      'INNERTUBE_CONTEXT': context,
      if (data['signatureTimestamp'] != null) 'STS': data['signatureTimestamp'],
      if (data['clientNumber'] != null)
        'INNERTUBE_CONTEXT_CLIENT_NAME': data['clientNumber'],
    };
    final scriptPath = script.path
        .replaceAll('&', '&amp;')
        .replaceAll('"', '&quot;');
    return '<html><head><meta property="og:url" content="https://www.youtube.com/watch?v=$videoId">'
        '<script src="$scriptPath"></script></head><body><div id="player"></div>'
        '<script>ytcfg.set(${encoded(config)});var ytInitialPlayerResponse = ${encoded(response)};'
        'var ytInitialData = {};</script></body></html>';
  }

  static Future<void> prepareVideo(
    YoutubeSession session,
    VideoId videoId,
  ) async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    final script = await playbackBridge;
    final ready = Completer<InAppWebViewController>();
    final proof = Completer<String>();
    final browser = HeadlessInAppWebView(
      initialSize: const Size(390, 844),
      initialUrlRequest: URLRequest(
        url: WebUri('https://www.youtube.com/watch?v=${videoId.value}'),
      ),
      initialUserScripts: UnmodifiableListView([
        UserScript(
          source: '''
            (function () {
              const play = HTMLMediaElement.prototype.play;
              HTMLMediaElement.prototype.play = function () { this.muted = true; return play.apply(this, arguments); };
              new MutationObserver(function () {
                document.querySelectorAll('video,audio').forEach(function (media) { media.muted = true; });
              }).observe(document, {childList: true, subtree: true});
            })()
          ''',
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: true,
        ),
        UserScript(
          source: script,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: true,
        ),
      ]),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        domStorageEnabled: true,
        sharedCookiesEnabled: true,
        thirdPartyCookiesEnabled: true,
        mediaPlaybackRequiresUserGesture: false,
      ),
      onWebViewCreated: (controller) {
        attachPlaybackBridge(
          controller,
          videoId: videoId.value,
          onToken: (token) {
            if (!proof.isCompleted) proof.complete(token);
          },
        );
        if (!ready.isCompleted) ready.complete(controller);
      },
      onLoadStop: (controller, url) {
        if (url != null &&
            url.host.endsWith('.youtube.com') &&
            !ready.isCompleted) {
          ready.complete(controller);
        }
      },
    );
    var retained = false;
    try {
      await browser.run();
      final controller = await ready.future.timeout(
        const Duration(seconds: 20),
      );
      var metadata = await readMetadata(controller);
      final loading = Stopwatch()..start();
      while ((metadata['context'] is! Map ||
              metadata['videoId'] != videoId.value) &&
          loading.elapsed < const Duration(seconds: 30)) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        metadata = await readMetadata(controller);
      }
      if (metadata['context'] is! Map || metadata['videoId'] != videoId.value) {
        throw const YoutubeAccountException(
          'YouTube took too long to connect. Please try again.',
        );
      }
      if (metadata['context'] is Map && metadata['loggedIn'] == false) {
        throw const YoutubeAccountException(
          'Your saved YouTube account needs sign-in again. Open Settings to reconnect.',
          needsSignIn: true,
        );
      }
      final clock = Stopwatch()..start();
      while (!proof.isCompleted &&
          clock.elapsed < const Duration(seconds: 25)) {
        await controller.evaluateJavascript(
          source: '''
          (function () {
            const video = document.querySelector('video');
            if (video) { video.muted = true; video.play().catch(function () {}); }
          })()
        ''',
        );
        if (!proof.isCompleted) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
      if (!proof.isCompleted) {
        throw const YoutubeAccountException(
          'YouTube could not verify this video. Check your YouTube account in Settings and try again.',
        );
      }
      await connect(
        session,
        controller,
        videoId: videoId.value,
        mediaToken: await proof.future,
        requireSignIn: true,
      );
      await controller.evaluateJavascript(
        source:
            "document.querySelectorAll('video,audio').forEach(media => media.pause())",
      );
      final media = YoutubeBrowserMediaClient(controller);
      final sabr = YoutubeSabrBrowser(controller);
      session.attachMediaTransport(
        send: media.send,
        close: browser.dispose,
        sabr: sabr.getStream,
      );
      retained = true;
    } on TimeoutException {
      throw const YoutubeAccountException(
        'YouTube took too long to connect. Please try again.',
      );
    } finally {
      if (!retained) {
        try {
          await browser.dispose();
        } catch (_) {}
      }
    }
  }
}
