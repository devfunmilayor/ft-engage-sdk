import 'package:flutter/material.dart';

import 'host.dart';

class ComposerNotice extends StatelessWidget {
  const ComposerNotice({
    super.key,
    required this.host,
    required this.icon,
    required this.text,
    this.action,
    this.onAction,
  });

  final MessengerHost host;
  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    return Container(
      color: c.bg,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Icon(icon, size: 18, color: c.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: TextStyle(color: c.ink)),
          ),
          if (action != null)
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: c.accent,
                foregroundColor: c.onAccent,
              ),
              onPressed: onAction,
              child: Text(action!),
            ),
        ],
      ),
    );
  }
}
