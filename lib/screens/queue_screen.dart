import '../widgets/cached_artwork.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:on_audio_query/on_audio_query.dart';
import '../services/audio_manager.dart';
import '../theme/app_theme.dart';

class QueueScreen extends StatefulWidget {
  const QueueScreen({super.key, this.audioManager});
  final AudioManager? audioManager;

  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends State<QueueScreen> {
  bool isQueueExpanded = false;
  AudioManager get _manager => widget.audioManager ?? AudioManager();
  // Native playback events also report unchanged queue state. Only rebuild
  // this page when its displayed sequence or current item actually changes.
  late final Stream<SequenceState> _queueStates = _manager
      .player
      .sequenceStateStream
      .distinct(
        (previous, next) =>
            identical(previous.sequence, next.sequence) &&
            previous.currentIndex == next.currentIndex,
      );

  @override
  Widget build(BuildContext context) {
    final manager = _manager;
    final player = manager.player;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Column(
          children: [
            // --- HEADER & CONTROLS ---
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("Queue", style: AppTheme.textTheme.displayMedium),
                  const SizedBox(height: 20),

                  // CONTROLS ROW
                  AppTheme.buildGlassContainer(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 10,
                    ),
                    borderRadius: 16,
                    opacity: 0.1,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        StreamBuilder<bool>(
                          stream: player.shuffleModeEnabledStream,
                          builder: (context, snapshot) {
                            final isShuffle = snapshot.data ?? false;
                            return IconButton(
                              icon: Icon(
                                Icons.shuffle_rounded,
                                color: isShuffle
                                    ? AppTheme.accentPrimary
                                    : AppTheme.textPrimary,
                              ),
                              onPressed: manager.toggleShuffle,
                            );
                          },
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.skip_previous_rounded,
                            color: Colors.white,
                          ),
                          onPressed: manager.previous,
                        ),
                        StreamBuilder<PlayerState>(
                          stream: player.playerStateStream,
                          builder: (context, snapshot) {
                            final playing = snapshot.data?.playing ?? false;
                            return Container(
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppTheme.accentPrimary,
                              ),
                              child: IconButton(
                                icon: Icon(
                                  playing
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  color: AppTheme.textPrimary,
                                ),
                                onPressed: () =>
                                    playing ? player.pause() : player.play(),
                              ),
                            );
                          },
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.skip_next_rounded,
                            color: Colors.white,
                          ),
                          onPressed: manager.next,
                        ),
                        StreamBuilder<LoopMode>(
                          stream: player.loopModeStream,
                          builder: (context, snapshot) {
                            final loopMode = snapshot.data ?? LoopMode.off;
                            var color = loopMode == LoopMode.off
                                ? AppTheme.textPrimary
                                : AppTheme.accentPrimary;
                            var icon = loopMode == LoopMode.one
                                ? Icons.repeat_one_rounded
                                : Icons.repeat_rounded;
                            return IconButton(
                              icon: Icon(icon, color: color),
                              onPressed: manager.cycleLoopMode,
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // --- QUEUE LIST ---
            Expanded(
              child: StreamBuilder<SequenceState>(
                stream: _queueStates,
                initialData: player.sequenceState,
                builder: (context, snapshot) {
                  final state = snapshot.data;
                  if (state == null || state.sequence.isEmpty) {
                    return const Center(
                      child: Text(
                        "Queue is empty",
                        style: TextStyle(color: Colors.white54),
                      ),
                    );
                  }

                  final sequence = state.sequence;
                  final int currentIndex = state.currentIndex ?? 0;

                  SongModel? getSong(dynamic tag) => manager.songFromTag(tag);

                  final currentSong = getSong(sequence[currentIndex].tag);
                  final nextUpCount = sequence.length - currentIndex - 1;
                  final nextUpList = sequence
                      .skip(currentIndex + 1)
                      .take(isQueueExpanded ? 20 : 5)
                      .toList();

                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 800),
                      child: ListView(
                        padding: const EdgeInsets.only(bottom: 100),
                        children: [
                          if (currentSong != null) ...[
                            const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 10,
                              ),
                              child: Text(
                                "Now Playing",
                                style: TextStyle(
                                  color: Colors.deepPurpleAccent,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            _buildQueueTile(currentSong, isPlaying: true),
                          ],

                          const SizedBox(height: 20),

                          if (nextUpList.isNotEmpty) ...[
                            const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  Text(
                                    "Next Up",
                                    style: TextStyle(
                                      color: Colors.grey,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Spacer(),
                                ],
                              ),
                            ),
                            ...nextUpList.asMap().entries.map((entry) {
                              final int relativeIndex = entry.key;
                              final item = entry.value;
                              final int absoluteIndex =
                                  currentIndex + 1 + relativeIndex;

                              final song = getSong(item.tag);
                              if (song == null) return const SizedBox.shrink();

                              return _LongPressPopDeleteTile(
                                key: Key("${song.id}_$absoluteIndex"),
                                onDelete: () {
                                  manager.removeFromQueue(absoluteIndex);
                                },
                                child: _buildQueueTile(song, isPlaying: false),
                              );
                            }),
                            if (nextUpCount > 5) ...[
                              const SizedBox(height: 16),
                              Center(
                                child: TextButton.icon(
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 24,
                                      vertical: 12,
                                    ),
                                    backgroundColor: AppTheme.accentPrimary
                                        .withValues(alpha: 0.15),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      isQueueExpanded = !isQueueExpanded;
                                    });
                                  },
                                  icon: Icon(
                                    isQueueExpanded
                                        ? Icons.expand_less_rounded
                                        : Icons.expand_more_rounded,
                                    color: AppTheme.accentPrimary,
                                  ),
                                  label: Text(
                                    isQueueExpanded ? "Show Less" : "Show More",
                                    style: const TextStyle(
                                      color: AppTheme.accentPrimary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQueueTile(SongModel song, {required bool isPlaying}) {
    return AppTheme.buildGlassContainer(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      borderRadius: 12,
      opacity: isPlaying ? 0.2 : 0.05,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        dense: true,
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
              color: Colors.white10,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.music_note_rounded, color: Colors.white),
          ),
        ),
        title: Text(
          song.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.textTheme.titleMedium?.copyWith(
            color: isPlaying ? AppTheme.accentPrimary : AppTheme.textPrimary,
            fontSize: 15,
          ),
        ),
        subtitle: Text(
          song.artist ?? "Unknown",
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.textTheme.bodyMedium,
        ),
        trailing: isPlaying
            ? const Icon(
                Icons.graphic_eq_rounded,
                color: AppTheme.accentPrimary,
                size: 20,
              )
            : null,
      ),
    );
  }
}

class _LongPressPopDeleteTile extends StatefulWidget {
  final VoidCallback onDelete;
  final Widget child;

  const _LongPressPopDeleteTile({
    required super.key,
    required this.onDelete,
    required this.child,
  });

  @override
  State<_LongPressPopDeleteTile> createState() =>
      _LongPressPopDeleteTileState();
}

class _LongPressPopDeleteTileState extends State<_LongPressPopDeleteTile>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
    );
    _scaleAnimation = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.08), weight: 50),
      TweenSequenceItem(tween: Tween(begin: 1.08, end: 0.0), weight: 50),
    ]).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleLongPress() async {
    await _controller.forward();
    if (mounted) {
      widget.onDelete();
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onLongPress: _handleLongPress,
      behavior: HitTestBehavior.opaque,
      child: ScaleTransition(scale: _scaleAnimation, child: widget.child),
    );
  }
}
