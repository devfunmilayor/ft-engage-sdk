import 'package:flutter/material.dart';

class ShareBar extends StatelessWidget {
  const ShareBar({
    super.key,
    required this.text,
    required this.onStop,
    this.topInset = 0,
  });

  final String text;
  final VoidCallback onStop;
  final double topInset;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFFC8322B),
    child: Padding(
      padding: EdgeInsets.fromLTRB(16, 6 + topInset, 8, 6),
      child: Row(
        children: [
          const Icon(Icons.fiber_manual_record, color: Colors.white, size: 10),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: onStop,
            style: TextButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFFC8322B),
              shape: const StadiumBorder(),
              minimumSize: const Size(72, 36),
            ),
            child: const Text(
              'Stop',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    ),
  );
}
