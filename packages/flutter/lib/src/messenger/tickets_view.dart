import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'blocks.dart';
import 'common.dart';
import 'format.dart';
import 'host.dart';
import 'skeleton_rows.dart';

String ticketWord(TicketStatus s) => switch (s) {
  TicketStatus.open => 'Open',
  TicketStatus.pending => 'Pending',
  TicketStatus.resolved => 'Resolved',
  TicketStatus.closed => 'Closed',
};

Widget _status(MessengerHost host, TicketStatus s) {
  final c = host.colors;
  final done = s == TicketStatus.resolved || s == TicketStatus.closed;
  return Tag(
    label: ticketWord(s),
    color: done ? c.muted : c.accentText,
    fill: done ? c.card : c.soft,
  );
}

/// The way in from the chat list, shown only while the company has tickets on.
class TicketsEntry extends StatelessWidget {
  const TicketsEntry({super.key, required this.host, required this.selected});

  final MessengerHost host;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    return ListTile(
      selected: selected,
      selectedTileColor: c.soft,
      leading: Icon(Icons.confirmation_number_outlined, color: c.accentText),
      title: Text(
        'Your tickets',
        style: TextStyle(fontWeight: FontWeight.w600, color: c.ink),
      ),
      trailing: Icon(Icons.chevron_right_rounded, color: c.muted),
      onTap: () => host.select(const TicketsDetail()),
    );
  }
}

class TicketsView extends StatefulWidget {
  const TicketsView({super.key, required this.host});

  final MessengerHost host;

  @override
  State<TicketsView> createState() => _TicketsViewState();
}

class _TicketsViewState extends State<TicketsView> {
  MessengerHost get host => widget.host;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(host.data.loadTickets());
    });
  }

  Widget _row(TicketItem t) {
    final c = host.colors;
    return ListTile(
      key: ValueKey(t.id),
      title: Text(
        t.subject,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontWeight: FontWeight.w600, color: c.ink),
      ),
      subtitle: Text(
        '#${t.number} · Updated ${listTime(context, t.updatedAt)}',
        style: TextStyle(fontSize: 12.5, color: c.muted),
      ),
      trailing: _status(host, t.status),
      onTap: () => host.select(TicketDetail(t.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    final s = host.snapshot;
    final tickets = s.tickets;
    return Column(
      children: [
        DetailHeader(
          colors: c,
          title: 'Your tickets',
          onBack: () => host.select(null),
        ),
        Expanded(
          child: tickets == null
              ? s.ticketsFailed
                    ? Blank(
                        colors: c,
                        title: 'Could not load your tickets',
                        text: 'Check your connection and try again.',
                        action: 'Try again',
                        onAction: () => unawaited(host.data.loadTickets()),
                      )
                    : Skeleton(colors: c)
              : tickets.isEmpty
              ? Blank(
                  colors: c,
                  title: 'No tickets yet',
                  text:
                      'When the team needs to follow something up, '
                      'it shows here.',
                )
              : RefreshIndicator(
                  onRefresh: host.data.loadTickets,
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      for (final t in tickets) _row(t),
                      if (s.ticketsCursor != null)
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: c.accentText,
                            minimumSize: const Size(48, 44),
                          ),
                          onPressed: () =>
                              unawaited(host.data.loadTickets(more: true)),
                          child: const Text('Show more'),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class TicketView extends StatefulWidget {
  const TicketView({super.key, required this.host, required this.id});

  final MessengerHost host;
  final String id;

  @override
  State<TicketView> createState() => _TicketViewState();
}

class _TicketViewState extends State<TicketView> {
  TicketItem? _ticket;
  var _failed = false;
  var _seen = 0;

  MessengerHost get host => widget.host;

  @override
  void initState() {
    super.initState();
    _seen = host.snapshot.ticketsChanged;
    unawaited(_load());
  }

  @override
  void didUpdateWidget(TicketView old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) {
      _ticket = null;
      unawaited(_load());
    } else if (host.snapshot.ticketsChanged != _seen) {
      _seen = host.snapshot.ticketsChanged;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final id = widget.id;
    final found = await host.data.ticket(id);
    if (!mounted || id != widget.id) return;
    setState(() {
      _ticket = found ?? _ticket;
      _failed = found == null;
    });
  }

  String _when(DateTime t) => '${dayLabel(context, t)}, ${clock(t)}';

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    final t = _ticket;
    final chat = t?.conversationId;
    return Column(
      children: [
        DetailHeader(
          colors: c,
          title: t == null ? 'Ticket' : 'Ticket #${t.number}',
          onBack: () => host.select(const TicketsDetail()),
        ),
        Expanded(
          child: t == null
              ? _failed
                    ? Blank(
                        colors: c,
                        title: 'Could not load this ticket',
                        text: 'Check your connection and try again.',
                        action: 'Try again',
                        onAction: () => unawaited(_load()),
                      )
                    : Skeleton(colors: c)
              : ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Text(
                      t.subject,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: _status(host, t.status),
                    ),
                    if (t.dueAt != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Expected by ${_when(t.dueAt!)}',
                          style: TextStyle(color: c.muted),
                        ),
                      ),
                    const SizedBox(height: 16),
                    for (final step in t.timeline)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        leading: Icon(Icons.circle, size: 10, color: c.accent),
                        title: Text(
                          step.note ?? ticketWord(step.status),
                          style: TextStyle(color: c.ink),
                        ),
                        subtitle: Text(
                          _when(step.at),
                          style: TextStyle(color: c.muted),
                        ),
                      ),
                    if (chat != null) ...[
                      const SizedBox(height: 12),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: c.accent,
                          foregroundColor: c.onAccent,
                          minimumSize: const Size.fromHeight(44),
                        ),
                        onPressed: () => unawaited(host.openChat(chat)),
                        child: const Text('Open the chat'),
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}
