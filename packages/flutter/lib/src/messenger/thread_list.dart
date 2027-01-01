import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import '../chat/chat_bits.dart';
import '../chat/chat_text.dart';
import 'call_card.dart';
import 'format.dart';
import 'host.dart';
import 'message_bubble.dart';

class ThreadList extends StatelessWidget {
  const ThreadList({
    super.key,
    required this.host,
    required this.query,
    required this.onReply,
  });

  final MessengerHost host;
  final String query;
  final ValueChanged<ChatMessage> onReply;

  Widget _line(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 10, 0, 4),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 12.5, color: host.colors.muted),
    ),
  );

  Widget _day(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 12, 0, 6),
    child: Row(
      children: [
        Expanded(child: Divider(color: host.colors.line)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            text,
            style: TextStyle(fontSize: 12, color: host.colors.muted),
          ),
        ),
        Expanded(child: Divider(color: host.colors.line)),
      ],
    ),
  );

  List<Widget> _items(BuildContext context) {
    final s = host.chatSnapshot;
    final list = searchMessages(s.messages, query);
    final out = <Widget>[];
    for (var i = 0; i < list.length; i++) {
      final m = list[i];
      final prev = i == 0 ? null : list[i - 1];
      if (prev == null ||
          DateUtils.dateOnly(prev.at.toLocal()) !=
              DateUtils.dateOnly(m.at.toLocal())) {
        out.add(_day(dayLabel(context, m.at)));
      }
      final first =
          prev == null ||
          prev.author != m.author ||
          prev.isSystem ||
          m.at.difference(prev.at).inMinutes > 3;
      if (m.meta?.event == 'call') {
        out.add(CallCard(host: host, message: m));
      } else if (m.isSystem) {
        out.add(_line(systemText(m)));
      } else {
        out.add(
          MessageBubble(
            key: ValueKey(m.pending ? 'c:${m.clientId}' : m.id),
            host: host,
            message: m,
            first: first,
            onReply: onReply,
            query: query,
          ),
        );
      }
    }
    return out;
  }

  Widget _quick(String label, VoidCallback onTap) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      foregroundColor: host.colors.accentText,
      backgroundColor: host.colors.card,
      side: BorderSide(color: host.colors.accent),
      shape: const StadiumBorder(),
    ),
    onPressed: onTap,
    child: Text(label),
  );

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    final s = host.chatSnapshot;
    final conv = s.conversation;
    final searching = query.trim().isNotEmpty;
    final items = [
      if (searching && s.hasOlder)
        Center(
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: c.accentText,
              minimumSize: const Size(48, 44),
            ),
            onPressed: host.chat.loadOlder,
            child: const Text('Search earlier messages'),
          ),
        ),
      ..._items(context),
      if (!searching && s.agentTyping != null)
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.only(top: 8, left: 38),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.line),
            ),
            child: TypingDots(color: c.muted),
          ),
        ),
      if (!searching && conv?.state == 'bot')
        Padding(
          padding: const EdgeInsets.fromLTRB(38, 8, 0, 2),
          child: Align(
            alignment: Alignment.centerLeft,
            child: _quick('Talk to a person', host.chat.talkToPerson),
          ),
        ),
    ].reversed.toList();
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Text(
            searching ? 'No message has that word.' : s.theme.greeting,
            textAlign: TextAlign.center,
            style: TextStyle(color: c.ink, fontWeight: FontWeight.w500),
          ),
        ),
      );
    }
    return NotificationListener<ScrollEndNotification>(
      onNotification: (n) {
        if (!searching && n.metrics.extentAfter < 200) host.chat.loadOlder();
        if (n.metrics.pixels < 60) host.chat.seen();
        return false;
      },
      child: ListView.builder(
        reverse: true,
        padding: EdgeInsets.symmetric(
          horizontal: host.wide ? 28 : 14,
          vertical: 12,
        ),
        itemCount: items.length,
        itemBuilder: (_, i) => items[i],
      ),
    );
  }
}
