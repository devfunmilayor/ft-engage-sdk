import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import '../insights/frame_capture.dart';
import 'chat_bits.dart';

/// Lets your team see this app's screen during a chat, when the customer agrees. Wrap your app once, for example in
/// `MaterialApp(builder: (context, child) => EngageScreenShare(chat: chat, child: child!))`.
///
/// Only your app is shared, never the rest of the phone. Each picture is masked on the device exactly like replay
/// (text inputs, anything marked `EngageSensitive`, web views and personal data are covered), sent only when the screen
/// changes, and never stored. A bar on every screen shows it is on and stops it at once.
class EngageScreenShare extends StatefulWidget {
  const EngageScreenShare({
    super.key,
    required this.chat,
    required this.child,
    this.frames = const FrameConfig(),
  });

  final FtEngageChat? chat;
  final Widget child;
  final FrameConfig frames;

  @override
  State<EngageScreenShare> createState() => _EngageScreenShareState();
}

class _EngageScreenShareState extends State<EngageScreenShare> {
  final _boundary = GlobalKey();
  StreamSubscription<ChatSnapshot>? _sub;
  ChatSnapshot _snap = const ChatSnapshot();
  Timer? _loop;
  String? _lastHash;
  DateTime _lastSent = DateTime.fromMillisecondsSinceEpoch(0);
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(EngageScreenShare old) {
    super.didUpdateWidget(old);
    if (old.chat != widget.chat) _listen();
  }

  void _listen() {
    _sub?.cancel();
    final chat = widget.chat;
    if (chat == null) return;
    _snap = chat.snapshot;
    _sub = chat.changes.listen((s) {
      final was = _snap.screen;
      setState(() => _snap = s);
      if (s.screen == 'asked' && was != 'asked') HapticFeedback.mediumImpact();
      if (s.screen == 'on' && _loop == null) _start();
      if (s.screen != 'on') _stop();
    });
  }

  void _start() {
    _lastHash = null;
    _loop = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
    _tick();
  }

  void _stop() {
    _loop?.cancel();
    _loop = null;
  }

  Future<void> _tick() async {
    final chat = widget.chat;
    final box = _boundary.currentContext?.findRenderObject();
    if (_busy || chat == null || box is! RenderRepaintBoundary) return;
    _busy = true;
    try {
      final context = _boundary.currentContext;
      final frame = await captureFrame(
        box,
        widget.frames,
        elements: context is Element ? context : null,
      );
      if (frame == null) return;
      final stale =
          DateTime.now().difference(_lastSent) > const Duration(seconds: 20);
      if (frame.hash == _lastHash && !stale) return;
      final sent = await chat.sendScreenFrame(
        'data:${frame.mime};base64,${base64Encode(frame.bytes)}',
      );
      if (sent) {
        _lastHash = frame.hash;
        _lastSent = DateTime.now();
      }
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _stop();
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chat = widget.chat;
    final accent = ChatColors.parse(_snap.theme.accent);
    final team = _snap.theme.teamName ?? 'the team';
    final point = _snap.point;
    final pointFresh =
        point != null &&
        DateTime.now().difference(point.at) < const Duration(seconds: 2);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: [
          RepaintBoundary(key: _boundary, child: widget.child),
          if (pointFresh)
            Positioned.fill(
              child: IgnorePointer(
                child: LayoutBuilder(
                  builder: (context, box) => Stack(
                    children: [
                      _Ring(
                        key: ValueKey(point.at),
                        at: Offset(
                          point.x * box.maxWidth,
                          point.y * box.maxHeight,
                        ),
                        color: accent,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            left: 12,
            right: 12,
            top: _snap.screen == 'on'
                ? MediaQueryData.fromView(View.of(context)).padding.top + 6
                : -80,
            child: _Bar(
              text: 'Sharing this app with $team',
              accent: accent,
              onStop: () => chat?.stopScreenShare(),
            ),
          ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 360),
            curve: Curves.easeOutBack,
            left: 12,
            right: 12,
            bottom: _snap.screen == 'asked'
                ? MediaQueryData.fromView(View.of(context)).padding.bottom + 12
                : -900,
            child: _Consent(
              who: _snap.screenAskedBy ?? team,
              accent: accent,
              onShare: () => chat?.answerScreenShare(accept: true),
              onNo: () => chat?.answerScreenShare(accept: false),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.text, required this.accent, required this.onStop});

  final String text;
  final Color accent;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFFE5484D),
    elevation: 6,
    borderRadius: BorderRadius.circular(22),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      child: Row(
        children: [
          const Icon(Icons.screen_share_rounded, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: onStop,
            style: TextButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFFE5484D),
              minimumSize: const Size(64, 34),
            ),
            child: const Text(
              'Stop',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Consent extends StatelessWidget {
  const _Consent({
    required this.who,
    required this.accent,
    required this.onShare,
    required this.onNo,
  });

  final String who;
  final Color accent;
  final VoidCallback onShare;
  final VoidCallback onNo;

  @override
  Widget build(BuildContext context) => Material(
    elevation: 12,
    borderRadius: BorderRadius.circular(20),
    color: Theme.of(context).colorScheme.surface,
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: accent.withValues(alpha: 0.12),
                child: Icon(Icons.screen_share_outlined, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  "$who wants to see this app's screen",
                  style: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Only this app is shared, never the rest of your phone. Passwords, card details and anything private stay hidden. You can stop at any time.',
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onNo,
                  child: const Text('Not now'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: accent),
                  onPressed: onShare,
                  child: const Text('Share'),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _Ring extends StatelessWidget {
  const _Ring({super.key, required this.at, required this.color});

  final Offset at;
  final Color color;

  @override
  Widget build(BuildContext context) => Positioned(
    left: at.dx - 32,
    top: at.dy - 32,
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 1600),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) => Opacity(
        opacity: (1 - t).clamp(0, 1),
        child: Transform.scale(
          scale: 0.4 + t,
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: color, width: 4),
              color: color.withValues(alpha: 0.12),
            ),
          ),
        ),
      ),
    ),
  );
}
