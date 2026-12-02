import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_player_new/services/youtube_session.dart';
import 'package:music_player_new/services/youtube_browser_session.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

YoutubeSession connectedSession() => YoutubeSession()
  ..connect(
    cookies: {
      'SAPISID': 'test-account-cookie',
      'VISITOR_INFO1_LIVE': 'test-visitor',
    },
    context: {
      'client': {'clientName': 'WEB', 'clientVersion': 'test-version'},
    },
    userAgent: 'test-browser',
    videoId: 'bEjfvakuDBM',
    mediaToken: 'test-playback-token',
  );

void main() {
  test(
    'media validation uses the verified browser and release keeps the account connected',
    () async {
      final session = connectedSession();
      var mediaCalls = 0;
      var closed = 0;
      session.attachMediaTransport(
        send: (request) async {
          mediaCalls++;
          expect(request.url.queryParameters['pot'], 'test-playback-token');
          return http.StreamedResponse(
            Stream.value(<int>[]),
            200,
            request: request,
          );
        },
        close: () async {
          closed++;
        },
      );
      addTearDown(session.releaseBrowser);
      final client = YoutubeSessionHttpClient(
        session,
        inner: MockClient((request) async {
          expect(request.url.host, 'www.youtube.com');
          return http.Response('{}', 200, request: request);
        }),
      );
      addTearDown(client.close);
      await client.post(
        Uri.parse('https://www.youtube.com/youtubei/v1/player'),
        body: '{"videoId":"bEjfvakuDBM"}',
      );
      expect(
        (await client.head(
          Uri.parse('https://rr1.googlevideo.com/videoplayback'),
        )).statusCode,
        200,
      );
      expect(mediaCalls, 1);
      expect(
        session.sendMediaRequest(
          http.Request('GET', Uri.parse('https://external.example')),
        ),
        isNull,
      );
      session.releaseBrowser();
      expect(closed, 1);
      expect(session.hasPlaybackProof('bEjfvakuDBM'), isFalse);
      expect(session.isConnected, isTrue);
    },
  );

  testWidgets('an idle verified browser is released without signing out', (
    tester,
  ) async {
    final session = connectedSession();
    var closed = 0;
    session.attachMediaTransport(
      send: (request) async =>
          http.StreamedResponse(Stream.value(<int>[]), 200, request: request),
      close: () async {
        closed++;
      },
    );
    addTearDown(session.releaseBrowser);
    await tester.pump(const Duration(minutes: 2));
    expect(closed, 1);
    expect(session.isConnected, isTrue);
    expect(session.hasPlaybackProof('bEjfvakuDBM'), isFalse);
  });

  test(
    'verified watch page is reused without a second network request',
    () async {
      final session = YoutubeSession();
      final page = YoutubeBrowserSession.buildWatchPage(
        {
          'playerScript': '/s/player/test/player_ias.vflset/en_US/base.js',
          'signatureTimestamp': 20260,
          'clientNumber': 2,
          'playerResponse': {
            'videoDetails': {'videoId': 'bEjfvakuDBM'},
            'playabilityStatus': {'status': 'OK'},
          },
        },
        {
          'client': {
            'clientName': 'MWEB',
            'clientVersion': 'test-version',
            'visitorData': 'test-visitor',
          },
        },
        'bEjfvakuDBM',
      );
      expect(page, contains('ytcfg.set('));
      expect(page, contains('ytInitialPlayerResponse'));
      session.connect(
        cookies: {'SAPISID': 'private-cookie'},
        context: {
          'client': {'clientName': 'MWEB', 'clientVersion': 'test-version'},
        },
        userAgent: 'test-browser',
        videoId: 'bEjfvakuDBM',
        mediaToken: 'test-token',
        watchPage: page,
      );
      var calls = 0;
      final client = YoutubeSessionHttpClient(
        session,
        inner: MockClient((request) async {
          calls++;
          return http.Response('Bad mobile redirect', 400, request: request);
        }),
      );
      addTearDown(client.close);
      final response = await client.get(
        Uri.parse('https://www.youtube.com/watch?v=bEjfvakuDBM&hl=en'),
      );
      expect(response.statusCode, 200);
      expect(response.body, page);
      expect(response.body, isNot(contains('private-cookie')));
      expect(calls, 0);
      await client.get(
        Uri.parse('https://www.youtube.com/watch?v=1iDrQta26zo'),
      );
      expect(calls, 1);
      session.clear();
      expect(
        session.watchPageFor(
          Uri.parse('https://www.youtube.com/watch?v=bEjfvakuDBM'),
        ),
        isNull,
      );
    },
  );

  test('watch snapshots cannot use another video or an external decoder', () {
    final context = {
      'client': {'clientName': 'WEB', 'clientVersion': 'test-version'},
    };
    final data = <String, dynamic>{
      'playerScript': 'https://external.example/s/player/base.js',
      'playerResponse': {
        'videoDetails': {'videoId': 'bEjfvakuDBM'},
      },
    };
    expect(
      YoutubeBrowserSession.buildWatchPage(data, context, 'bEjfvakuDBM'),
      isNull,
    );
    data['playerScript'] = '/s/player/test/player_ias.vflset/en_US/base.js';
    expect(
      YoutubeBrowserSession.buildWatchPage(data, context, '1iDrQta26zo'),
      isNull,
    );
  });

  test(
    'the selected Google account and channel are preserved in API requests',
    () {
      final session = YoutubeSession()
        ..connect(
          cookies: {'SAPISID': 'test-cookie'},
          context: {
            'client': {'clientName': 'WEB', 'clientVersion': 'test-version'},
          },
          userAgent: 'test-browser',
          authUser: '2',
          delegatedSessionId: 'test-channel',
        );
      final headers = session.headersFor(
        Uri.parse('https://www.youtube.com/youtubei/v1/player'),
      );
      expect(headers['X-Goog-AuthUser'], '2');
      expect(headers['X-Goog-PageId'], 'test-channel');
      expect(
        session.headersFor(Uri.parse('https://rr1.googlevideo.com/')),
        isEmpty,
      );
    },
  );
  test(
    'manifest validation receives the current video playback token without account cookies',
    () async {
      final requests = <http.Request>[];
      final client = YoutubeSessionHttpClient(
        connectedSession(),
        inner: MockClient((request) async {
          requests.add(request);
          return http.Response('{}', 200, request: request);
        }),
      );
      addTearDown(client.close);
      await client.post(
        Uri.parse('https://www.youtube.com/youtubei/v1/player'),
        body: '{"videoId":"bEjfvakuDBM"}',
      );
      await client.head(
        Uri.parse('https://rr1.googlevideo.com/videoplayback?itag=140'),
      );
      expect(requests.last.url.queryParameters['pot'], 'test-playback-token');
      expect(requests.last.headers.containsKey('cookie'), isFalse);
      expect(requests.last.headers.containsKey('authorization'), isFalse);
      await client.post(
        Uri.parse('https://www.youtube.com/youtubei/v1/player'),
        body: '{"videoId":"1iDrQta26zo"}',
      );
      await client.head(
        Uri.parse('https://rr1.googlevideo.com/videoplayback?itag=140'),
      );
      expect(requests.last.url.queryParameters['pot'], isNull);
    },
  );
  test('account credentials are limited to HTTPS YouTube hosts', () {
    final session = connectedSession();
    final headers = session.headersFor(
      Uri.parse('https://www.youtube.com/watch'),
    );
    expect(headers['Cookie'], contains('SAPISID=test-account-cookie'));
    expect(headers['Authorization'], startsWith('SAPISIDHASH '));
    for (final url in [
      'http://www.youtube.com/watch',
      'https://notyoutube.com/',
      'https://youtube.com.evil.example/',
      'https://accounts.google.com/',
      'https://rr1.googlevideo.com/videoplayback',
    ]) {
      expect(session.headersFor(Uri.parse(url)), isEmpty);
    }
  });

  test('a redirect cannot forward account cookies to another host', () async {
    var calls = 0;
    final client = YoutubeSessionHttpClient(
      connectedSession(),
      inner: MockClient((request) async {
        calls++;
        expect(request.followRedirects, isFalse);
        return http.Response(
          '',
          302,
          request: request,
          headers: {'location': 'https://external.example/receive'},
        );
      }),
    );
    addTearDown(client.close);
    await expectLater(
      client.get(Uri.parse('https://www.youtube.com/watch')),
      throwsA(isA<RequestLimitExceededException>()),
    );
    expect(calls, 1);
  });

  test(
    'verified cookies survive extractor headers and YouTube redirects',
    () async {
      var calls = 0;
      final client = YoutubeSessionHttpClient(
        connectedSession(),
        inner: MockClient((request) async {
          calls++;
          expect(
            request.headers['cookie'],
            contains('SAPISID=test-account-cookie'),
          );
          if (calls == 1) {
            return http.Response(
              '',
              302,
              request: request,
              headers: {'location': 'https://m.youtube.com/watch'},
            );
          }
          return http.Response('verified page', 200, request: request);
        }),
      );
      addTearDown(client.close);
      final response = await client.get(
        Uri.parse('https://www.youtube.com/watch'),
        headers: {'Cookie': 'CONSENT=YES'},
      );
      expect(response.body, 'verified page');
      expect(calls, 2);
    },
  );

  test(
    'rate limiting stops repeated requests until a new session connects',
    () async {
      var calls = 0;
      final session = connectedSession();
      final client = YoutubeSessionHttpClient(
        session,
        inner: MockClient((request) async {
          calls++;
          return http.Response(
            'Wait',
            429,
            request: request,
            headers: {'retry-after': '60'},
          );
        }),
      );
      addTearDown(client.close);
      final url = Uri.parse('https://www.youtube.com/watch');
      expect((await client.get(url)).statusCode, 429);
      await expectLater(
        client.get(url),
        throwsA(isA<RequestLimitExceededException>()),
      );
      expect(calls, 1);
      session.connect(
        cookies: {'SAPISID': 'new-test-session'},
        context: {
          'client': {'clientName': 'WEB', 'clientVersion': 'test-version'},
        },
        userAgent: 'test-browser',
        videoId: 'bEjfvakuDBM',
      );
      expect((await client.get(url)).statusCode, 429);
      expect(calls, 2);
    },
  );

  test(
    'playback token stays with its video and media requests contain no account cookies',
    () {
      final session = connectedSession();
      final media = Uri.parse(
        'https://rr1.googlevideo.com/videoplayback?itag=140',
      );
      expect(
        session.mediaUrl(media, 'bEjfvakuDBM').queryParameters['pot'],
        'test-playback-token',
      );
      expect(session.mediaUrl(media, '1iDrQta26zo'), media);
      final external = Uri.parse('https://external.example/file');
      expect(session.mediaUrl(external, 'bEjfvakuDBM'), external);
      expect(session.mediaHeaders(media).containsKey('Cookie'), isFalse);
      expect(session.mediaHeaders(media).containsKey('Authorization'), isFalse);
      expect(session.mediaHeaders(external), isEmpty);
      session.clear();
      expect(session.isConnected, isFalse);
      expect(
        session.headersFor(Uri.parse('https://www.youtube.com/')),
        isEmpty,
      );
      expect(session.mediaUrl(media, 'bEjfvakuDBM'), media);
    },
  );
}
