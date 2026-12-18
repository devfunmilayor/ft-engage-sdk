import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'chat_bits.dart';
import 'chat_bubble.dart';
import 'chat_style.dart';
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

/// The customer's ended chats, newest first, as a full screen that rises in and lists every one of them.
Future<void> showPreviousChats(
  BuildContext context,
  FtEngageChat chat,
  ChatColors colors, {
  String? fontFamily,
}) => Navigator.of(context).push(
  PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 420),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (_, _, _) => withChatFont(
      context,
      PreviousChatsScreen(chat: chat, colors: colors),
      family: fontFamily,
    ),
    transitionsBuilder: (_, a, _, child) {
      final rise = CurvedAnimation(
        parent: a,
        curve: const Cubic(0.2, 0.9, 0.25, 1),
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: CurvedAnimation(parent: a, curve: const Interval(0, 0.5)),
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.08),
            end: Offset.zero,
          ).animate(rise),
          child: child,
        ),
      );
    },
  ),
);

/// Every finished chat in a scrolling list. Tapping one opens it to read.
class PreviousChatsScreen extends StatelessWidget {
  const PreviousChatsScreen({
    super.key,
    required this.chat,
    required this.colors,
  });

  final FtEngageChat chat;
  final ChatColors colors;

  @override
  Widget build(BuildContext context) {
    final earlier = chat.snapshot.earlier;
    return Scaffold(
      key: const Key('previous-chats-screen'),
      backgroundColor: colors.bg,
      appBar: AppBar(
        backgroundColor: colors.header,
        foregroundColor: colors.onHeader,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Previous chats',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            Text(
              earlier.isEmpty
                  ? 'Nothing yet'
                  : earlier.length == 1
                  ? '1 conversation'
                  : '${earlier.length} conversations',
              style: TextStyle(
                fontSize: 11.5,
                color: colors.onHeader.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
      ),
      body: earlier.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.forum_outlined, size: 44, color: colors.faint),
                    const SizedBox(height: 12),
                    Text(
                      'Your finished chats will show here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, color: colors.muted),
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              key: const Key('previous-chats-list'),
              padding: EdgeInsets.fromLTRB(
                14,
                12,
                14,
                MediaQuery.paddingOf(context).bottom + 20,
              ),
              itemCount: earlier.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, i) => _Entrance(
                index: i,
                child: _Tile(
                  chat: chat,
                  conversation: earlier[i],
                  colors: colors,
                ),
              ),
            ),
    );
  }
}

class _Entrance extends StatelessWidget {
  const _Entrance({required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final delay = (index > 8 ? 8 : index) * 45;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 320 + delay),
      curve: Interval(delay / (320 + delay), 1, curve: Curves.easeOutCubic),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 16),
          child: child,
        ),
      ),
      child: child,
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
        return Material(
          color: c.card,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            key: Key('previous-${widget.conversation.id}'),
            borderRadius: BorderRadius.circular(16),
            onTap: all == null
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => withChatFont(
                        context,
                        PreviousChatScreen(
                          chat: widget.chat,
                          conversation: widget.conversation,
                          messages: all,
                          colors: c,
                        ),
                      ),
                    ),
                  ),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: c.line, width: 0.8),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: c.accent.withValues(alpha: 0.13),
                    child: Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 19,
                      color: c.accent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          first == null ? 'Chat with $who' : dayOf(first.at),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          first == null
                              ? (all == null ? 'Loading' : 'Chat with $who')
                              : previewOf(first),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: c.faint),
                ],
              ),
            ),
          ),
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
                      style: TextStyle(fontSize: 11.5, color: colors.faint),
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
