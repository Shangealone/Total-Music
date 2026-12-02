import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'youtube_browser_session.dart';
import 'youtube_session.dart';

class YoutubeAccount {
  YoutubeAccount({
    YoutubeSession? session,
    Future<void> Function(YoutubeSession, VideoId)? prepareBrowser,
    Future<void> Function()? clearBrowser,
  }) : session = session ?? YoutubeSession.shared,
       _prepareBrowser = prepareBrowser ?? YoutubeBrowserSession.prepareVideo,
       _clearBrowser = clearBrowser ?? _clearCookies;

  static final instance = YoutubeAccount();
  static const preferenceKey = 'youtube_account_saved';
  final YoutubeSession session;
  final Future<void> Function(YoutubeSession, VideoId) _prepareBrowser;
  final Future<void> Function() _clearBrowser;
  final List<void Function()> _listeners = [];
  Future<void>? _initialization;
  bool _isSaved = false;
  bool get isSaved => _isSaved;

  void addListener(void Function() listener) => _listeners.add(listener);
  void removeListener(void Function() listener) => _listeners.remove(listener);
  void _notify() {
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  Future<void> initialize() => _initialization ??= _load();
  Future<void> _load() async {
    _isSaved =
        (await SharedPreferences.getInstance()).getBool(preferenceKey) ?? false;
    _notify();
  }

  Future<void> rememberAccount() async {
    await initialize();
    // Only this non-sensitive flag is stored here. The WebView retains its own
    // cookies, and account credentials are never written to SharedPreferences.
    await (await SharedPreferences.getInstance()).setBool(preferenceKey, true);
    _isSaved = true;
    _notify();
  }

  Future<void> prepareVideo(VideoId videoId) async {
    await initialize();
    if (!_isSaved || session.hasPlaybackProof(videoId.value)) return;
    try {
      await _prepareBrowser(session, videoId);
    } on YoutubeAccountException catch (error) {
      if (error.needsSignIn) {
        session.clear();
        await (await SharedPreferences.getInstance()).remove(preferenceKey);
        _isSaved = false;
        _notify();
      }
      rethrow;
    }
  }

  Future<void> disconnect() async {
    await initialize();
    await _clearBrowser();
    session.clear();
    await (await SharedPreferences.getInstance()).remove(preferenceKey);
    _isSaved = false;
    _notify();
  }

  static Future<void> _clearCookies() async {
    final manager = CookieManager.instance();
    await manager.deleteCookies(
      url: WebUri('https://www.youtube.com'),
      domain: '.youtube.com',
    );
    await manager.deleteCookies(url: WebUri('https://accounts.google.com'));
    await manager.deleteCookies(
      url: WebUri('https://accounts.google.com'),
      domain: '.google.com',
    );
  }
}
