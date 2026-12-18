import 'package:flutter/material.dart';

const chatSpeeds = [1.0, 1.25, 1.5, 2.0];

String chatSpeedLabel(double speed) =>
    speed == speed.roundToDouble() ? '${speed.toInt()}×' : '$speed×';

double nextChatSpeed(double speed) {
  final i = chatSpeeds.indexOf(speed);
  return chatSpeeds[(i + 1) % chatSpeeds.length];
}

/// The playback speed of a voice note: tap to step through 1×, 1.25×, 1.5× and 2×.
class SpeedPill extends StatelessWidget {
  const SpeedPill({
    super.key,
    required this.speed,
    required this.color,
    required this.onChanged,
  });

  final double speed;
  final Color color;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Playback speed',
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => onChanged(nextChatSpeed(speed)),
      child: Container(
        constraints: const BoxConstraints(minWidth: 42, minHeight: 30),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: speed == 1 ? null : color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Text(
          chatSpeedLabel(speed),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ),
    ),
  );
}
