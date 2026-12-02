import '../services/music_library.dart';
import '../widgets/cached_artwork.dart';
import 'package:flutter/material.dart';
import 'package:on_audio_query/on_audio_query.dart';
import '../services/audio_manager.dart';
import 'now_playing_screen.dart';
import '../theme/app_theme.dart';
import '../utils/responsive.dart';

class AlbumsScreen extends StatelessWidget {
  const AlbumsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
            child: Text("Albums", style: AppTheme.textTheme.displayMedium),
          ),
        ),
        FutureBuilder<List<AlbumModel>>(
          future: MusicLibrary.instance.queryAlbums(
            sortType: AlbumSortType.ALBUM,
            orderType: OrderType.ASC_OR_SMALLER,
            uriType: UriType.EXTERNAL,
            ignoreCase: true,
          ),
          builder: (context, item) {
            if (item.data == null || item.data!.isEmpty) {
              return const SliverToBoxAdapter(
                child: Center(
                  child: Text(
                    "No albums found",
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              );
            }

            return SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: Responsive.getGridCrossAxisCount(
                  context,
                  mobile: 1,
                  tablet: 2,
                  desktop: 3,
                ),
                mainAxisExtent: 75,
              ),
              delegate: SliverChildBuilderDelegate((context, index) {
                final album = item.data![index];
                return AppTheme.buildGlassContainer(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 5,
                  ),
                  borderRadius: 16,
                  opacity: 0.05,
                  child: ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    leading: CachedArtwork(
                      id: album.id,
                      type: ArtworkType.ALBUM, // Fetch Album Art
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
                          Icons.album_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    title: Text(
                      album.album,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.textTheme.titleMedium?.copyWith(
                        fontSize: 16,
                      ),
                    ),
                    subtitle: Text(
                      album.artist ?? "Unknown",
                      style: AppTheme.textTheme.bodyMedium,
                    ),
                    trailing: const Icon(
                      Icons.arrow_forward_ios,
                      color: AppTheme.textMuted,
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
        title: Text(album.album, style: AppTheme.textTheme.titleLarge),
        backgroundColor: Colors.transparent,
        iconTheme: const IconThemeData(color: AppTheme.textPrimary),
        elevation: 0,
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: AppTheme.primaryGradient),
        child: FutureBuilder<List<SongModel>>(
          // Query songs by ALBUM_ID
          future: MusicLibrary.instance.queryAudiosFrom(
            AudiosFromType.ALBUM_ID,
            album.id,
          ),
          builder: (context, item) {
            if (item.data == null || item.data!.isEmpty) {
              return const Center(
                child: CircularProgressIndicator(color: Colors.white),
              );
            }

            return GridView.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: Responsive.getGridCrossAxisCount(
                  context,
                  mobile: 1,
                  tablet: 2,
                  desktop: 3,
                ),
                mainAxisExtent: 75,
              ),
              padding: const EdgeInsets.only(top: 100, bottom: 20),
              itemCount: item.data!.length,
              itemBuilder: (context, index) {
                final song = item.data![index];
                return AppTheme.buildGlassContainer(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 5,
                  ),
                  borderRadius: 12,
                  opacity: 0.05,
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
                          color: AppTheme.accentPrimary.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(
                          Icons.music_note_rounded,
                          color: AppTheme.accentPrimary,
                        ),
                      ),
                    ),
                    title: Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.textTheme.titleMedium?.copyWith(
                        fontSize: 15,
                      ),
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
