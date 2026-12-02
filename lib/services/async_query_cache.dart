/// Shares in-flight requests and briefly retains results across screens.
class AsyncQueryCache {
  AsyncQueryCache({
    this.maxAge = const Duration(seconds: 30),
    this.maxEntries = 32,
    DateTime Function()? now,
  }) : assert(maxEntries > 0),
       _now = now ?? DateTime.now;

  final Duration maxAge;
  final int maxEntries;
  final DateTime Function() _now;
  final _entries = <Object, _QueryEntry>{};

  Future<T> get<T>(Object key, Future<T> Function() loader) {
    final existing = _entries[key];
    if (existing != null &&
        (!existing.completed || _now().difference(existing.created) < maxAge)) {
      return existing.future as Future<T>;
    }
    final entry = _QueryEntry(_now());
    final future = Future<T>.sync(loader).then(
      (result) {
        entry.completed = true;
        entry.created = _now();
        return result;
      },
      onError: (Object error, StackTrace stack) {
        if (identical(_entries[key], entry)) _entries.remove(key);
        Error.throwWithStackTrace(error, stack);
      },
    );
    entry.future = future;
    _entries.remove(key);
    _entries[key] = entry;
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    return future;
  }

  void clear() => _entries.clear();
}

class _QueryEntry {
  _QueryEntry(this.created);
  DateTime created;
  bool completed = false;
  late Future<dynamic> future;
}
