import '../services/music_library.dart';
import '../widgets/cached_artwork.dart';
import 'package:flutter/material.dart';
import 'package:on_audio_query/on_audio_query.dart';
import '../services/audio_manager.dart';
import '../services/playlist_service.dart';
import 'now_playing_screen.dart';

class PlaylistDetailScreen extends StatefulWidget {
  final String playlistName;
  final List<dynamic> songIds;

  const PlaylistDetailScreen({
    super.key,
    required this.playlistName,
    required this.songIds,
  });

  @override
  State<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends State<PlaylistDetailScreen> {
  List<SongModel> _playlistSongs = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadSongs();
    });
  }

  Future<void> _loadSongs() async {
    if (widget.songIds.isEmpty) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }
    final playlistIds = widget.songIds.toSet();
    // 1. Get ALL songs from phone
    List<SongModel> allSongs = await MusicLibrary.instance.querySongs(
      sortType: null,
      orderType: OrderType.ASC_OR_SMALLER,
      uriType: UriType.EXTERNAL,
      ignoreCase: true,
    );

    // 2. Filter to keep only songs that match our Playlist IDs
    List<SongModel> matchedSongs = [];
    for (var song in allSongs) {
      if (playlistIds.contains(song.id)) {
        matchedSongs.add(song);
      }
    }

    if (!mounted) return;
    setState(() {
      _playlistSongs = matchedSongs;
      _isLoading = false;
    });
  }

  // Remove song logic
  void _removeSong(int songId) async {
    await PlaylistService.removeSongFromPlaylist(widget.playlistName, songId);
    if (!mounted) return;
    // Remove locally from UI to reflect change instantly
    setState(() {
      _playlistSongs.removeWhere((s) => s.id == songId);
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Song removed from playlist")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(
          widget.playlistName,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () =>
              Navigator.pop(context, true), // Return 'true' to trigger refresh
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
            : _playlistSongs.isEmpty
            ? const Center(
                child: Text(
                  "Empty Playlist",
                  style: TextStyle(color: Colors.white54),
                ),
              )
            : ListView.builder(
                itemExtent: 75.0,
                padding: const EdgeInsets.only(top: 100, bottom: 20),
                itemCount: _playlistSongs.length,
                itemBuilder: (context, index) {
                  final song = _playlistSongs[index];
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
                      contentPadding: const EdgeInsets.only(left: 12, right: 8),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: CachedArtwork(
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
                              Icons.music_note_rounded,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      title: Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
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

                      // DELETE BUTTON
                      trailing: IconButton(
                        icon: const Icon(
                          Icons.remove_circle_outline,
                          color: Colors.white54,
                        ),
                        onPressed: () => _removeSong(song.id),
                      ),

                      onTap: () {
                        AudioManager().playSongList(_playlistSongs, index);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const NowPlayingScreen(),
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
