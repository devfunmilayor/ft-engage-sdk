import 'dart:convert';

import 'package:flutter/material.dart';

class DataImage extends StatelessWidget {
  const DataImage(this.url, {super.key, required this.label});

  final String url;
  final String label;

  @override
  Widget build(BuildContext context) {
    final comma = url.indexOf(',');
    if (comma < 0) return const SizedBox.shrink();
    return Image.memory(
      base64Decode(url.substring(comma + 1)),
      gaplessPlayback: true,
      fit: BoxFit.contain,
      semanticLabel: label,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
  }
}
