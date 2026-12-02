import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:music_player_new/services/song_artwork_cache.dart';

void main() {
  test(
    'cancels offscreen queued artwork after the last subscriber leaves',
    () async {
      final completions = <int, Completer<Uint8List?>>{};
      final cache = SongArtworkCache(
        maxConcurrentLoads: 1,
        loader: (id) {
          final completion = Completer<Uint8List?>();
          completions[id] = completion;
          return completion.future;
        },
      );
      final active = cache.request(1);
      final offscreen = cache.request(2);
      final shared = cache.request(2);
      offscreen.cancel();
      expect(completions.keys, [1]);
      shared.cancel();
      shared.cancel();
      expect(await shared.future, isNull);
      completions[1]!.complete(null);
      await active.future;
      expect(completions.keys, [1]);
      expect(cache.contains(2), isFalse);
      final visibleAgain = cache.request(2);
      expect(completions.keys, [1, 2]);
      completions[2]!.complete(null);
      await visibleAgain.future;
    },
  );

  test('a remaining subscriber still gets the queued artwork', () async {
    final completions = <int, Completer<Uint8List?>>{};
    final cache = SongArtworkCache(
      maxConcurrentLoads: 1,
      loader: (id) {
        final completion = Completer<Uint8List?>();
        completions[id] = completion;
        return completion.future;
      },
    );
    final active = cache.request(1);
    final first = cache.request(2);
    final remaining = cache.request(2);
    first.cancel();
    completions[1]!.complete(null);
    await active.future;
    completions[2]!.complete(Uint8List.fromList([2]));
    expect(await remaining.future, [2]);
  });

  test('deduplicates requests and remembers songs without artwork', () async {
    var calls = 0;
    final completion = Completer<Uint8List?>();
    final cache = SongArtworkCache(
      loader: (_) {
        calls++;
        return completion.future;
      },
    );

    final first = cache.load(1);
    final second = cache.load(1);
    expect(calls, 1);
    expect(identical(first, second), isTrue);
    completion.complete(null);
    expect(await first, isNull);
    expect(await second, isNull);
    expect(await cache.load(1), isNull);
    expect(calls, 1);
  });

  test('limits concurrent queries and drains queued requests', () async {
    final completions = <int, Completer<Uint8List?>>{};
    final cache = SongArtworkCache(
      loader: (id) {
        final completion = Completer<Uint8List?>();
        completions[id] = completion;
        return completion.future;
      },
    );

    final requests = List.generate(6, cache.load);
    expect(completions.keys, [0, 1]);
    for (var id = 0; id < requests.length; id++) {
      completions[id]!.complete(Uint8List.fromList([id]));
      await requests[id];
      expect(completions.length, (id + 3).clamp(0, 6));
    }
    expect(await Future.wait(requests), hasLength(6));
  });

  test('evicts the least recently used artwork at the entry limit', () async {
    final cache = SongArtworkCache(
      maxEntries: 2,
      loader: (id) async => Uint8List.fromList([id]),
    );
    await cache.load(1);
    await cache.load(2);
    await cache.load(1);
    await cache.load(3);

    expect(cache.contains(1), isTrue);
    expect(cache.contains(2), isFalse);
    expect(cache.contains(3), isTrue);
  });

  test('caps cached bytes and also bounds missing-artwork entries', () async {
    final cache = SongArtworkCache(
      maxBytes: 4,
      maxEntries: 2,
      loader: (id) async => id < 3 ? Uint8List(3) : null,
    );
    await cache.load(1);
    await cache.load(2);
    expect(cache.contains(1), isFalse);
    expect(cache.contains(2), isTrue);
    await cache.load(3);
    await cache.load(4);
    expect(cache.contains(2), isFalse);
    expect(cache.contains(3), isTrue);
    expect(cache.contains(4), isTrue);
  });

  test('failed queries can retry and do not stall the queue', () async {
    var attempts = 0;
    final cache = SongArtworkCache(
      maxConcurrentLoads: 1,
      loader: (id) async {
        if (id == 1 && attempts++ == 0) throw StateError('Unreadable file');
        return Uint8List.fromList([id]);
      },
    );
    final failed = cache.load(1);
    final queued = cache.load(2);
    expect(await failed, isNull);
    expect(await queued, [2]);
    expect(await cache.load(1), [1]);
  });

  test('clear invalidates cached entries and increments revision', () async {
    var value = 1;
    final cache = SongArtworkCache(
      loader: (_) async => Uint8List.fromList([value]),
    );
    expect(await cache.load(10), [1]);
    final revBefore = cache.revision;
    value = 2;
    cache.clear();
    expect(cache.revision, greaterThan(revBefore));
    expect(cache.contains(10), isFalse);
    expect(await cache.load(10), [2]);
  });

  test('registers file paths by song id and path hash id', () {
    const path = '/storage/emulated/0/Download/Total Music/Song.m4a';
    final pathId = SongArtworkCache.registerPath(path);
    expect(pathId, lessThan(0));
    expect(SongArtworkCache.filePathForId(pathId), path);
    SongArtworkCache.registerFilePath(42, path);
    expect(SongArtworkCache.filePathForId(42), path);
  });
}
