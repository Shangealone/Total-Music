import 'package:flutter_test/flutter_test.dart';
import 'package:music_player_new/services/playlist_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'bulk additions preserve order and exclude existing and duplicate IDs',
    () async {
      await PlaylistService.createPlaylist('Favorites');
      await PlaylistService.addSongToPlaylist('Favorites', 1);
      await PlaylistService.addSongsToPlaylist('Favorites', [2, 1, 3, 2]);
      expect((await PlaylistService.getPlaylists())['Favorites'], [1, 2, 3]);
      await PlaylistService.removeSongFromPlaylist('Favorites', 2);
      expect((await PlaylistService.getPlaylists())['Favorites'], [1, 3]);
    },
  );

  test(
    'history preserves recency without duplicates and stays limited to 50',
    () async {
      for (var id = 0; id < 55; id++) {
        await PlaylistService.addSongToHistory(id);
      }
      await PlaylistService.addSongToHistory(54);
      final history = await PlaylistService.getRecentlyPlayed();
      expect(history.length, 50);
      expect(history.first, 54);
      expect(history.last, 5);
      await PlaylistService.addSongToHistory(10);
      final moved = await PlaylistService.getRecentlyPlayed();
      expect(moved.first, 10);
      expect(moved.where((id) => id == 10), hasLength(1));
    },
  );
}
