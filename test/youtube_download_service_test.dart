import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audiotags/audiotags.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_player_new/services/youtube_download_service.dart';
import 'package:music_player_new/services/youtube_session.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

class FakeAudioStream implements AudioOnlyStreamInfo {
  FakeAudioStream([this.byteCount = 1024]);
  final int byteCount;
  @override
  final fragments = <Never>[];
  @override
  final container = StreamContainer.mp4;
  @override
  final url = Uri.parse('https://media.example/audio?c=ANDROID');
  @override
  FileSize get size => FileSize(byteCount);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeStreams implements StreamClient {
  Future<StreamManifest> Function() response = () async =>
      StreamManifest([FakeAudioStream()]);

  @override
  Future<StreamManifest> getManifest(
    dynamic videoId, {
    bool fullManifest = false,
    List<YoutubeApiClient>? ytClients,
    bool requireWatchPage = true,
  }) {
    if (requireWatchPage) {
      throw RequestLimitExceededException('The watch page is rate-limited.');
    }
    return response();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class BrowserAudioStream extends FakeAudioStream {
  BrowserAudioStream() : super(3);
  @override
  Uri get url => Uri.parse('https://rr1.googlevideo.com/videoplayback');
  @override
  VideoId get videoId => VideoId('bEjfvakuDBM');
}

void main() {
  final videoId = VideoId('bEjfvakuDBM');

  test(
    'a completed browser transfer releases the browser and preserves exact audio bytes',
    () async {
      final session = YoutubeSession()
        ..connect(
          cookies: {'SAPISID': 'private-test-cookie'},
          context: {
            'client': {'clientName': 'WEB', 'clientVersion': 'test-version'},
          },
          userAgent: 'test-browser',
          videoId: videoId.value,
          mediaToken: 'test-proof',
        );
      var closed = false;
      session.attachMediaTransport(
        send: (request) async {
          expect(request.url.queryParameters['pot'], 'test-proof');
          expect(request.headers.containsKey('cookie'), isFalse);
          return http.StreamedResponse(
            Stream.value([1, 2, 3]),
            206,
            request: request,
            headers: {'content-range': 'bytes 0-2/3'},
          );
        },
        close: () async {
          closed = true;
        },
      );
      final service = YoutubeDownloadService(
        FakeStreams(),
        session: session,
        mediaClient: MockClient(
          (_) async => throw StateError('The direct HTTP client must not run.'),
        ),
      );
      addTearDown(service.close);
      final chunks = await service.getStream(BrowserAudioStream()).toList();
      expect(chunks.expand((bytes) => bytes), [1, 2, 3]);
      expect(closed, isTrue);
      expect(session.isConnected, isTrue);
      expect(session.hasPlaybackProof(videoId.value), isFalse);
    },
  );

  test(
    'failed account preparation stops extraction before requesting streams',
    () async {
      var manifestCalls = 0;
      final streams = FakeStreams()
        ..response = () async {
          manifestCalls++;
          return StreamManifest([FakeAudioStream()]);
        };
      final service = YoutubeDownloadService(
        streams,
        prepareVideo: (_) async {
          throw const YoutubeAccountException(
            'Reconnect your account.',
            needsSignIn: true,
          );
        },
      );
      addTearDown(service.close);
      await expectLater(
        service.getManifest(videoId),
        throwsA(isA<YoutubeAccountException>()),
      );
      expect(manifestCalls, 0);
    },
  );

  test(
    'returns download options even when the extra watch page is rate-limited',
    () async {
      final requests = <http.Request>[];
      final yt = YoutubeExplode(
        httpClient: YoutubeHttpClient(
          MockClient((request) async {
            requests.add(request);
            if (request.url.path == '/watch') {
              return http.Response('Too many requests', 429, request: request);
            }
            if (request.url.path == '/youtubei/v1/player') {
              return http.Response(
                jsonEncode({
                  'playabilityStatus': {'status': 'OK'},
                  'streamingData': {
                    'adaptiveFormats': [
                      {
                        'itag': 140,
                        'url': 'https://media.example/audio?c=ANDROID',
                        'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                        'bitrate': 128000,
                        'contentLength': '1024',
                        'audioQuality': 'AUDIO_QUALITY_MEDIUM',
                      },
                    ],
                  },
                }),
                200,
                request: request,
              );
            }
            if (request.method == 'HEAD') {
              return http.Response(
                '',
                200,
                headers: {'content-length': '1024'},
                request: request,
              );
            }
            return http.Response('Unexpected request', 404, request: request);
          }),
        ),
      );
      addTearDown(yt.close);
      final manifest = await YoutubeDownloadService(
        yt.videos.streamsClient,
      ).getManifest(videoId);
      expect(manifest.audioOnly, hasLength(1));
      expect(
        requests.where((request) => request.url.path == '/watch'),
        isEmpty,
      );
      final playerCalls = requests
          .where((request) => request.method == 'POST')
          .toList();
      expect(playerCalls, hasLength(1));
      final payload = jsonDecode(playerCalls.single.body);
      expect(payload['context']['client']['clientName'], 'ANDROID');
      expect(
        payload['context']['client'].containsKey('androidSdkVersion'),
        isFalse,
      );
    },
  );

  test('rejects manifests with no downloadable audio or muxed video', () async {
    final streams = FakeStreams()..response = () async => StreamManifest([]);
    await expectLater(
      YoutubeDownloadService(streams).getManifest(videoId),
      throwsA(isA<VideoUnavailableException>()),
    );
  });

  test(
    'preserves verification errors so the user sees the actual restriction',
    () async {
      final error = VideoUnplayableException.unplayable(
        videoId,
        reason: 'Sign in to confirm you’re not a bot',
      );
      final streams = FakeStreams()..response = () async => throw error;
      await expectLater(
        YoutubeDownloadService(streams).getManifest(videoId),
        throwsA(same(error)),
      );
      expect(
        getYoutubeErrorMessage(error),
        contains('YouTube account in Settings'),
      );
    },
  );

  testWidgets('a stalled manifest request stops after 30 seconds', (
    tester,
  ) async {
    final stalled = Completer<StreamManifest>();
    final streams = FakeStreams()..response = () => stalled.future;
    final result = expectLater(
      YoutubeDownloadService(streams).getManifest(videoId),
      throwsA(isA<TimeoutException>()),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 30));
    await result;
  });

  test('network, timeout and storage failures have useful messages', () {
    expect(
      getYoutubeErrorMessage(const SocketException('offline')),
      contains('internet connection'),
    );
    expect(
      getYoutubeErrorMessage(TimeoutException('no data')),
      contains('too long'),
    );
    expect(
      getYoutubeErrorMessage(const FileSystemException('disk full')),
      contains('free space'),
    );
  });

  test(
    'downloads a complete file in bounded ranges without losing bytes',
    () async {
      final bytes = Uint8List.fromList(
        List.generate(2 * 1024 * 1024 + 17, (index) => index % 251),
      );
      final ranges = <String>[];
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        final range = request.headers['range']!;
        ranges.add(range);
        final parts = range.substring(6).split('-').map(int.parse).toList();
        expect(parts[1] - parts[0] + 1, lessThanOrEqualTo(1024 * 1024));
        return http.Response.bytes(
          bytes.sublist(parts[0], parts[1] + 1),
          206,
          request: request,
          headers: {
            'content-range': 'bytes ${parts[0]}-${parts[1]}/${bytes.length}',
          },
        );
      });
      final service = YoutubeDownloadService(
        FakeStreams(),
        mediaClient: client,
      );
      addTearDown(service.close);
      final chunks = await service
          .getStream(FakeAudioStream(bytes.length))
          .toList();
      expect(chunks.expand((chunk) => chunk), orderedEquals(bytes));
      expect(ranges, [
        'bytes=0-1048575',
        'bytes=1048576-2097151',
        'bytes=2097152-2097168',
      ]);
    },
  );

  test(
    'accepts a complete response when a server ignores the first Range',
    () async {
      var calls = 0;
      final service = YoutubeDownloadService(
        FakeStreams(),
        mediaClient: MockClient((request) async {
          calls++;
          return http.Response.bytes([1, 2, 3], 200, request: request);
        }),
      );
      addTearDown(service.close);
      final chunks = await service.getStream(FakeAudioStream(3)).toList();
      expect(chunks.expand((chunk) => chunk), [1, 2, 3]);
      expect(calls, 1);
    },
  );

  test(
    'a truncated response fails instead of marking a partial file complete',
    () async {
      final service = YoutubeDownloadService(
        FakeStreams(),
        mediaClient: MockClient((request) async {
          return http.Response.bytes(
            [1, 2],
            206,
            request: request,
            headers: {'content-range': 'bytes 0-2/3'},
          );
        }),
      );
      addTearDown(service.close);
      await expectLater(
        service.getStream(FakeAudioStream(3)).toList(),
        throwsA(isA<HttpException>()),
      );
    },
  );

  test('rejects a response for the wrong byte offset', () async {
    final service = YoutubeDownloadService(
      FakeStreams(),
      mediaClient: MockClient((request) async {
        return http.Response.bytes(
          [2, 3],
          206,
          request: request,
          headers: {'content-range': 'bytes 1-2/3'},
        );
      }),
    );
    addTearDown(service.close);
    await expectLater(
      service.getStream(FakeAudioStream(3)).toList(),
      throwsA(isA<HttpException>()),
    );
  });

  for (final status in [403, 429]) {
    test(
      'HTTP $status stops the transfer without a watch-page retry loop',
      () async {
        var calls = 0;
        final service = YoutubeDownloadService(
          FakeStreams(),
          mediaClient: MockClient((request) async {
            calls++;
            return http.Response('Rejected', status, request: request);
          }),
        );
        addTearDown(service.close);
        await expectLater(
          service.getStream(FakeAudioStream()).toList(),
          throwsA(
            status == 429
                ? isA<RequestLimitExceededException>()
                : isA<FatalFailureException>(),
          ),
        );
        expect(calls, 1);
      },
    );
  }

  test(
    'embedMetadataAndThumbnail writes a temp jpg, embeds coverFront artwork, and cleans up the temp file',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('yt_thumb_test_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final video = Video(
        videoId,
        'Test Song',
        'Test Artist',
        ChannelId('UC_x5XG1OV2P6uZZ5FSM9Ttw'),
        null,
        null,
        null,
        'Description',
        const Duration(minutes: 3),
        ThumbnailSet(videoId.value),
        null,
        const Engagement(100, null, null),
        false,
      );
      final expectedBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);
      final service = YoutubeDownloadService(
        FakeStreams(),
        mediaClient: MockClient((request) async {
          return http.Response.bytes(expectedBytes, 200, request: request);
        }),
      );
      addTearDown(service.close);

      Tag? writtenTag;
      var tempJpgExistedDuringWrite = false;
      await service.embedMetadataAndThumbnail(
        video,
        '${tempDir.path}/Test Song.m4a',
        tempDir: tempDir,
        tagWriter: (path, tag) async {
          writtenTag = tag;
          final tempFiles = tempDir
              .listSync()
              .whereType<File>()
              .where((file) => file.path.endsWith('.jpg'))
              .toList();
          tempJpgExistedDuringWrite = tempFiles.isNotEmpty;
        },
      );

      expect(tempJpgExistedDuringWrite, isTrue);
      expect(writtenTag, isNotNull);
      expect(writtenTag!.title, 'Test Song');
      expect(writtenTag!.trackArtist, 'Test Artist');
      expect(writtenTag!.album, 'Test Song');
      expect(writtenTag!.pictures, hasLength(1));
      expect(writtenTag!.pictures.single.pictureType, PictureType.coverFront);
      expect(writtenTag!.pictures.single.bytes, expectedBytes);
      expect(
        tempDir.listSync().where((file) => file.path.endsWith('.jpg')),
        isEmpty,
      );
    },
  );

  test(
    'embedMetadataAndThumbnail falls back to text tags when thumbnail download fails',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('yt_thumb_fail_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final video = Video(
        videoId,
        'Fallback Song',
        'Fallback Artist',
        ChannelId('UC_x5XG1OV2P6uZZ5FSM9Ttw'),
        null,
        null,
        null,
        'Description',
        const Duration(minutes: 3),
        ThumbnailSet(videoId.value),
        null,
        const Engagement(100, null, null),
        false,
      );
      final service = YoutubeDownloadService(
        FakeStreams(),
        mediaClient: MockClient((request) async {
          return http.Response('Not Found', 404, request: request);
        }),
      );
      addTearDown(service.close);

      Tag? writtenTag;
      await service.embedMetadataAndThumbnail(
        video,
        '${tempDir.path}/Fallback Song.mp4',
        tempDir: tempDir,
        tagWriter: (path, tag) async {
          writtenTag = tag;
        },
      );

      expect(writtenTag, isNotNull);
      expect(writtenTag!.title, 'Fallback Song');
      expect(writtenTag!.trackArtist, 'Fallback Artist');
      expect(writtenTag!.album, 'Fallback Song');
      expect(writtenTag!.pictures, isEmpty);
    },
  );
}
