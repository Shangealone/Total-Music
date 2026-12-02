import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audiotags/audiotags.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'youtube_session.dart';

class YoutubeDownloadService {
  YoutubeDownloadService(
    this._streams, {
    http.Client? mediaClient,
    this.session,
    this.prepareVideo,
  }) : _mediaClient = mediaClient ?? http.Client();

  final StreamClient _streams;
  final http.Client _mediaClient;
  final YoutubeSession? session;
  final Future<void> Function(VideoId)? prepareVideo;
  Future<void> _manifestQueue = Future.value();

  Future<StreamManifest> getManifest(VideoId videoId) {
    final result = _manifestQueue.then((_) => _fetchManifest(videoId));
    _manifestQueue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<StreamManifest> _fetchManifest(VideoId videoId) async {
    await prepareVideo?.call(videoId);
    final sabr = session?.sabrManifest(videoId);
    if (sabr != null) return sabr;
    // Anonymous Android extraction avoids the blocked watch page. A connected
    // browser session uses web streams and the JavaScript decoder instead.
    final manifest = await _streams
        .getManifest(
          videoId,
          ytClients: session?.isConnected == true
              ? [session!.client!, YoutubeApiClient.safari]
              : [YoutubeApiClient.androidSdkless],
          requireWatchPage: session?.isConnected ?? false,
        )
        .timeout(Duration(seconds: session?.isConnected == true ? 60 : 30));
    if (manifest.audioOnly.isEmpty && manifest.muxed.isEmpty) {
      throw VideoUnavailableException(
        'This video has no downloadable audio or combined video stream.',
      );
    }
    return manifest;
  }

  Stream<List<int>> getStream(StreamInfo stream) async* {
    if (prepareVideo != null) await prepareVideo!(stream.videoId);
    try {
      yield* _getPreparedStream(stream);
    } finally {
      session?.releaseBrowser();
    }
  }

  Stream<List<int>> _getPreparedStream(StreamInfo stream) async* {
    final sabr = session?.sabrStream(stream);
    if (sabr != null) {
      yield* sabr;
      return;
    }
    if (stream.fragments.isNotEmpty ||
        stream is HlsAudioStreamInfo ||
        stream is HlsMuxedStreamInfo ||
        stream is HlsVideoStreamInfo) {
      yield* _streams.get(stream);
      return;
    }

    final size = stream.size.totalBytes;
    if (size <= 0) throw const HttpException('The download has no file size.');
    var offset = 0;
    while (offset < size) {
      final start = offset;
      final end = math.min(start + 1024 * 1024 - 1, size - 1);
      final mediaUrl =
          session?.mediaUrl(stream.url, stream.videoId.value) ?? stream.url;
      final request = http.Request('GET', mediaUrl)
        ..headers['Range'] = 'bytes=$start-$end'
        ..headers.addAll(session?.mediaHeaders(mediaUrl) ?? {});
      final response =
          await (session?.sendMediaRequest(request) ??
                  _mediaClient.send(request))
              .timeout(const Duration(seconds: 15));
      if (response.statusCode == 429) {
        throw RequestLimitExceededException.httpRequest(response);
      }
      if (response.statusCode != 206 &&
          !(response.statusCode == 200 && start == 0)) {
        throw FatalFailureException.httpRequest(response);
      }

      var expectedBytes = size;
      if (response.statusCode == 206) {
        final range = RegExp(
          r'^bytes (\d+)-(\d+)/(\d+|\*)$',
        ).firstMatch(response.headers['content-range'] ?? '');
        if (range == null ||
            int.parse(range.group(1)!) != start ||
            int.parse(range.group(2)!) > end ||
            int.parse(range.group(2)!) < start ||
            (range.group(3) != '*' && int.parse(range.group(3)!) != size)) {
          throw const HttpException(
            'YouTube returned an invalid download range.',
          );
        }
        expectedBytes = int.parse(range.group(2)!) - start + 1;
      }

      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 15),
      )) {
        if (offset - start + chunk.length > expectedBytes) {
          throw const HttpException(
            'YouTube returned unexpected download bytes.',
          );
        }
        offset += chunk.length;
        yield chunk;
      }
      if (offset - start != expectedBytes) {
        throw const HttpException(
          'The download ended before all bytes arrived.',
        );
      }
    }
  }

  Future<Uint8List?> fetchThumbnailBytes(Video video) async {
    final candidates = <String>{
      video.thumbnails.highResUrl,
      video.thumbnails.maxResUrl,
      video.thumbnails.standardResUrl,
      video.thumbnails.mediumResUrl,
      video.thumbnails.lowResUrl,
    }.where((url) => url.trim().isNotEmpty);

    for (final url in candidates) {
      try {
        final response = await _mediaClient
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 20));
        if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
          return response.bodyBytes;
        }
      } catch (_) {
        // Try the next resolution candidate if this URL fails.
      }
    }
    return null;
  }

  Future<void> embedMetadataAndThumbnail(
    Video video,
    String outputFilePath, {
    Directory? tempDir,
    Future<void> Function(String path, Tag tag)? tagWriter,
  }) async {
    final lowerPath = outputFilePath.toLowerCase();
    if (!lowerPath.endsWith('.m4a') &&
        !lowerPath.endsWith('.mp4') &&
        !lowerPath.endsWith('.mp3')) {
      return;
    }

    File? tempThumbFile;
    try {
      final pictures = <Picture>[];
      try {
        final thumbnailBytes = await fetchThumbnailBytes(video);
        if (thumbnailBytes != null && thumbnailBytes.isNotEmpty) {
          final cacheDir = tempDir ?? await getTemporaryDirectory();
          tempThumbFile = File(
            '${cacheDir.path}/yt_thumb_${DateTime.now().microsecondsSinceEpoch}.jpg',
          );
          await tempThumbFile.writeAsBytes(thumbnailBytes, flush: true);
          final savedBytes = await tempThumbFile.readAsBytes();
          if (savedBytes.isNotEmpty) {
            pictures.add(
              Picture(
                bytes: savedBytes,
                mimeType: MimeType.jpeg,
                pictureType: PictureType.coverFront,
              ),
            );
          }
        }
      } catch (_) {
        // Proceed with text tags only when thumbnail download or temp file fails.
      }

      final write = tagWriter ?? AudioTags.write;
      final tag = Tag(
        title: video.title,
        trackArtist: video.author,
        album: video.title,
        albumArtist: video.author,
        pictures: pictures,
      );
      try {
        await write(outputFilePath, tag);
      } catch (_) {
        if (pictures.isNotEmpty) {
          await write(
            outputFilePath,
            Tag(
              title: video.title,
              trackArtist: video.author,
              album: video.title,
              albumArtist: video.author,
              pictures: const [],
            ),
          );
        } else {
          rethrow;
        }
      }
    } finally {
      if (tempThumbFile != null) {
        try {
          if (await tempThumbFile.exists()) {
            await tempThumbFile.delete();
          }
        } catch (_) {}
      }
    }
  }

  void close() {
    _mediaClient.close();
    session?.releaseBrowser();
  }
}

String getYoutubeErrorMessage(Object error) {
  if (error is YoutubeAccountException) return error.message;
  final message = error.toString().toLowerCase();
  if (message.contains('confirm') && message.contains('bot')) {
    return 'YouTube is asking for verification. Check your YouTube account in Settings.';
  }
  if (error is TimeoutException || message.contains('timed out')) {
    return 'YouTube took too long to respond. Please try again.';
  }
  if (error is SocketException || message.contains('network')) {
    return 'Please check your internet connection and try again.';
  }
  if (error is RequestLimitExceededException ||
      message.contains('rate limit')) {
    return 'YouTube is limiting this connection. Please wait and try again later.';
  }
  if (error is VideoRequiresPurchaseException ||
      message.contains('sign in') ||
      message.contains('age-restricted') ||
      message.contains('age restricted')) {
    return 'This video requires a YouTube account or purchase and cannot be '
        'downloaded here.';
  }
  if (error is FatalFailureException && error.statusCode == 400) {
    return 'YouTube could not provide download options for this video. Please try again.';
  }
  if (error is FatalFailureException || message.contains('403')) {
    return 'YouTube blocked access to this video’s download. Try another track or try again later.';
  }
  if (error is VideoUnplayableException ||
      error is VideoUnavailableException ||
      error is VideoRequiresPurchaseException) {
    return 'This track is currently unavailable to download.';
  }
  if (error is FileSystemException) {
    return 'Could not save the download. Check storage permission and free space.';
  }
  return 'Something went wrong while downloading. Please try again later.';
}
