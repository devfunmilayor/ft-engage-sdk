import 'package:flutter/material.dart';

/// The chat as a popup card: on a phone it rises from the bottom as a rounded sheet below the status bar, and on a
/// tablet or the web it is a floating card in the middle. [EngageChatScreen.open] wraps the chat in it.
class ChatPopup extends StatelessWidget {
  const ChatPopup({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final wide = mq.size.width >= 700;
    final card = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.vertical(
          top: const Radius.circular(26),
          bottom: Radius.circular(wide ? 26 : 0),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 40,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.vertical(
          top: const Radius.circular(26),
          bottom: Radius.circular(wide ? 26 : 0),
        ),
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          removeBottom: wide,
          child: child,
        ),
      ),
    );
    if (wide) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460, maxHeight: 760),
            child: card,
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(top: mq.padding.top + 12),
      child: card,
    );
  }
}
