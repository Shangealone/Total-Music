import 'dart:io'; // Required for file deletion
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:audiotags/audiotags.dart';
import '../services/audio_manager.dart';
import '../services/playlist_service.dart';
import 'now_playing_screen.dart';
import 'playlist_screen.dart';
import '../widgets/mini_player.dart';
import 'library_screen.dart';
import 'albums_screen.dart';
import 'queue_screen.dart';
import 'youtube_download_screen.dart'; // Imported downloader screen module
import '../theme/app_theme.dart';
import '../utils/responsive.dart';

class SongListScreen extends StatefulWidget {
  const SongListScreen({super.key});

  @override
  State<SongListScreen> createState() => _SongListScreenState();
}

class _SongListScreenState extends State<SongListScreen> with WidgetsBindingObserver {
  final OnAudioQuery _audioQuery = OnAudioQuery();
  final AudioManager _audioManager = AudioManager();
  final Map<String, Uint8List> _artworkCache = {};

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
  bool _isBundleMode = false;
  final Set<SongModel> _selectedSongs = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkPermissionsSilent();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive || state == AppLifecycleState.resumed) {
      _resetSearchState();
    }
    if (state == AppLifecycleState.resumed) {
      _refreshSongs();
    }
  }

  void _resetSearchState() {
    FocusScope.of(context).unfocus();
    if (_isSearching || _searchQuery.isNotEmpty || _searchController.text.isNotEmpty) {
      setState(() {
        _isSearching = false;
        _searchQuery = "";
        _searchController.clear();
      });
    }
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
      backgroundColor: AppTheme.backgroundLight,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
                          child: const Icon(Icons.music_note_rounded, color: Colors.white),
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
                            style: AppTheme.textTheme.titleMedium,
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

              _buildOptionTile(Icons.playlist_add_rounded, "Add to Playlist", () {
                Navigator.pop(context);
                _showAddToPlaylistDialog(song);
              }),

              _buildOptionTile(Icons.queue_music_rounded, "Add to Queue", () {
                Navigator.pop(context);
                _audioManager.addToQueue(song);
              }),

              const Divider(color: Colors.white24),

              _buildOptionTile(
                Icons.delete_rounded,
                "Delete from Device",
                () {
                  Navigator.pop(context);
                  _showDeleteConfirmationDialog(song);
                },
                color: Colors.redAccent,
                textColor: Colors.redAccent,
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
      backgroundColor: AppTheme.backgroundLight,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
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
                  leading: const Icon(Icons.album_rounded, color: Colors.deepPurpleAccent),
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

  void _showBulkSongOptions(BuildContext context, List<SongModel> selectedSongs) {
    _closeMenu();
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.backgroundLight,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      "${selectedSongs.length} Song${selectedSongs.length == 1 ? '' : 's'} Selected",
                      style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    TextButton(
                      onPressed: () {
                        Navigator.pop(context);
                        setState(() {
                          _isBundleMode = false;
                          _selectedSongs.clear();
                        });
                      },
                      child: const Text("Clear Selection", style: TextStyle(color: Colors.deepPurpleAccent)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              const Divider(color: Colors.white24),

              _buildOptionTile(Icons.playlist_add_rounded, "Add to Playlist", () {
                Navigator.pop(context);
                _showBulkAddToPlaylistDialog(selectedSongs);
              }),

              _buildOptionTile(Icons.queue_music_rounded, "Add to Queue", () {
                Navigator.pop(context);
                for (final song in selectedSongs) {
                  _audioManager.addToQueue(song);
                }
                setState(() {
                  _isBundleMode = false;
                  _selectedSongs.clear();
                });
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Added ${selectedSongs.length} song${selectedSongs.length == 1 ? '' : 's'} to queue")));
              }),

              const Divider(color: Colors.white24),

              _buildOptionTile(
                Icons.delete_rounded,
                "Delete from Device",
                () {
                  Navigator.pop(context);
                  _showBulkDeleteConfirmationDialog(selectedSongs);
                },
                color: Colors.redAccent,
                textColor: Colors.redAccent,
              ),
            ],
          ),
        );
      },
    );
  }

  void _showBulkAddToPlaylistDialog(List<SongModel> selectedSongs) async {
    final playlists = await PlaylistService.getPlaylists();
    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.backgroundLight,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (context) {
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text("Add ${selectedSongs.length} Song${selectedSongs.length == 1 ? '' : 's'} to Playlist", style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 20),
              if (playlists.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text("No playlists created yet", style: TextStyle(color: Colors.grey)),
                ),
              ...playlists.keys.map(
                (name) => ListTile(
                  leading: const Icon(Icons.album_rounded, color: Colors.deepPurpleAccent),
                  title: Text(name, style: const TextStyle(color: Colors.white)),
                  onTap: () async {
                    for (final song in selectedSongs) {
                      await PlaylistService.addSongToPlaylist(name, song.id);
                    }
                    if (mounted) {
                      Navigator.pop(context);
                      setState(() {
                        _isBundleMode = false;
                        _selectedSongs.clear();
                      });
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Added ${selectedSongs.length} song${selectedSongs.length == 1 ? '' : 's'} to $name")));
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

  void _showBulkDeleteConfirmationDialog(List<SongModel> selectedSongs) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: AppTheme.backgroundLight,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.redAccent),
              SizedBox(width: 10),
              Text("Delete Songs", style: TextStyle(color: Colors.white)),
            ],
          ),
          content: Text(
            "Are you sure you want to permanently delete ${selectedSongs.length} selected song${selectedSongs.length == 1 ? '' : 's'} from your device? This cannot be undone.",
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
                    for (final song in selectedSongs) {
                      final file = File(song.data);
                      if (await file.exists()) {
                        await file.delete();
                      }
                      _deletedSongIds.add(song.id);
                    }
                    if (mounted) {
                      setState(() {
                        _isBundleMode = false;
                        _selectedSongs.clear();
                      });
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text("Deleted ${selectedSongs.length} song${selectedSongs.length == 1 ? '' : 's'}"), backgroundColor: Colors.redAccent, duration: const Duration(seconds: 2)),
                      );
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Error deleting some songs"), backgroundColor: Colors.redAccent));
                    }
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

  ListTile _buildOptionTile(
    IconData icon,
    String title,
    VoidCallback onTap, {
    Color color = Colors.deepPurpleAccent,
    Color textColor = Colors.white,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: SizedBox(
        width: 50,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Icon(icon, color: color, size: 26),
        ),
      ),
      horizontalTitleGap: 15,
      title: Text(title, style: TextStyle(color: textColor, fontSize: 16)),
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
              gradient: AppTheme.primaryGradient,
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
                            if (index != 2) _resetSearchState();
                          },
                          children: [
                            const AlbumsScreen(),
                            YoutubeDownloadScreen(
                              onDownloadComplete: _refreshSongs,
                            ),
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
                  color: AppTheme.backgroundLight,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white12),
                  boxShadow: const [
                    BoxShadow(color: Colors.black54, blurRadius: 16, offset: Offset(0, 8)),
                  ],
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
                      child: _isBundleMode
                          ? Text("${_selectedSongs.length} Selected", style: AppTheme.textTheme.displayMedium?.copyWith(color: AppTheme.accentPrimary))
                          : (_isSearching
                              ? TextField(
                                  controller: _searchController,
                                  autofocus: true,
                                  style: AppTheme.textTheme.titleLarge,
                                  decoration: InputDecoration(hintText: "Search songs...", hintStyle: AppTheme.textTheme.titleLarge?.copyWith(color: AppTheme.textMuted), border: InputBorder.none),
                                  onChanged: (val) => setState(() => _searchQuery = val.trim().toLowerCase()),
                                )
                              : Text("All Songs", style: AppTheme.textTheme.displayMedium)),
                    ),
                    Row(
                      children: [
                        if (_isBundleMode) ...[
                          IconButton(
                            icon: const Icon(Icons.more_vert_rounded, color: Colors.white, size: 28),
                            onPressed: () {
                              if (_selectedSongs.isNotEmpty) {
                                _showBulkSongOptions(context, _selectedSongs.toList());
                              }
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
                            onPressed: () => setState(() {
                              _isBundleMode = false;
                              _selectedSongs.clear();
                            }),
                          ),
                        ] else ...[
                          IconButton(icon: Icon(_isSearching ? Icons.close : Icons.search_rounded, color: Colors.white, size: 28), onPressed: _toggleSearch),
                          if (!_isSearching) ...[
                            IconButton(
                              icon: const Icon(Icons.playlist_play_rounded, color: Colors.white, size: 28),
                              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PlaylistScreen())),
                            ),
                            IconButton(
                              icon: Icon(Icons.sort, color: _isSortMenuOpen ? Colors.deepPurpleAccent : Colors.white, size: 28),
                              onPressed: () => setState(() => _isSortMenuOpen = !_isSortMenuOpen),
                            ),
                          ],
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
                  final query = _searchQuery.toLowerCase();
                  songs = songs.where((song) => song.title.toLowerCase().startsWith(query) || (song.artist?.toLowerCase().startsWith(query) ?? false)).toList();
                }
                if (songs.isEmpty) {
                  return const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.only(top: 50), child: Center(child: Text("No matches found", style: TextStyle(color: Colors.white54)))));
                }
                final crossAxisCount = Responsive.getGridCrossAxisCount(context, mobile: 1, tablet: 2, desktop: 3);
                if (crossAxisCount == 1) {
                  return SliverFixedExtentList(
                    itemExtent: 75.0,
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _buildSongTile(songs[index], songs, index),
                      childCount: songs.length,
                    ),
                  );
                }
                return SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    mainAxisExtent: 75.0,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => _buildSongTile(songs[index], songs, index),
                    childCount: songs.length,
                  ),
                );
              },
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 120)),
          ],
        ),
      ),
    );
  }

  Widget _buildHighlightedText(String text, TextStyle? baseStyle) {
    if (!_isSearching || _searchQuery.isEmpty) {
      return Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: baseStyle);
    }
    final query = _searchQuery.toLowerCase();
    final lowerText = text.toLowerCase();
    if (!lowerText.contains(query)) {
      return Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: baseStyle);
    }

    final List<TextSpan> spans = [];
    int start = 0;
    while (true) {
      final int index = lowerText.indexOf(query, start);
      if (index == -1) {
        if (start < text.length) {
          spans.add(TextSpan(text: text.substring(start), style: baseStyle));
        }
        break;
      }
      if (index > start) {
        spans.add(TextSpan(text: text.substring(start, index), style: baseStyle));
      }
      spans.add(TextSpan(
        text: text.substring(index, index + query.length),
        style: baseStyle?.copyWith(
          color: AppTheme.accentPrimary,
          fontWeight: FontWeight.bold,
        ) ?? const TextStyle(color: AppTheme.accentPrimary, fontWeight: FontWeight.bold),
      ));
      start = index + query.length;
    }

    return Text.rich(
      TextSpan(children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _buildThumbnail(SongModel song) {
    if (_artworkCache.containsKey(song.data)) {
      return Image.memory(_artworkCache[song.data]!, cacheWidth: 150, fit: BoxFit.cover);
    }

    return FutureBuilder<Tag?>(
      future: AudioTags.read(song.data),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done && snapshot.data?.pictures.isNotEmpty == true) {
          final bytes = snapshot.data!.pictures.first.bytes;
          _artworkCache[song.data] = bytes;
          return Image.memory(bytes, cacheWidth: 150, fit: BoxFit.cover);
        }
        return Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(color: AppTheme.accentPrimary.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(12)),
          child: const Icon(Icons.music_note, color: Colors.purpleAccent),
        );
      }
    );
  }

  Widget _buildSongTile(SongModel song, List<SongModel> list, int index) {
    return AppTheme.buildGlassContainer(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      opacity: _isBundleMode && _selectedSongs.contains(song) ? 0.15 : 0.05,
      blur: 10.0,
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 12, right: 4, top: 4, bottom: 4),
        dense: true,
        leading: Stack(
          alignment: Alignment.center,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 50,
                height: 50,
                child: _buildThumbnail(song),
              ),
            ),
            if (_isBundleMode && _selectedSongs.contains(song))
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: AppTheme.accentPrimary.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.check_rounded, color: Colors.white, size: 30),
              ),
          ],
        ),
        title: _buildHighlightedText(song.title, AppTheme.textTheme.titleMedium?.copyWith(fontSize: 16)),
        subtitle: _buildHighlightedText(song.artist ?? "Unknown Artist", AppTheme.textTheme.bodyMedium),
        trailing: IconButton(
          icon: Icon(_isBundleMode && _selectedSongs.contains(song) ? Icons.check_circle_rounded : Icons.more_horiz_rounded, color: _isBundleMode && _selectedSongs.contains(song) ? AppTheme.accentPrimary : AppTheme.textSecondary),
          onPressed: () => _isBundleMode && _selectedSongs.isNotEmpty ? _showBulkSongOptions(context, _selectedSongs.toList()) : _showSongOptions(context, song),
        ),
        onLongPress: () {
          setState(() {
            _isBundleMode = true;
            if (_selectedSongs.contains(song)) {
              _selectedSongs.remove(song);
              if (_selectedSongs.isEmpty) _isBundleMode = false;
            } else {
              _selectedSongs.add(song);
            }
          });
        },
        onTap: () {
          _closeMenu();
          if (_isSearching) FocusScope.of(context).unfocus();
          if (_isBundleMode) {
            setState(() {
              if (_selectedSongs.contains(song)) {
                _selectedSongs.remove(song);
                if (_selectedSongs.isEmpty) _isBundleMode = false;
              } else {
                _selectedSongs.add(song);
              }
            });
            return;
          }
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
    return AnimatedContainer(duration: const Duration(milliseconds: 300), height: 6, width: _currentPage == index ? 24 : 6, margin: const EdgeInsets.symmetric(horizontal: 4), decoration: BoxDecoration(color: _currentPage == index ? AppTheme.accentPrimary : Colors.white24, borderRadius: BorderRadius.circular(6)));
  }

  Widget _buildSortItem(int index, String text, SongSortType type, OrderType order) {
    return InkWell(
      onTap: () => _onSortSelected(index, type, order),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        width: double.infinity,
        color: _selectedSortIndex == index ? Colors.deepPurpleAccent.withValues(alpha: 0.2) : null,
        child: Text(text, style: TextStyle(color: _selectedSortIndex == index ? Colors.deepPurpleAccent : Colors.white)),
      ),
    );
  }

  void _showDeleteConfirmationDialog(SongModel song) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: AppTheme.backgroundLight,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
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