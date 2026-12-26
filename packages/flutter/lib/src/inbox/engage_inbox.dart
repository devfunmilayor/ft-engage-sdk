import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import '../in_app/font_style.dart';

/// A ready-made App Inbox: the person's messages, newest first, with unread
/// ones marked. Tapping a message marks it read and calls [onOpen] with it, so
/// the app can follow its deep link; swiping removes it. Pull down to refresh.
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

  void _open(InboxMessage m) {
    if (!m.read) {
      setState(
        () => _messages = [
          for (final x in _messages!) x.id == m.id ? x.copyWith(read: true) : x,
        ],
      );
      widget.markRead([m.id]);
    }
    widget.onOpen?.call(m);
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
    final messages = _messages;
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
                  child: ListTile(
                    key: Key('inbox-message-${m.id}'),
                    onTap: () => _open(m),
                    leading: m.imageUrl == null
                        ? null
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Image.network(
                              m.imageUrl!,
                              width: 48,
                              height: 48,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox(width: 48, height: 48),
                            ),
                          ),
                    title: Text(
                      m.title,
                      style: withBlockFont(
                        TextStyle(
                          fontWeight: m.read
                              ? FontWeight.w400
                              : FontWeight.w700,
                        ),
                        m.titleFont,
                      ),
                    ),
                    subtitle: m.body.isEmpty
                        ? null
                        : Text(
                            m.body,
                            style: withBlockFont(null, m.bodyFont),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                    trailing: m.read
                        ? null
                        : Icon(
                            key: Key('inbox-unread-${m.id}'),
                            Icons.circle,
                            size: 10,
                            color: theme.colorScheme.primary,
                            semanticLabel: 'Unread',
                          ),
                  ),
                );
              },
            ),
    );
  }
}
