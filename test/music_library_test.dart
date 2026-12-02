import 'package:flutter_test/flutter_test.dart';
import 'package:music_player_new/services/music_library.dart';
import 'package:on_audio_query/on_audio_query.dart';

class FakeAudioQuery extends OnAudioQuery {
  int songCalls = 0;

  @override
  Future<List<SongModel>> querySongs({
    SongSortType? sortType,
    OrderType? orderType,
    UriType? uriType,
    bool? ignoreCase,
    String? path,
  }) async {
    songCalls++;
    return [];
  }
}

void main() {
  test(
    'library screens share scans while sort changes and refresh stay fresh',
    () async {
      final query = FakeAudioQuery();
      final library = MusicLibrary(query: query);
      await Future.wait([
        library.querySongs(),
        library.querySongs(sortType: SongSortType.TITLE),
      ]);
      expect(query.songCalls, 1);
      await library.querySongs(sortType: SongSortType.DATE_ADDED);
      expect(query.songCalls, 2);
      await library.querySongs();
      expect(query.songCalls, 2);
      library.invalidate();
      await library.querySongs();
      expect(query.songCalls, 3);
    },
  );
}
