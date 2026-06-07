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
      if (mounted) setState(() => _isFavorite = isFav);
    }
  }

  void _toggleFavorite() async {
    final song = AudioManager().currentSongNotifier.value ?? widget.songToPlay;
    if (song != null) {
      bool newStatus = await PlaylistService.toggleFavorite(song.id);
      setState(() => _isFavorite = newStatus);
    }
  }

  Stream<PositionData> get _positionDataStream =>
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
            Icons.keyboard_arrow_down,
            color: Colors.white,
            size: 30,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: Icon(
              _isFavorite ? Icons.favorite : Icons.favorite_border,
              color: _isFavorite ? Colors.deepPurpleAccent : Colors.white,
              size: 28,
            ),
            onPressed: _toggleFavorite,
          ),
          // --- THE SLEEP TIMER ICON ---
          IconButton(
            icon: const Icon(Icons.timer_outlined, color: Colors.white, size: 28),
            onPressed: () => _showSleepTimerDialog(context),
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
                  const SizedBox(height: 30),

                  // --- THE VISUALIZER ---
                  StreamBuilder<bool>(
                    stream: _audioPlayer.playingStream,
                    builder: (context, snapshot) {
                      final isPlaying = snapshot.data ?? false;
                      return MusicVisualizer(isPlaying: isPlaying);
                    },
                  ),
                  const SizedBox(height: 15),

                  // --- ALBUM ARTWORK ---
                  Hero(
                    tag: 'artwork_${displaySong.id}',
                    child: AspectRatio(
                      aspectRatio: 1, 
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.5),
                              blurRadius: 30,
                              offset: const Offset(0, 15),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: QueryArtworkWidget(
                            id: displaySong.id,
                            type: ArtworkType.AUDIO,
                            size: 1000,
                            quality: 100,
                            artworkQuality: FilterQuality.high,
                            artworkFit: BoxFit.cover,
                            keepOldArtwork: true,
                            nullArtworkWidget: Container(
                              color: Colors.white.withOpacity(0.1),
                              child: const Icon(
                                Icons.music_note,
                                size: 120,
                                color: Colors.white54,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 40),

                  // --- TITLE & ARTIST ---
                  Column(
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
                  const SizedBox(height: 30),

                  // --- PROGRESS BAR ---
                  StreamBuilder<PositionData>(
                    stream: _positionDataStream,
                    builder: (context, snapshot) {
                      final positionData = snapshot.data;
                      return ProgressBar(
                        progress: positionData?.position ?? Duration.zero,
                        buffered: positionData?.bufferedPosition ?? Duration.zero,
                        total: positionData?.duration ?? Duration.zero,
                        progressBarColor: Colors.deepPurpleAccent,
                        baseBarColor: Colors.white.withOpacity(0.1),
                        bufferedBarColor: Colors.white.withOpacity(0.1),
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
                  
                  // --- PLAYBACK CONTROLS ---
                  Controls(audioPlayer: _audioPlayer),
                  
                  const SizedBox(height: 20),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  // --- SLEEP TIMER MENU LOGIC ---
  void _showSleepTimerDialog(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1A1A),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(25))),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text("Sleep Timer",
                  style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
              const SizedBox(height: 20),
              ListTile(
                leading: const Icon(Icons.timer, color: Colors.deepPurpleAccent),
                title: const Text("15 Minutes",
                    style: TextStyle(color: Colors.white)),
                onTap: () {
                  AudioManager().setSleepTimer(15);
                  Navigator.pop(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.more_time, color: Colors.deepPurpleAccent),
                title: const Text("30 Minutes",
                    style: TextStyle(color: Colors.white)),
                onTap: () {
                  AudioManager().setSleepTimer(30);
                  Navigator.pop(context);
                },
              ),
              // NEW: Custom Option
              ListTile(
                leading: const Icon(Icons.tune, color: Colors.deepPurpleAccent),
                title: const Text("Custom", style: TextStyle(color: Colors.white)),
                onTap: () {
                  Navigator.pop(context); // Close the bottom menu
                  _showCustomTimeDialog(context); // Open the custom time pop-up
                },
              ),
              ListTile(
                leading: const Icon(Icons.timer_off, color: Colors.grey),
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
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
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
              child: const Text("Set Timer", 
                  style: TextStyle(color: Colors.deepPurpleAccent, fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }
}