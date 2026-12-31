import 'dart:async';

import 'package:flutter/material.dart';

import '../chat/engage_screen_share.dart';
import '../insights/own_screens.dart';
import 'call_button.dart';
import 'call_controls.dart';
import 'data_image.dart';
import 'format.dart';
import 'live_call.dart';

OverlayEntry showFloatingCall(
  OverlayState overlay,
  LiveCall live,
  VoidCallback reopen,
) {
  late final OverlayEntry entry;
  var removed = false;
  void remove() {
    if (removed) return;
    removed = true;
    entry.remove();
    entry.dispose();
  }

  void watch() {
    if (LiveCall.current.value == live) return;
    LiveCall.current.removeListener(watch);
    remove();
  }

  entry = OverlayEntry(
    builder: (_) => ConversationContent(
      child: FloatingCall(
        live: live,
        onExpand: () {
          LiveCall.current.removeListener(watch);
          remove();
          live.minimized.value = false;
          reopen();
        },
      ),
    ),
  );
  LiveCall.current.addListener(watch);
  overlay.insert(entry);
  return entry;
}

class FloatingCall extends StatefulWidget {
  const FloatingCall({super.key, required this.live, required this.onExpand});

  final LiveCall live;
  final VoidCallback onExpand;

  @override
  State<FloatingCall> createState() => _FloatingCallState();
}

class _FloatingCallState extends State<FloatingCall> {
  var _peek = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.live, EngageScreenShare.lastFrame]),
    builder: (context, _) {
      final live = widget.live;
      final frame = EngageScreenShare.lastFrame.value;
      final first = live.name.split(' ').first;
      return Align(
        alignment: Alignment.bottomCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_peek && frame != null)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.6,
                ),
                child: DataImage(frame, label: 'What $first sees'),
              ),
            if (frame != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF13181B),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => setState(() => _peek = !_peek),
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  label: Text(
                    _peek ? 'Back to my view' : 'See what $first sees',
                  ),
                ),
              ),
            Material(
              color: const Color(0xFF0D2A22),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              first,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              timer(live.seconds),
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                      ),
                      CallButton(
                        icon: live.call.muted
                            ? Icons.mic_off_rounded
                            : Icons.mic_none_rounded,
                        label: live.call.muted ? 'Unmute' : 'Mute',
                        showLabel: false,
                        size: 44,
                        onTap: () => live.call.mute(!live.call.muted),
                      ),
                      const SizedBox(width: 8),
                      CallButton(
                        icon: Icons.open_in_full_rounded,
                        label: 'Open call',
                        showLabel: false,
                        size: 44,
                        onTap: widget.onExpand,
                      ),
                      const SizedBox(width: 8),
                      CallButton(
                        icon: Icons.call_end_rounded,
                        label: 'End call',
                        fill: hangRed,
                        showLabel: false,
                        size: 44,
                        onTap: () => unawaited(live.hangUp()),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
