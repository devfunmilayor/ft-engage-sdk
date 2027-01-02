import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'blocks.dart';
import 'skeleton_rows.dart';
import 'chat_row.dart';
import 'chat_rows.dart';
import 'chat_search.dart';
import 'common.dart';
import 'host.dart';
import 'more_menu.dart';
import 'tickets_view.dart';

class ChatsView extends StatefulWidget {
  const ChatsView({
    super.key,
    required this.host,
    required this.selectedId,
    this.ticketsOpen = false,
  });

  final MessengerHost host;
  final String? selectedId;
  final bool ticketsOpen;

  @override
  State<ChatsView> createState() => _ChatsViewState();
}

class _ChatsViewState extends State<ChatsView> {
  var _filter = ChatFilter.all;

  MessengerHost get host => widget.host;

  Widget _group(String label, IconData? icon) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
    child: Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 16, color: host.colors.muted),
          const SizedBox(width: 6),
        ],
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: host.colors.muted,
          ),
        ),
      ],
    ),
  );

  Widget _row(ChatRowData r) => ChatRow(
    key: ValueKey(r.id),
    colors: host.colors,
    row: r,
    query: host.snapshot.query,
    selected: r.id == widget.selectedId,
    onTap: () => unawaited(host.openChat(r.id)),
  );

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    final s = host.snapshot;
    final history = s.features.history;
    final pins = s.pins;
    final all = history
        ? [...?s.history?.map(rowOfHistory)]
        : rowsFromChat(host.chatSnapshot);
    final rows = all.where((r) => matches(r, _filter)).toList();
    final pinned = rows.where((r) => pins.contains(r.id)).toList();
    final rest = rows.where((r) => !pins.contains(r.id)).toList();
    final awaited = history && s.history == null;
    final failed = all.isEmpty && awaited && s.status == 'offline';
    final loading =
        all.isEmpty && (s.status == 'loading' || awaited && !failed);
    return Column(
      children: [
        PageHeader(
          colors: c,
          title: 'Chats',
          actions: [
            IconButton(
              tooltip: 'More',
              onPressed: () => showMoreMenu(context, host),
              icon: Icon(Icons.more_horiz_rounded, color: c.ink),
            ),
            IconButton.filled(
              key: host.anchor('newChat'),
              tooltip: 'New chat',
              style: IconButton.styleFrom(
                backgroundColor: c.accent,
                foregroundColor: c.onAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: host.newChat,
              icon: const Icon(Icons.edit_square),
            ),
            if (!host.wide)
              IconButton(
                tooltip: 'Close support',
                onPressed: host.close,
                icon: Icon(Icons.close_rounded, color: c.ink),
              ),
          ],
        ),
        if (history) ChatSearchField(key: host.anchor('history'), host: host),
        if (s.features.tickets)
          TicketsEntry(host: host, selected: widget.ticketsOpen),
        Chips<ChatFilter>(
          colors: c,
          values: ChatFilter.values,
          selected: _filter,
          label: (f) => switch (f) {
            ChatFilter.all => 'All',
            ChatFilter.unread => 'Unread',
            ChatFilter.open => 'Open',
            ChatFilter.resolved => 'Resolved',
          },
          onSelected: (f) => setState(() => _filter = f),
        ),
        Expanded(
          child: loading
              ? Skeleton(colors: c)
              : failed
              ? Blank(
                  colors: c,
                  title: 'Chats could not be loaded',
                  text: 'Check your connection and try again.',
                  action: 'Try again',
                  onAction: () => unawaited(host.data.reload()),
                )
              : rows.isEmpty
              ? Blank(
                  colors: c,
                  title: all.isEmpty && s.query.isEmpty
                      ? 'No chats yet'
                      : 'Nothing found',
                  text: all.isEmpty && s.query.isEmpty
                      ? 'Ask us anything. Your messages stay here.'
                      : 'Try another word or filter.',
                  action: all.isEmpty && s.query.isEmpty
                      ? 'Start a chat'
                      : null,
                  onAction: host.newChat,
                )
              : NotificationListener<ScrollEndNotification>(
                  onNotification: (n) {
                    if (n.metrics.extentAfter < 200 &&
                        s.historyCursor != null) {
                      unawaited(host.data.loadHistory(more: true));
                    }
                    return false;
                  },
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      if (pinned.isNotEmpty) ...[
                        _group('Pinned', Icons.push_pin_outlined),
                        ...pinned.map(_row),
                        if (rest.isNotEmpty) _group('Recent', null),
                      ],
                      ...rest.map(_row),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}
