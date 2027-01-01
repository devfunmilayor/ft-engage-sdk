import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'full_article.dart';
import 'blocks.dart';
import 'call_detail.dart';
import 'calls_view.dart';
import 'chats_view.dart';
import 'help_source.dart';
import 'help_view.dart';
import 'host.dart';
import 'thread_view.dart';
import 'tickets_view.dart';
import 'update_detail.dart';
import 'updates_view.dart';
import 'views.dart';

Widget listPane(MessengerHost host, MessengerTab tab, MessengerDetail? detail) {
  final s = host.snapshot;
  final signIn = s.status == 'signin';
  final paused = signIn || s.status == 'paused' || s.status == 'off';
  final noChat = tab == MessengerTab.chats && !s.features.chats;
  if (noChat ||
      paused && (tab == MessengerTab.chats || tab == MessengerTab.calls)) {
    final team = s.theme.teamName ?? 'Support';
    return Column(
      children: [
        PageHeader(
          colors: host.colors,
          title: tabTitle(tab),
          actions: [
            IconButton(
              tooltip: 'Close support',
              onPressed: host.close,
              icon: Icon(Icons.close_rounded, color: host.colors.ink),
            ),
          ],
        ),
        Expanded(
          child: Blank(
            colors: host.colors,
            title: signIn
                ? 'Chats could not be opened'
                : paused
                ? '$team chat is paused'
                : 'Chat is not available',
            text: signIn
                ? 'We could not confirm your account with $team. Your history is safe.'
                : 'Your history is safe. Help articles and updates still work.',
            action: signIn ? 'Try again' : null,
            onAction: () => unawaited(host.data.reload()),
          ),
        ),
      ],
    );
  }
  return switch (tab) {
    MessengerTab.chats => ChatsView(
      host: host,
      selectedId: detail is ChatDetail
          ? host.chatSnapshot.conversation?.id
          : null,
      ticketsOpen: detail is TicketsDetail || detail is TicketDetail,
    ),
    MessengerTab.calls => CallsView(
      host: host,
      selectedId: detail is CallDetailPage ? detail.call.id : null,
    ),
    MessengerTab.updates => UpdatesView(host: host),
    MessengerTab.help => HelpView(host: host),
  };
}

Widget detailPane(MessengerHost host, MessengerDetail detail) =>
    switch (detail) {
      ChatDetail() => ThreadView(host: host),
      CallDetailPage(:final call) => CallDetailView(host: host, call: call),
      UpdateDetail(:final id) => UpdateDetailView(host: host, id: id),
      TicketsDetail() => TicketsView(host: host),
      TicketDetail(:final id) => TicketView(host: host, id: id),
      ArticleDetail(:final article) => FullArticle(
        host: host,
        article: article as EngageHelpArticle,
      ),
    };
