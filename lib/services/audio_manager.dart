import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'playlist_service.dart';

class AudioManager {
  static final AudioManager _instance = AudioManager._internal();
  factory AudioManager() => _instance;

  final AudioPlayer _player = AudioPlayer();
  ConcatenatingAudioSource? _playlist;

  // Cache to prevent MethodChannel crashes when passing objects to native OS
  final Map<String, SongModel> _songCache = {};

  // Notifiers for UI to listen to
  final ValueNotifier<SongModel?> currentSongNotifier = ValueNotifier(null);
  final ValueNotifier<int?> sleepTimerNotifier = ValueNotifier<int?>(null);
  
  bool isMiniPlayerDismissed = false;

  void dismissMiniPlayer() {
    isMiniPlayerDismissed = true;
    currentSongNotifier.value = null;
    _player.stop();
  }
  
  Timer? _sleepTimer;

  AudioManager._internal() {
    _player.playbackEventStream.listen(
      (event) {},
      onError: (Object e, StackTrace stackTrace) {
        debugPrint('PLAYER ERROR: $e');
      },
    );

    _player.playerStateStream.listen((state) {
      if (state.playing && isMiniPlayerDismissed) {
        isMiniPlayerDismissed = false;
      }
    });

    _player.currentIndexStream.listen((index) {
      if (isMiniPlayerDismissed) return;

      final sequence = _player.sequence;
      
      if (sequence.isEmpty || index == null || index < 0 || index >= sequence.length) return;

      final source = sequence[index];
      final song = songFromTag(source.tag);
      
      if (song != null) {
        currentSongNotifier.value = song;
        PlaylistService.addSongToHistory(song.id);
      }
    });
  }

  AudioPlayer get player => _player;

  // --- SLEEP TIMER FEATURE ---
  void setSleepTimer(int minutes) {
    _sleepTimer?.cancel();
    if (minutes == 0) {
      sleepTimerNotifier.value = null;
      return;
    }
    
    sleepTimerNotifier.value = minutes;
    
    _sleepTimer = Timer(Duration(minutes: minutes), () {
      _player.pause();
      sleepTimerNotifier.value = null;
      debugPrint("Sleep Timer finished: Playback paused.");
    });
  }

  // --- PLAYBACK CONTROL ---
  
  Future<void> playSongList(List<SongModel> songs, int index) async {
    isMiniPlayerDismissed = false;
    for (var song in songs) {
      _songCache[song.id.toString()] = song;
    }

    // Natural playlist songs are NOT tagged as manual
    _playlist = ConcatenatingAudioSource(
      useLazyPreparation: true,
      children: songs.map((s) => _createAudioSource(s, isManual: false)).toList(),
    );
    
    try {
      await _player.setAudioSource(_playlist!, initialIndex: index);
      await _player.play();
    } catch (e) {
      debugPrint("PLAYBACK ERROR: $e");
    }
  }

  // Inserts the song immediately after the current song
  Future<void> playNext(SongModel song) async {
    isMiniPlayerDismissed = false;
    _songCache[song.id.toString()] = song;
    if (_playlist == null) {
      await playSongList([song], 0);
      return;
    }
    final currentIndex = _player.currentIndex ?? 0;
    
    // Tag this as a manual insertion
    await _playlist!.insert(currentIndex + 1, _createAudioSource(song, isManual: true));
  }

  // Smart Add: Finds the end of the manual queue and inserts it there
  Future<void> addToQueue(SongModel song) async {
    isMiniPlayerDismissed = false;
    _songCache[song.id.toString()] = song;
    if (_playlist == null) {
      await playSongList([song], 0);
      return;
    }

    final sequence = _player.sequence;  
    final currentIndex = _player.currentIndex ?? 0;
    
    int insertIndex = currentIndex + 1;
    
    // Scan ahead to bypass already manually queued songs
    while (insertIndex < sequence.length) {
      final item = sequence[insertIndex].tag as MediaItem;
      if (item.extras?['isManual'] == true) {
        insertIndex++; // Skip past this manual song
      } else {
        break; // We hit the natural playlist, stop here!
      }
    }

    // Tag this as a manual insertion and put it at the found index
    await _playlist!.insert(insertIndex, _createAudioSource(song, isManual: true));
  }

  Future<void> removeFromQueue(int index) async {
    if (_playlist != null && index < _playlist!.length) {
      await _playlist!.removeAt(index);
    }
  }

  // Smart Clear: Now ONLY removes songs you manually queued!
  Future<void> clearNextUp() async {
    if (_playlist != null) {
      final sequence = _player.sequence;
      final currentIndex = _player.currentIndex ?? 0;
      
      // Go backwards so indices don't shift while deleting
      for (int i = sequence.length - 1; i > currentIndex; i--) {
        final item = sequence[i].tag as MediaItem;
        if (item.extras?['isManual'] == true) {
          await _playlist!.removeAt(i);
        }
      }
    }
  }

  Future<void> next() async {
    isMiniPlayerDismissed = false;
    if (_playlist != null && _player.hasNext) {
      await _player.seekToNext();
    }
  }

  Future<void> previous() async {
    isMiniPlayerDismissed = false;
    if (_playlist == null) return;
    if (_player.position.inSeconds > 3) {
      await _player.seek(Duration.zero);
    } else if (_player.hasPrevious) {
      await _player.seekToPrevious();
    }
  }

  void toggleShuffle() async {
    if (_playlist != null && _playlist!.length > 1) {
      final enable = !_player.shuffleModeEnabled;
      await _player.setShuffleModeEnabled(enable);
    }
  }

  void cycleLoopMode() async {
    if (_playlist == null) return;
    final current = _player.loopMode;
    final nextMode = current == LoopMode.off
        ? LoopMode.all
        : (current == LoopMode.all ? LoopMode.one : LoopMode.off);
    await _player.setLoopMode(nextMode);
  }

  // --- INTERNAL HELPERS ---
  
  // Now accepts an `isManual` parameter and stores it in the extras map
  AudioSource _createAudioSource(SongModel song, {bool isManual = false}) {
    final bool fileExists = song.data.isNotEmpty && File(song.data).existsSync();
    final Uri audioUri = fileExists
        ? Uri.file(song.data)
        : ((song.id > 0)
            ? Uri.parse("content://media/external/audio/media/${song.id}")
            : Uri.file(song.data));
    final artworkUri = Uri.parse("content://media/external/audio/albumart/${song.albumId}");

    return AudioSource.uri(
      audioUri,
      tag: MediaItem(
        id: song.id.toString(),
        title: song.title,
        artist: song.artist ?? "Unknown Artist",
        album: song.album ?? "Unknown Album",
        artUri: artworkUri,
        // The magic tag that tells the queue logic how to handle this song
        extras: {'isManual': isManual},
      ),
    );
  }

  SongModel createSongModelFromPath(String path, {String? title, String? artist}) {
    final fileName = path.split('/').last.replaceAll(RegExp(r'\.(mp3|m4a|mp4)$'), '');
    return SongModel({
      '_id': -1 * path.hashCode.abs(),
      '_data': path,
      'title': title ?? fileName,
      'artist': artist ?? 'Unknown Artist',
      'album': 'YouTube Downloads',
      'duration': 0,
    });
  }

  SongModel? songFromTag(dynamic tag) {
    if (tag is SongModel) return tag;
    if (tag is MediaItem) {
      return _songCache[tag.id];
    }
    return null;
  }
}