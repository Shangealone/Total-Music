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

class PlayerScreen extends StatefulWidget {
  final SongModel? songToPlay;

  const PlayerScreen({super.key, this.songToPlay});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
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
          const SizedBox(width: 16),
        ],
      ),
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF300040), Color(0xFF000000)],
          ),
        ),
        child: ValueListenableBuilder<SongModel?>(
          valueListenable: AudioManager().currentSongNotifier,
          builder: (context, playingSong, child) {
            final displaySong = playingSong ?? widget.songToPlay;
            if (displaySong == null) return const SizedBox.shrink();

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 25.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(height: 60),
                  // HERO ANIMATION END (Flies to this spot)
                  RepaintBoundary(
                    child: Hero(
                      tag: 'artwork_${displaySong.id}',
                      child: AspectRatio(
                        aspectRatio: 1, // Square artwork looks more modern
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.5),
                                blurRadius: 30,
                                offset: const Offset(0, 15),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(20),
                            child: CachedArtwork(
                              id: displaySong.id,
                              type: ArtworkType.AUDIO,
                              size: 1000,
                              artworkQuality:
                                  FilterQuality.high, // HD Quality here
                              artworkFit: BoxFit.cover,
                              nullArtworkWidget: Container(
                                color: Colors.white.withValues(alpha: 0.1),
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
                  ),
                  const SizedBox(height: 50),

                  // Title & Artist
                  RepaintBoundary(
                    child: Column(
                      children: [
                        Text(
                          displaySong.title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          displaySong.artist ?? "Unknown Artist",
                          style: TextStyle(
                            color: Colors.grey[400],
                            fontSize: 18,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 40),

                  // Progress Bar
                  StreamBuilder<PositionData>(
                    stream: _positionDataStream,
                    builder: (context, snapshot) {
                      final positionData = snapshot.data;
                      return ProgressBar(
                        progress: positionData?.position ?? Duration.zero,
                        buffered:
                            positionData?.bufferedPosition ?? Duration.zero,
                        total: positionData?.duration ?? Duration.zero,
                        progressBarColor: Colors.deepPurpleAccent,
                        baseBarColor: Colors.white.withValues(alpha: 0.1),
                        bufferedBarColor: Colors.white.withValues(alpha: 0.1),
                        thumbColor: Colors.white,
                        barHeight: 4.0,
                        thumbRadius: 6.0,
                        timeLabelTextStyle: const TextStyle(
                          color: Colors.white70,
                          fontWeight: FontWeight.w500,
                        ),
                        onSeek: _audioPlayer.seek,
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  Controls(audioPlayer: _audioPlayer),
                  const SizedBox(height: 40),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
