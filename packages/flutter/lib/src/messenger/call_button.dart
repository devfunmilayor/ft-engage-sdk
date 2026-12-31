import 'package:flutter/material.dart';

class CallButton extends StatelessWidget {
  const CallButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.fill = const Color(0xFF2A2C2E),
    this.ink = Colors.white,
    this.showLabel = true,
    this.size = 56,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color fill;
  final Color ink;
  final bool showLabel;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: InkWell(
      borderRadius: BorderRadius.circular(size),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
            child: Icon(icon, color: ink, size: size * 0.42),
          ),
          if (showLabel) ...[
            const SizedBox(height: 8),
            Text(
              label,
              style: const TextStyle(color: Colors.white, fontSize: 12.5),
            ),
          ],
        ],
      ),
    ),
  );
}
