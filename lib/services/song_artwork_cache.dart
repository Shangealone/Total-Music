import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';
import 'package:audiotags/audiotags.dart';
import 'package:on_audio_query/on_audio_query.dart';

typedef ArtworkLoader = Future<Uint8List?> Function(int songId);

/// Keeps small thumbnails (including missing artwork) without retaining a
/// library's worth of full-size covers or flooding the platform with requests.
class SongArtworkCache {
  SongArtworkCache({
    required ArtworkLoader loader,
    this.maxEntries = 128,
    this.maxBytes = 8 * 1024 * 1024,
    this.maxConcurrentLoads = 2,
  }) : assert(maxEntries > 0),
       assert(maxBytes > 0),
       assert(maxConcurrentLoads > 0),
       _loader = loader;

  static const thumbnailSize = 150;
  static final _filePaths = <int, String>{};
  static final audio = _shared(ArtworkType.AUDIO, thumbnailSize, 128);
  static final albums = _shared(ArtworkType.ALBUM, thumbnailSize, 64);
  static final covers = _shared(ArtworkType.AUDIO, 600, 12);

  static int idForPath(String path) => -1 * path.hashCode.abs();

  static int registerPath(String path) {
    final id = idForPath(path);
    if (path.isNotEmpty) {
      _filePaths[id] = path;
    }
    return id;
  }

  static void registerFilePath(int songId, String path) {
    if (path.isEmpty) return;
    _filePaths[songId] = path;
    _filePaths[idForPath(path)] = path;
  }

  static String? filePathForId(int songId) => _filePaths[songId];

  static void clearAll() {
    audio.clear();
    albums.clear();
    covers.clear();
  }

  static SongArtworkCache _shared(ArtworkType type, int size, int entries) =>
      SongArtworkCache(
        maxEntries: entries,
        loader: (id) async {
          if (id > 0) {
            try {
              final bytes = await OnAudioQuery().queryArtwork(
                id,
                type,
                size: size,
                quality: 75,
              );
              if (bytes != null && bytes.isNotEmpty) return bytes;
            } catch (_) {}
          }
          if (type == ArtworkType.AUDIO) {
            final path = _filePaths[id];
            if (path != null && path.isNotEmpty) {
              try {
                if (await File(path).exists()) {
                  final tag = await AudioTags.read(path);
                  if (tag != null && tag.pictures.isNotEmpty) {
                    final bytes = tag.pictures.first.bytes;
                    if (bytes.isNotEmpty) return bytes;
                  }
                }
              } catch (_) {}
            }
          }
          return null;
        },
      );

  final ArtworkLoader _loader;
  final int maxEntries;
  final int maxBytes;
  final int maxConcurrentLoads;
  final _cache = <int, Uint8List?>{};
  final _pending = <int, _ArtworkLoad>{};
  final _queue = Queue<int>();
  int _cachedBytes = 0;
  int _activeLoads = 0;
  int _revision = 0;

  int get revision => _revision;

  void clear() {
    _cache.clear();
    _cachedBytes = 0;
    _revision++;
  }

  void evict(int songId) {
    if (_cache.containsKey(songId)) {
      final removed = _cache.remove(songId);
      _cachedBytes -= removed?.lengthInBytes ?? 0;
      _revision++;
    }
  }

  bool contains(int songId) => _cache.containsKey(songId);

  Uint8List? peek(int songId) {
    if (!_cache.containsKey(songId)) return null;
    // Move recently used entries to the end for least-recently-used eviction.
    final bytes = _cache.remove(songId);
    _cache[songId] = bytes;
    return bytes;
  }

  Future<Uint8List?> load(int songId) {
    if (contains(songId)) return Future.value(peek(songId));
    final load = _getLoad(songId);
    load.keepAlive = true;
    _drainQueue();
    return load.completer.future;
  }

  ArtworkRequest request(int songId) {
    if (contains(songId)) {
      return ArtworkRequest._(Future.value(peek(songId)), () {});
    }
    final load = _getLoad(songId);
    load.listeners++;
    _drainQueue();
    var released = false;
    return ArtworkRequest._(load.completer.future, () {
      if (released) return;
      released = true;
      load.listeners--;
      if (load.listeners == 0 && !load.keepAlive && !load.started) {
        _queue.remove(songId);
        _pending.remove(songId);
        load.completer.complete(null);
      }
    });
  }

  _ArtworkLoad _getLoad(int songId) {
    final existing = _pending[songId];
    if (existing != null) return existing;
    final load = _ArtworkLoad();
    _pending[songId] = load;
    _queue.add(songId);
    return load;
  }

  void _drainQueue() {
    while (_activeLoads < maxConcurrentLoads && _queue.isNotEmpty) {
      final songId = _queue.removeFirst();
      _pending[songId]!.started = true;
      _activeLoads++;
      unawaited(_load(songId));
    }
  }

  Future<void> _load(int songId) async {
    Uint8List? bytes;
    try {
      bytes = await _loader(songId);
      if (bytes != null && bytes.isEmpty) bytes = null;
      _cache[songId] = bytes;
      _cachedBytes += bytes?.lengthInBytes ?? 0;
      while (_cache.length > maxEntries || _cachedBytes > maxBytes) {
        final removed = _cache.remove(_cache.keys.first);
        _cachedBytes -= removed?.lengthInBytes ?? 0;
      }
    } catch (_) {
      // A failed query shows a placeholder, but can retry on a later visit.
    } finally {
      _pending.remove(songId)!.completer.complete(bytes);
      _activeLoads--;
      _drainQueue();
    }
  }
}

class ArtworkRequest {
  ArtworkRequest._(this.future, this.cancel);
  final Future<Uint8List?> future;
  final void Function() cancel;
}

class _ArtworkLoad {
  final completer = Completer<Uint8List?>();
  int listeners = 0;
  bool started = false;
  bool keepAlive = false;
}
