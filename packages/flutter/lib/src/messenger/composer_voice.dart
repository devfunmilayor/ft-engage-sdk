import 'package:flutter/material.dart';

import 'colors.dart';
import 'format.dart';
import 'voice_draft.dart';

class VoiceBar extends StatelessWidget {
  const VoiceBar({
    super.key,
    required this.colors,
    required this.voice,
    required this.onSend,
  });

  final MessengerColors colors;
  final VoiceDraft voice;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 56,
    child: Row(
      children: [
        IconButton(
          tooltip: 'Delete recording',
          onPressed: voice.discard,
          icon: Icon(Icons.delete_outline_rounded, color: colors.red),
        ),
        if (voice.recording)
          Icon(Icons.fiber_manual_record_rounded, color: colors.red, size: 14)
        else
          IconButton(
            tooltip: 'Play recording',
            onPressed: voice.play,
            icon: Icon(Icons.play_arrow_rounded, color: colors.accentText),
          ),
        const SizedBox(width: 6),
        Text(
          timer(voice.elapsedMs ~/ 1000),
          style: TextStyle(fontWeight: FontWeight.w600, color: colors.ink),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: ClipRect(
            child: OverflowBox(
              maxWidth: 200,
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  for (final v in voice.levels)
                    Container(
                      width: 3,
                      height: 4 + 22 * v,
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      decoration: BoxDecoration(
                        color: colors.accent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (voice.recording)
          IconButton(
            tooltip: 'Stop and listen',
            onPressed: voice.stop,
            icon: Icon(Icons.stop_circle_outlined, color: colors.muted),
          ),
        IconButton.filled(
          tooltip: 'Send voice note',
          style: IconButton.styleFrom(
            backgroundColor: colors.accent,
            foregroundColor: colors.onAccent,
          ),
          onPressed: onSend,
          icon: const Icon(Icons.send_outlined, size: 20),
        ),
      ],
    ),
  );
}
