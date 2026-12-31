import 'dart:async';

import 'package:flutter/material.dart';

import '../chat/engage_screen_share.dart';
import '../chat/share_bar.dart';
import 'data_image.dart';
import 'host.dart';
import 'live_call.dart';

class CallStage extends StatelessWidget {
  const CallStage({super.key, required this.host, required this.live});

  final MessengerHost host;
  final LiveCall live;

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    final s = host.chatSnapshot;
    final first = live.name.split(' ').first;
    final sharing = s.screen == 'on';
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          if (sharing)
            ShareBar(
              text: 'You are sharing this app',
              onStop: () => unawaited(host.chat.stopScreenShare()),
            )
          else
            Container(
              width: double.infinity,
              color: c.soft,
              padding: const EdgeInsets.all(12),
              child: Text(
                '$first is showing their screen',
                style: TextStyle(fontWeight: FontWeight.w600, color: c.ink),
              ),
            ),
          Expanded(
            child: sharing
                ? ValueListenableBuilder(
                    valueListenable: EngageScreenShare.lastFrame,
                    builder: (_, frame, _) => frame == null
                        ? const Center(child: CircularProgressIndicator())
                        : DataImage(frame, label: 'What $first sees'),
                  )
                : DataImage(s.agentFrame!, label: '$first\'s screen'),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              sharing
                  ? 'This is what $first sees. Private values never leave '
                        'your phone.'
                  : 'View only. It closes when $first stops.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: c.muted),
            ),
          ),
          if (sharing)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: c.accent,
                  foregroundColor: c.onAccent,
                  minimumSize: const Size.fromHeight(44),
                ),
                onPressed: host.close,
                icon: const Icon(Icons.open_in_full_rounded, size: 18),
                label: Text('Go to the app and show $first'),
              ),
            ),
        ],
      ),
    );
  }
}
