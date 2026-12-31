import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:url_launcher/url_launcher.dart';

import 'blocks.dart';
import 'format.dart';
import 'host.dart';

class UpdateDetailView extends StatelessWidget {
  const UpdateDetailView({super.key, required this.host, required this.id});

  final MessengerHost host;
  final String id;

  void _open(InboxMessage m, String? link) {
    final handler = host.options.onOpenUpdate;
    if (handler != null) {
      handler(m, link);
      return;
    }
    final url = Uri.tryParse(link ?? '');
    if (url != null && (url.isScheme('https') || url.isScheme('http'))) {
      unawaited(launchUrl(url, mode: LaunchMode.externalApplication));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    final m = host.snapshot.inbox?.where((m) => m.id == id).firstOrNull;
    final actions = m == null
        ? const <(String, String?)>[]
        : m.buttons.isNotEmpty
        ? [for (final b in m.buttons) (b.label, b.link)]
        : [if (m.deepLink != null) ('Open', m.deepLink)];
    return Column(
      children: [
        DetailHeader(
          colors: c,
          title: 'Updates',
          subtitle: m?.createdAt == null
              ? null
              : listTime(context, m!.createdAt!),
          onBack: host.wide ? null : () => host.select(null),
          actions: [
            if (m != null)
              IconButton(
                tooltip: 'Remove',
                onPressed: () {
                  unawaited(host.data.removeInbox([m.id]));
                  host.select(null);
                },
                icon: Icon(Icons.delete_outline_rounded, color: c.muted),
              ),
          ],
        ),
        Expanded(
          child: m == null
              ? const SizedBox.shrink()
              : ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    if (m.imageUrl != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Image.network(
                            m.imageUrl!,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    Text(
                      m.title,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(m.body, style: TextStyle(color: c.ink)),
                    const SizedBox(height: 16),
                    for (final (label, link) in actions)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: c.accent,
                            foregroundColor: c.onAccent,
                            minimumSize: const Size.fromHeight(44),
                          ),
                          onPressed: () => _open(m, link),
                          child: Text(label),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
