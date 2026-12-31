import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import '../chat/chat_capture.dart';
import '../chat/chat_rating.dart';
import '../insights/own_screens.dart';
import 'chat_info.dart';
import 'composer.dart';
import 'host.dart';
import 'thread_header.dart';
import 'thread_list.dart';

class ThreadView extends StatefulWidget {
  const ThreadView({super.key, required this.host});

  final MessengerHost host;

  @override
  State<ThreadView> createState() => _ThreadViewState();
}

class _ThreadViewState extends State<ThreadView> {
  late final _capture = ChatCapture((e) => widget.host.chat.captured(e));
  ChatMessage? _reply;
  String? _search;
  final _rated = <String>{};

  MessengerHost get host => widget.host;

  @override
  void initState() {
    super.initState();
    unawaited(_capture.start(block: host.chatSnapshot.blockScreenshots));
    host.chat.show();
  }

  @override
  void didUpdateWidget(ThreadView old) {
    super.didUpdateWidget(old);
    final c = host.chatSnapshot.conversation;
    if (c != null && c.ended && c.rating == null && _rated.add(c.id)) {
      if (DateTime.now()
              .difference(
                host.chatSnapshot.messages.lastOrNull?.at ?? DateTime(2000),
              )
              .inMinutes <
          10) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _rate());
      }
    }
  }

  void _rate() {
    if (!mounted) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ConversationContent(
        child: RatingSheet(
          colors: host.colors.chat,
          onRate: (r, comment) =>
              host.chat.rate(r, comment: comment.isEmpty ? null : comment),
          emojiBase:
              host.options.emojiBase ??
              'https://fonts.gstatic.com/s/e/notoemoji/latest',
        ),
      ),
    );
  }

  @override
  void dispose() {
    host.chat.hide();
    unawaited(_capture.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: host.colors.thread,
    child: Column(
      children: [
        ThreadHeader(
          host: host,
          onInfo: () => showChatInfo(
            context,
            host,
            onSearch: () => setState(() => _search = ''),
            onEnd: () async {
              await host.chat.end();
              _rated.add(host.chatSnapshot.conversation?.id ?? '');
              _rate();
            },
          ),
        ),
        if (_search != null)
          ColoredBox(
            color: host.colors.bg,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      autofocus: true,
                      style: TextStyle(color: host.colors.ink),
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: 'Search in this chat',
                      ),
                      onChanged: (v) => setState(() => _search = v),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close search',
                    onPressed: () => setState(() => _search = null),
                    icon: Icon(Icons.close_rounded, color: host.colors.ink),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: ThreadList(
            host: host,
            query: _search ?? '',
            onReply: (m) => setState(() => _reply = m),
          ),
        ),
        Composer(
          key: ValueKey(host.chatSnapshot.conversation?.id ?? 'new'),
          host: host,
          replyTo: _reply,
          onReplyDone: () => setState(() => _reply = null),
        ),
      ],
    ),
  );
}
