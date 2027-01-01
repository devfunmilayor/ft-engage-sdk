import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import '../chat/chat_document.dart';
import '../chat/chat_media.dart';
import '../chat/chat_text.dart';
import 'host.dart';

class BubbleBody extends StatelessWidget {
  const BubbleBody({
    super.key,
    required this.host,
    required this.message,
    this.query = '',
  });

  final MessengerHost host;
  final ChatMessage message;
  final String query;

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    final s = host.chatSnapshot;
    final m = message;
    final quoted = s.byId(m.replyTo);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (quoted != null)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.fromLTRB(9, 4, 9, 4),
            decoration: BoxDecoration(
              color: c.ink.withValues(alpha: 0.06),
              border: Border(left: BorderSide(color: c.accent, width: 3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  authorOf(quoted),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: c.accentText,
                  ),
                ),
                Text(
                  previewOf(quoted),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: c.muted),
                ),
              ],
            ),
          ),
        if (m.deleted)
          Text(
            'This message was deleted',
            style: TextStyle(fontStyle: FontStyle.italic, color: c.muted),
          ),
        if (!m.deleted && m.attachment != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: switch (m.kind) {
              'image' => ChatPicture(
                attachment: m.attachment!,
                chat: host.chat,
                dataSaver: s.dataSaver,
              ),
              'voice' => VoicePlayer(
                message: m,
                chat: host.chat,
                colors: c.chat,
              ),
              _ => ChatDocumentTile(
                attachment: m.attachment!,
                chat: host.chat,
                colors: c.chat,
                mine: false,
              ),
            },
          ),
        if (!m.deleted && m.body.isNotEmpty)
          Text.rich(
            TextSpan(children: _marked(m.body, c.accent)),
            style: TextStyle(fontSize: 14.5, height: 1.45, color: c.ink),
          ),
      ],
    );
  }

  List<TextSpan> _marked(String text, Color accent) {
    final out = <TextSpan>[];
    var from = 0;
    for (final (start, end) in matchRanges(text, query)) {
      out.add(TextSpan(text: text.substring(from, start)));
      out.add(
        TextSpan(
          text: text.substring(start, end),
          style: TextStyle(
            backgroundColor: accent.withValues(alpha: 0.28),
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      from = end;
    }
    return out..add(TextSpan(text: text.substring(from)));
  }
}
