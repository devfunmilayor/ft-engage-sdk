import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'host.dart';
import 'sheet.dart';

Future<void> showMoreMenu(BuildContext context, MessengerHost host) {
  final c = host.colors;
  final f = host.snapshot.features;
  final name = host.snapshot.theme.teamName ?? 'Support';
  return messengerSheet<void>(
    context,
    c,
    title: '$name support',
    children: (sheet) {
      void pick(VoidCallback then) {
        Navigator.pop(sheet);
        then();
      }

      return [
        if (f.replyTime != null)
          Text(f.replyTime!, style: TextStyle(color: c.muted)),
        if (f.walkthrough.on)
          SheetOption(
            colors: c,
            icon: Icons.play_arrow_rounded,
            label: 'How to use chat',
            onTap: () => pick(host.replayTour),
          ),
        SheetOption(
          colors: c,
          icon: Icons.notifications_none_rounded,
          label: host.chatSnapshot.notify
              ? 'Turn notifications off'
              : 'Turn notifications on',
          onTap: () => pick(
            () => unawaited(
              host.chat.setNotifications(!host.chatSnapshot.notify),
            ),
          ),
        ),
        SheetOption(
          colors: c,
          icon: Icons.shield_outlined,
          label: 'Privacy: what we hide and record',
          onTap: () => pick(() => unawaited(showPrivacy(context, host))),
        ),
        if (f.calls && f.history)
          SheetOption(
            colors: c,
            icon: Icons.call_outlined,
            label: 'Clear my call list',
            onTap: () => pick(() => unawaited(host.data.removeCall(null))),
          ),
      ];
    },
  );
}

Future<void> showPrivacy(BuildContext context, MessengerHost host) =>
    messengerSheet<void>(
      context,
      host.colors,
      title: 'What we hide and record',
      children: (sheet) => [
        for (final line in const [
          'Card numbers, PINs and one-time codes are hidden before a message '
              'is stored.',
          'Calls are recorded. You are told before a call starts.',
          'Screen sharing only shows this app, only when you agree. Private '
              'values are covered on your device.',
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(line, style: TextStyle(color: host.colors.ink)),
          ),
      ],
    );
