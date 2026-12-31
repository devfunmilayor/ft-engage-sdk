import 'dart:async';
import 'dart:convert';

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
  final store = host.chat.messengerStore;
  final raw = await store.read('messenger.pins');
  final pins = {if (raw != null) ...(jsonDecode(raw) as List).cast<String>()};
  final pinned = conv != null && pins.contains(conv.id);
  final shared = [
    for (final m in s.messages)
      if (!m.deleted && m.attachment != null && m.kind != 'voice') m,
  ];
  if (!context.mounted) return;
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
            onTap: () => pick(() {
              pinned ? pins.remove(conv.id) : pins.add(conv.id);
              unawaited(
                store.write('messenger.pins', jsonEncode(pins.toList())),
              );
            }),
          ),
        SheetOption(
          colors: c,
          icon: Icons.notifications_none_rounded,
          label: s.notify ? 'Mute notifications' : 'Unmute notifications',
          onTap: () =>
              pick(() => unawaited(host.chat.setNotifications(!s.notify))),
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
