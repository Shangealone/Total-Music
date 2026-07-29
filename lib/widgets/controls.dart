import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import '../services/audio_manager.dart';
import '../theme/app_theme.dart';

class Controls extends StatelessWidget {
  final AudioPlayer audioPlayer;

  const Controls({super.key, required this.audioPlayer});

  @override
  Widget build(BuildContext context) {
    final manager = AudioManager();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          // 1. SHUFFLE (Listen to NATIVE stream)
          StreamBuilder<bool>(
            stream: audioPlayer.shuffleModeEnabledStream,
            builder: (context, snapshot) {
              final isShuffle = snapshot.data ?? false;
              return IconButton(
                iconSize: 28,
                icon: Icon(
                  Icons.shuffle_rounded,
                  color: isShuffle ? AppTheme.accentPrimary : AppTheme.textPrimary,
                ),
                onPressed: manager.toggleShuffle,
              );
            },
          ),

          // 2. PREVIOUS
          IconButton(
            iconSize: 45,
            icon: const Icon(Icons.skip_previous_rounded, color: AppTheme.textPrimary),
            onPressed: manager.previous,
          ),

          // 3. PLAY/PAUSE
          Container(
            width: 80,
            height: 80,
            alignment: Alignment.center,
            child: StreamBuilder<PlayerState>(
              stream: audioPlayer.playerStateStream,
              builder: (context, snapshot) {
                final playing = snapshot.data?.playing ?? false;
                final processingState = snapshot.data?.processingState;

                if (processingState == ProcessingState.loading ||
                    processingState == ProcessingState.buffering) {
                  return const SizedBox(
                    width: 50,
                    height: 50,
                    child: CircularProgressIndicator(
                      color: AppTheme.accentPrimary,
                      strokeWidth: 4,
                    ),
                  );
                }
                return GestureDetector(
                  onTap: playing ? audioPlayer.pause : audioPlayer.play,
                  child: Icon(
                    playing
                        ? Icons.pause_circle_rounded
                        : Icons.play_circle_rounded,
                    color: AppTheme.textPrimary,
                    size: 80,
                  ),
                );
              },
            ),
          ),

          // 4. NEXT
          IconButton(
            iconSize: 45,
            icon: const Icon(Icons.skip_next_rounded, color: AppTheme.textPrimary),
            onPressed: manager.next,
          ),

          // 5. LOOP (Listen to NATIVE stream)
          StreamBuilder<LoopMode>(
            stream: audioPlayer.loopModeStream,
            builder: (context, snapshot) {
              final loopMode = snapshot.data ?? LoopMode.off;
              IconData icon;
              Color color;
              switch (loopMode) {
                case LoopMode.off:
                  icon = Icons.repeat_rounded;
                  color = AppTheme.textPrimary;
                  break;
                case LoopMode.all:
                  icon = Icons.repeat_rounded;
                  color = AppTheme.accentPrimary;
                  break;
                case LoopMode.one:
                  icon = Icons.repeat_one_rounded;
                  color = AppTheme.accentPrimary;
                  break;
              }
              return IconButton(
                iconSize: 28,
                icon: Icon(icon, color: color),
                onPressed: manager.cycleLoopMode,
              );
            },
          ),
        ],
      ),
    );
  }
}
