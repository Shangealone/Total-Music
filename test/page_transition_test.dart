import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:music_player_new/screens/queue_screen.dart';
import 'package:music_player_new/services/audio_manager.dart';
import 'package:music_player_new/widgets/mini_player.dart';
import 'package:music_player_new/widgets/retained_page.dart';

import 'audio_manager_test.dart' show FakeAudioPlayer, song;

class PageCounter extends StatefulWidget {
  const PageCounter({super.key, required this.onCreated});
  final VoidCallback onCreated;
  @override
  State<PageCounter> createState() => _PageCounterState();
}

class ReportingAudioPlayer extends FakeAudioPlayer {
  final updates = StreamController<SequenceState>.broadcast();
  @override
  Stream<SequenceState> get sequenceStateStream => updates.stream;
  @override
  SequenceState get sequenceState => SequenceState(
    sequence: sequence,
    currentIndex: currentIndex,
    shuffleIndices: List.generate(sequence.length, (index) => index),
    shuffleModeEnabled: false,
    loopMode: LoopMode.off,
  );
  @override
  Stream<bool> get shuffleModeEnabledStream => const Stream.empty();
  @override
  Stream<LoopMode> get loopModeStream => const Stream.empty();
}

class _PageCounterState extends State<PageCounter> {
  int count = 0;
  @override
  void initState() {
    super.initState();
    widget.onCreated();
  }

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => setState(() => count++),
    child: Text('Count $count'),
  );
}

void main() {
  testWidgets(
    'playback updates leave queue tiles alone until the track changes',
    (tester) async {
      final player = ReportingAudioPlayer();
      final manager = AudioManager.withPlayer(player);
      await manager.playSongList([song(1), song(2)], 0);
      await tester.pumpWidget(
        MaterialApp(home: QueueScreen(audioManager: manager)),
      );
      final state = player.sequenceState;
      player.updates.add(state);
      await tester.pumpAndSettle();
      final tileFinder = find.ancestor(
        of: find.text('Song 1'),
        matching: find.byType(ListTile),
      );
      final before = tester.widget<ListTile>(tileFinder);
      player.updates.add(state.copyWith(currentIndex: 0));
      await tester.pumpAndSettle();
      expect(identical(before, tester.widget<ListTile>(tileFinder)), isTrue);
      player.updates.add(state.copyWith(currentIndex: 1));
      await tester.pumpAndSettle();
      expect(find.text('Song 1'), findsNothing);
      expect(find.text('Song 2'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await player.updates.close();
    },
  );

  testWidgets(
    'neighbor pages warm before entry and retain state after leaving',
    (tester) async {
      final controller = PageController();
      var created = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: PageView(
            controller: controller,
            allowImplicitScrolling: true,
            children: [
              RetainedPage(child: PageCounter(onCreated: () => created++)),
              const RetainedPage(child: Text('Queue')),
              const RetainedPage(child: Text('Library')),
              const RetainedPage(child: Text('Albums')),
            ],
          ),
        ),
      );
      expect(find.text('Queue', skipOffstage: false), findsOneWidget);
      await tester.tap(find.text('Count 0'));
      await tester.pump();
      controller.jumpToPage(3);
      await tester.pumpAndSettle();
      controller.jumpToPage(0);
      await tester.pumpAndSettle();
      expect(find.text('Count 1'), findsOneWidget);
      expect(created, 1);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'the shared mini player uses an opaque surface without live blur',
    (tester) async {
      final manager = AudioManager.withPlayer(FakeAudioPlayer());
      manager.currentSongNotifier.value = song(99999);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MiniPlayer(audioManager: manager)),
        ),
      );
      await tester.pump();
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.text('Song 99999'), findsOneWidget);
      final surfaces = tester.widgetList<Container>(find.byType(Container));
      expect(
        surfaces.any(
          (surface) =>
              surface.decoration is BoxDecoration &&
              (surface.decoration as BoxDecoration).color?.a == 1,
        ),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
}
