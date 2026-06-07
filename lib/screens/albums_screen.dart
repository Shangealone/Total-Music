import 'package:flutter/material.dart';
import 'package:on_audio_query/on_audio_query.dart';
import '../services/audio_manager.dart';
import 'now_playing_screen.dart';

class AlbumsScreen extends StatelessWidget {
  final OnAudioQuery _audioQuery = OnAudioQuery();

  AlbumsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 20),
            child: Text(
              "Albums",
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),
        ),
        FutureBuilder<List<AlbumModel>>(
          future: _audioQuery.queryAlbums(
            sortType: AlbumSortType.ALBUM,
            orderType: OrderType.ASC_OR_SMALLER,
            uriType: UriType.EXTERNAL,
            ignoreCase: true,
          ),
          builder: (context, item) {
            if (item.data == null || item.data!.isEmpty)
              return const SliverToBoxAdapter(
                child: Center(
                  child: Text(
                    "No albums found",
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              );

            return SliverList(
              delegate: SliverChildBuilderDelegate((context, index) {
                final album = item.data![index];
                return Container(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.05),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white.withOpacity(0.05)),
                  ),
                  child: ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    leading: QueryArtworkWidget(
                      id: album.id,
                      type: ArtworkType.ALBUM, // Fetch Album Art
                      artworkWidth: 45,
                      artworkHeight: 45,
                      artworkBorder: BorderRadius.circular(8),
                      nullArtworkWidget: Container(
                        width: 45,
                        height: 45,
                        decoration: BoxDecoration(
                          color: Colors.deepPurpleAccent.withOpacity(0.5),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.album, color: Colors.white),
                      ),
                    ),
                    title: Text(
                      album.album,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      album.artist ?? "Unknown",
                      style: const TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                    trailing: const Icon(
                      Icons.arrow_forward_ios,
                      color: Colors.white30,
                      size: 14,
                    ),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => AlbumDetailScreen(album: album),
                        ),
                      );
                    },
                  ),
                );
              }, childCount: item.data!.length),
            );
          },
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 120)),
      ],
    );
  }
}

// --- SUB SCREEN: SONGS IN ALBUM ---
class AlbumDetailScreen extends StatelessWidget {
  final AlbumModel album;
  const AlbumDetailScreen({super.key, required this.album});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(album.album, style: const TextStyle(color: Colors.white)),
        backgroundColor: Colors.transparent,
        iconTheme: const IconThemeData(color: Colors.white),
        elevation: 0,
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF300040), Color(0xFF000000)],
          ),
        ),
        child: FutureBuilder<List<SongModel>>(
          // Query songs by ALBUM_ID
          future: OnAudioQuery().queryAudiosFrom(
            AudiosFromType.ALBUM_ID,
            album.id,
          ),
          builder: (context, item) {
            if (item.data == null || item.data!.isEmpty)
              return const Center(
                child: CircularProgressIndicator(color: Colors.white),
              );

            return ListView.builder(
              padding: const EdgeInsets.only(top: 100, bottom: 20),
              itemCount: item.data!.length,
              itemBuilder: (context, index) {
                final song = item.data![index];
                return Container(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.05),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ListTile(
                    leading: QueryArtworkWidget(
                      id: song.id,
                      type: ArtworkType.AUDIO,
                      artworkWidth: 45,
                      artworkHeight: 45,
                      artworkBorder: BorderRadius.circular(8),
                      nullArtworkWidget: Container(
                        width: 45,
                        height: 45,
                        decoration: BoxDecoration(
                          color: Colors.deepPurpleAccent.withOpacity(0.5),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(
                          Icons.music_note,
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
                      AudioManager().playSongList(item.data!, index);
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
            );
          },
        ),
      ),
    );
  }
}