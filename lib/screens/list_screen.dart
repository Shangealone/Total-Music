import 'dart:io'; // Required for file deletion
import 'package:flutter/material.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/audio_manager.dart';
import '../services/playlist_service.dart';
import 'now_playing_screen.dart';
import 'playlist_screen.dart';
import '../widgets/mini_player.dart';
import 'library_screen.dart';
import 'albums_screen.dart';
import 'queue_screen.dart';
import 'youtube_download_screen.dart'; // Imported downloader screen module

class SongListScreen extends StatefulWidget {
  const SongListScreen({super.key});

  @override
  State<SongListScreen> createState() => _SongListScreenState();
}

class _SongListScreenState extends State<SongListScreen> {
  final OnAudioQuery _audioQuery = OnAudioQuery();
  final AudioManager _audioManager = AudioManager();

  bool _hasPermission = false;
  final PageController _pageController = PageController(initialPage: 2);
  int _currentPage = 2;

  SongSortType _sortType = SongSortType.DATE_ADDED;
  OrderType _orderType = OrderType.DESC_OR_GREATER;
  int _selectedSortIndex = 1;

  bool _isSortMenuOpen = false;
  Future<List<SongModel>> _songsFuture = Future.value([]);

  bool _isSearching = false;
  String _searchQuery = "";
  final TextEditingController _searchController = TextEditingController();

  // Tracks deleted IDs locally for instant, real-time UI updates
  final List<int> _deletedSongIds = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkPermissionsSilent();
    });
  }

  // --- SAFE CRASH-PROOF PERMISSIONS LOGIC ---
  Future<void> _checkPermissionsSilent() async {
    bool hasLibraryAccess = await _audioQuery.permissionsStatus();

    if (hasLibraryAccess) {
      if (mounted) {
        setState(() {
          _hasPermission = true;
        });
        _refreshSongs(); 
      }
    } else {
      if (mounted) {
        setState(() {
          _hasPermission = false;
        });
      }
    }
  }

  Future<void> _requestPermissionsManually() async {
    bool libraryGranted = await _audioQuery.permissionsRequest();

    if (libraryGranted) {
      setState(() {
        _hasPermission = true;
      });
      _refreshSongs();
      return;
    }

    Map<Permission, PermissionStatus> statuses = await [
      Permission.audio,
      Permission.storage,
      Permission.notification,
    ].request();

    if (statuses[Permission.audio]!.isGranted ||
        statuses[Permission.storage]!.isGranted) {
      setState(() {
        _hasPermission = true;
      });
      _refreshSongs();
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text("Total Music requires library access to show your songs."),
            backgroundColor: Colors.redAccent,
            action: SnackBarAction(
              label: "Settings",
              textColor: Colors.white,
              onPressed: () => openAppSettings(),
            ),
          ),
        );
      }
    }
  }

  void _refreshSongs() {
    if (!_hasPermission) return; 
    setState(() {
      _songsFuture = _audioQuery.querySongs(
        sortType: _sortType,
        orderType: _orderType,
        uriType: UriType.EXTERNAL,
        ignoreCase: true,
      );
    });
  }

  // --- UI LOGIC ---

  void _onSortSelected(int index, SongSortType type, OrderType order) {
    setState(() {
      _selectedSortIndex = index;
      _sortType = type;
      _orderType = order;
      _isSortMenuOpen = false;
      _refreshSongs();
    });
  }

  void _closeMenu() {
    if (_isSortMenuOpen) setState(() => _isSortMenuOpen = false);
    if (_isSearching && _searchQuery.isEmpty) {
      setState(() => _isSearching = false);
    }
  }

  void _toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) {
        _searchQuery = "";
        _searchController.clear();
      }
    });
  }

  // --- SONG OPTIONS MENU ---

  void _showSongOptions(BuildContext context, SongModel song) {
    _closeMenu();
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return Container(
          padding: const EdgeInsets.fromLTRB(0, 20, 0, 30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: QueryArtworkWidget(
                        id: song.id,
                        type: ArtworkType.AUDIO,
                        artworkWidth: 50,
                        artworkHeight: 50,
                        nullArtworkWidget: Container(
                          width: 50,
                          height: 50,
                          color: Colors.white10,
                          child: const Icon(Icons.music_note, color: Colors.white),
                        ),
                      ),
                    ),
                    const SizedBox(width: 15),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.title,
                            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            song.artist ?? "Unknown Artist",
                            style: const TextStyle(color: Colors.grey, fontSize: 14),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 15),
              const Divider(color: Colors.white24),

              _buildOptionTile(Icons.playlist_add, "Add to Playlist", () {
                Navigator.pop(context);
                _showAddToPlaylistDialog(song);
              }),

              _buildOptionTile(Icons.play_arrow_rounded, "Play Next", () {
                Navigator.pop(context);
                _audioManager.playNext(song);
              }),

              _buildOptionTile(Icons.queue_music, "Add to Queue", () {
                Navigator.pop(context);
                _audioManager.addToQueue(song);
              }),

              const Divider(color: Colors.white24),

              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
                title: const Text("Delete from Device", style: TextStyle(color: Colors.redAccent)),
                onTap: () {
                  Navigator.pop(context);
                  _showDeleteConfirmationDialog(song);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  void _showAddToPlaylistDialog(SongModel song) async {
    final playlists = await PlaylistService.getPlaylists();
    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text("Select Playlist", style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 20),
              if (playlists.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text("No playlists created yet", style: TextStyle(color: Colors.grey)),
                ),
              ...playlists.keys.map(
                (name) => ListTile(
                  leading: const Icon(Icons.album, color: Colors.deepPurpleAccent),
                  title: Text(name, style: const TextStyle(color: Colors.white)),
                  onTap: () async {
                    await PlaylistService.addSongToPlaylist(name, song.id);
                    if (mounted) {
                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Added to $name")));
                    }
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  ListTile _buildOptionTile(IconData icon, String title, VoidCallback onTap) {
    return ListTile(
      leading: Icon(icon, color: Colors.deepPurpleAccent),
      title: Text(title, style: const TextStyle(color: Colors.white)),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Container(
            width: double.infinity,
            height: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF300040), Color(0xFF000000)],
              ),
            ),
          ),
          !_hasPermission
              ? _buildPermissionRequest()
              : SafeArea(
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 15, bottom: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(5, (index) => _buildDot(index)),
                        ),
                      ),
                      Expanded(
                        child: PageView(
                          controller: _pageController,
                          onPageChanged: (index) {
                            setState(() => _currentPage = index);
                            _closeMenu();
                          },
                          children: [
                            AlbumsScreen(),
                            const YoutubeDownloadScreen(), // SWAPPED: ArtistsScreen replaced here
                            _buildAllSongsPage(),
                            const QueueScreen(),
                            LibraryScreen(
                              onRecentlyAddedPressed: () {
                                _onSortSelected(1, SongSortType.DATE_ADDED, OrderType.DESC_OR_GREATER);
                                _pageController.animateToPage(2, duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
          if (_isSortMenuOpen && _currentPage == 2)
            Positioned(
              top: 80,
              right: 16,
              child: Container(
                width: 200,
                decoration: BoxDecoration(
                  color: const Color(0xFF1E1E1E),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white.withOpacity(0.1)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildSortItem(0, "Title", SongSortType.TITLE, OrderType.ASC_OR_SMALLER),
                    const Divider(height: 1, color: Colors.white12),
                    _buildSortItem(1, "Date Added", SongSortType.DATE_ADDED, OrderType.DESC_OR_GREATER),
                    const Divider(height: 1, color: Colors.white12),
                    _buildSortItem(2, "Artist", SongSortType.ARTIST, OrderType.ASC_OR_SMALLER),
                  ],
                ),
              ),
            ),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: const MiniPlayer(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAllSongsPage() {
    return NotificationListener<ScrollNotification>(
      onNotification: (scrollNotification) {
        if (_isSortMenuOpen && scrollNotification is ScrollStartNotification) _closeMenu();
        if (_isSearching && scrollNotification is ScrollStartNotification) FocusScope.of(context).unfocus();
        return false;
      },
      child: GestureDetector(
        onTap: () {
          _closeMenu();
          FocusScope.of(context).unfocus();
        },
        behavior: HitTestBehavior.translucent,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: _isSearching
                          ? TextField(
                              controller: _searchController,
                              autofocus: true,
                              style: const TextStyle(color: Colors.white, fontSize: 20),
                              decoration: const InputDecoration(hintText: "Search songs...", hintStyle: TextStyle(color: Colors.white54), border: InputBorder.none),
                              onChanged: (val) => setState(() => _searchQuery = val.toLowerCase()),
                            )
                          : const Text("All Songs", style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.white)),
                    ),
                    Row(
                      children: [
                        IconButton(icon: Icon(_isSearching ? Icons.close : Icons.search, color: Colors.white, size: 28), onPressed: _toggleSearch),
                        if (!_isSearching) ...[
                          IconButton(
                            icon: const Icon(Icons.playlist_play, color: Colors.white, size: 28),
                            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PlaylistScreen())),
                          ),
                          IconButton(
                            icon: Icon(Icons.sort, color: _isSortMenuOpen ? Colors.deepPurpleAccent : Colors.white, size: 28),
                            onPressed: () => setState(() => _isSortMenuOpen = !_isSortMenuOpen),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
            FutureBuilder<List<SongModel>>(
              future: _hasPermission ? _songsFuture : Future.value([]),
              builder: (context, item) {
                if (!_hasPermission) {
                  return const SliverToBoxAdapter(child: SizedBox.shrink());
                }
                
                if (item.connectionState == ConnectionState.waiting) {
                  return const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(top: 40),
                      child: Center(child: CircularProgressIndicator(color: Colors.deepPurpleAccent)),
                    ),
                  );
                }

                if (item.data == null || item.data!.isEmpty) {
                  return const SliverToBoxAdapter(child: Center(child: Text("No songs found", style: TextStyle(color: Colors.white))));
                }
                List<SongModel> songs = item.data!;
                if (_deletedSongIds.isNotEmpty) {
                  songs = songs.where((s) => !_deletedSongIds.contains(s.id)).toList();
                }
                if (_isSearching && _searchQuery.isNotEmpty) {
                  songs = songs.where((song) => song.title.toLowerCase().contains(_searchQuery) || (song.artist?.toLowerCase().contains(_searchQuery) ?? false)).toList();
                }
                if (songs.isEmpty) {
                  return const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.only(top: 50), child: Center(child: Text("No matches found", style: TextStyle(color: Colors.white54)))));
                }
                return SliverList(delegate: SliverChildBuilderDelegate((context, index) => _buildSongTile(songs[index], songs, index), childCount: songs.length));
              },
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 120)),
          ],
        ),
      ),
    );
  }

  Widget _buildSongTile(SongModel song, List<SongModel> list, int index) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(color: Colors.white.withOpacity(0.05), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white.withOpacity(0.05))),
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 12, right: 4),
        dense: true,
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: QueryArtworkWidget(
            id: song.id,
            type: ArtworkType.AUDIO,
            artworkWidth: 50,
            artworkHeight: 50,
            size: 200,
            quality: 80,
            artworkFit: BoxFit.cover,
            nullArtworkWidget: Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(color: Colors.deepPurpleAccent.withOpacity(0.5), borderRadius: BorderRadius.circular(8)),
              child: const Icon(Icons.music_note, color: Colors.white, size: 24),
            ),
          ),
        ),
        title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.white, fontSize: 15)),
        subtitle: Text(song.artist ?? "Unknown Artist", maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.grey[400], fontSize: 13)),
        trailing: IconButton(icon: const Icon(Icons.more_vert, color: Colors.white70), onPressed: () => _showSongOptions(context, song)),
        onTap: () {
          _closeMenu();
          if (_isSearching) FocusScope.of(context).unfocus();
          _audioManager.playSongList(list, index);
          Navigator.push(context, MaterialPageRoute(builder: (_) => const NowPlayingScreen()));
        },
      ),
    );
  }

  Widget _buildPermissionRequest() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.music_note_rounded, size: 80, color: Colors.white24),
          const SizedBox(height: 20),
          const Text("Welcome to Total Music", style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          const Text("We need access to your songs to play them.", style: TextStyle(color: Colors.white70)),
          const SizedBox(height: 30),
          ElevatedButton(
            onPressed: _requestPermissionsManually,
            style: ElevatedButton.styleFrom(backgroundColor: Colors.deepPurpleAccent, padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 15), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30))),
            child: const Text("Grant Permission", style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildDot(int index) {
    return AnimatedContainer(duration: const Duration(milliseconds: 300), height: 8, width: _currentPage == index ? 24 : 8, margin: const EdgeInsets.symmetric(horizontal: 4), decoration: BoxDecoration(color: _currentPage == index ? Colors.deepPurpleAccent : Colors.white24, borderRadius: BorderRadius.circular(4)));
  }

  Widget _buildSortItem(int index, String text, SongSortType type, OrderType order) {
    return InkWell(
      onTap: () => _onSortSelected(index, type, order),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        width: double.infinity,
        color: _selectedSortIndex == index ? Colors.deepPurpleAccent.withOpacity(0.2) : null,
        child: Text(text, style: TextStyle(color: _selectedSortIndex == index ? Colors.deepPurpleAccent : Colors.white)),
      ),
    );
  }

  void _showDeleteConfirmationDialog(SongModel song) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1E1E1E),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.redAccent),
              SizedBox(width: 10),
              Text("Delete Song", style: TextStyle(color: Colors.white)),
            ],
          ),
          content: Text(
            "Are you sure you want to permanently delete '${song.title}' from your device? This cannot be undone.",
            style: const TextStyle(color: Colors.white70),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cancel", style: TextStyle(color: Colors.grey)),
            ),
            TextButton(
              onPressed: () async {
                Navigator.pop(context);

                var status = await Permission.manageExternalStorage.status;
                if (!status.isGranted) {
                  status = await Permission.manageExternalStorage.request();
                }

                if (status.isGranted) {
                  try {
                    final file = File(song.data); 
                    if (await file.exists()) {
                      await file.delete();
                      if (mounted) {
                        setState(() {
                          _deletedSongIds.add(song.id);
                        });
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text("Deleted: ${song.title}"), backgroundColor: Colors.redAccent, duration: const Duration(seconds: 2)),
                        );
                      }
                    } else {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("File not found on device.")));
                      }
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Permission denied by system storage rules."), backgroundColor: Colors.redAccent));
                    }
                  }
                } else {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: const Text("Please allow 'All Files Access' to delete songs."),
                        backgroundColor: Colors.redAccent,
                        duration: const Duration(seconds: 5),
                        action: SnackBarAction(
                          label: "SETTINGS",
                          textColor: Colors.white,
                          onPressed: () => openAppSettings(),
                        ),
                      ),
                    );
                  }
                }
              },
              child: const Text("Delete", style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }
}