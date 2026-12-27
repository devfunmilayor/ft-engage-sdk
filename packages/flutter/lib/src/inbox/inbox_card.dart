import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import '../in_app/font_style.dart';

/// Whether a message has anything only a card shows. A plain message stays a
/// list row, as before.
bool inboxIsCard(InboxMessage m) =>
    m.buttons.isNotEmpty ||
    m.category != null ||
    m.pinned ||
    m.expiresAt != null;

TextStyle _titleStyle(InboxMessage m) => withBlockFont(
  TextStyle(fontWeight: m.read ? FontWeight.w400 : FontWeight.w700),
  m.titleFont,
)!;

Widget _unread(BuildContext context, InboxMessage m) => Icon(
  key: Key('inbox-unread-${m.id}'),
  Icons.circle,
  size: 10,
  color: Theme.of(context).colorScheme.primary,
  semanticLabel: 'Unread',
);

/// A plain inbox message.
class InboxListTile extends StatelessWidget {
  const InboxListTile({super.key, required this.message, required this.onTap});

  final InboxMessage message;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final m = message;
    return ListTile(
      key: Key('inbox-message-${m.id}'),
      onTap: onTap,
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
      title: Text(m.title, style: _titleStyle(m)),
      subtitle: m.body.isEmpty
          ? null
          : Text(
              m.body,
              style: withBlockFont(null, m.bodyFont),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
      trailing: m.read ? null : _unread(context, m),
    );
  }
}

/// An inbox card: picture, pin and category, words, buttons and expiry.
class InboxCardTile extends StatelessWidget {
  const InboxCardTile({
    super.key,
    required this.message,
    required this.onTap,
    required this.onButton,
  });

  final InboxMessage message;
  final VoidCallback onTap;
  final void Function(InboxButton button) onButton;

  @override
  Widget build(BuildContext context) {
    final m = message;
    final theme = Theme.of(context);
    final small = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final expires = m.expiresAt;
    return InkWell(
      key: Key('inbox-message-${m.id}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (m.imageUrl != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    m.imageUrl!,
                    height: 160,
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            if (m.pinned || m.category != null || !m.read)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    if (m.pinned)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: Icon(
                          Icons.push_pin,
                          size: 14,
                          color: small?.color,
                          semanticLabel: 'Pinned',
                        ),
                      ),
                    Expanded(child: Text(m.category ?? '', style: small)),
                    if (!m.read) _unread(context, m),
                  ],
                ),
              ),
            Text(
              m.title,
              style: theme.textTheme.titleMedium?.merge(_titleStyle(m)),
            ),
            if (m.body.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  m.body,
                  style: withBlockFont(theme.textTheme.bodyMedium, m.bodyFont),
                ),
              ),
            if (m.buttons.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (i, b) in m.buttons.indexed)
                      i == 0
                          ? FilledButton(
                              key: Key('inbox-button-${m.id}-$i'),
                              onPressed: () => onButton(b),
                              child: Text(b.label),
                            )
                          : OutlinedButton(
                              key: Key('inbox-button-${m.id}-$i'),
                              onPressed: () => onButton(b),
                              child: Text(b.label),
                            ),
                  ],
                ),
              ),
            if (expires != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Until ${MaterialLocalizations.of(context).formatMediumDate(expires.toLocal())}',
                  style: small,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
