import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'blocks.dart';
import 'call_words.dart';
import 'common.dart';
import 'format.dart';
import 'host.dart';

class CallDetailView extends StatelessWidget {
  const CallDetailView({super.key, required this.host, required this.call});

  final MessengerHost host;
  final CallItem call;

  Widget _fact(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    child: Row(
      children: [
        Text(label, style: TextStyle(color: host.colors.muted)),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(color: host.colors.ink),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    final missed = callMissed(call);
    final seconds = call.seconds;
    return Column(
      children: [
        DetailHeader(
          colors: c,
          title: 'Call details',
          onBack: host.wide ? null : () => host.select(null),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Center(
                child: Avatar(
                  colors: c,
                  size: 80,
                  name: call.agentName,
                  url: call.agentAvatarUrl,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                callName(call),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: c.ink,
                ),
              ),
              const SizedBox(height: 6),
              Center(
                child: Tag(
                  label: missed ? 'Missed call' : callLine(call),
                  color: missed ? c.red : c.muted,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (host.canCall)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: c.accent,
                        foregroundColor: c.onAccent,
                      ),
                      onPressed: () => host.callTeam(call.conversationId),
                      icon: const Icon(Icons.call_outlined, size: 18),
                      label: const Text('Call back'),
                    ),
                  if (host.snapshot.features.chats)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: c.ink),
                      onPressed: () =>
                          unawaited(host.openChat(call.conversationId)),
                      icon: const Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 18,
                      ),
                      label: const Text('Message'),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: c.line),
                ),
                child: Column(
                  children: [
                    _fact(
                      'When',
                      '${dayLabel(context, call.startedAt)}, '
                          '${clock(call.startedAt)}',
                    ),
                    Divider(height: 1, color: c.line),
                    _fact(
                      'Length',
                      seconds == null ? 'Not answered' : spoken(seconds),
                    ),
                    if (call.chatTitle != null) ...[
                      Divider(height: 1, color: c.line),
                      _fact('About', call.chatTitle!),
                    ],
                  ],
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: c.muted),
                onPressed: () {
                  unawaited(host.data.removeCall(call.id));
                  host.select(null);
                },
                child: const Text('Remove from my list'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
