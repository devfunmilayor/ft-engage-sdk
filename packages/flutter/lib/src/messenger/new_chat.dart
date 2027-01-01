import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'host.dart';
import 'options.dart';
import 'sheet.dart';

Future<void> showNewChat(
  BuildContext context,
  MessengerHost host,
  void Function([EngageTopic? topic]) open,
  void Function(ChatTopicChoice topic) openServed,
) => messengerSheet<void>(
  context,
  host.colors,
  title: 'What is it about?',
  children: (sheet) => [
    for (final t in host.options.topics)
      SheetOption(
        colors: host.colors,
        icon: t.icon,
        label: t.title,
        hint: t.subtitle,
        onTap: () {
          Navigator.pop(sheet);
          open(t);
        },
      ),
    if (host.options.topics.isEmpty)
      for (final t in host.snapshot.features.topics)
        SheetOption(
          colors: host.colors,
          icon: Icons.label_outline_rounded,
          label: t.title,
          hint: t.hint.isEmpty ? null : t.hint,
          onTap: () {
            Navigator.pop(sheet);
            openServed(t);
          },
        ),
    SheetOption(
      colors: host.colors,
      icon: Icons.auto_awesome,
      label: 'Something else',
      onTap: () {
        Navigator.pop(sheet);
        open();
      },
    ),
  ],
);
