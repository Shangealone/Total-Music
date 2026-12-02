import '../services/music_library.dart';
import '../widgets/cached_artwork.dart';
import 'package:flutter/material.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'dart:io'; // For parsing paths
import '../services/audio_manager.dart';
import 'now_playing_screen.dart';

class FoldersScreen extends StatefulWidget {
  const FoldersScreen({super.key});

  @override
  State<FoldersScreen> createState() => _FoldersScreenState();
}

class _FoldersScreenState extends State<FoldersScreen> {
  // Map of "Folder Name" -> List of Songs inside it
  Map<String, List<SongModel>> _folders = {};
  List<String> _folderNames = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchFolders();
    });
  }

  Future<void> _fetchFolders() async {
    // Get all songs
    List<SongModel> allSongs = await MusicLibrary.instance.querySongs(
      sortType: SongSortType.TITLE,
      orderType: OrderType.ASC_OR_SMALLER,
      uriType: UriType.EXTERNAL,
      ignoreCase: true,
    );

    Map<String, List<SongModel>> tempFolders = {};

    for (var song in allSongs) {
      // Logic to get the folder name from the path
      // song.data gives the full path: /storage/.../Music/MySong.mp3
      String path = song.data;
      String directory = File(path).parent.path; // Get parent folder path
      String folderName = directory
          .split('/')
          .last; // Get just the name "Music"

      if (!tempFolders.containsKey(folderName)) {
        tempFolders[folderName] = [];
      }
      tempFolders[folderName]!.add(song);
    }

    if (!mounted) return;
    setState(() {
      _folders = tempFolders;
      _folderNames = tempFolders.keys.toList();
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text(
          "Folders",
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
            : ListView.builder(
                itemExtent: 75.0,
                padding: const EdgeInsets.only(top: 100),
                itemCount: _folders.length,
                itemBuilder: (context, index) {
                  String folderName = _folderNames[index];
                  List<SongModel> songsInFolder = _folders[folderName]!;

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
                      leading: const Icon(
                        Icons.folder_rounded,
                        color: Colors.amber,
                        size: 40,
                      ),
                      title: Text(
                        folderName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      subtitle: Text(
                        "${songsInFolder.length} Songs",
                        style: const TextStyle(color: Colors.grey),
                      ),
                      trailing: const Icon(
                        Icons.arrow_forward_ios,
                        color: Colors.white24,
                        size: 16,
                      ),
                      onTap: () {
                        // Navigate to a temporary list screen for this folder
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => FolderDetailScreen(
                              folderName: folderName,
                              songs: songsInFolder,
                            ),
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

// --- SUB-SCREEN: Songs inside a specific folder ---
class FolderDetailScreen extends StatelessWidget {
  final String folderName;
  final List<SongModel> songs;

  const FolderDetailScreen({
    super.key,
    required this.folderName,
    required this.songs,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(folderName, style: const TextStyle(color: Colors.white)),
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
        child: ListView.builder(
          itemExtent: 75.0,
          padding: const EdgeInsets.only(top: 100, bottom: 20),
          itemCount: songs.length,
          itemBuilder: (context, index) {
            final song = songs[index];
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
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
                      color: Colors.deepPurpleAccent.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.music_note_rounded,
                      color: Colors.white,
                    ),
                  ),
                ),
                title: Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white),
                ),
                onTap: () {
                  AudioManager().playSongList(songs, index);
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const NowPlayingScreen()),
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
