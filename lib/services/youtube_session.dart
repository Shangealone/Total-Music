import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'youtube_sabr_playback.dart';

class YoutubeSession {
  static final shared = YoutubeSession();

  Map<String, String> _cookies = {};
  Map<String, dynamic>? _context;
  String? _userAgent;
  String? _mediaToken;
  String? _watchPage;
  YoutubeSabrPlayback? _sabr;
  Stream<List<int>> Function(YoutubeSabrPlayback, int)? _sabrSender;
  Future<http.StreamedResponse> Function(http.BaseRequest)? _mediaSender;
  Future<void> Function()? _closeBrowser;
  Timer? _browserIdle;
  String? _videoId;
  DateTime? _proofCreatedAt;
  String _authUser = '0';
  String? _delegatedSessionId;
  int revision = 0;
  final List<void Function()> _listeners = [];

  void addListener(void Function() listener) => _listeners.add(listener);
  void removeListener(void Function() listener) => _listeners.remove(listener);
  void _notify() {
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  bool get isConnected => _context != null && _cookies.isNotEmpty;

  bool hasPlaybackProof(String videoId, {DateTime? now}) =>
      _videoId == videoId &&
      _mediaToken != null &&
      _proofCreatedAt != null &&
      (now ?? DateTime.now()).difference(_proofCreatedAt!) <
          const Duration(minutes: 3);

  void connect({
    required Map<String, String> cookies,
    required Map<String, dynamic> context,
    required String userAgent,
    String? videoId,
    String? mediaToken,
    String? watchPage,
    YoutubeSabrPlayback? sabrPlayback,
    String authUser = '0',
    String? delegatedSessionId,
  }) {
    final client = context['client'];
    if (client is! Map ||
        client['clientName'] == null ||
        client['clientVersion'] == null) {
      throw StateError(
        'Open the YouTube video before connecting this session.',
      );
    }
    releaseBrowser();
    _cookies = Map.of(cookies);
    _context = Map<String, dynamic>.from(jsonDecode(jsonEncode(context)));
    _userAgent = userAgent;
    _videoId = videoId;
    _mediaToken = mediaToken;
    _watchPage = watchPage;
    _sabr = sabrPlayback;
    _proofCreatedAt = mediaToken == null ? null : DateTime.now();
    _authUser = authUser;
    _delegatedSessionId = delegatedSessionId;
    revision++;
    _notify();
  }

  YoutubeApiClient? get client {
    final context = _context;
    if (context == null) return null;
    return YoutubeApiClient({
      'context': jsonDecode(jsonEncode(context)),
    }, 'https://www.youtube.com/youtubei/v1/player?prettyPrint=false');
  }

  String? watchPageFor(Uri uri) {
    final videoId = uri.queryParameters['v'];
    if (uri.scheme != 'https' ||
        !(uri.host == 'youtube.com' || uri.host.endsWith('.youtube.com')) ||
        uri.path != '/watch' ||
        videoId == null ||
        !hasPlaybackProof(videoId)) {
      return null;
    }
    return _watchPage;
  }

  void attachMediaTransport({
    required Future<http.StreamedResponse> Function(http.BaseRequest) send,
    required Future<void> Function() close,
    Stream<List<int>> Function(YoutubeSabrPlayback, int)? sabr,
  }) {
    _mediaSender = send;
    _closeBrowser = close;
    _sabrSender = sabr;
    _touchBrowser();
  }

  StreamManifest? sabrManifest(VideoId videoId) =>
      _sabr?.videoId == videoId &&
          _sabrSender != null &&
          hasPlaybackProof(videoId.value)
      ? _sabr!.manifest
      : null;

  Stream<List<int>>? sabrStream(StreamInfo stream) {
    final playback = _sabr;
    if (stream is! SabrAudioStreamInfo ||
        playback == null ||
        playback.videoId != stream.videoId ||
        _sabrSender == null) {
      return null;
    }
    return _readSabr(playback, stream.tag);
  }

  Stream<List<int>> _readSabr(YoutubeSabrPlayback playback, int tag) async* {
    _touchBrowser();
    await for (final chunk in _sabrSender!(playback, tag)) {
      _touchBrowser();
      yield chunk;
    }
  }

  Future<http.StreamedResponse>? sendMediaRequest(http.BaseRequest request) {
    if (_mediaSender == null ||
        request.url.scheme != 'https' ||
        !request.url.host.endsWith('.googlevideo.com')) {
      return null;
    }
    _touchBrowser();
    return _mediaSender!(request);
  }

  void _touchBrowser() {
    _browserIdle?.cancel();
    _browserIdle = Timer(const Duration(minutes: 2), releaseBrowser);
  }

  void releaseBrowser() {
    _browserIdle?.cancel();
    _browserIdle = null;
    final close = _closeBrowser;
    _closeBrowser = null;
    _mediaSender = null;
    _sabrSender = null;
    _sabr = null;
    _mediaToken = null;
    _proofCreatedAt = null;
    _watchPage = null;
    if (close != null) unawaited(close().catchError((Object _) {}));
  }

  Map<String, String> headersFor(Uri uri, {DateTime? now}) {
    if (!isConnected ||
        uri.scheme != 'https' ||
        !(uri.host == 'youtube.com' || uri.host.endsWith('.youtube.com'))) {
      return {};
    }
    final headers = <String, String>{
      'Cookie': _cookies.entries
          .map((entry) => '${entry.key}=${entry.value}')
          .join('; '),
      'User-Agent': _userAgent!,
      'Origin': 'https://www.youtube.com',
      'X-Origin': 'https://www.youtube.com',
    };
    final sapisid = _cookies['SAPISID'] ?? _cookies['__Secure-3PAPISID'];
    final visitorData = _context?['client']?['visitorData'];
    if (visitorData is String && visitorData.isNotEmpty) {
      headers['X-Goog-Visitor-Id'] = visitorData;
    }
    if (sapisid != null) {
      final seconds = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
      final digest = sha1.convert(
        utf8.encode('$seconds $sapisid https://www.youtube.com'),
      );
      headers['Authorization'] = 'SAPISIDHASH ${seconds}_$digest';
      headers['X-Goog-AuthUser'] = _authUser;
      if (_delegatedSessionId != null) {
        headers['X-Goog-PageId'] = _delegatedSessionId!;
      }
    }
    return headers;
  }

  Uri mediaUrl(Uri uri, String videoId) {
    if (_videoId != videoId ||
        _mediaToken == null ||
        uri.scheme != 'https' ||
        !uri.host.endsWith('.googlevideo.com')) {
      return uri;
    }
    return uri.replace(
      queryParameters: {...uri.queryParameters, 'pot': _mediaToken!},
    );
  }

  Map<String, String> mediaHeaders(Uri uri) {
    if (!isConnected ||
        uri.scheme != 'https' ||
        !uri.host.endsWith('.googlevideo.com')) {
      return {};
    }
    return {
      'User-Agent': _userAgent!,
      'Origin': 'https://www.youtube.com',
      'Referer': 'https://www.youtube.com/',
    };
  }

  void clear() {
    releaseBrowser();
    _cookies.clear();
    _context = null;
    _userAgent = null;
    _mediaToken = null;
    _watchPage = null;
    _videoId = null;
    _proofCreatedAt = null;
    _authUser = '0';
    _delegatedSessionId = null;
    revision++;
    _notify();
  }
}

class YoutubeAccountException implements Exception {
  const YoutubeAccountException(this.message, {this.needsSignIn = false});
  final String message;
  final bool needsSignIn;
}

class YoutubeSessionHttpClient extends http.BaseClient {
  YoutubeSessionHttpClient(this.session, {http.Client? inner})
    : _inner = inner ?? http.Client();

  final YoutubeSession session;
  final http.Client _inner;
  DateTime? _blockedUntil;
  int _sessionRevision = -1;
  String? _playerVideoId;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final watchPage = request.method == 'GET'
        ? session.watchPageFor(request.url)
        : null;
    if (watchPage != null) {
      return http.StreamedResponse(
        Stream.value(utf8.encode(watchPage)),
        200,
        request: request,
        headers: {'content-type': 'text/html; charset=utf-8', 'set-cookie': ''},
      );
    }
    if (request is http.Request &&
        request.method == 'POST' &&
        request.url.path.endsWith('/player')) {
      final body = jsonDecode(request.body);
      if (body is Map) _playerVideoId = body['videoId'] as String?;
    }
    final mediaUrl = session.mediaUrl(request.url, _playerVideoId ?? '');
    if (mediaUrl != request.url && request is http.Request) {
      final previous = request;
      request = http.Request(previous.method, mediaUrl)
        ..bodyBytes = previous.bodyBytes
        ..headers.addAll(previous.headers);
      request.headers.addAll(session.mediaHeaders(mediaUrl));
    }
    final browserResponse = session.sendMediaRequest(request);
    if (browserResponse != null) return browserResponse;
    // Apply these after the extractor's watch-page cookies so the verified
    // session is preserved. Never send account cookies to media or other hosts.
    if (_sessionRevision != session.revision) {
      _blockedUntil = null;
      _sessionRevision = session.revision;
    }
    if (_blockedUntil?.isAfter(DateTime.now()) ?? false) {
      throw RequestLimitExceededException(
        'YouTube asked this connection to wait.',
      );
    }
    for (var redirects = 0; redirects <= 3; redirects++) {
      request.followRedirects = false;
      request.headers.addAll(session.headersFor(request.url));
      final response = await _inner.send(request);
      if (response.statusCode == 429) {
        final seconds =
            int.tryParse(response.headers['retry-after'] ?? '') ?? 60;
        _blockedUntil = DateTime.now().add(
          Duration(seconds: seconds.clamp(1, 3600)),
        );
        return response;
      }
      if (![301, 302, 303, 307, 308].contains(response.statusCode)) {
        return response;
      }
      final location = response.headers['location'];
      if (location == null) return response;
      final next = request.url.resolve(location);
      if (next.scheme != 'https' ||
          !(next.host == 'youtube.com' || next.host.endsWith('.youtube.com'))) {
        _blockedUntil = DateTime.now().add(const Duration(minutes: 1));
        throw RequestLimitExceededException(
          'YouTube requires verification for this connection.',
        );
      }
      await response.stream.drain<void>();
      final previous = request;
      final method =
          response.statusCode == 303 ||
              ((response.statusCode == 301 || response.statusCode == 302) &&
                  previous.method == 'POST')
          ? 'GET'
          : previous.method;
      final redirected = http.Request(method, next)
        ..headers.addAll(previous.headers);
      if (method == previous.method && previous is http.Request) {
        redirected.bodyBytes = previous.bodyBytes;
      }
      request = redirected;
    }
    throw http.ClientException('Too many YouTube redirects.');
  }

  @override
  void close() => _inner.close();
}
