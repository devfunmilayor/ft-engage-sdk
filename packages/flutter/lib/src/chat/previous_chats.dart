import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'chat_bits.dart';
import 'chat_bubble.dart';
import 'chat_text.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String dayOf(DateTime t) {
  final l = t.toLocal();
  return '${l.day} ${_months[l.month - 1]} ${l.year}';
}

/// The customer's ended chats, newest first. Tapping one opens it to read.
Future<void> showPreviousChats(
  BuildContext context,
  FtEngageChat chat,
  ChatColors colors,
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  backgroundColor: colors.bg,
  builder: (sheet) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(sheet).height * 0.7,
      ),
      child: _Sheet(chat: chat, colors: colors),
    ),
  ),
);

class _Sheet extends StatelessWidget {
  const _Sheet({required this.chat, required this.colors});

  final FtEngageChat chat;
  final ChatColors colors;

  @override
  Widget build(BuildContext context) {
    final earlier = chat.snapshot.earlier.take(20).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(
            'Previous chats',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: colors.ink,
            ),
          ),
        ),
        if (earlier.isEmpty)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              'Your finished chats will show here.',
              style: TextStyle(color: colors.muted),
            ),
          )
        else
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final c in earlier)
                  _Tile(chat: chat, conversation: c, colors: colors),
              ],
            ),
          ),
      ],
    );
  }
}

class _Tile extends StatefulWidget {
  const _Tile({
    required this.chat,
    required this.conversation,
    required this.colors,
  });

  final FtEngageChat chat;
  final ChatConversation conversation;
  final ChatColors colors;

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  late final Future<List<ChatMessage>> _messages = widget.chat.transcript(
    widget.conversation.id,
  );

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final who = widget.conversation.agentName ?? 'AI assistant';
    return FutureBuilder<List<ChatMessage>>(
      future: _messages,
      builder: (context, snap) {
        final all = snap.data;
        final shown = all?.where((m) => m.author != 'system').toList();
        final first = shown?.firstOrNull;
        return ListTile(
          key: Key('previous-${widget.conversation.id}'),
          leading: CircleAvatar(
            backgroundColor: c.accent.withValues(alpha: 0.15),
            child: Icon(Icons.chat_bubble_outline_rounded, color: c.accent),
          ),
          title: Text(
            first == null ? 'Chat with $who' : dayOf(first.at),
            style: TextStyle(color: c.ink, fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            first == null
                ? (all == null ? 'Loading' : 'Chat with $who')
                : previewOf(first),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: c.muted),
          ),
          trailing: Icon(Icons.chevron_right_rounded, color: c.faint),
          onTap: all == null
              ? null
              : () {
                  Navigator.of(context).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PreviousChatScreen(
                        chat: widget.chat,
                        conversation: widget.conversation,
                        messages: all,
                        colors: c,
                      ),
                    ),
                  );
                },
        );
      },
    );
  }
}

/// An ended chat, to read. It cannot be replied to.
class PreviousChatScreen extends StatelessWidget {
  const PreviousChatScreen({
    super.key,
    required this.chat,
    required this.conversation,
    required this.messages,
    required this.colors,
  });

  final FtEngageChat chat;
  final ChatConversation conversation;
  final List<ChatMessage> messages;
  final ChatColors colors;

  @override
  Widget build(BuildContext context) {
    final snapshot = chat.snapshot.copyWith(
      conversation: () => conversation,
      messages: messages,
    );
    final first = messages.firstOrNull;
    return Scaffold(
      backgroundColor: colors.bg,
      appBar: AppBar(
        backgroundColor: colors.header,
        foregroundColor: colors.onHeader,
        title: Text(first == null ? 'Previous chat' : dayOf(first.at)),
      ),
      body: messages.isEmpty
          ? Center(
              child: Text(
                'This chat could not be loaded.',
                style: TextStyle(color: colors.muted),
              ),
            )
          : ListView.builder(
              key: const Key('previous-chat-messages'),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              itemCount: messages.length,
              itemBuilder: (context, i) {
                final m = messages[i];
                if (m.author == 'system') {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      systemText(m),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: colors.faint),
                    ),
                  );
                }
                final previous = i == 0 ? null : messages[i - 1];
                return ChatBubble(
                  message: m,
                  first: previous == null || previous.author != m.author,
                  snapshot: snapshot,
                  chat: chat,
                  colors: colors,
                  onReply: (_) {},
                );
              },
            ),
    );
  }
}
