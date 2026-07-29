import 'package:flutter/material.dart';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

class MusicVisualizer extends StatefulWidget {
  final bool isPlaying;
  
  const MusicVisualizer({
    super.key, 
    required this.isPlaying, 
  });

  @override
  State<MusicVisualizer> createState() => _MusicVisualizerState();
}

class _MusicVisualizerState extends State<MusicVisualizer>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  final int barCount = 30;
  
  late List<double> _currentAmplitudes;
  late List<double> _targetAmplitudes;

  @override
  void initState() {
    super.initState();
    // Initialize bars at a resting state
    _currentAmplitudes = List.generate(barCount, (index) => 0.1);
    _targetAmplitudes = List.generate(barCount, (index) => _getRandomAmplitude());

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _generateNewTargets();
          if (widget.isPlaying) {
            _controller.forward(from: 0.0);
          }
        }
      });

    if (widget.isPlaying) {
      _controller.forward();
    }
  }

  double _getRandomAmplitude() {
    return 0.1 + math.Random().nextDouble() * 0.9;
  }

  void _generateNewTargets() {
    setState(() {
      for (int i = 0; i < barCount; i++) {
        _currentAmplitudes[i] = _targetAmplitudes[i];
        _targetAmplitudes[i] = _getRandomAmplitude();
      }
    });
  }

  @override
  void didUpdateWidget(MusicVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !oldWidget.isPlaying) {
      _controller.forward(from: _controller.value);
    } else if (!widget.isPlaying && oldWidget.isPlaying) {
      setState(() {
        _currentAmplitudes = List.from(_targetAmplitudes);
        _targetAmplitudes = List.generate(barCount, (index) => 0.1);
      });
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
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            List<double> animatedAmplitudes = List.generate(barCount, (i) {
              return lerpDouble(
                    _currentAmplitudes[i],
                    _targetAmplitudes[i],
                    Curves.easeInOut.transform(_controller.value), 
                  ) ??
                  0.1;
            });

            return CustomPaint(
              painter: VisualizerPainter(
                amplitudes: animatedAmplitudes,
                color: Colors.purpleAccent,
              ),
            );
          },
        ),
      ),
    );
  }
}

class VisualizerPainter extends CustomPainter {
  final List<double> amplitudes;
  final Color color;

  VisualizerPainter({required this.amplitudes, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3.0 // <-- CHANGED: Thinner bars to match the smaller size
      ..strokeCap = StrokeCap.round;

    final double width = size.width;
    final double height = size.height;
    final double spacing = width / amplitudes.length;

    for (int i = 0; i < amplitudes.length; i++) {
      final double x = i * spacing + (spacing / 2);
      final double barHeight = amplitudes[i] * height;

      canvas.drawLine(
        Offset(x, height / 2 - barHeight / 2),
        Offset(x, height / 2 + barHeight / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant VisualizerPainter oldDelegate) => true;
}