import '../widgets/cached_artwork.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:audio_video_progress_bar/audio_video_progress_bar.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'package:rxdart/rxdart.dart';
import '../services/audio_manager.dart';
import '../services/playlist_service.dart';
import '../models/position_data.dart';
import '../widgets/controls.dart';
import '../widgets/visualizer_widget.dart';
import '../theme/app_theme.dart';
import '../utils/responsive.dart';
import 'dart:ui';

class NowPlayingScreen extends StatefulWidget {
  final SongModel? songToPlay;

  const NowPlayingScreen({super.key, this.songToPlay});

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  final AudioPlayer _audioPlayer = AudioManager().player;
  bool _isFavorite = false;

  @override
  void initState() {
    super.initState();
    AudioManager().currentSongNotifier.addListener(_checkFavoriteStatus);
    _checkFavoriteStatus();
  }

  @override
  void dispose() {
    AudioManager().currentSongNotifier.removeListener(_checkFavoriteStatus);
    super.dispose();
  }

  void _checkFavoriteStatus() async {
    final song = AudioManager().currentSongNotifier.value ?? widget.songToPlay;
    if (song != null) {
      bool isFav = await PlaylistService.isFavorite(song.id);
      if (mounted &&
          (AudioManager().currentSongNotifier.value ?? widget.songToPlay)?.id ==
              song.id &&
          _isFavorite != isFav) {
        setState(() => _isFavorite = isFav);
      }
    }
  }

  void _toggleFavorite() async {
    final song = AudioManager().currentSongNotifier.value ?? widget.songToPlay;
    if (song != null) {
      bool newStatus = await PlaylistService.toggleFavorite(song.id);
      if (mounted &&
          (AudioManager().currentSongNotifier.value ?? widget.songToPlay)?.id ==
              song.id) {
        setState(() => _isFavorite = newStatus);
      }
    }
  }

  late final Stream<PositionData> _positionDataStream =
      Rx.combineLatest3<Duration, Duration, Duration?, PositionData>(
        _audioPlayer.positionStream,
        _audioPlayer.bufferedPositionStream,
        _audioPlayer.durationStream,
        (position, bufferedPosition, duration) =>
            PositionData(position, bufferedPosition, duration ?? Duration.zero),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: Colors.white,
            size: 30,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: Icon(
              _isFavorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              color: _isFavorite ? Colors.deepPurpleAccent : Colors.white,
              size: 28,
            ),
            onPressed: _toggleFavorite,
          ),
          // --- THE SLEEP TIMER ICON ---
          IconButton(
            icon: const Icon(
              Icons.timer_outlined,
              color: Colors.white,
              size: 28,
            ),
            onPressed: () => _showSleepTimerDialog(context),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: Stack(
        children: [
          // Dynamic Blurred Background
          Positioned.fill(
            child: ValueListenableBuilder<SongModel?>(
              valueListenable: AudioManager().currentSongNotifier,
              builder: (context, song, child) {
                final displaySong = song ?? widget.songToPlay;
                if (displaySong == null) {
                  return Container(
                    decoration: const BoxDecoration(
                      gradient: AppTheme.primaryGradient,
                    ),
                  );
                }

                return RepaintBoundary(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ImageFiltered(
                        imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
                        child: CachedArtwork(
                          id: displaySong.id,
                          type: ArtworkType.AUDIO,
                          artworkFit: BoxFit.cover,
                          size: 150,
                          nullArtworkWidget: Container(
                            decoration: const BoxDecoration(
                              gradient: AppTheme.primaryGradient,
                            ),
                          ),
                        ),
                      ),
                      Container(
                        color: AppTheme.backgroundDark.withValues(
                          alpha: 0.6,
                        ), // Darken the blur
                      ),
                    ],
                  ),
                );
              },
            ),
          ),

          // Main Content
          SafeArea(
            child: ValueListenableBuilder<SongModel?>(
              valueListenable: AudioManager().currentSongNotifier,
              builder: (context, playingSong, child) {
                final displaySong = playingSong ?? widget.songToPlay;
                if (displaySong == null) return const SizedBox.shrink();

                // --- THE VISUALIZER ---
                final visualizer = StreamBuilder<bool>(
                  stream: _audioPlayer.playingStream,
                  builder: (context, snapshot) {
                    final isPlaying = snapshot.data ?? false;
                    return MusicVisualizer(isPlaying: isPlaying);
                  },
                );

                // --- ALBUM ARTWORK ---
                final albumArt = RepaintBoundary(
                  child: Hero(
                    tag: 'artwork_${displaySong.id}',
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(30),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.6),
                              blurRadius: 40,
                              offset: const Offset(0, 20),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(30),
                          child: CachedArtwork(
                            id: displaySong.id,
                            type: ArtworkType.AUDIO,
                            size: 600,
                            artworkQuality: FilterQuality.high,
                            artworkFit: BoxFit.cover,
                            nullArtworkWidget: Container(
                              color: AppTheme.backgroundLight.withValues(
                                alpha: 0.5,
                              ),
                              child: const Icon(
                                Icons.music_note_rounded,
                                size: 120,
                                color: Colors.white54,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );

                // --- TITLE & ARTIST ---
                final titleArtist = RepaintBoundary(
                  child: Column(
                    children: [
                      Text(
                        displaySong.title,
                        style: AppTheme.textTheme.displayMedium?.copyWith(
                          fontSize: 26,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        displaySong.artist ?? "Unknown Artist",
                        style: AppTheme.textTheme.titleMedium?.copyWith(
                          color: AppTheme.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                );

                // --- PROGRESS BAR ---
                final progressBar = StreamBuilder<PositionData>(
                  stream: _positionDataStream,
                  builder: (context, snapshot) {
                    final positionData = snapshot.data;
                    return ProgressBar(
                      progress: positionData?.position ?? Duration.zero,
                      buffered: positionData?.bufferedPosition ?? Duration.zero,
                      total: positionData?.duration ?? Duration.zero,
                      progressBarColor: AppTheme.accentPrimary,
                      baseBarColor: Colors.white.withValues(alpha: 0.2),
                      bufferedBarColor: Colors.white.withValues(alpha: 0.2),
                      thumbColor: Colors.white,
                      barHeight: 5.0,
                      thumbRadius: 7.0,
                      timeLabelTextStyle: AppTheme.textTheme.labelLarge
                          ?.copyWith(color: AppTheme.textSecondary),
                      onSeek: _audioPlayer.seek,
                    );
                  },
                );

                // --- PLAYBACK CONTROLS ---
                final controls = Controls(audioPlayer: _audioPlayer);

                return Responsive(
                  mobile: LayoutBuilder(
                    builder: (context, constraints) {
                      return SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 25.0,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const SizedBox(height: 30),
                                visualizer,
                                const SizedBox(height: 15),
                                albumArt,
                                const SizedBox(height: 40),
                                titleArtist,
                                const SizedBox(height: 30),
                                progressBar,
                                const SizedBox(height: 10),
                                controls,
                                const SizedBox(height: 20),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  tablet: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 40.0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Expanded(
                          flex: 4,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 400),
                            child: albumArt,
                          ),
                        ),
                        const SizedBox(width: 40),
                        Expanded(
                          flex: 6,
                          child: SingleChildScrollView(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                visualizer,
                                const SizedBox(height: 30),
                                titleArtist,
                                const SizedBox(height: 40),
                                progressBar,
                                const SizedBox(height: 20),
                                controls,
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // --- SLEEP TIMER MENU LOGIC ---
  void _showSleepTimerDialog(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1A1A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
      ),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                "Sleep Timer",
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 20),
              ListTile(
                leading: const Icon(
                  Icons.timer_outlined,
                  color: Colors.deepPurpleAccent,
                ),
                title: const Text(
                  "15 Minutes",
                  style: TextStyle(color: Colors.white),
                ),
                onTap: () {
                  AudioManager().setSleepTimer(15);
                  Navigator.pop(context);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.more_time_rounded,
                  color: Colors.deepPurpleAccent,
                ),
                title: const Text(
                  "30 Minutes",
                  style: TextStyle(color: Colors.white),
                ),
                onTap: () {
                  AudioManager().setSleepTimer(30);
                  Navigator.pop(context);
                },
              ),
              // NEW: Custom Option
              ListTile(
                leading: const Icon(
                  Icons.tune_rounded,
                  color: Colors.deepPurpleAccent,
                ),
                title: const Text(
                  "Custom",
                  style: TextStyle(color: Colors.white),
                ),
                onTap: () {
                  Navigator.pop(context); // Close the bottom menu
                  _showCustomTimeDialog(context); // Open the custom time pop-up
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.timer_off_rounded,
                  color: Colors.grey,
                ),
                title: const Text("Off", style: TextStyle(color: Colors.white)),
                onTap: () {
                  AudioManager().setSleepTimer(0);
                  Navigator.pop(context);
                },
              ),
              const SizedBox(height: 20),
            ],
          ),
        );
      },
    );
  }

  // --- CUSTOM TIMER POP-UP LOGIC ---
  void _showCustomTimeDialog(BuildContext context) {
    final TextEditingController controller = TextEditingController();

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1E1E1E),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
          title: const Text(
            "Custom Sleep Timer",
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            style: const TextStyle(color: Colors.white, fontSize: 18),
            decoration: const InputDecoration(
              hintText: "Enter minutes...",
              hintStyle: TextStyle(color: Colors.white54),
              enabledBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: Colors.deepPurpleAccent),
              ),
              focusedBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: Colors.purpleAccent, width: 2),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cancel", style: TextStyle(color: Colors.grey)),
            ),
            TextButton(
              onPressed: () {
                final int? minutes = int.tryParse(controller.text);
                if (minutes != null && minutes > 0) {
                  AudioManager().setSleepTimer(minutes);
                  Navigator.pop(context);

                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text("Sleep timer set for $minutes minutes"),
                      backgroundColor: Colors.deepPurpleAccent,
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              },
              child: const Text(
                "Set Timer",
                style: TextStyle(
                  color: Colors.deepPurpleAccent,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
