import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'blocks.dart';
import 'skeleton_rows.dart';
import 'format.dart';
import 'host.dart';

class UpdatesView extends StatelessWidget {
  const UpdatesView({super.key, required this.host});

  final MessengerHost host;

  Widget _card(BuildContext context, InboxMessage m) {
    final c = host.colors;
    return Padding(
      key: ValueKey(m.id),
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: Material(
        color: c.bg,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: c.line),
        ),
        child: InkWell(
          onTap: () {
            if (!m.read) unawaited(host.data.readInbox([m.id]));
            host.select(UpdateDetail(m.id));
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (m.imageUrl != null)
                AspectRatio(
                  aspectRatio: 2.8,
                  child: Image.network(
                    m.imageUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => ColoredBox(color: c.soft),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (!m.read)
                          Semantics(
                            label: 'Unread',
                            child: Container(
                              width: 8,
                              height: 8,
                              margin: const EdgeInsets.only(right: 8),
                              decoration: BoxDecoration(
                                color: c.accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        Expanded(
                          child: Text(
                            m.title,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: c.ink,
                            ),
                          ),
                        ),
                        if (m.pinned)
                          Icon(
                            Icons.push_pin_outlined,
                            size: 15,
                            color: c.muted,
                          ),
                      ],
                    ),
                    Text(m.body, style: TextStyle(color: c.muted)),
                    if (m.createdAt != null)
                      Text(
                        listTime(context, m.createdAt!),
                        style: TextStyle(fontSize: 12, color: c.muted),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    final list = host.snapshot.inbox;
    final unread = [
      for (final m in list ?? const <InboxMessage>[])
        if (!m.read) m.id,
    ];
    return Column(
      children: [
        PageHeader(
          colors: c,
          title: 'Updates',
          actions: [
            if (unread.isNotEmpty)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: c.accentText),
                onPressed: () => unawaited(host.data.readInbox(unread)),
                child: const Text('Mark all read'),
              ),
            if (!host.wide)
              IconButton(
                tooltip: 'Close support',
                onPressed: host.close,
                icon: Icon(Icons.close_rounded, color: c.ink),
              ),
          ],
        ),
        Expanded(
          child: list == null
              ? Skeleton(colors: c)
              : list.isEmpty
              ? Blank(
                  colors: c,
                  title: host.snapshot.inboxSignIn
                      ? 'Sign in to see your updates'
                      : 'Nothing new',
                  text: host.snapshot.inboxSignIn
                      ? 'They are kept with your account.'
                      : 'News from us will land here.',
                )
              : ListView(
                  padding: EdgeInsets.zero,
                  children: [for (final m in list) _card(context, m)],
                ),
        ),
      ],
    );
  }
}
