import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_player_new/widgets/visualizer_widget.dart';

void main() {
  testWidgets('animation repaints without rebuilding and rests when paused', (
    tester,
  ) async {
    Widget host(bool playing) =>
        MaterialApp(home: MusicVisualizer(isPlaying: playing));
    VisualizerPainter painter() =>
        tester
                .widget<CustomPaint>(
                  find.descendant(
                    of: find.byType(MusicVisualizer),
                    matching: find.byType(CustomPaint),
                  ),
                )
                .painter!
            as VisualizerPainter;

    await tester.pumpWidget(host(true));
    final initialPainter = painter();
    await tester.pump(const Duration(milliseconds: 300));
    expect(identical(painter(), initialPainter), isTrue);
    await tester.pump(const Duration(milliseconds: 500));
    expect(identical(painter(), initialPainter), isTrue);
    await tester.pumpWidget(host(false));
    await tester.pumpAndSettle();
    expect(painter().targetAmplitudes, everyElement(0.1));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(host(true));
    await tester.pump(const Duration(milliseconds: 300));
    expect(painter().targetAmplitudes, isNot(everyElement(0.1)));
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });
}
