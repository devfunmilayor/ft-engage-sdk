import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'help_source.dart';

class EngageTopic {
  const EngageTopic({
    required this.title,
    this.subtitle,
    this.icon = Icons.chat_bubble_outline_rounded,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
}

class EngageMessengerOptions {
  const EngageMessengerOptions({
    this.calls,
    this.help,
    this.topics = const [],
    this.onOpenUpdate,
    this.fontFamily,
    this.tab,
    this.emojiBase,
  });

  final CallAudioFactory? calls;
  final EngageHelpSource? help;
  final List<EngageTopic> topics;
  final void Function(InboxMessage message, String? link)? onOpenUpdate;
  final String? fontFamily;
  final MessengerTab? tab;
  final String? emojiBase;
}
