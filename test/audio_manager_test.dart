import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:music_player_new/services/audio_manager.dart';
import 'package:on_audio_query/on_audio_query.dart';

class FakeAudioPlayer implements AudioPlayer {
  int loads = 0;
  int plays = 0;
  int batchInserts = 0;
  @override
  int? currentIndex;
  @override
  List<IndexedAudioSource> sequence = [];

  @override
  Stream<PlaybackEvent> get playbackEventStream => const Stream.empty();
  @override
  Stream<PlayerState> get playerStateStream => const Stream.empty();
  @override
  Stream<int?> get currentIndexStream => const Stream.empty();

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> sources, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async {
    loads++;
    sequence = sources.cast<IndexedAudioSource>().toList();
    currentIndex = initialIndex;
    return const Duration(minutes: 3);
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    if (index != null) currentIndex = index;
  }

  @override
  Future<void> play() async {
    plays++;
  }

  @override
  Future<void> insertAudioSource(int index, AudioSource source) async {
    sequence.insert(index, source as IndexedAudioSource);
  }

  @override
  Future<void> insertAudioSources(int index, List<AudioSource> sources) async {
    batchInserts++;
    sequence.insertAll(index, sources.cast<IndexedAudioSource>());
  }

  @override
  Future<void> removeAudioSourceAt(int index) async {
    sequence.removeAt(index);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SongModel song(int id) => SongModel({
  '_id': id,
  '_data': '/music/song$id.mp3',
  'title': 'Song $id',
  'artist': 'Artist',
});

void main() {
  test(
    'reuses loaded playlists, but detects a list edited by its screen',
    () async {
      final player = FakeAudioPlayer();
      final manager = AudioManager.withPlayer(player);
      final songs = [song(1), song(2), song(3)];
      await manager.playSongList(songs, 0);
      await manager.playSongList(List.of(songs), 2);
      expect(player.loads, 1);
      expect(player.currentIndex, 2);
      expect(player.plays, 2);
      songs.removeAt(0);
      await manager.playSongList(songs, 0);
      expect(player.loads, 2);
      expect((player.sequence.first.tag as MediaItem).id, '2');
    },
  );

  test(
    'batch queue insertions preserve manual order and smart clear behavior',
    () async {
      final player = FakeAudioPlayer();
      final manager = AudioManager.withPlayer(player);
      await manager.playSongList([song(1), song(2), song(3)], 0);
      await manager.addSongsToQueue([song(4), song(5)]);
      await manager.addToQueue(song(6));
      List<String> ids() => player.sequence
          .map((source) => (source.tag as MediaItem).id)
          .toList();
      expect(ids(), ['1', '4', '5', '6', '2', '3']);
      expect(player.batchInserts, 2);
      await manager.clearNextUp();
      expect(ids(), ['1', '2', '3']);
      await manager.playNext(song(7));
      expect(ids(), ['1', '7', '2', '3']);
      expect(manager.songFromTag(player.sequence[1].tag)?.id, 7);
    },
  );

  test('invalid selections leave playback unchanged', () async {
    final player = FakeAudioPlayer();
    final manager = AudioManager.withPlayer(player);
    await manager.playSongList([], 0);
    await manager.playSongList([song(1)], 2);
    expect(player.loads, 0);
    expect(player.plays, 0);
  });
}
