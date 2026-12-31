import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'host.dart';
import 'live_call.dart';
import 'sheet.dart';

Future<bool> _consent(BuildContext context, MessengerHost host) async =>
    await messengerSheet<bool>(
      context,
      host.colors,
      title: 'This call is recorded',
      children: (sheet) => [
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text(
            'We keep recordings to check the quality of our help. Never say '
            'your PIN or a one-time code.',
            style: TextStyle(color: host.colors.muted),
          ),
        ),
        SheetButtons(
          colors: host.colors,
          no: 'Not now',
          yes: 'Agree and call',
          onNo: () => Navigator.pop(sheet, false),
          onYes: () => Navigator.pop(sheet, true),
        ),
      ],
    ) ??
    false;

Future<void> askForPerson(FtEngageChat chat, String opening) async {
  if (chat.snapshot.conversation?.ended ?? false) chat.openNewConversation();
  if (chat.snapshot.conversation == null) {
    final made = chat.changes.firstWhere((s) => s.conversation != null);
    chat.send(opening);
    try {
      await made.timeout(const Duration(seconds: 20));
    } on TimeoutException {
      return;
    }
  }
  await chat.talkToPerson();
}

Future<void> placeCall(
  BuildContext context,
  MessengerHost host, [
  String? conversationId,
]) async {
  if (!await _consent(context, host) || !context.mounted) return;
  final chat = host.chat;
  if (conversationId != null &&
      chat.snapshot.conversation?.id != conversationId) {
    await chat.view(conversationId);
  }
  final conv = chat.snapshot.conversation;
  if (conv == null || conv.ended || conv.state != 'agent') {
    if (conv != null) host.select(const ChatDetail());
    if (conv == null || conv.ended) host.newChat();
    unawaited(askForPerson(chat, 'Please call me.'));
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            host.snapshot.teamOnline == false
                ? 'Nobody is online. Leave a message and we will reply.'
                : 'We are finding a person. Call once they join.',
          ),
        ),
      );
    }
    return;
  }
  final live = LiveCall.create(
    host.data,
    host.options.calls,
    name: conv.agentName ?? host.snapshot.theme.teamName ?? 'Support',
    avatarUrl: conv.agentAvatarUrl,
    conversationId: conv.id,
  );
  await live?.start();
}
