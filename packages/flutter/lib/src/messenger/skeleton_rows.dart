import 'package:flutter/material.dart';

import 'colors.dart';

class Skeleton extends StatelessWidget {
  const Skeleton({super.key, required this.colors});

  final MessengerColors colors;

  Widget _bar(double width) => FractionallySizedBox(
    alignment: Alignment.centerLeft,
    widthFactor: width,
    child: Container(
      height: 12,
      decoration: BoxDecoration(
        color: colors.alt,
        borderRadius: BorderRadius.circular(6),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    child: ListView(
      padding: const EdgeInsets.all(14),
      children: [
        for (final w in const [0.8, 0.6, 0.72, 0.55, 0.66])
          Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: Row(
              children: [
                CircleAvatar(radius: 22, backgroundColor: colors.alt),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    children: [
                      _bar(w),
                      const SizedBox(height: 8),
                      _bar(w - 0.25),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
