import 'package:flutter/material.dart';

import 'host.dart';
import 'options.dart';
import 'sheet.dart';

Future<void> showNewChat(
  BuildContext context,
  MessengerHost host,
  void Function([EngageTopic? topic]) open,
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
