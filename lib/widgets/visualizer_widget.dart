import 'package:flutter/material.dart';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

class MusicVisualizer extends StatefulWidget {
  final bool isPlaying;

  const MusicVisualizer({super.key, required this.isPlaying});

  @override
  State<MusicVisualizer> createState() => _MusicVisualizerState();
}

class _MusicVisualizerState extends State<MusicVisualizer>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  final int barCount = 30;
  final math.Random _random = math.Random();

  late List<double> _currentAmplitudes;
  late List<double> _targetAmplitudes;

  @override
  void initState() {
    super.initState();
    // Initialize bars at a resting state
    _currentAmplitudes = List.generate(barCount, (index) => 0.1);
    _targetAmplitudes = List.generate(
      barCount,
      (index) => widget.isPlaying ? _getRandomAmplitude() : 0.1,
    );

    _controller =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 700),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed && widget.isPlaying) {
            _generateNewTargets();
            _controller.forward(from: 0.0);
          }
        });

    if (widget.isPlaying) {
      _controller.forward();
    }
  }

  double _getRandomAmplitude() {
    return 0.1 + _random.nextDouble() * 0.9;
  }

  void _generateNewTargets() {
    for (int i = 0; i < barCount; i++) {
      _currentAmplitudes[i] = _targetAmplitudes[i];
      _targetAmplitudes[i] = _getRandomAmplitude();
    }
  }

  @override
  void didUpdateWidget(MusicVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !oldWidget.isPlaying) {
      final progress = Curves.easeInOut.transform(_controller.value);
      for (int i = 0; i < barCount; i++) {
        _currentAmplitudes[i] = lerpDouble(
          _currentAmplitudes[i],
          _targetAmplitudes[i],
          progress,
        )!;
        _targetAmplitudes[i] = _getRandomAmplitude();
      }
      _controller.forward(from: 0);
    } else if (!widget.isPlaying && oldWidget.isPlaying) {
      final progress = Curves.easeInOut.transform(_controller.value);
      for (int i = 0; i < barCount; i++) {
        _currentAmplitudes[i] = lerpDouble(
          _currentAmplitudes[i],
          _targetAmplitudes[i],
          progress,
        )!;
        _targetAmplitudes[i] = 0.1;
      }
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: 40, // <-- CHANGED: Height reduced from 80 to 40
        width: double.infinity,
        child: CustomPaint(
          painter: VisualizerPainter(
            animation: _controller,
            currentAmplitudes: _currentAmplitudes,
            targetAmplitudes: _targetAmplitudes,
            color: Colors.purpleAccent,
          ),
        ),
      ),
    );
  }
}

class VisualizerPainter extends CustomPainter {
  final Animation<double> animation;
  final List<double> currentAmplitudes;
  final List<double> targetAmplitudes;
  final Color color;

  VisualizerPainter({
    required this.animation,
    required this.currentAmplitudes,
    required this.targetAmplitudes,
    required this.color,
  }) : super(repaint: animation);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth =
          3.0 // <-- CHANGED: Thinner bars to match the smaller size
      ..strokeCap = StrokeCap.round;

    final double width = size.width;
    final double height = size.height;
    final double spacing = width / currentAmplitudes.length;
    final progress = Curves.easeInOut.transform(animation.value);

    for (int i = 0; i < currentAmplitudes.length; i++) {
      final double x = i * spacing + (spacing / 2);
      final double barHeight =
          lerpDouble(currentAmplitudes[i], targetAmplitudes[i], progress)! *
          height;

      canvas.drawLine(
        Offset(x, height / 2 - barHeight / 2),
        Offset(x, height / 2 + barHeight / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant VisualizerPainter oldDelegate) =>
      animation != oldDelegate.animation ||
      color != oldDelegate.color ||
      currentAmplitudes != oldDelegate.currentAmplitudes ||
      targetAmplitudes != oldDelegate.targetAmplitudes;
}
