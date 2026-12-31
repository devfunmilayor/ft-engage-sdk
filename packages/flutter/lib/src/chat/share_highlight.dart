import 'package:flutter/material.dart';

class ShareHighlight extends StatelessWidget {
  const ShareHighlight({super.key, required this.area});

  final ({double x, double y, double w, double h}) area;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: LayoutBuilder(
      builder: (context, box) => Stack(
        children: [
          Positioned(
            left: area.x.clamp(0, 1) * box.maxWidth,
            top: area.y.clamp(0, 1) * box.maxHeight,
            width: area.w.clamp(0, 1) * box.maxWidth,
            height: area.h.clamp(0, 1) * box.maxHeight,
            child: DecoratedBox(
              key: const Key('share-highlight'),
              decoration: BoxDecoration(
                color: const Color(0x22E6A817),
                border: Border.all(color: const Color(0xFFE6A817), width: 3),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
