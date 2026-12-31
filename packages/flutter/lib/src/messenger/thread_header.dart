import 'package:flutter/material.dart';

import 'blocks.dart';
import 'common.dart';
import 'host.dart';

class ThreadHeader extends StatelessWidget {
  const ThreadHeader({super.key, required this.host, required this.onInfo});

  final MessengerHost host;
  final VoidCallback onInfo;

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    final s = host.chatSnapshot;
    final conv = s.conversation;
    final team = host.snapshot.theme.teamName ?? s.theme.teamName ?? 'Support';
    final person = conv?.agentName != null && conv?.state != 'bot';
    final assistant =
        conv?.state == 'bot' ||
        (conv == null && host.snapshot.features.assistant);
    final history = host.snapshot.history
        ?.where((h) => h.id == conv?.id)
        .firstOrNull;
    final subtitle = s.agentTyping != null
        ? '${s.agentTyping} is typing...'
        : switch (conv?.state) {
            'queued' => 'Connecting you to a person',
            'ended' => 'Chat ended',
            'bot' => 'Answers straight away',
            'agent' => '$team support',
            _ => host.snapshot.features.replyTime ?? 'Send us a message',
          };
    return DetailHeader(
      colors: c,
      onBack: host.wide ? null : () => host.select(null),
      leading: Avatar(
        colors: c,
        size: 36,
        name: person ? conv!.agentName : team,
        url: person ? conv!.agentAvatarUrl : s.theme.avatarUrl,
        online: history?.agentOnline,
        assistant: assistant,
      ),
      title: person ? conv!.agentName! : (assistant ? '$team Assistant' : team),
      subtitle: subtitle,
      actions: [
        if (host.canCall && !(conv?.ended ?? false))
          IconButton(
            key: host.anchor('callButton'),
            tooltip: 'Call us, recorded',
            onPressed: () => host.callTeam(conv?.id),
            icon: Icon(Icons.call_outlined, color: c.ink),
          ),
        IconButton(
          tooltip: 'Chat details',
          onPressed: onInfo,
          icon: Icon(Icons.info_outline_rounded, color: c.ink),
        ),
      ],
    );
  }
}
