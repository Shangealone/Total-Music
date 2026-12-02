import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../services/youtube_account.dart';
import '../services/youtube_browser_session.dart';
import '../services/youtube_session.dart';
import '../theme/app_theme.dart';

class YoutubeVerificationScreen extends StatefulWidget {
  const YoutubeVerificationScreen({
    super.key,
    this.video,
    required this.session,
    this.account,
  });
  final Video? video;
  final YoutubeSession session;
  final YoutubeAccount? account;
  @override
  State<YoutubeVerificationScreen> createState() =>
      _YoutubeVerificationScreenState();
}

class _YoutubeVerificationScreenState extends State<YoutubeVerificationScreen> {
  InAppWebViewController? _controller;
  String? _mediaToken;
  String? _error;
  bool _saving = false;
  double _progress = 0;
  late final _bridgeScript = YoutubeBrowserSession.playbackBridge;
  String get _youtubeUrl => widget.video?.url ?? 'https://www.youtube.com/';

  @override
  void initState() {
    super.initState();
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
  }

  bool _trustedPage(Uri uri) =>
      uri.scheme == 'https' &&
      (uri.host == 'youtube.com' ||
          uri.host.endsWith('.youtube.com') ||
          uri.host == 'accounts.google.com' ||
          uri.host == 'consent.google.com' ||
          uri.host == 'www.google.com');

  Future<void> _save() async {
    final controller = _controller;
    if (controller == null || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await YoutubeBrowserSession.connect(
        widget.session,
        controller,
        videoId: widget.video?.id.value,
        mediaToken: _mediaToken,
        requireSignIn: widget.video == null,
      );
      if (widget.video == null) {
        await (widget.account ?? YoutubeAccount.instance).rememberAccount();
      }
      // Playback cleanup must not turn a successful save into an error.
      try {
        await controller.evaluateJavascript(
          source:
              "document.querySelectorAll('video,audio').forEach(e => e.pause())",
        );
      } catch (_) {}
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is YoutubeAccountException
              ? error.message
              : 'Could not save this YouTube account. Let the page load and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppTheme.backgroundDark,
    appBar: AppBar(
      title: Text(
        widget.video == null ? 'YouTube account' : 'YouTube verification',
      ),
      actions: [
        IconButton(
          tooltip: 'Open YouTube',
          icon: const Icon(Icons.home_outlined),
          onPressed: () => _controller?.loadUrl(
            urlRequest: URLRequest(url: WebUri(_youtubeUrl)),
          ),
        ),
        if (widget.video == null)
          IconButton(
            tooltip: 'Sign in or switch Google account',
            icon: const Icon(Icons.login),
            onPressed: () => _controller?.loadUrl(
              urlRequest: URLRequest(
                url: WebUri(
                  'https://accounts.google.com/AccountChooser?continue=https%3A%2F%2Fwww.youtube.com%2F',
                ),
              ),
            ),
          ),
        TextButton(
          onPressed: _saving ? null : _save,
          child: Text(
            _saving
                ? 'Saving…'
                : widget.video == null
                ? 'Save account'
                : 'Connect session',
          ),
        ),
      ],
    ),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            widget.video == null
                ? 'Sign in to YouTube, then tap Save account. Downloads will reuse this account automatically.'
                : 'Complete any YouTube verification or sign in, then tap Connect session.',
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Text(
              _error!,
              style: const TextStyle(color: Colors.redAccent),
            ),
          ),
        if (_progress < 1) LinearProgressIndicator(value: _progress),
        Expanded(
          child: FutureBuilder<String>(
            future: _bridgeScript,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(
                  child: Text('Could not open YouTube. Please try again.'),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              return InAppWebView(
                initialUrlRequest: URLRequest(url: WebUri(_youtubeUrl)),
                initialUserScripts: UnmodifiableListView([
                  UserScript(
                    source: snapshot.data!,
                    injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                    forMainFrameOnly: true,
                  ),
                ]),
                initialSettings: InAppWebViewSettings(
                  javaScriptEnabled: true,
                  domStorageEnabled: true,
                  sharedCookiesEnabled: true,
                  thirdPartyCookiesEnabled: true,
                  useShouldOverrideUrlLoading: true,
                  mediaPlaybackRequiresUserGesture: true,
                ),
                onWebViewCreated: (controller) {
                  _controller = controller;
                  final video = widget.video;
                  if (video != null) {
                    YoutubeBrowserSession.attachPlaybackBridge(
                      controller,
                      videoId: video.id.value,
                      onToken: (token) => _mediaToken = token,
                    );
                  }
                },
                onProgressChanged: (_, progress) {
                  if (mounted) setState(() => _progress = progress / 100);
                },
                shouldOverrideUrlLoading: (_, action) async {
                  final url = action.request.url;
                  return url != null && _trustedPage(url)
                      ? NavigationActionPolicy.ALLOW
                      : NavigationActionPolicy.CANCEL;
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}
