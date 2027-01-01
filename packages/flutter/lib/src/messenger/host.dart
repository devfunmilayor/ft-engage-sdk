import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'colors.dart';
import 'help_source.dart';
import 'options.dart';

sealed class MessengerDetail {
  const MessengerDetail();
}

class ChatDetail extends MessengerDetail {
  const ChatDetail();
}

class CallDetailPage extends MessengerDetail {
  const CallDetailPage(this.call);
  final CallItem call;
}

class UpdateDetail extends MessengerDetail {
  const UpdateDetail(this.id);
  final String id;
}

class TicketsDetail extends MessengerDetail {
  const TicketsDetail();
}

class TicketDetail extends MessengerDetail {
  const TicketDetail(this.id);
  final String id;
}

class ArticleDetail extends MessengerDetail {
  const ArticleDetail(this.article);
  final Object article;
}

abstract interface class MessengerHost {
  EngageMessengerData get data;
  FtEngageChat get chat;
  EngageMessengerOptions get options;
  MessengerColors get colors;
  EngageHelpSource? get helpSource;
  MessengerSnapshot get snapshot;
  ChatSnapshot get chatSnapshot;
  bool get wide;
  GlobalKey anchor(String name);
  void select(MessengerDetail? detail);
  void showTab(MessengerTab tab);
  Future<void> openChat(String conversationId);
  void newChat();
  void callTeam([String? conversationId]);
  bool get canCall;
  void replayTour();
  void close();
}
