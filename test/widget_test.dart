import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_player_new/services/song_artwork_cache.dart';
import 'package:music_player_new/widgets/song_thumbnail.dart';

class DeferredArtworkPhysics extends ScrollPhysics {
  const DeferredArtworkPhysics(this.shouldDefer);

  final bool Function() shouldDefer;

  @override
  DeferredArtworkPhysics applyTo(ScrollPhysics? ancestor) => this;

  @override
  bool recommendDeferredLoading(
    double velocity,
    ScrollMetrics metrics,
    BuildContext context,
  ) => shouldDefer();
}

Widget thumbnailHost(SongArtworkCache cache, {int songId = 1}) {
  return MaterialApp(
    home: SizedBox(
      width: 50,
      height: 50,
      child: SongThumbnail(songId: songId, cache: cache),
    ),
  );
}

void main() {
  testWidgets('rebuilds reuse artwork requests and missing-artwork results', (
    tester,
  ) async {
    var calls = 0;
    final completion = Completer<Uint8List?>();
    final cache = SongArtworkCache(
      loader: (_) {
        calls++;
        return completion.future;
      },
    );
    await tester.pumpWidget(thumbnailHost(cache));
    await tester.pumpWidget(thumbnailHost(cache));
    expect(calls, 1);
    completion.complete(null);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(thumbnailHost(cache));
    expect(calls, 1);
    expect(find.byIcon(Icons.music_note), findsOneWidget);

    cache.clear();
    await tester.pumpWidget(thumbnailHost(cache));
    expect(calls, 2);
  });

  testWidgets('defers queries during fast scrolling and cancels on disposal', (
    tester,
  ) async {
    var defer = true;
    var calls = 0;
    final cache = SongArtworkCache(
      loader: (_) async {
        calls++;
        return null;
      },
    );
    Widget host(int id) => MaterialApp(
      home: ListView(
        physics: DeferredArtworkPhysics(() => defer),
        children: [
          SizedBox(
            height: 50,
            child: SongThumbnail(songId: id, cache: cache),
          ),
        ],
      ),
    );

    await tester.pumpWidget(host(1));
    await tester.pump(const Duration(milliseconds: 200));
    expect(calls, 0);
    defer = false;
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(calls, 1);

    defer = true;
    await tester.pumpWidget(host(2));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 200));
    expect(calls, 1);
  });

  testWidgets('a late response cannot replace artwork for a different song', (
    tester,
  ) async {
    final first = Completer<Uint8List?>();
    final cache = SongArtworkCache(
      loader: (id) => id == 1 ? first.future : Future.value(null),
    );
    await tester.pumpWidget(thumbnailHost(cache));
    await tester.pumpWidget(thumbnailHost(cache, songId: 2));
    first.complete(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aE1cAAAAASUVORK5CYII=',
      ),
    );
    await tester.pump();
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.music_note), findsOneWidget);
  });

  testWidgets('10,000 songs only build and query artwork near the viewport', (
    tester,
  ) async {
    var calls = 0;
    var builtRows = 0;
    final controller = ScrollController();
    final cache = SongArtworkCache(
      loader: (_) async {
        calls++;
        return null;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: CustomScrollView(
            controller: controller,
            slivers: [
              SliverFixedExtentList(
                itemExtent: 75,
                delegate: SliverChildBuilderDelegate((context, index) {
                  builtRows++;
                  return ListTile(
                    title: Text('Song $index'),
                    leading: SizedBox(
                      width: 50,
                      height: 50,
                      child: SongThumbnail(
                        key: ValueKey(index),
                        songId: index,
                        cache: cache,
                      ),
                    ),
                  );
                }, childCount: 10000),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(builtRows, lessThan(30));
    expect(calls, lessThan(30));
    controller.jumpTo(75000);
    await tester.pumpAndSettle();
    expect(builtRows, lessThan(60));
    expect(calls, lessThan(60));
    expect(find.text('Song 1000'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    expect(tester.takeException(), isNull);
  });
}
