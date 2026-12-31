import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import '../chat/engage_screen_share.dart';
import 'colors.dart';
import 'host.dart';
import 'sheet.dart';

Widget _point(MessengerColors c, IconData icon, String text) => Padding(
  padding: const EdgeInsets.only(bottom: 10),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 18, color: c.accentText),
      const SizedBox(width: 10),
      Expanded(
        child: Text(text, style: TextStyle(color: c.muted)),
      ),
    ],
  ),
);

Future<void> offerShare(BuildContext context, MessengerHost host) async {
  final c = host.colors;
  final conv = host.chatSnapshot.conversation;
  final first = conv?.agentName?.split(' ').first ?? 'the team';
  final wrapped = EngageScreenShare.wraps(context);
  final yes = await messengerSheet<bool>(
    context,
    c,
    title: kIsWeb
        ? 'Screen sharing works in our mobile app'
        : 'Show $first this app\'s screen?',
    children: (sheet) => [
      if (kIsWeb)
        FilledButton(
          onPressed: () => Navigator.pop(sheet),
          child: const Text('Close'),
        )
      else ...[
        _point(
          c,
          Icons.visibility_outlined,
          'Only this app is shared, never the rest of your phone. View only.',
        ),
        _point(
          c,
          Icons.shield_outlined,
          'Passwords, PINs, card and ID values and what you type stay hidden.',
        ),
        _point(c, Icons.info_outline_rounded, 'You can stop at any time.'),
        SheetButtons(
          colors: c,
          no: 'Not now',
          yes: 'Share',
          onNo: () => Navigator.pop(sheet, false),
          onYes: () => Navigator.pop(sheet, true),
        ),
      ],
    ],
  );
  if (yes == true) {
    await host.chat.shareScreen(
      tools: wrapped ? EngageScreenShare.tools : const ['point'],
    );
  }
}
