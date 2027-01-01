import 'dart:async';

import 'package:flutter/material.dart';

import 'blocks.dart';
import 'call_start.dart';
import 'help_source.dart';
import 'host.dart';

class ArticleView extends StatelessWidget {
  const ArticleView({super.key, required this.host, required this.article});

  final MessengerHost host;
  final EngageHelpArticle article;

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    return Column(
      children: [
        DetailHeader(
          colors: c,
          title: article.topic.isEmpty ? 'Help' : article.topic,
          subtitle: 'Help article',
          onBack: host.wide ? null : () => host.select(null),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                article.title,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: c.ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(article.summary, style: TextStyle(color: c.ink)),
              const SizedBox(height: 12),
              for (final line in article.body)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(line, style: TextStyle(color: c.ink)),
                ),
              for (final (i, step) in article.steps.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '${i + 1}. $step',
                    style: TextStyle(color: c.ink),
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                'Did this answer it?',
                style: TextStyle(fontWeight: FontWeight.w700, color: c.ink),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: c.ink),
                    onPressed: () {
                      unawaited(host.helpSource?.helpful(article.id, true));
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        const SnackBar(content: Text('Thanks for telling us')),
                      );
                    },
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Yes'),
                  ),
                  if (host.snapshot.features.chats)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: c.accent,
                        foregroundColor: c.onAccent,
                      ),
                      onPressed: () {
                        unawaited(host.helpSource?.helpful(article.id, false));
                        host.newChat();
                        unawaited(
                          askForPerson(
                            host.chat,
                            'I still need help with: ${article.title}',
                          ),
                        );
                      },
                      icon: const Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 18,
                      ),
                      label: const Text('No, chat with us'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
