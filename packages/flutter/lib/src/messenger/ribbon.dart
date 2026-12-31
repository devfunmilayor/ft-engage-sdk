import 'package:flutter/material.dart';

import 'format.dart';
import 'live_call.dart';

class CallRibbon extends StatelessWidget {
  const CallRibbon({super.key, required this.live});

  final LiveCall live;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFF13803F),
    child: InkWell(
      onTap: () => live.minimized.value = false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.call_rounded, size: 16, color: Colors.white),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'On a call, tap to return',
                style: TextStyle(color: Colors.white),
              ),
            ),
            Text(
              timer(live.seconds),
              style: const TextStyle(color: Colors.white),
            ),
          ],
        ),
      ),
    ),
  );
}

class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(8),
    color: const Color(0xFFFFF4D6),
    child: const Text(
      'No network. Showing what is saved on this phone.',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 12.5, color: Color(0xFF6B4E00)),
    ),
  );
}
