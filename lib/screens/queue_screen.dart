import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:on_audio_query/on_audio_query.dart';
import '../services/audio_manager.dart';

class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final manager = AudioManager();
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
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        "Queue",
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => manager.clearNextUp(),
                        icon: const Icon(Icons.clear_all, color: Colors.redAccent, size: 20),
                        label: const Text("Clear All", style: TextStyle(color: Colors.redAccent)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // CONTROLS ROW
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.05),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        StreamBuilder<bool>(
                          stream: player.shuffleModeEnabledStream,
                          builder: (context, snapshot) {
                            final isShuffle = snapshot.data ?? false;
                            return IconButton(
                              icon: Icon(Icons.shuffle,
                                  color: isShuffle ? Colors.deepPurpleAccent : Colors.white),
                              onPressed: manager.toggleShuffle,
                            );
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.skip_previous, color: Colors.white),
                          onPressed: manager.previous,
                        ),
                        StreamBuilder<PlayerState>(
                          stream: player.playerStateStream,
                          builder: (context, snapshot) {
                            final playing = snapshot.data?.playing ?? false;
                            return Container(
                              decoration: const BoxDecoration(
                                  shape: BoxShape.circle, color: Colors.deepPurpleAccent),
                              child: IconButton(
                                icon: Icon(playing ? Icons.pause : Icons.play_arrow,
                                    color: Colors.white),
                                onPressed: () => playing ? player.pause() : player.play(),
                              ),
                            );
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.skip_next, color: Colors.white),
                          onPressed: manager.next,
                        ),
                        StreamBuilder<LoopMode>(
                          stream: player.loopModeStream,
                          builder: (context, snapshot) {
                            final loopMode = snapshot.data ?? LoopMode.off;
                            var color = loopMode == LoopMode.off ? Colors.white : Colors.deepPurpleAccent;
                            var icon = loopMode == LoopMode.one ? Icons.repeat_one : Icons.repeat;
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
              child: StreamBuilder<SequenceState?>(
                stream: player.sequenceStateStream,
                builder: (context, snapshot) {
                  final state = snapshot.data;
                  if (state == null || state.sequence.isEmpty) {
                    return const Center(
                      child: Text("Queue is empty",
                          style: TextStyle(color: Colors.white54)),
                    );
                  }

                  final sequence = state.sequence;
                  final int currentIndex = state.currentIndex ?? 0;

                  SongModel? getSong(dynamic tag) => manager.songFromTag(tag);

                  final currentSong = getSong(sequence[currentIndex].tag);
                  final nextUpList = sequence.skip(currentIndex + 1).take(5).toList();

                  return ListView(
                    padding: const EdgeInsets.only(bottom: 100),
                    children: [
                      if (currentSong != null) ...[
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                          child: Text(
                            "Now Playing",
                            style: TextStyle(
                                color: Colors.deepPurpleAccent,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                        _buildQueueTile(currentSong, isPlaying: true),
                      ],

                      const SizedBox(height: 20),

                      if (nextUpList.isNotEmpty) ...[
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                          child: Row(
                            children: [
                              Text("Next Up",
                                  style: TextStyle(
                                      color: Colors.grey, fontWeight: FontWeight.bold)),
                              Spacer(),
                              // Cleaned up: No more confusing "400 songs in queue" text!
                            ],
                          ),
                        ),
                        ...nextUpList.asMap().entries.map((entry) {
                          final int relativeIndex = entry.key;
                          final item = entry.value;
                          final int absoluteIndex = currentIndex + 1 + relativeIndex;

                          final song = getSong(item.tag);
                          if (song == null) return const SizedBox.shrink();

                          return Dismissible(
                            key: Key("${song.id}_$absoluteIndex"),
                            direction: DismissDirection.endToStart,
                            background: Container(
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.only(right: 20),
                              margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 16),
                              decoration: BoxDecoration(
                                color: Colors.redAccent.withOpacity(0.2),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(Icons.delete_outline, color: Colors.redAccent),
                            ),
                            onDismissed: (direction) {
                              manager.removeFromQueue(absoluteIndex);
                            },
                            child: _buildQueueTile(song, isPlaying: false),
                          );
                        }).toList(),
                      ],
                    ],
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
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: isPlaying
            ? Colors.deepPurpleAccent.withOpacity(0.2)
            : Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isPlaying ? Colors.deepPurpleAccent : Colors.white.withOpacity(0.05),
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        dense: true,
        leading: QueryArtworkWidget(
          id: song.id,
          type: ArtworkType.AUDIO,
          artworkWidth: 45,
          artworkHeight: 45,
          artworkBorder: BorderRadius.circular(8),
          nullArtworkWidget: Container(
            width: 45,
            height: 45,
            decoration:
                BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(8)),
            child: const Icon(Icons.music_note, color: Colors.white),
          ),
        ),
        title: Text(
          song.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isPlaying ? Colors.deepPurpleAccent : Colors.white,
            fontSize: 15,
          ),
        ),
        subtitle: Text(
          song.artist ?? "Unknown",
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: Colors.grey[400], fontSize: 13),
        ),
        trailing: isPlaying
            ? const Icon(Icons.graphic_eq, color: Colors.deepPurpleAccent, size: 20)
            : null,
      ),
    );
  }
}