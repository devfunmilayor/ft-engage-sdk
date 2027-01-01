import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import '../chat/chat_text.dart';
import 'bubble_body.dart';
import 'common.dart';
import 'format.dart';
import 'host.dart';
import 'message_menu.dart';

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.host,
    required this.message,
    required this.first,
    required this.onReply,
    this.query = '',
  });

  final MessengerHost host;
  final ChatMessage message;
  final bool first;
  final ValueChanged<ChatMessage> onReply;
  final String query;

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    final m = message;
    final mine = m.mine;
    final conv = host.chatSnapshot.conversation;
    final read = conv != null && m.seq > 0 && m.seq <= conv.agentReadSeq;
    final bubble = Container(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * (host.wide ? 0.44 : 0.74),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: mine ? c.mine : c.card,
        border: mine ? null : Border.all(color: c.line),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(mine || !first ? 14 : 6),
          topRight: Radius.circular(mine && first ? 6 : 14),
          bottomLeft: const Radius.circular(14),
          bottomRight: const Radius.circular(14),
        ),
      ),
      child: BubbleBody(host: host, message: m, query: query),
    );
    final column = Column(
      crossAxisAlignment: mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (first && !mine)
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    authorOf(m),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: c.muted),
                  ),
                ),
                if (m.author == 'bot') ...[
                  const SizedBox(width: 6),
                  Tag(label: 'Assistant', color: c.accentText, fill: c.soft),
                ],
                const SizedBox(width: 6),
                Text(
                  clock(m.at),
                  style: TextStyle(fontSize: 12, color: c.muted),
                ),
              ],
            ),
          ),
        GestureDetector(
          onLongPress: () {
            HapticFeedback.mediumImpact();
            showMessageMenu(context, host, m, onReply);
          },
          child: bubble,
        ),
        if (!m.deleted && (m.reactions?.isNotEmpty ?? false))
          MessageReactions(host: host, message: m),
        if (mine)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (m.masked)
                  Icon(Icons.shield_outlined, size: 12, color: c.muted),
                const SizedBox(width: 4),
                Text(
                  clock(m.at),
                  style: TextStyle(fontSize: 11.5, color: c.muted),
                ),
                const SizedBox(width: 4),
                if (m.pending &&
                    host.chatSnapshot.upload?.clientId == m.clientId)
                  Text(
                    'Uploading ${host.chatSnapshot.upload!.percent}% ',
                    style: TextStyle(fontSize: 11.5, color: c.muted),
                  ),
                if (m.failed && !m.pending)
                  Text(
                    'Not sent ',
                    style: TextStyle(fontSize: 11.5, color: c.red),
                  ),
                Icon(
                  m.failed && !m.pending
                      ? Icons.error_outline_rounded
                      : m.pending
                      ? Icons.schedule_rounded
                      : read
                      ? Icons.done_all_rounded
                      : Icons.check_rounded,
                  size: 14,
                  color: m.failed && !m.pending
                      ? c.red
                      : read
                      ? c.accentText
                      : c.muted,
                ),
                if (read)
                  Text(
                    ' Read',
                    style: TextStyle(fontSize: 11.5, color: c.accentText),
                  ),
              ],
            ),
          ),
      ],
    );
    return Padding(
      padding: EdgeInsets.only(top: first ? 9 : 3),
      child: Row(
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!mine) ...[
            SizedBox(
              width: 30,
              child: first
                  ? Avatar(
                      colors: c,
                      size: 30,
                      name: m.authorName,
                      url: m.authorAvatarUrl,
                      assistant: m.author == 'bot',
                    )
                  : null,
            ),
            const SizedBox(width: 8),
          ],
          Flexible(child: column),
        ],
      ),
    );
  }
}

/// What each side put on a message. Tapping your own takes it off.
class MessageReactions extends StatelessWidget {
  const MessageReactions({
    super.key,
    required this.host,
    required this.message,
  });

  final MessengerHost host;
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    final open = !(host.chatSnapshot.conversation?.ended ?? false);
    final on = host.snapshot.features.reactions && open;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Wrap(
        spacing: 4,
        children: [
          for (final r in message.reactions ?? const <ChatReaction>[])
            Semantics(
              button: r.mine && on,
              label: r.mine ? 'Your reaction' : 'Reaction from the team',
              child: InkWell(
                key: ValueKey('reaction-${message.id}-${r.by}'),
                borderRadius: BorderRadius.circular(14),
                onTap: r.mine && on
                    ? () => unawaited(host.chat.react(message.id, null))
                    : null,
                child: Container(
                  constraints: BoxConstraints(
                    minWidth: 32,
                    minHeight: r.mine ? 32 : 26,
                  ),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: r.mine ? c.soft : c.card,
                    border: Border.all(color: c.line),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(r.emoji, style: const TextStyle(fontSize: 15)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
