import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:music_player_new/services/async_query_cache.dart';

void main() {
  test(
    'shares in-flight requests and starts expiry when they complete',
    () async {
      var now = DateTime(2026);
      var calls = 0;
      final completion = Completer<int>();
      final cache = AsyncQueryCache(now: () => now);
      Future<int> load() {
        calls++;
        return completion.future;
      }

      final first = cache.get('songs', load);
      now = now.add(const Duration(minutes: 1));
      final second = cache.get('songs', load);
      expect(identical(first, second), isTrue);
      expect(calls, 1);
      completion.complete(42);
      expect(await first, 42);
      expect(await cache.get('songs', load), 42);
      expect(calls, 1);
      now = now.add(const Duration(seconds: 31));
      await cache.get('songs', load);
      expect(calls, 2);
    },
  );

  test(
    'invalidation prevents late responses from replacing fresh results',
    () async {
      final cache = AsyncQueryCache();
      final oldResponse = Completer<int>();
      final old = cache.get('songs', () => oldResponse.future);
      cache.clear();
      expect(await cache.get('songs', () async => 2), 2);
      oldResponse.complete(1);
      expect(await old, 1);
      expect(await cache.get('songs', () async => 3), 2);
    },
  );

  test('failed requests can retry, and entry count is bounded', () async {
    final cache = AsyncQueryCache(maxEntries: 2);
    await expectLater(
      cache.get<int>('a', () async => throw StateError('Denied')),
      throwsStateError,
    );
    expect(await cache.get('a', () async => 1), 1);
    await cache.get('b', () async => 2);
    await cache.get('c', () async => 3);
    expect(await cache.get('a', () async => 4), 4);
  });
}
