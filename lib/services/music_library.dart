import 'package:on_audio_query/on_audio_query.dart';

import 'async_query_cache.dart';
import 'song_artwork_cache.dart';

class MusicLibrary {
  MusicLibrary({OnAudioQuery? query}) : _query = query ?? OnAudioQuery();
  static final instance = MusicLibrary();
  final OnAudioQuery _query;
  final _cache = AsyncQueryCache();

  void invalidate() => _cache.clear();

  static List<SongModel> _registerSongs(List<SongModel> songs) {
    for (final song in songs) {
      SongArtworkCache.registerFilePath(song.id, song.data);
    }
    return songs;
  }

  Future<List<SongModel>> querySongs({
    SongSortType? sortType,
    OrderType orderType = OrderType.ASC_OR_SMALLER,
    UriType uriType = UriType.EXTERNAL,
    bool ignoreCase = true,
  }) => _cache.get(
    ('songs', sortType ?? SongSortType.TITLE, orderType, uriType, ignoreCase),
    () async => _registerSongs(
      await _query.querySongs(
        sortType: sortType ?? SongSortType.TITLE,
        orderType: orderType,
        uriType: uriType,
        ignoreCase: ignoreCase,
      ),
    ),
  );

  Future<List<AlbumModel>> queryAlbums({
    AlbumSortType sortType = AlbumSortType.ALBUM,
    OrderType orderType = OrderType.ASC_OR_SMALLER,
    UriType uriType = UriType.EXTERNAL,
    bool ignoreCase = true,
  }) => _cache.get(
    ('albums', sortType, orderType, uriType, ignoreCase),
    () => _query.queryAlbums(
      sortType: sortType,
      orderType: orderType,
      uriType: uriType,
      ignoreCase: ignoreCase,
    ),
  );

  Future<List<ArtistModel>> queryArtists({
    ArtistSortType sortType = ArtistSortType.ARTIST,
    OrderType orderType = OrderType.ASC_OR_SMALLER,
    UriType uriType = UriType.EXTERNAL,
    bool ignoreCase = true,
  }) => _cache.get(
    ('artists', sortType, orderType, uriType, ignoreCase),
    () => _query.queryArtists(
      sortType: sortType,
      orderType: orderType,
      uriType: uriType,
      ignoreCase: ignoreCase,
    ),
  );

  Future<List<SongModel>> queryAudiosFrom(AudiosFromType type, Object id) =>
      _cache.get(
        ('detail', type, id),
        () async => _registerSongs(await _query.queryAudiosFrom(type, id)),
      );
}
