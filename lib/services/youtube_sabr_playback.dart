import 'package:http_parser/http_parser.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

class SabrAudioStreamInfo extends AudioOnlyStreamInfo {
  SabrAudioStreamInfo(VideoId videoId, Map<String, dynamic> format, Uri url)
    : super(
        videoId,
        number(format['itag']),
        url,
        StreamContainer.parse(
          MediaType.parse(format['mimeType'] as String).subtype,
        ),
        FileSize(
          number(format['contentLength']) > 0
              ? number(format['contentLength'])
              : number(format['bitrate']) *
                    number(format['approxDurationMs']) ~/
                    8000,
        ),
        Bitrate(number(format['bitrate'])),
        MediaType.parse(format['mimeType'] as String).parameters['codecs'] ??
            '',
        format['audioQuality']?.toString() ?? '',
        [],
        MediaType.parse(format['mimeType'] as String),
        null,
      );

  static int number(Object? value) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? 0;
}

class YoutubeSabrPlayback {
  YoutubeSabrPlayback._(this.videoId, this.config, this.manifest);
  final VideoId videoId;
  final Map<String, dynamic> config;
  final StreamManifest manifest;

  static YoutubeSabrPlayback? fromBrowser(
    Map<String, dynamic> data,
    Map<String, dynamic> context,
    String videoId,
    String token,
  ) {
    final response = data['playerResponse'];
    final client = context['client'];
    if (response is! Map ||
        client is! Map ||
        response['videoDetails'] is! Map ||
        response['videoDetails']['videoId'] != videoId) {
      return null;
    }
    final streaming = response['streamingData'];
    if (streaming is! Map || streaming['adaptiveFormats'] is! List) return null;
    final rawUrl = data['sabrUrl'] ?? streaming['serverAbrStreamingUrl'];
    if (rawUrl is! String) return null;
    final uri = Uri.tryParse(rawUrl);
    if (uri == null ||
        uri.scheme != 'https' ||
        !uri.host.endsWith('.googlevideo.com') ||
        uri.path != '/videoplayback') {
      return null;
    }
    final playerConfig = response['playerConfig'];
    final common = playerConfig is Map
        ? playerConfig['mediaCommonConfig']
        : null;
    final requestConfig = common is Map
        ? common['mediaUstreamerRequestConfig']
        : null;
    final opaque = requestConfig is Map
        ? requestConfig['videoPlaybackUstreamerConfig']
        : null;
    if (opaque is! String && data['sabrContextReady'] != true) return null;
    final formats = <Map<String, dynamic>>[];
    for (final raw in streaming['adaptiveFormats'] as List) {
      if (raw is! Map ||
          raw['mimeType'] is! String ||
          SabrAudioStreamInfo.number(raw['itag']) <= 0) {
        continue;
      }
      final format = <String, dynamic>{
        for (final key in [
          'itag',
          'lastModified',
          'xtags',
          'width',
          'height',
          'bitrate',
          'averageBitrate',
          'mimeType',
          'audioQuality',
          'qualityLabel',
          'isDrc',
        ])
          if (raw[key] != null) key: raw[key],
        'approxDurationMs': SabrAudioStreamInfo.number(raw['approxDurationMs']),
        'contentLength': SabrAudioStreamInfo.number(raw['contentLength']),
        if (raw['audioTrack'] is Map) 'audioTrackId': raw['audioTrack']['id'],
        'audioIsDefault':
            raw['audioTrack'] is! Map ||
            raw['audioTrack']['audioIsDefault'] == true,
      };
      formats.add(format);
    }
    var audio = formats
        .where((format) => (format['mimeType'] as String).startsWith('audio/'))
        .toList();
    final defaultAudio = audio
        .where((format) => format['audioIsDefault'] == true)
        .toList();
    if (defaultAudio.isNotEmpty) audio = defaultAudio;
    final streams = <SabrAudioStreamInfo>[];
    final seen = <int>{};
    for (final format in audio) {
      try {
        final stream = SabrAudioStreamInfo(VideoId(videoId), format, uri);
        if (stream.size.totalBytes > 0 && seen.add(stream.tag)) {
          streams.add(stream);
        }
      } on FormatException {
        continue;
      }
    }
    if (streams.isEmpty) return null;
    final config = <String, dynamic>{
      'videoId': videoId,
      'serverAbrStreamingUrl': uri.toString(),
      'poToken': token,
      'videoPlaybackUstreamerConfig': opaque is String ? opaque : '',
      'durationMs':
          SabrAudioStreamInfo.number(
            response['videoDetails']['lengthSeconds'],
          ) *
          1000,
      'formats': formats
          .where(
            (format) =>
                (format['mimeType'] as String).startsWith('video/') ||
                audio.contains(format),
          )
          .toList(),
      'clientInfo': {
        'clientName': SabrAudioStreamInfo.number(data['clientNumber']),
        'clientVersion': client['clientVersion'],
        for (final key in [
          'deviceMake',
          'deviceModel',
          'osName',
          'osVersion',
          'timeZone',
        ])
          if (client[key] is String) key: client[key],
      },
    };
    return YoutubeSabrPlayback._(
      VideoId(videoId),
      config,
      StreamManifest(streams),
    );
  }
}
