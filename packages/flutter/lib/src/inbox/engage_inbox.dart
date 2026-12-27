import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import '../in_app/font_style.dart';
import 'inbox_card.dart';

/// A ready-made App Inbox: the person's messages, newest first, with unread
/// ones marked. Tapping a message marks it read and calls [onOpen] with it, so
/// the app can follow its deep link; swiping removes it. Pull down to refresh.
///
/// A message with buttons, a category, a pin or an expiry is drawn as a card.
/// A tapped button calls [onOpen] with the message carrying the button's link
/// as its `deepLink`.
class EngageInbox extends StatefulWidget {
  const EngageInbox({
    super.key,
    required this.load,
    required this.markRead,
    required this.remove,
    this.onOpen,
    this.empty,
  });

  /// Usually `engage.inbox`.
  final Future<Inbox?> Function() load;

  /// Usually `engage.markInboxRead`.
  final Future<bool> Function(List<String> ids) markRead;

  /// Usually `engage.removeFromInbox`.
  final Future<bool> Function(List<String> ids) remove;
  final void Function(InboxMessage message)? onOpen;

  /// Shown when there are no messages.
  final Widget? empty;

  @override
  State<EngageInbox> createState() => _EngageInboxState();
}

class _EngageInboxState extends State<EngageInbox> {
  List<InboxMessage>? _messages;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final inbox = await widget.load();
    if (!mounted) return;
    setState(() => _messages = inbox?.messages ?? _messages ?? const []);
  }

  void _open(InboxMessage m, {String? link}) {
    if (!m.read) {
      setState(
        () => _messages = [
          for (final x in _messages!) x.id == m.id ? x.copyWith(read: true) : x,
        ],
      );
      widget.markRead([m.id]);
    }
    widget.onOpen?.call(m.copyWith(deepLink: link));
  }

  void _remove(InboxMessage m) {
    setState(
      () => _messages = [
        for (final x in _messages!)
          if (x.id != m.id) x,
      ],
    );
    widget.remove([m.id]);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final messages = _messages
        ?.where((m) => m.expiresAt?.isAfter(now) ?? true)
        .toList();
    if (messages == null) return const Center(child: SizedBox.shrink());
    final theme = Theme.of(context);
    return RefreshIndicator(
      onRefresh: _refresh,
      child: messages.isEmpty
          ? ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.all(32),
                  child:
                      widget.empty ??
                      const Center(child: Text('No messages yet.')),
                ),
              ],
            )
          : ListView.separated(
              itemCount: messages.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final m = messages[i];
                return Dismissible(
                  key: ValueKey('inbox-${m.id}'),
                  direction: DismissDirection.endToStart,
                  onDismissed: (_) => _remove(m),
                  background: Container(
                    color: theme.colorScheme.errorContainer,
                  ),
                  child: inboxIsCard(m)
                      ? InboxCardTile(
                          message: m,
                          onTap: () => _open(m),
                          onButton: (b) => _open(m, link: b.link),
                        )
                      : InboxListTile(message: m, onTap: () => _open(m)),
                );
              },
            ),
    );
  }
}
