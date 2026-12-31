import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'format.dart';
import 'host.dart';

class CallCard extends StatelessWidget {
  const CallCard({super.key, required this.host, required this.message});

  final MessengerHost host;
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    final meta = message.meta;
    final missed = meta?.callStatus == 'missed';
    final mine = meta?.by == 'customer';
    final seconds = meta?.seconds;
    final title = !missed
        ? 'Voice call'
        : mine
        ? 'Call not answered'
        : 'Missed call';
    final detail = missed || seconds == null
        ? clock(message.at)
        : '${spoken(seconds)}, recorded';
    final tint = missed && !mine ? c.red : c.accentText;
    final ended = host.chatSnapshot.conversation?.ended ?? false;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(left: 38, top: 8),
        constraints: const BoxConstraints(maxWidth: 320),
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.line),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: missed && !mine ? c.red.withValues(alpha: 0.14) : c.soft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                missed ? Icons.phone_missed_rounded : Icons.call_outlined,
                color: tint,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(fontWeight: FontWeight.w600, color: c.ink),
                  ),
                  Text(
                    detail,
                    style: TextStyle(fontSize: 12.5, color: c.muted),
                  ),
                ],
              ),
            ),
            if (host.canCall)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: c.accentText),
                onPressed: () => host.callTeam(
                  ended ? null : host.chatSnapshot.conversation?.id,
                ),
                child: Text(ended ? 'Request a call back' : 'Call back'),
              ),
          ],
        ),
      ),
    );
  }
}
