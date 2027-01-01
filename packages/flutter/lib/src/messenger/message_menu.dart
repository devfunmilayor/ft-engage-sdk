import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'host.dart';
import 'sheet.dart';

Future<void> showMessageMenu(
  BuildContext context,
  MessengerHost host,
  ChatMessage m,
  ValueChanged<ChatMessage> onReply,
) {
  final open = !(host.chatSnapshot.conversation?.ended ?? false);
  final c = host.colors;
  return messengerSheet<void>(
    context,
    c,
    title: 'Message',
    children: (sheet) => [
      if (host.snapshot.features.reactions &&
          open &&
          !m.isSystem &&
          !m.deleted &&
          !m.pending &&
          !m.failed)
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            for (final emoji in chatReactions)
              IconButton(
                isSelected: emoji == m.myReaction,
                style: IconButton.styleFrom(
                  backgroundColor: emoji == m.myReaction ? c.soft : null,
                ),
                tooltip: emoji == m.myReaction
                    ? 'Remove your reaction'
                    : 'React $emoji',
                onPressed: () {
                  Navigator.pop(sheet);
                  unawaited(
                    host.chat.react(m.id, emoji == m.myReaction ? null : emoji),
                  );
                },
                icon: Text(emoji, style: const TextStyle(fontSize: 24)),
              ),
          ],
        ),
      if (open && !m.deleted && !m.pending && !m.failed)
        SheetOption(
          colors: c,
          icon: Icons.reply_rounded,
          label: 'Reply',
          onTap: () {
            Navigator.pop(sheet);
            onReply(m);
          },
        ),
      if (m.body.isNotEmpty)
        SheetOption(
          colors: c,
          icon: Icons.copy_rounded,
          label: 'Copy',
          onTap: () {
            Navigator.pop(sheet);
            unawaited(Clipboard.setData(ClipboardData(text: m.body)));
          },
        ),
      if (m.failed && !m.pending)
        SheetOption(
          colors: c,
          icon: Icons.delete_outline_rounded,
          label: 'Remove',
          onTap: () {
            Navigator.pop(sheet);
            unawaited(host.chat.remove(m.id));
          },
        ),
      if (open &&
          !m.failed &&
          m.mine &&
          !m.pending &&
          !m.deleted &&
          DateTime.now().difference(m.at).inMinutes < 60)
        SheetOption(
          colors: c,
          icon: Icons.delete_outline_rounded,
          label: 'Delete for everyone',
          onTap: () {
            Navigator.pop(sheet);
            unawaited(host.chat.remove(m.id));
          },
        ),
    ],
  );
}
