import 'package:flutter/material.dart';

import '../insights/own_screens.dart';
import 'colors.dart';

Future<T?> messengerSheet<T>(
  BuildContext context,
  MessengerColors colors, {
  required String title,
  required List<Widget> Function(BuildContext context) children,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: colors.bg,
  constraints: const BoxConstraints(maxWidth: 440),
  builder: (sheet) => ConversationContent(
    child: SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheet).height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.ink,
                ),
              ),
              const SizedBox(height: 8),
              ...children(sheet),
            ],
          ),
        ),
      ),
    ),
  ),
);

class SheetOption extends StatelessWidget {
  const SheetOption({
    super.key,
    required this.colors,
    required this.icon,
    required this.label,
    required this.onTap,
    this.hint,
  });

  final MessengerColors colors;
  final IconData icon;
  final String label;
  final String? hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: CircleAvatar(
      backgroundColor: colors.soft,
      child: Icon(icon, color: colors.accentText),
    ),
    title: Text(
      label,
      style: TextStyle(fontWeight: FontWeight.w600, color: colors.ink),
    ),
    subtitle: hint == null
        ? null
        : Text(hint!, style: TextStyle(color: colors.muted)),
    onTap: onTap,
  );
}

class SheetButtons extends StatelessWidget {
  const SheetButtons({
    super.key,
    required this.colors,
    required this.no,
    required this.yes,
    required this.onNo,
    required this.onYes,
  });

  final MessengerColors colors;
  final String no;
  final String yes;
  final VoidCallback onNo;
  final VoidCallback onYes;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            foregroundColor: colors.ink,
            minimumSize: const Size.fromHeight(44),
          ),
          onPressed: onNo,
          child: Text(no),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colors.accent,
            foregroundColor: colors.onAccent,
            minimumSize: const Size.fromHeight(44),
          ),
          onPressed: onYes,
          child: Text(yes),
        ),
      ),
    ],
  );
}
