import '../services/music_library.dart';
import '../widgets/cached_artwork.dart';
import 'package:flutter/material.dart';
import 'package:on_audio_query/on_audio_query.dart';
import '../services/audio_manager.dart';
import '../services/playlist_service.dart';
import 'player_screen.dart';

class RecentlyPlayedScreen extends StatefulWidget {
  const RecentlyPlayedScreen({super.key});

  @override
  State<RecentlyPlayedScreen> createState() => _RecentlyPlayedScreenState();
}

class _RecentlyPlayedScreenState extends State<RecentlyPlayedScreen> {
  List<SongModel> _historySongs = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadHistory();
    });
  }

  Future<void> _loadHistory() async {
    // 1. Get IDs from storage
    List<int> historyIds = await PlaylistService.getRecentlyPlayed();
    if (historyIds.isEmpty) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    // 2. Get ALL songs from device
    List<SongModel> allSongs = await MusicLibrary.instance.querySongs(
      sortType: null,
      orderType: OrderType.ASC_OR_SMALLER,
      uriType: UriType.EXTERNAL,
      ignoreCase: true,
    );

    // 3. Filter and Sort based on History Order
    List<SongModel> matchedSongs = [];
    final songsById = {for (final song in allSongs) song.id: song};
    for (var id in historyIds) {
      final song = songsById[id];
      if (song != null) matchedSongs.add(song);
    }

    if (!mounted) return;
    setState(() {
      _historySongs = matchedSongs;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text(
          "Recently Played",
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF300040), Color(0xFF000000)],
          ),
        ),
        child: _isLoading
            ? const Center(
                child: CircularProgressIndicator(color: Colors.white),
              )
            : _historySongs.isEmpty
            ? const Center(
                child: Text(
                  "No history yet",
                  style: TextStyle(color: Colors.white54),
                ),
              )
            : ListView.builder(
                itemExtent: 75.0,
                padding: const EdgeInsets.only(top: 100, bottom: 20),
                itemCount: _historySongs.length,
                itemBuilder: (context, index) {
                  final song = _historySongs[index];
                  return Container(
                    margin: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ListTile(
                      leading: CachedArtwork(
                        id: song.id,
                        type: ArtworkType.AUDIO,
                        artworkWidth: 45,
                        artworkHeight: 45,
                        artworkBorder: BorderRadius.circular(8),
                        nullArtworkWidget: Container(
                          width: 45,
                          height: 45,
                          decoration: BoxDecoration(
                            color: Colors.deepPurpleAccent.withValues(
                              alpha: 0.5,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.history,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                      ),
                      title: Text(
                        song.title,
                        maxLines: 1,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      subtitle: Text(
                        song.artist ?? "Unknown",
                        maxLines: 1,
                        style: const TextStyle(color: Colors.grey),
                      ),
                      onTap: () {
                        AudioManager().playSongList(_historySongs, index);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => PlayerScreen(songToPlay: song),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
      ),
    );
  }
}
