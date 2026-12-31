import 'package:flutter/material.dart';

import 'colors.dart';
import 'tour_painter.dart';

class TourArt extends StatefulWidget {
  const TourArt({super.key, required this.step, required this.colors});

  final String step;
  final MessengerColors colors;

  @override
  State<TourArt> createState() => _TourArtState();
}

class _TourArtState extends State<TourArt> with SingleTickerProviderStateMixin {
  late final _time = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _time.value = 1;
    } else if (!_time.isCompleted) {
      _time.forward();
    }
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ColoredBox(
      color: widget.colors.soft,
      child: SizedBox(
        height: 118,
        child: AnimatedBuilder(
          animation: _time,
          builder: (_, _) => CustomPaint(
            painter: ArtPainter(widget.step, widget.colors, _time.value * 2),
          ),
        ),
      ),
    ),
  );
}
