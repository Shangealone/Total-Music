import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:audiotags/audiotags.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../theme/app_theme.dart';
import '../utils/responsive.dart';
import '../services/audio_manager.dart';
import '../services/music_library.dart';
import '../services/song_artwork_cache.dart';
import '../services/youtube_download_service.dart';
import '../services/youtube_session.dart';
import '../services/youtube_web_solver.dart';
import '../services/youtube_account.dart';
import '../services/youtube_search_service.dart';
import '../widgets/cached_artwork.dart';
import 'settings_screen.dart';

enum DownloadStatus { downloading, converting, completed, error }

class DownloadTask {
  final String title;
  final String? artist;
  String? filePath;
  double downloadPercentage;
  double downloadedMB;
  double totalMB;
  DownloadStatus status;
  String? errorMessage;

  DownloadTask({
    required this.title,
    this.artist,
    this.filePath,
    this.downloadPercentage = 0.0,
    this.downloadedMB = 0.0,
    this.totalMB = 0.0,
    this.status = DownloadStatus.downloading,
    this.errorMessage,
  });
}

class DownloadProgressNotifier extends ValueNotifier<DownloadTask?> {
  DownloadProgressNotifier(super.value);
  void notify() => notifyListeners();
}

String getFriendlyErrorMessage(Object error) {
  return getYoutubeErrorMessage(error);
}

void showErrorBanner(
  BuildContext context,
  Object error, {
  VoidCallback? onVerify,
  String? message,
}) {
  final displayMessage = message ?? getFriendlyErrorMessage(error);

  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      action: onVerify == null
          ? null
          : SnackBarAction(label: 'Verify', onPressed: onVerify),
      content: Row(
        children: [
          const Icon(Icons.error_outline, color: Colors.white),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              displayMessage,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, color: Colors.white, size: 20),
            onPressed: () {
              ScaffoldMessenger.of(context).hideCurrentSnackBar();
            },
          ),
        ],
      ),
      backgroundColor: Colors.redAccent.shade700,
      duration: const Duration(seconds: 10),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
  );
}

class YoutubeDownloadScreen extends StatefulWidget {
  final VoidCallback? onDownloadComplete;
  final YoutubeSearchService? searchService;

  const YoutubeDownloadScreen({
    super.key,
    this.onDownloadComplete,
    this.searchService,
  });

  @override
  State<YoutubeDownloadScreen> createState() => _YoutubeDownloadScreenState();
}

class _YoutubeDownloadScreenState extends State<YoutubeDownloadScreen>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  final TextEditingController _searchController = TextEditingController();
  final _youtubeSession = YoutubeSession.shared;
  late final _searchService = widget.searchService ?? YoutubeSearchService();
  late final YoutubeExplode _yt = YoutubeExplode(
    httpClient: YoutubeHttpClient(YoutubeSessionHttpClient(_youtubeSession)),
    jsSolver: YoutubeWebSolver(),
  );
  late final _downloadService = YoutubeDownloadService(
    _yt.videos.streamsClient,
    session: _youtubeSession,
    prepareVideo: YoutubeAccount.instance.prepareVideo,
  );

  // State Management
  List<Video> _searchResults = [];
  bool _isSearching = false;
  int _searchRequest = 0;
  int _currentTab = 0; // 0: Search, 1: Downloads

  // Download State
  final DownloadProgressNotifier _progressNotifier = DownloadProgressNotifier(
    null,
  );
  DownloadTask? get _currentTask => _progressNotifier.value;
  set _currentTask(DownloadTask? val) {
    _progressNotifier.value = val;
    _progressNotifier.notify();
  }

  final List<DownloadTask> _tasks = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadExistingDownloads();
    });
  }

  Future<void> _loadExistingDownloads() async {
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final dirPaths = [
        '/storage/emulated/0/Download/Total Music',
        '${appDir.path}/downloads',
        '/storage/emulated/0/Download',
      ];
      final scannedTasks = await compute(_scanDownloadsInIsolate, dirPaths);
      if (!mounted) return;
      final knownPaths = _tasks.map((task) => task.filePath).toSet();
      for (var task in scannedTasks) {
        if (task.filePath != null) {
          SongArtworkCache.registerPath(task.filePath!);
        }
        if (knownPaths.add(task.filePath)) {
          _tasks.add(task);
        }
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _performSearch() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;
    final request = ++_searchRequest;

    FocusScope.of(context).unfocus();
    setState(() {
      _isSearching = true;
      _searchResults = [];
    });

    try {
      final results = await _searchService.search(query);
      if (mounted && request == _searchRequest) {
        setState(() {
          _searchResults = results.take(15).toList();
          _isSearching = false;
        });
      }
    } catch (e) {
      debugPrint('YouTube search error: ${e.runtimeType}');
      if (mounted && request == _searchRequest) {
        setState(() {
          _isSearching = false;
        });
        showErrorBanner(context, e, message: getYoutubeSearchErrorMessage(e));
      }
    }
  }

  String _formatDuration(Duration? duration) {
    if (duration == null) return "0:00";
    final minutes = duration.inMinutes;
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return "$minutes:$seconds";
  }

  Future<StreamManifest> _loadDownloadManifest(Video video) async {
    try {
      return await _downloadService.getManifest(video.id);
    } catch (error, stackTrace) {
      debugPrint('YouTube manifest error: ${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
      rethrow;
    }
  }

  Future<bool> _verifyYoutube(Video video) async {
    final before = _youtubeSession.revision;
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => const SettingsScreen()));
    return mounted &&
        _youtubeSession.revision != before &&
        YoutubeAccount.instance.isSaved;
  }

  void _showDownloadModal(BuildContext context, Video video) {
    if (_currentTask?.status == DownloadStatus.downloading ||
        _currentTask?.status == DownloadStatus.converting) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please wait for the current download to finish.'),
        ),
      );
      return;
    }
    StreamInfo? selectedStream;
    StreamManifest? manifest;
    var manifestFuture = _loadDownloadManifest(video);
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.backgroundLight,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            Future<void> verifyAndReload() async {
              final connected = await _verifyYoutube(video);
              if (connected && context.mounted) {
                setModalState(() {
                  manifest = null;
                  selectedStream = null;
                  manifestFuture = _loadDownloadManifest(video);
                });
              }
            }

            return FutureBuilder<StreamManifest>(
              future: manifestFuture,
              builder: (context, snapshot) {
                final isLoadingManifest =
                    snapshot.connectionState != ConnectionState.done;
                final errorMessage = snapshot.hasError
                    ? getFriendlyErrorMessage(snapshot.error!)
                    : null;
                if (!isLoadingManifest &&
                    !snapshot.hasError &&
                    manifest == null) {
                  final m = snapshot.data!;
                  manifest = m;
                  final mp4Audio = m.audioOnly.where(
                    (stream) => stream.container.name == 'mp4',
                  );
                  if (mp4Audio.isNotEmpty) {
                    selectedStream = mp4Audio.withHighestBitrate();
                  } else if (m.audioOnly.isNotEmpty) {
                    selectedStream = m.audioOnly.withHighestBitrate();
                  } else {
                    selectedStream = m.muxed.withHighestBitrate();
                  }
                }
                return SafeArea(
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.of(context).size.height * 0.8,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.white24,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          "Download video as",
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (isLoadingManifest)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 40),
                            child: Center(
                              child: CircularProgressIndicator(
                                color: AppTheme.accentPrimary,
                              ),
                            ),
                          )
                        else if (errorMessage != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 20),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.error_outline,
                                    color: Colors.redAccent,
                                    size: 48,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    errorMessage,
                                    style: const TextStyle(
                                      color: Colors.redAccent,
                                      fontSize: 14,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 12),
                                  FilledButton.icon(
                                    onPressed: verifyAndReload,
                                    icon: const Icon(
                                      Icons.verified_user_outlined,
                                    ),
                                    label: const Text(
                                      'YouTube account settings',
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: () => setModalState(() {
                                      manifest = null;
                                      selectedStream = null;
                                      manifestFuture = _loadDownloadManifest(
                                        video,
                                      );
                                    }),
                                    icon: const Icon(Icons.refresh),
                                    label: const Text('Try again'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else ...[
                          Expanded(
                            child: SingleChildScrollView(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (manifest!.audioOnly.isNotEmpty) ...[
                                    const Text(
                                      "Music",
                                      style: TextStyle(
                                        color: AppTheme.textSecondary,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    ...(() {
                                      final mp4Audio = manifest!.audioOnly
                                          .where(
                                            (stream) =>
                                                stream.container.name == 'mp4',
                                          );
                                      final sortedAudio =
                                          (mp4Audio.isNotEmpty
                                                  ? mp4Audio
                                                  : manifest!.audioOnly)
                                              .toList()
                                            ..sort(
                                              (a, b) => a.size.totalBytes
                                                  .compareTo(b.size.totalBytes),
                                            );
                                      final List<(String, AudioOnlyStreamInfo)>
                                      mappedOptions = [];
                                      if (sortedAudio.length >= 2) {
                                        mappedOptions.add((
                                          "Fast",
                                          sortedAudio.first,
                                        ));
                                        mappedOptions.add((
                                          "Classic MP3",
                                          sortedAudio.last,
                                        ));
                                      } else {
                                        mappedOptions.add((
                                          "Classic MP3",
                                          sortedAudio.first,
                                        ));
                                      }
                                      return mappedOptions.map((option) {
                                        final label = option.$1;
                                        final stream = option.$2;
                                        final isSelected =
                                            selectedStream == stream;
                                        final sizeMb =
                                            (stream.size.totalBytes /
                                                    (1024 * 1024))
                                                .toStringAsFixed(1);
                                        return _buildStreamOptionTile(
                                          icon: Icons.music_note_rounded,
                                          label: label,
                                          sizeMb: "${sizeMb}MB",
                                          isSelected: isSelected,
                                          onTap: () => setModalState(
                                            () => selectedStream = stream,
                                          ),
                                        );
                                      });
                                    })(),
                                    const SizedBox(height: 16),
                                  ],
                                  if (manifest!.muxed.isNotEmpty) ...[
                                    const Text(
                                      "Video",
                                      style: TextStyle(
                                        color: AppTheme.textSecondary,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    ...manifest!.muxed.map((stream) {
                                      final isSelected =
                                          selectedStream == stream;
                                      final sizeMb =
                                          (stream.size.totalBytes /
                                                  (1024 * 1024))
                                              .toStringAsFixed(1);
                                      final quality = stream.qualityLabel;
                                      return _buildStreamOptionTile(
                                        icon: Icons.play_circle_outline_rounded,
                                        label: "Video ($quality)",
                                        sizeMb: "${sizeMb}MB",
                                        isSelected: isSelected,
                                        onTap: () => setModalState(
                                          () => selectedStream = stream,
                                        ),
                                      );
                                    }),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              onPressed: selectedStream == null
                                  ? null
                                  : () {
                                      Navigator.pop(context);
                                      _downloadStream(video, selectedStream!);
                                    },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.accentPrimary,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(24),
                                ),
                              ),
                              child: const Text(
                                "Download",
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: verifyAndReload,
                            icon: const Icon(Icons.verified_user_outlined),
                            label: Text(
                              _youtubeSession.isConnected
                                  ? 'YouTube account settings'
                                  : 'Sign in to YouTube',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildStreamOptionTile({
    required IconData icon,
    required String label,
    required String sizeMb,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            Icon(icon, color: Colors.white70, size: 24),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Text(
              sizeMb,
              style: const TextStyle(color: Colors.white54, fontSize: 13),
            ),
            const SizedBox(width: 16),
            Icon(
              isSelected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              color: isSelected ? AppTheme.accentPrimary : Colors.white24,
              size: 22,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _downloadStream(Video video, StreamInfo streamInfo) async {
    final storageStatus = await Permission.storage.request();
    final manageStatus = await Permission.manageExternalStorage.request();
    final isGranted = storageStatus.isGranted || manageStatus.isGranted;

    if (!isGranted) {
      if (mounted) {
        setState(() {
          _currentTask = DownloadTask(
            title: video.title,
            artist: video.author,
            status: DownloadStatus.error,
            errorMessage: "Storage permission denied.",
          );
        });
      }
      return;
    }

    final totalBytes = streamInfo.size.totalBytes;
    final totalMBVal = totalBytes / (1024 * 1024);
    final task = DownloadTask(
      title: video.title,
      artist: video.author,
      totalMB: totalMBVal,
      status: DownloadStatus.downloading,
    );

    if (mounted) {
      setState(() {
        _currentTask = task;
        if (!_tasks.any(
          (t) =>
              t.title == task.title && t.status == DownloadStatus.downloading,
        )) {
          _tasks.insert(0, task);
        }
      });
    }

    File? rawFile;
    try {
      debugPrint('--- DOWNLOAD DEBUG: Starting task for ${video.title} ---');
      final totalMusicDir = Directory(
        '/storage/emulated/0/Download/Total Music',
      );
      if (!await totalMusicDir.exists()) {
        await totalMusicDir.create(recursive: true);
      }
      final saveDir = totalMusicDir;
      final tempDir = await getTemporaryDirectory();
      final rawExt = streamInfo.container.name.toLowerCase();
      final cleanTitle = video.title
          .replaceAll(RegExp(r'[^\w\s\-.]'), '')
          .trim();
      final String safeTitle = cleanTitle.isNotEmpty
          ? cleanTitle
          : "downloaded_media";
      final String rawTempPath =
          '${tempDir.path}/${DateTime.now().millisecondsSinceEpoch}.tmp';
      rawFile = File(rawTempPath);
      if (await rawFile.exists()) await rawFile.delete();

      debugPrint(
        '--- DOWNLOAD DEBUG: Manifest fetched. Getting stream using internal client with timeout... ---',
      );
      final stream = _downloadService
          .getStream(streamInfo)
          .timeout(
            const Duration(seconds: 15),
            onTimeout: (sink) => sink.addError(
              TimeoutException(
                "Stream connection timed out after 15 seconds without receiving data.",
              ),
            ),
          );
      debugPrint(
        '--- DOWNLOAD DEBUG: Stream obtained. Opening file at $rawTempPath... ---',
      );
      final IOSink sink = rawFile.openWrite(mode: FileMode.write);
      int downloadedBytes = 0;
      final progressClock = Stopwatch()..start();

      try {
        await sink.addStream(
          stream.map((chunk) {
            downloadedBytes += chunk.length;
            if (mounted) {
              task.downloadedMB = downloadedBytes / (1024 * 1024);
              task.totalMB = totalMBVal;
              task.downloadPercentage = totalBytes > 0
                  ? (downloadedBytes / totalBytes)
                  : 0.0;
              if (progressClock.elapsedMilliseconds >= 100 ||
                  downloadedBytes >= totalBytes) {
                progressClock.reset();
                _progressNotifier.notify();
              }
            }
            return chunk;
          }),
        );
      } catch (error, stackTrace) {
        // A failed addStream may already have closed the sink. Preserve the
        // original network error instead of reporting "File closed".
        try {
          await sink.close();
        } catch (_) {}
        Error.throwWithStackTrace(error, stackTrace);
      }
      await sink.close();

      if (!await rawFile.exists() || await rawFile.length() == 0) {
        if (await rawFile.exists()) await rawFile.delete();
        throw Exception("Downloaded raw file is empty or missing.");
      }

      if (mounted) {
        setState(() {
          task.status = DownloadStatus.converting;
          _currentTask = task;
        });
      }

      final String targetExt = streamInfo is AudioOnlyStreamInfo
          ? 'm4a'
          : 'mp4';
      Directory destDir = saveDir;
      final String targetPath = '${destDir.path}/$safeTitle.$targetExt';
      final File targetFile = File(targetPath);
      if (await targetFile.exists()) await targetFile.delete();

      final metaTitle = video.title.replaceAll('"', '').replaceAll("'", "");
      final metaArtist = video.author.replaceAll('"', '').replaceAll("'", "");
      final command = streamInfo is AudioOnlyStreamInfo
          ? '-y -i "$rawTempPath" -vn -b:a 192k -metadata title="$metaTitle" -metadata artist="$metaArtist" -metadata album="$metaTitle" "$targetPath"'
          : '-y -i "$rawTempPath" -metadata title="$metaTitle" -metadata artist="$metaArtist" -metadata album="$metaTitle" "$targetPath"';

      final session = await FFmpegKit.execute(command);
      final returnCode = await session.getReturnCode();

      bool conversionSuccess = false;
      if (ReturnCode.isSuccess(returnCode)) {
        if (await targetFile.exists() && await targetFile.length() > 0) {
          conversionSuccess = true;
        } else {
          debugPrint(
            "FFmpeg returned success but target file is missing or 0 bytes.",
          );
        }
      }

      if (conversionSuccess) {
        if (await rawFile.exists()) await rawFile.delete();
        try {
          await _embedThumbnail(video, targetPath, tempDir: tempDir);
        } catch (_) {}
        SongArtworkCache.registerPath(targetPath);
        try {
          await OnAudioQuery().scanMedia(targetPath);
        } catch (_) {}
        MusicLibrary.instance.invalidate();
        SongArtworkCache.clearAll();

        final savedSizeMB = await targetFile.length() / (1024 * 1024);
        if (mounted) {
          setState(() {
            task.status = DownloadStatus.completed;
            task.filePath = targetPath;
            task.downloadedMB = savedSizeMB;
            task.totalMB = task.downloadedMB;
            _currentTask = task;
          });
        }
        if (mounted) widget.onDownloadComplete?.call();
      } else {
        debugPrint(
          "FFmpeg conversion failed or invalid output, falling back to raw file copy.",
        );
        if (await targetFile.exists()) await targetFile.delete();
        final String fallbackExt =
            (streamInfo is AudioOnlyStreamInfo && rawExt == 'mp4')
            ? 'm4a'
            : rawExt;
        final String fallbackPath = '${destDir.path}/$safeTitle.$fallbackExt';
        final File fallbackFile = File(fallbackPath);
        if (await fallbackFile.exists()) await fallbackFile.delete();
        await rawFile.copy(fallbackPath);

        if (!await fallbackFile.exists() || await fallbackFile.length() == 0) {
          if (await fallbackFile.exists()) await fallbackFile.delete();
          throw Exception("Failed to save valid file bytes to disk.");
        }

        try {
          await _embedThumbnail(video, fallbackPath, tempDir: tempDir);
        } catch (_) {}
        SongArtworkCache.registerPath(fallbackPath);
        try {
          await OnAudioQuery().scanMedia(fallbackPath);
        } catch (_) {}
        MusicLibrary.instance.invalidate();
        SongArtworkCache.clearAll();
        if (await rawFile.exists()) await rawFile.delete();

        final savedSizeMB = await fallbackFile.length() / (1024 * 1024);
        if (mounted) {
          setState(() {
            task.status = DownloadStatus.completed;
            task.filePath = fallbackPath;
            task.downloadedMB = savedSizeMB;
            task.totalMB = task.downloadedMB;
            _currentTask = task;
          });
        }
        if (mounted) widget.onDownloadComplete?.call();
      }
    } catch (e, stackTrace) {
      debugPrint('YouTube download error: ${e.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
      if (rawFile != null && await rawFile.exists()) {
        try {
          await rawFile.delete();
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          task.status = DownloadStatus.error;
          task.errorMessage = getFriendlyErrorMessage(e);
          _currentTask = task;
        });
        showErrorBanner(
          context,
          e,
          onVerify: () async {
            if (await _verifyYoutube(video) && mounted) {
              _showDownloadModal(context, video);
            }
          },
        );
      }
    }
  }

  Future<void> _embedThumbnail(
    Video video,
    String filePath, {
    Directory? tempDir,
  }) async {
    try {
      await _downloadService.embedMetadataAndThumbnail(
        video,
        filePath,
        tempDir: tempDir,
      );
    } catch (e) {
      debugPrint("Error embedding thumbnail: $e");
    }
  }

  @override
  void dispose() {
    _searchService.close();
    _downloadService.close();
    _yt.close();
    _searchController.dispose();
    _progressNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        "YT Browser",
                        style: AppTheme.textTheme.displayMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          padding: const EdgeInsets.all(4),
                          child: Row(
                            children: [
                              _buildTabButton("Search", 0),
                              _buildTabButton(
                                "Downloads (${_tasks.length})",
                                1,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_currentTab == 0) ...[
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          style: AppTheme.textTheme.titleMedium,
                          decoration: InputDecoration(
                            hintText: "Search for music or videos...",
                            hintStyle: AppTheme.textTheme.titleMedium?.copyWith(
                              color: AppTheme.textMuted,
                            ),
                            filled: true,
                            fillColor: Colors.white.withValues(alpha: 0.05),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide.none,
                            ),
                            prefixIcon: const Icon(
                              Icons.search_rounded,
                              color: AppTheme.accentPrimary,
                            ),
                          ),
                          onSubmitted: (_) => _performSearch(),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: _currentTab == 0
                ? _buildSearchResults()
                : _buildDownloadsList(),
          ),
          ValueListenableBuilder<DownloadTask?>(
            valueListenable: _progressNotifier,
            builder: (context, currentTask, _) {
              if (currentTask == null) return const SizedBox.shrink();
              return Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: AppTheme.backgroundLight,
                  border: Border(top: BorderSide(color: Colors.white12)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Icon(
                          currentTask.status == DownloadStatus.downloading
                              ? Icons.downloading_rounded
                              : (currentTask.status == DownloadStatus.converting
                                    ? Icons.autorenew_rounded
                                    : (currentTask.status ==
                                              DownloadStatus.completed
                                          ? Icons.check_circle_rounded
                                          : Icons.error_outline_rounded)),
                          color: currentTask.status == DownloadStatus.completed
                              ? Colors.green
                              : (currentTask.status == DownloadStatus.error
                                    ? Colors.redAccent
                                    : const Color(0xFFFFD600)),
                          size: 28,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                currentTask.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                currentTask.status == DownloadStatus.downloading
                                    ? "Downloading: ${currentTask.downloadedMB.toStringAsFixed(1)} MB / ${currentTask.totalMB.toStringAsFixed(1)} MB (${(currentTask.downloadPercentage * 100).toStringAsFixed(0)}%)"
                                    : (currentTask.status ==
                                              DownloadStatus.converting
                                          ? "Converting to standard format (FFmpeg)..."
                                          : (currentTask.status ==
                                                    DownloadStatus.completed
                                                ? "Download & conversion completed!"
                                                : (currentTask.errorMessage ??
                                                      "Download error"))),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color:
                                      currentTask.status ==
                                          DownloadStatus.completed
                                      ? Colors.greenAccent
                                      : (currentTask.status ==
                                                DownloadStatus.error
                                            ? Colors.redAccent
                                            : Colors.white70),
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (currentTask.status == DownloadStatus.completed ||
                            currentTask.status == DownloadStatus.error)
                          IconButton(
                            icon: const Icon(
                              Icons.close,
                              color: Colors.white54,
                              size: 20,
                            ),
                            onPressed: () => _currentTask = null,
                          ),
                      ],
                    ),
                    if (currentTask.status == DownloadStatus.downloading ||
                        currentTask.status == DownloadStatus.converting) ...[
                      const SizedBox(height: 12),
                      LinearProgressIndicator(
                        value: currentTask.status == DownloadStatus.converting
                            ? null
                            : currentTask.downloadPercentage,
                        color: const Color(0xFFFFD600),
                        backgroundColor: Colors.white12,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSearchResults() {
    if (_isSearching) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.accentPrimary),
      );
    }

    if (_searchResults.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.youtube_searched_for_rounded,
              size: 64,
              color: Colors.white.withValues(alpha: 0.2),
            ),
            const SizedBox(height: 16),
            Text(
              "Search YouTube to download Music & Videos",
              style: TextStyle(color: Colors.white.withValues(alpha: 0.5)),
            ),
          ],
        ),
      );
    }

    return GridView.builder(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: Responsive.getGridCrossAxisCount(
          context,
          mobile: 1,
          tablet: 2,
          desktop: 2,
        ),
        mainAxisExtent: 110,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      itemCount: _searchResults.length,
      itemBuilder: (context, index) {
        final video = _searchResults[index];
        return GestureDetector(
          onTap: () => showDialog(
            context: context,
            builder: (_) => VideoPreviewDialog(videoId: video.id.value),
          ),
          child: AppTheme.buildGlassContainer(
            margin: const EdgeInsets.only(bottom: 12),
            borderRadius: 16,
            opacity: 0.05,
            child: Padding(
              padding: const EdgeInsets.all(8.0),
              child: Row(
                children: [
                  Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: CachedNetworkImage(
                          imageUrl: video.thumbnails.mediumResUrl,
                          width: 130,
                          height: 85,
                          memCacheWidth: 200,
                          fit: BoxFit.cover,
                          errorWidget: (context, url, error) => Container(
                            width: 130,
                            height: 85,
                            color: Colors.white10,
                            child: const Icon(
                              Icons.video_library,
                              color: Colors.white54,
                            ),
                          ),
                        ),
                      ),
                      Container(
                        margin: const EdgeInsets.all(4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          _formatDuration(video.duration),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          video.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.textTheme.titleMedium?.copyWith(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          video.author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.textTheme.bodyMedium?.copyWith(
                            color: AppTheme.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.file_download_outlined,
                      color: AppTheme.accentPrimary,
                      size: 28,
                    ),
                    onPressed: () => _showDownloadModal(context, video),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTabButton(String label, int index) {
    final isSelected = _currentTab == index;
    return GestureDetector(
      onTap: () {
        if (mounted) setState(() => _currentTab = index);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.accentPrimary : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: AppTheme.textTheme.labelMedium?.copyWith(
            color: isSelected ? Colors.white : AppTheme.textSecondary,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Widget _buildDownloadsList() {
    if (_tasks.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.download_done_rounded,
              size: 64,
              color: AppTheme.textMuted.withValues(alpha: 0.3),
            ),
            const SizedBox(height: 16),
            Text(
              "No downloads yet",
              style: AppTheme.textTheme.titleMedium?.copyWith(
                color: AppTheme.textMuted,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      itemCount: _tasks.length,
      itemBuilder: (context, index) {
        final task = _tasks[index];
        final isCompleted = task.status == DownloadStatus.completed;
        final isDownloading = task.status == DownloadStatus.downloading;
        final isConverting = task.status == DownloadStatus.converting;
        final isError = task.status == DownloadStatus.error;

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              if (isCompleted && task.filePath != null)
                CachedArtwork(
                  id: SongArtworkCache.registerPath(task.filePath!),
                  type: ArtworkType.AUDIO,
                  artworkWidth: 46,
                  artworkHeight: 46,
                  artworkBorder: BorderRadius.circular(23),
                  nullArtworkWidget: Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: AppTheme.accentPrimary.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.music_note_rounded,
                      color: AppTheme.accentPrimary,
                    ),
                  ),
                )
              else
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: AppTheme.accentPrimary.withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isCompleted
                        ? Icons.music_note_rounded
                        : (isError
                              ? Icons.error_outline_rounded
                              : Icons.downloading_rounded),
                    color: isCompleted
                        ? AppTheme.accentPrimary
                        : (isError ? Colors.redAccent : const Color(0xFFFFD600)),
                  ),
                ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    if (isError) ...[
                      const SizedBox(height: 4),
                      Text(
                        task.errorMessage ?? "Download error",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.textTheme.bodySmall?.copyWith(
                          color: Colors.redAccent,
                        ),
                      ),
                    ] else ...[
                      Text(
                        (() {
                          final sizeStr = task.totalMB > 0
                              ? "${task.downloadedMB.toStringAsFixed(1)} MB${!isCompleted ? ' / ${task.totalMB.toStringAsFixed(1)} MB' : ''}"
                              : "";
                          final statusStr = isCompleted
                              ? "Completed"
                              : (isConverting
                                    ? "Converting..."
                                    : "${(task.downloadPercentage * 100).toStringAsFixed(0)}%");
                          return sizeStr.isNotEmpty
                              ? "$sizeStr • $statusStr"
                              : statusStr;
                        })(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.textTheme.bodySmall?.copyWith(
                          color: isCompleted
                              ? Colors.greenAccent
                              : (isConverting || isDownloading
                                    ? const Color(0xFFFFD600)
                                    : AppTheme.textMuted),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    if (isDownloading || isConverting) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: isDownloading ? task.downloadPercentage : null,
                          backgroundColor: Colors.white12,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            isConverting
                                ? const Color(0xFFFFD600)
                                : AppTheme.accentPrimary,
                          ),
                          minHeight: 4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isCompleted)
                IconButton(
                  icon: const Icon(
                    Icons.play_circle_fill_rounded,
                    color: AppTheme.accentPrimary,
                    size: 36,
                  ),
                  onPressed: () => _playDownloadedTrack(task),
                ),
              IconButton(
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: Colors.redAccent,
                  size: 24,
                ),
                onPressed: () => _deleteDownloadedTrack(task),
              ),
            ],
          ),
        );
      },
    );
  }

  void _playDownloadedTrack(DownloadTask task) {
    if (task.filePath == null || !File(task.filePath!).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("File not found on device"),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }
    final song = AudioManager().createSongModelFromPath(
      task.filePath!,
      title: task.title,
      artist: task.artist,
    );
    AudioManager().playSongList([song], 0);
  }

  void _deleteDownloadedTrack(DownloadTask task) async {
    if (task.filePath != null) {
      final file = File(task.filePath!);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
    }
    if (mounted) {
      setState(() {
        _tasks.remove(task);
        if (_currentTask == task) _currentTask = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Deleted: ${task.title}"),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }
}

class VideoPreviewDialog extends StatefulWidget {
  final String videoId;
  const VideoPreviewDialog({super.key, required this.videoId});

  @override
  State<VideoPreviewDialog> createState() => _VideoPreviewDialogState();
}

class _VideoPreviewDialogState extends State<VideoPreviewDialog> {
  late YoutubePlayerController _controller;

  @override
  void initState() {
    super.initState();
    _controller = YoutubePlayerController(
      initialVideoId: widget.videoId,
      flags: const YoutubePlayerFlags(autoPlay: true, mute: false),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.black,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          YoutubePlayer(
            controller: _controller,
            showVideoProgressIndicator: true,
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(
              'Close',
              style: TextStyle(color: Colors.purpleAccent),
            ),
          ),
        ],
      ),
    );
  }
}

Future<List<DownloadTask>> _scanDownloadsInIsolate(
  List<String> dirPaths,
) async {
  final List<DownloadTask> results = [];
  for (var dirPath in dirPaths) {
    final destDir = Directory(dirPath);
    if (await destDir.exists()) {
      final files = destDir.listSync();
      for (var file in files) {
        if (file is File &&
            (file.path.endsWith('.mp3') ||
                file.path.endsWith('.m4a') ||
                file.path.endsWith('.mp4')) &&
            !file.path.contains('_raw') &&
            !file.path.endsWith('.tmp')) {
          final stat = file.statSync();
          if (stat.size == 0) continue;
          final sizeMB = stat.size / (1024 * 1024);
          final fileName = file.path.split('/').last;
          String title = fileName.replaceAll(RegExp(r'\.(mp3|m4a|mp4)$'), '');
          String? artist;
          try {
            final tag = await AudioTags.read(file.path);
            if (tag != null) {
              if (tag.title != null && tag.title!.isNotEmpty) {
                title = tag.title!;
              }
              if (tag.trackArtist != null && tag.trackArtist!.isNotEmpty) {
                artist = tag.trackArtist;
              }
            }
          } catch (_) {}
          results.add(
            DownloadTask(
              title: title,
              artist: artist,
              filePath: file.path,
              downloadedMB: sizeMB,
              totalMB: sizeMB,
              downloadPercentage: 1.0,
              status: DownloadStatus.completed,
            ),
          );
        }
      }
    }
  }
  return results;
}
