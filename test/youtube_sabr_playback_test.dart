import 'package:flutter_test/flutter_test.dart';
import 'package:music_player_new/services/youtube_sabr_playback.dart';
import 'package:music_player_new/services/youtube_session.dart';
import 'package:music_player_new/services/youtube_download_service.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

const id = 'bEjfvakuDBM';
Map<String, dynamic> fixture() => {
  'clientNumber': 2,
  'sabrContextReady': true,
  'sabrUrl': 'https://rr1.googlevideo.com/videoplayback?ump=1',
  'playerResponse': {
    'videoDetails': {'videoId': id, 'lengthSeconds': '4'},
    'streamingData': {
      'adaptiveFormats': [
        {
          'itag': 140,
          'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
          'bitrate': 128000,
          'approxDurationMs': '4000',
          'contentLength': '64000',
          'audioQuality': 'AUDIO_QUALITY_MEDIUM',
        },
        {
          'itag': 134,
          'mimeType': 'video/mp4; codecs="avc1"',
          'height': 360,
          'bitrate': 128000,
          'approxDurationMs': '4000',
        },
      ],
    },
  },
};
const context = {
  'client': {'clientName': 'MWEB', 'clientVersion': 'test'},
};

class UnusedStreams implements StreamClient {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Legacy extraction must not run.');
}

void main() {
  test(
    'native metadata supplies audio options and all formats needed by SABR',
    () {
      final playback = YoutubeSabrPlayback.fromBrowser(
        fixture(),
        context,
        id,
        'test-proof',
      )!;
      final audio = playback.manifest.audioOnly.single;
      expect(audio, isA<SabrAudioStreamInfo>());
      expect(audio.tag, 140);
      expect(audio.container, StreamContainer.mp4);
      expect(audio.size.totalBytes, 64000);
      expect(audio.audioCodec, 'mp4a.40.2');
      expect(playback.config['durationMs'], 4000);
      expect((playback.config['formats'] as List).length, 2);
    },
  );
  test(
    'rejects wrong videos, unrelated origins and missing playback context',
    () {
      expect(
        YoutubeSabrPlayback.fromBrowser(
          fixture(),
          context,
          '1iDrQta26zo',
          'test',
        ),
        isNull,
      );
      expect(
        YoutubeSabrPlayback.fromBrowser(
          fixture()
            ..['sabrUrl'] =
                'https://googlevideo.com.attacker.test/videoplayback',
          context,
          id,
          'test',
        ),
        isNull,
      );
      expect(
        YoutubeSabrPlayback.fromBrowser(
          fixture()..['sabrContextReady'] = false,
          context,
          id,
          'test',
        ),
        isNull,
      );
    },
  );
  test(
    'filters translated audio tracks and estimates size when unavailable',
    () {
      final data = fixture();
      final formats =
          data['playerResponse']['streamingData']['adaptiveFormats'] as List;
      formats[0]['audioTrack'] = {'id': 'en', 'audioIsDefault': true};
      formats[0].remove('contentLength');
      formats.add({
        ...Map<String, Object>.from(formats[0] as Map),
        'itag': 141,
        'audioTrack': {'id': 'fr', 'audioIsDefault': false},
      });
      final playback = YoutubeSabrPlayback.fromBrowser(
        data,
        context,
        id,
        'test',
      )!;
      expect(playback.manifest.audioOnly.single.tag, 140);
      expect(playback.manifest.audioOnly.single.size.totalBytes, 64000);
    },
  );
  test(
    'download service uses native SABR and releases it without disconnecting account',
    () async {
      final playback = YoutubeSabrPlayback.fromBrowser(
        fixture(),
        context,
        id,
        'test',
      )!;
      final session = YoutubeSession()
        ..connect(
          cookies: {'SAPISID': 'test'},
          context: context,
          userAgent: 'test',
          videoId: id,
          mediaToken: 'test',
          sabrPlayback: playback,
        );
      var closed = false;
      session.attachMediaTransport(
        send: (_) async => throw StateError('HTTP must not run.'),
        close: () async {
          closed = true;
        },
        sabr: (selected, tag) async* {
          expect(tag, 140);
          yield [0, 1, 255];
          yield [2, 3];
        },
      );
      final service = YoutubeDownloadService(UnusedStreams(), session: session);
      addTearDown(service.close);
      final manifest = await service.getManifest(VideoId(id));
      expect(session.sabrManifest(VideoId('1iDrQta26zo')), isNull);
      expect(
        (await service.getStream(manifest.audioOnly.single).toList()).expand(
          (chunk) => chunk,
        ),
        [0, 1, 255, 2, 3],
      );
      expect(closed, true);
      expect(session.sabrManifest(VideoId(id)), isNull);
      expect(session.isConnected, true);
    },
  );
}
