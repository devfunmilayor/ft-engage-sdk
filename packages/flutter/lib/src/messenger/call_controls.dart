import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'call_button.dart';
import 'call_screen.dart';
import 'host.dart';
import 'live_call.dart';
import 'share_sheet.dart';

const hangRed = Color(0xFFD3342B);

class CallControls extends StatelessWidget {
  const CallControls({super.key, required this.host, required this.live});

  final MessengerHost host;
  final LiveCall live;

  Widget _row(List<Widget> children) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (live.incoming) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: Colors.white12,
            ),
            onPressed: () {
              unawaited(host.openChat(live.conversationId));
              unawaited(live.decline());
            },
            icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
            label: const Text('Reply with a message'),
          ),
          const SizedBox(height: 16),
          _row([
            CallButton(
              icon: Icons.call_end_rounded,
              label: 'Decline',
              fill: hangRed,
              onTap: live.decline,
            ),
            CallButton(
              icon: Icons.call_rounded,
              label: 'Answer',
              fill: const Color(0xFF1E9E55),
              onTap: live.answer,
            ),
          ]),
        ],
      );
    }
    if (callFailed(live)) {
      return _row([
        CallButton(
          icon: Icons.close_rounded,
          label: 'Close',
          onTap: live.close,
        ),
      ]);
    }
    final s = host.chatSnapshot;
    final sharing = s.screen == 'on';
    final share = host.snapshot.features.screenShare && !kIsWeb;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (share && !sharing && s.agentFrame == null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Material(
              color: Colors.white10,
              borderRadius: BorderRadius.circular(14),
              child: ListTile(
                leading: const Icon(
                  Icons.screen_share_outlined,
                  color: Colors.white,
                ),
                title: Text(
                  'Show ${live.name.split(' ').first} what you see',
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
                subtitle: const Text(
                  'Share this app\'s screen. Private values stay hidden.',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
                onTap: () => unawaited(offerShare(context, host)),
              ),
            ),
          ),
        if (kIsWeb)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Screen sharing works in our mobile app.',
              style: TextStyle(color: Colors.white70),
            ),
          ),
        _row([
          CallButton(
            icon: live.call.muted
                ? Icons.mic_off_rounded
                : Icons.mic_none_rounded,
            label: live.call.muted ? 'Unmute' : 'Mute',
            fill: live.call.muted ? Colors.white : const Color(0xFF2A2C2E),
            ink: live.call.muted ? Colors.black : Colors.white,
            onTap: () => live.call.mute(!live.call.muted),
          ),
          CallButton(
            icon: Icons.volume_up_outlined,
            label: 'Speaker',
            fill: live.call.speakerOn ? Colors.white : const Color(0xFF2A2C2E),
            ink: live.call.speakerOn ? Colors.black : Colors.white,
            onTap: () => unawaited(live.call.speaker(!live.call.speakerOn)),
          ),
          if (share)
            CallButton(
              icon: Icons.screen_share_outlined,
              label: sharing ? 'Stop share' : 'Share',
              fill: sharing ? Colors.white : const Color(0xFF2A2C2E),
              ink: sharing ? Colors.black : Colors.white,
              onTap: () => unawaited(
                sharing
                    ? host.chat.stopScreenShare()
                    : offerShare(context, host),
              ),
            ),
          CallButton(
            icon: Icons.call_end_rounded,
            label: 'End',
            fill: hangRed,
            onTap: live.hangUp,
          ),
        ]),
      ],
    );
  }
}
