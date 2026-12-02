import '../widgets/cached_artwork.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:on_audio_query/on_audio_query.dart';
import '../services/audio_manager.dart';
import '../screens/now_playing_screen.dart';
import '../theme/app_theme.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, this.audioManager});
  final AudioManager? audioManager;

  @override
  Widget build(BuildContext context) {
    final manager = audioManager ?? AudioManager();
    return ValueListenableBuilder<SongModel?>(
      valueListenable: manager.currentSongNotifier,
      builder: (context, song, child) {
        if (song == null) return const SizedBox.shrink();

        return Dismissible(
          key: ValueKey('mini_player_${song.id}'),
          direction: DismissDirection.down,
          confirmDismiss: (_) async {
            manager.dismissMiniPlayer();
            return true;
          },
          child: GestureDetector(
            onTap: () {
              Navigator.push(
                context,
                PageRouteBuilder(
                  pageBuilder: (_, _, _) => const NowPlayingScreen(),
                  transitionsBuilder: (_, a, _, c) =>
                      FadeTransition(opacity: a, child: c),
                  transitionDuration: const Duration(milliseconds: 400),
                ),
              );
            },
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: AppTheme.buildGlassContainer(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  borderRadius: 30, // Pill shape
                  surfaceColor: AppTheme.backgroundLight,
                  child: SizedBox(
                    height: 56, // Slightly taller for proportion
                    child: Row(
                      children: [
                        RepaintBoundary(
                          child: Hero(
                            tag: 'artwork_${song.id}',
                            child: Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: AppTheme.accentPrimary.withValues(
                                      alpha: 0.3,
                                    ),
                                    blurRadius: 10,
                                  ),
                                ],
                              ),
                              child: ClipOval(
                                child: CachedArtwork(
                                  id: song.id,
                                  type: ArtworkType.AUDIO,
                                  artworkWidth: 46,
                                  artworkHeight: 46,
                                  artworkQuality: FilterQuality.high,
                                  nullArtworkWidget: Container(
                                    width: 46,
                                    height: 46,
                                    decoration: const BoxDecoration(
                                      color: AppTheme.backgroundLight,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.music_note_rounded,
                                      color: AppTheme.accentPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                song.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.textTheme.titleMedium?.copyWith(
                                  fontSize: 16,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                song.artist ?? "Unknown",
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                        StreamBuilder<PlayerState>(
                          stream: manager.player.playerStateStream,
                          builder: (context, snapshot) {
                            final playing = snapshot.data?.playing ?? false;
                            return IconButton(
                              icon: Icon(
                                playing
                                    ? Icons.pause_circle_rounded
                                    : Icons.play_circle_rounded,
                                color: AppTheme.textPrimary,
                                size: 38,
                              ),
                              onPressed: () {
                                if (playing) {
                                  manager.player.pause();
                                } else {
                                  manager.player.play();
                                }
                              },
                            );
                          },
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.skip_next_rounded,
                            color: AppTheme.textSecondary,
                            size: 28,
                          ),
                          onPressed: manager.next,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
