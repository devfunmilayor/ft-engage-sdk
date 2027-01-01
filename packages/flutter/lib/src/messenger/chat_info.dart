import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import '../chat/chat_document.dart';
import '../chat/chat_media.dart';
import 'host.dart';
import 'share_sheet.dart';
import 'sheet.dart';

Future<void> showChatInfo(
  BuildContext context,
  MessengerHost host, {
  required VoidCallback onSearch,
  required VoidCallback onEnd,
}) async {
  final c = host.colors;
  final s = host.chatSnapshot;
  final conv = s.conversation;
  final pinned = conv != null && host.data.snapshot.pins.contains(conv.id);
  final muted =
      conv != null && host.data.snapshot.features.mutedChats.contains(conv.id);
  final shared = [
    for (final m in s.messages)
      if (!m.deleted && m.attachment != null && m.kind != 'voice') m,
  ];
  await messengerSheet<void>(
    context,
    c,
    title: conv?.agentName ?? s.theme.teamName ?? 'Support',
    children: (sheet) {
      void pick(VoidCallback then) {
        Navigator.pop(sheet);
        then();
      }

      return [
        if (shared.isNotEmpty) ...[
          Text(
            'Shared in this chat',
            style: TextStyle(fontSize: 12.5, color: c.muted),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 70,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final m in shared)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: SizedBox(
                      width: m.kind == 'image' ? 90 : 220,
                      child: m.kind == 'image'
                          ? ChatPicture(
                              attachment: m.attachment!,
                              chat: host.chat,
                              dataSaver: s.dataSaver,
                            )
                          : ChatDocumentTile(
                              attachment: m.attachment!,
                              chat: host.chat,
                              colors: c.chat,
                              mine: false,
                            ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        SheetOption(
          colors: c,
          icon: Icons.search_rounded,
          label: 'Search in this chat',
          onTap: () => pick(onSearch),
        ),
        if (conv != null)
          SheetOption(
            colors: c,
            icon: Icons.push_pin_outlined,
            label: pinned ? 'Unpin chat' : 'Pin chat',
            onTap: () => pick(() => unawaited(host.data.togglePin(conv.id))),
          ),
        SheetOption(
          colors: c,
          icon: Icons.notifications_none_rounded,
          label: s.notify ? 'Mute notifications' : 'Unmute notifications',
          onTap: () =>
              pick(() => unawaited(host.chat.setNotifications(!s.notify))),
        ),
        if (conv != null && host.snapshot.features.mute)
          SheetOption(
            colors: c,
            icon: Icons.notifications_off_outlined,
            label: muted ? 'Unmute this chat' : 'Mute this chat',
            onTap: () =>
                pick(() => unawaited(host.data.setChatMuted(conv.id, !muted))),
          ),
        if (conv != null && host.snapshot.features.emailCopy)
          SheetOption(
            colors: c,
            icon: Icons.mail_outline_rounded,
            label: 'Email me a copy',
            onTap: () => pick(() async {
              final messenger = ScaffoldMessenger.maybeOf(context);
              final line = await host.data.emailChat(conv.id);
              messenger?.showSnackBar(SnackBar(content: Text(line)));
            }),
          ),
        if (conv != null && !conv.ended && host.snapshot.features.screenShare)
          SheetOption(
            colors: c,
            icon: Icons.screen_share_outlined,
            label: 'Share this app\'s screen',
            onTap: () => pick(() => unawaited(offerShare(context, host))),
          ),
        if (conv != null && !conv.ended)
          SheetOption(
            colors: c,
            icon: Icons.check_rounded,
            label: 'End and rate this chat',
            onTap: () => pick(onEnd),
          ),
      ];
    },
  );
}
