import 'dart:math';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'chat_text.dart';

class ChatColors {
  const ChatColors({required this.accent, required this.dark});

  final Color accent;
  final bool dark;

  Color get bg => dark ? const Color(0xFF0E1014) : const Color(0xFFF5F6F8);
  Color get card => dark ? const Color(0xFF16181D) : Colors.white;
  Color get ink => dark ? const Color(0xFFF2F3F5) : const Color(0xFF0A0B0E);
  Color get muted => dark ? const Color(0xFFA7ADB8) : const Color(0xFF5A606B);
  Color get faint => dark ? const Color(0xFF6B717C) : const Color(0xFF9AA0AA);
  Color get line => dark ? const Color(0xFF23262D) : const Color(0xFFE6E8EC);
  Color get mine => Color.alphaBlend(accent.withValues(alpha: 0.14), card);

  static Color parse(String? hex) {
    if (hex == null || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(hex)) {
      return const Color(0xFF0E7C66);
    }
    return Color(int.parse('FF${hex.substring(1)}', radix: 16));
  }
}

class Ticks extends StatelessWidget {
  const Ticks({
    super.key,
    required this.message,
    required this.chat,
    required this.colors,
  });

  final ChatMessage message;
  final ChatConversation? chat;
  final ChatColors colors;

  @override
  Widget build(BuildContext context) {
    final m = message;
    final c = chat;
    final (IconData icon, Color color, String label) = m.pending
        ? (
            Icons.schedule_rounded,
            colors.faint,
            m.failed ? 'Waiting for the network' : 'Sending',
          )
        : c != null && m.seq <= c.agentReadSeq
        ? (Icons.done_all_rounded, colors.accent, 'Read')
        : (Icons.done_all_rounded, colors.faint, 'Delivered');
    return Semantics(
      label: label,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        transitionBuilder: (child, a) =>
            ScaleTransition(scale: a, child: child),
        child: Icon(icon, key: ValueKey(label), size: 15, color: color),
      ),
    );
  }
}

class TypingDots extends StatefulWidget {
  const TypingDots({super.key, required this.color});

  final Color color;

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Typing',
    child: AnimatedBuilder(
      animation: _c,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++)
            Transform.translate(
              offset: Offset(
                0,
                MediaQuery.of(context).disableAnimations
                    ? 0
                    : -4 * max(0, sin(_c.value * 2 * pi - i * 0.9)),
              ),
              child: Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: widget.color,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class ChatChip extends StatelessWidget {
  const ChatChip({
    super.key,
    required this.text,
    required this.colors,
    this.warn = false,
  });

  final String text;
  final ChatColors colors;
  final bool warn;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: colors.line),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12.5,
          color: warn ? const Color(0xFFB45309) : colors.muted,
        ),
      ),
    ),
  );
}

class QuoteBox extends StatelessWidget {
  const QuoteBox({
    super.key,
    required this.message,
    required this.colors,
    this.onTap,
    this.onClose,
  });

  final ChatMessage message;
  final ChatColors colors;
  final VoidCallback? onTap;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
      decoration: BoxDecoration(
        color: colors.ink.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(8),
        border: Border(left: BorderSide(color: colors.accent, width: 3)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  authorOf(message),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colors.accent,
                  ),
                ),
                Text(
                  previewOf(message),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: colors.muted),
                ),
              ],
            ),
          ),
          if (onClose != null)
            IconButton(
              tooltip: 'Cancel reply',
              onPressed: onClose,
              icon: Icon(Icons.close_rounded, size: 18, color: colors.muted),
            ),
        ],
      ),
    ),
  );
}
