import 'dart:io';
import 'package:flutter/material.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';
import 'package:permission_handler/permission_handler.dart';

class YoutubeDownloadScreen extends StatefulWidget {
  const YoutubeDownloadScreen({super.key});

  @override
  State<YoutubeDownloadScreen> createState() => _YoutubeDownloadScreenState();
}

class _YoutubeDownloadScreenState extends State<YoutubeDownloadScreen> {
  final TextEditingController _searchController = TextEditingController();
  final YoutubeExplode _yt = YoutubeExplode();
  YoutubePlayerController? _playerController;
  
  // State Management
  List<Video> _searchResults = [];
  bool _isSearching = false;
  Video? _selectedVideo;
  
  // Download State
  bool _isDownloading = false;
  String _statusMessage = "";
  double _downloadProgress = 0.0;

  // 1. Search YouTube natively
  Future<void> _performSearch() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;

    setState(() {
      _isSearching = true;
      _searchResults = [];
      _selectedVideo = null;
      _statusMessage = "";
    });

    try {
      // Fetch top 10 results from YouTube
      final results = await _yt.search.search(query);
      
      setState(() {
        _searchResults = results.take(10).toList();
        _isSearching = false;
      });
    } catch (e) {
      setState(() {
        _isSearching = false;
        _statusMessage = "Error searching YouTube: $e";
      });
    }
  }

  // 2. Select a video from the list to preview
  void _selectVideo(Video video) {
    FocusScope.of(context).unfocus(); // Hide keyboard
    
    setState(() {
      _selectedVideo = video;
      _statusMessage = "Ready to download!";
      _playerController = YoutubePlayerController.fromVideoId(
        videoId: video.id.value,
        autoPlay: false,
        params: const YoutubePlayerParams(
          showControls: true,
          showFullscreenButton: true,
        ),
      );
    });
  }

  // 3. Close preview and go back to search results
  void _closePreview() {
    _playerController?.close();
    setState(() {
      _selectedVideo = null;
      _playerController = null;
      _statusMessage = "";
      _downloadProgress = 0.0;
    });
  }

  // 4. Safely request permissions and download the MP3
  Future<void> _downloadAudio() async {
    if (_selectedVideo == null) return;

    var status = await Permission.manageExternalStorage.status;
    if (!status.isGranted) {
      status = await Permission.manageExternalStorage.request();
    }
    if (!status.isGranted) {
      status = await Permission.storage.request();
    }

    if (!status.isGranted) {
      setState(() => _statusMessage = "Storage permission denied.");
      return;
    }

    setState(() {
      _isDownloading = true;
      _statusMessage = "Connecting to audio stream...";
      _downloadProgress = 0.0;
    });

    try {
      _playerController?.pauseVideo();

      final manifest = await _yt.videos.streamsClient.getManifest(_selectedVideo!.id);
      final audioStreamInfo = manifest.audioOnly.withHighestBitrate();

      final cleanTitle = _selectedVideo!.title.replaceAll(RegExp(r'[^\w\s\-.]'), '');
      final Directory downloadDir = Directory('/storage/emulated/0/Download');
      
      if (!await downloadDir.exists()) {
        await downloadDir.create(recursive: true);
      }
      
      final File file = File('${downloadDir.path}/$cleanTitle.mp3');
      if (await file.exists()) {
        await file.delete(); 
      }

      final stream = _yt.videos.streamsClient.get(audioStreamInfo);
      final fileStream = file.openWrite(mode: FileMode.write);

      int downloadedBytes = 0;
      final totalBytes = audioStreamInfo.size.totalBytes;

      await for (final data in stream) {
        downloadedBytes += data.length;
        fileStream.add(data);
        
        setState(() {
          _downloadProgress = downloadedBytes / totalBytes;
          _statusMessage = "Downloading Audio: ${(_downloadProgress * 100).toStringAsFixed(0)}%";
        });
      }

      await fileStream.flush();
      await fileStream.close();

      setState(() {
        _isDownloading = false;
        _statusMessage = "Success! Saved '$cleanTitle.mp3' to Downloads.";
      });
      
    } catch (e) {
      setState(() {
        _isDownloading = false;
        _statusMessage = "Error downloading: Make sure you have an active internet connection.";
        debugPrint(e.toString());
      });
    }
  }

  @override
  void dispose() {
    _playerController?.close();
    _yt.close();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Column(
        children: [
          // HEADER & SEARCH BAR
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "YT Browser",
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          hintText: "Search for a song or artist...",
                          hintStyle: const TextStyle(color: Colors.white30),
                          filled: true,
                          fillColor: Colors.white.withOpacity(0.05),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                          prefixIcon: const Icon(Icons.search, color: Colors.deepPurpleAccent),
                        ),
                        onSubmitted: (_) => _performSearch(),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // MAIN CONTENT AREA
          Expanded(
            child: _selectedVideo != null 
                ? _buildPlayerView() 
                : _buildSearchResults(),
          ),
        ],
      ),
    );
  }

  // --- VIEW 1: SEARCH RESULTS LIST ---
  Widget _buildSearchResults() {
    if (_isSearching) {
      return const Center(child: CircularProgressIndicator(color: Colors.deepPurpleAccent));
    }

    if (_searchResults.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.youtube_searched_for, size: 64, color: Colors.white.withOpacity(0.2)),
            const SizedBox(height: 16),
            Text("Search YouTube to download MP3s", style: TextStyle(color: Colors.white.withOpacity(0.5))),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      itemCount: _searchResults.length,
      itemBuilder: (context, index) {
        final video = _searchResults[index];
        return GestureDetector(
          onTap: () => _selectVideo(video),
          child: Container(
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.05),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                // Thumbnail
                ClipRRect(
                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(12)),
                  child: Image.network(
                    video.thumbnails.mediumResUrl,
                    width: 120,
                    height: 90,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 12),
                // Details
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          video.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          video.author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white54, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // --- VIEW 2: PLAYER & DOWNLOADER ---
  Widget _buildPlayerView() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Back Button
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _isDownloading ? null : _closePreview,
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              label: const Text("Back to Results", style: TextStyle(color: Colors.white)),
            ),
          ),
          const SizedBox(height: 10),

          // Modern Player
          if (_playerController != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: YoutubePlayer(
                controller: _playerController!,
                aspectRatio: 16 / 9,
              ),
            ),
          const SizedBox(height: 20),

          // Video Title
          Text(
            _selectedVideo!.title,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
          ),
          const SizedBox(height: 20),
          
          // Download Button
          ElevatedButton.icon(
            onPressed: _isDownloading ? null : _downloadAudio,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.deepPurpleAccent,
              disabledBackgroundColor: Colors.deepPurpleAccent.withOpacity(0.3),
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: _isDownloading 
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.download, color: Colors.white),
            label: Text(
              _isDownloading ? "Extracting..." : "Download MP3", 
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)
            ),
          ),
          const SizedBox(height: 20),
          
          // Status Tracker
          if (_statusMessage.isNotEmpty) ...[
            Text(
              _statusMessage,
              style: TextStyle(
                color: _statusMessage.contains("Error") || _statusMessage.contains("denied") 
                    ? Colors.redAccent 
                    : Colors.grey[400], 
                fontSize: 14
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
          ],
          
          if (_isDownloading && _downloadProgress > 0)
            LinearProgressIndicator(
              value: _downloadProgress,
              color: Colors.deepPurpleAccent,
              backgroundColor: Colors.white.withOpacity(0.1),
              borderRadius: BorderRadius.circular(4),
            ),
        ],
      ),
    );
  }
}