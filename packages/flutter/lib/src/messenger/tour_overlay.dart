import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'host.dart';
import 'tour_card.dart';
import 'tour_steps.dart';

class TourOverlay extends StatefulWidget {
  const TourOverlay({
    super.key,
    required this.host,
    required this.steps,
    required this.onStep,
    required this.onDone,
    this.initial = 0,
  });

  final MessengerHost host;
  final List<TourStep> steps;
  final int initial;
  final ValueChanged<TourStep> onStep;
  final void Function(String status, int step) onDone;

  @override
  State<TourOverlay> createState() => _TourOverlayState();
}

class _TourOverlayState extends State<TourOverlay> {
  late int _at = widget.initial.clamp(0, widget.steps.length - 1);
  Timer? _next;
  Timer? _measure;
  Rect? _spot;
  var _paused = false;

  bool get _still {
    final media = MediaQuery.of(context);
    return media.accessibleNavigation || media.disableAnimations;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_next == null && _measure == null) _show();
  }

  void _show() {
    final step = widget.steps[_at];
    _spot = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onStep(step);
      _measure = Timer(const Duration(milliseconds: 80), _find);
    });
    _schedule();
  }

  void _schedule() {
    _next?.cancel();
    if (_paused || _still || _at >= widget.steps.length - 1) return;
    _next = Timer(const Duration(seconds: 5), () => _go(_at + 1));
  }

  void _find() {
    final name = widget.steps[_at].anchor;
    final target = name == null
        ? null
        : widget.host.anchor(name).currentContext?.findRenderObject();
    final own = context.findRenderObject();
    if (!mounted || target is! RenderBox || own is! RenderBox) return;
    if (!target.attached || !target.hasSize) return;
    final at = target.localToGlobal(Offset.zero, ancestor: own);
    setState(() => _spot = (at & target.size).inflate(4));
  }

  void _go(int step) {
    if (step >= widget.steps.length) return _finish('completed');
    if (step < 0) return;
    setState(() => _at = step);
    _show();
  }

  void _finish(String status) {
    _next?.cancel();
    widget.onDone(status, _at);
  }

  @override
  void dispose() {
    _next?.cancel();
    _measure?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          _finish('skipped'),
    },
    child: Focus(
      autofocus: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final spot = _spot;
          final below = spot != null && spot.center.dy < box.maxHeight / 2;
          return Stack(
            children: [
              Positioned.fill(
                child: ModalBarrier(
                  dismissible: false,
                  color: Colors.transparent,
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(painter: SpotPainter(spot)),
                ),
              ),
              Positioned(
                left: 24,
                right: 24,
                top: spot == null ? 0 : (below ? spot.bottom + 10 : 0),
                bottom: spot == null
                    ? 0
                    : (below ? 0 : box.maxHeight - spot.top + 10),
                child: Align(
                  alignment: spot == null
                      ? Alignment.center
                      : below
                      ? Alignment.topCenter
                      : Alignment.bottomCenter,
                  child: TourCard(
                    colors: widget.host.colors,
                    step: widget.steps[_at],
                    index: _at,
                    count: widget.steps.length,
                    paused: _paused || _still,
                    onPause: _still
                        ? null
                        : () {
                            setState(() => _paused = !_paused);
                            _schedule();
                          },
                    onBack: _at == 0 ? null : () => _go(_at - 1),
                    onNext: () => _go(_at + 1),
                    onSkip: () => _finish('skipped'),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class SpotPainter extends CustomPainter {
  const SpotPainter(this.spot);

  final Rect? spot;

  @override
  void paint(Canvas canvas, Size size) {
    var path = Path()..addRect(Offset.zero & size);
    final hole = spot;
    if (hole != null) {
      path = Path.combine(
        PathOperation.difference,
        path,
        Path()
          ..addRRect(RRect.fromRectAndRadius(hole, const Radius.circular(14))),
      );
    }
    canvas.drawPath(path, Paint()..color = const Color(0x99000000));
  }

  @override
  bool shouldRepaint(SpotPainter old) => old.spot != spot;
}
