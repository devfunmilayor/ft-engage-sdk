import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'call_controls.dart';
import 'call_identity.dart';
import 'call_stage.dart';
import 'host.dart';
import 'live_call.dart';

class CallScreen extends StatelessWidget {
  const CallScreen({super.key, required this.host, required this.live});

  final MessengerHost host;
  final LiveCall live;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: live,
    builder: (context, _) {
      final s = host.chatSnapshot;
      final staged = s.screen == 'on' || s.agentFrame != null;
      final team = host.snapshot.theme.teamName ?? 'Support';
      return Material(
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment.topCenter,
              radius: 1.2,
              colors: [Color(0xFF0C5C4A), Color(0xFF090B0C)],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Minimise call',
                      onPressed: () => live.minimized.value = true,
                      icon: const Icon(
                        Icons.chevron_left_rounded,
                        color: Colors.white,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        '$team support',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Open chat',
                      onPressed: () {
                        live.minimized.value = true;
                        unawaited(host.openChat(live.conversationId));
                      },
                      icon: const Icon(
                        Icons.chat_bubble_outline_rounded,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: staged
                      ? Column(
                          children: [
                            CallIdentity(host: host, live: live, compact: true),
                            Expanded(
                              child: CallStage(host: host, live: live),
                            ),
                          ],
                        )
                      : CallIdentity(host: host, live: live),
                ),
                CallControls(host: host, live: live),
              ],
            ),
          ),
        ),
      );
    },
  );
}

bool callFailed(LiveCall live) => live.call.phase == CallPhase.refused;
