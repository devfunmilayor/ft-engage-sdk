import 'dart:math';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'call_words.dart';
import 'common.dart';
import 'format.dart';
import 'host.dart';
import 'live_call.dart';

class CallIdentity extends StatelessWidget {
  const CallIdentity({
    super.key,
    required this.host,
    required this.live,
    this.compact = false,
  });

  final MessengerHost host;
  final LiveCall live;
  final bool compact;

  String get _status {
    if (live.incoming) return 'Incoming call';
    return switch (live.call.phase) {
      CallPhase.connected => '${timer(live.seconds)}, recorded',
      CallPhase.refused => refusalText(live.call.refusal),
      CallPhase.ended => 'Call ended',
      _ => 'Calling, recorded',
    };
  }

  @override
  Widget build(BuildContext context) {
    final avatar = Avatar(
      colors: host.colors,
      name: live.name,
      url: live.avatarUrl,
      size: compact ? 40 : 148,
    );
    final name = Text(
      live.name,
      style: TextStyle(
        color: Colors.white,
        fontSize: compact ? 15 : 24,
        fontWeight: FontWeight.w700,
      ),
    );
    final status = Text(
      _status,
      textAlign: compact ? TextAlign.start : TextAlign.center,
      style: const TextStyle(color: Colors.white70, fontSize: 13),
    );
    if (compact) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Row(
          children: [
            avatar,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [name, status],
              ),
            ),
          ],
        ),
      );
    }
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white30),
              ),
              child: avatar,
            ),
            const SizedBox(height: 28),
            name,
            const SizedBox(height: 4),
            status,
            if (live.incoming)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'Answering means you agree to it being recorded',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 12.5),
                ),
              ),
            if (live.call.phase == CallPhase.connected)
              Padding(
                padding: const EdgeInsets.only(top: 20),
                child: ExcludeSemantics(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < 17; i++)
                        Container(
                          width: 3,
                          height: 6 + 18 * sin(i * 0.9 + live.seconds).abs(),
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          color: Colors.white70,
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
