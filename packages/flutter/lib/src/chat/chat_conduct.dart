import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

/// The notice that comes up when a message used foul language. A first warning goes after a few seconds; the strict
/// warning stays until the customer closes it, because it is on their record.
class ConductNotice extends StatefulWidget {
  const ConductNotice({
    super.key,
    required this.conduct,
    required this.onClose,
  });

  final ChatConduct conduct;
  final VoidCallback onClose;

  @override
  State<ConductNotice> createState() => _ConductNoticeState();
}

class _ConductNoticeState extends State<ConductNotice> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didUpdateWidget(ConductNotice old) {
    super.didUpdateWidget(old);
    if (old.conduct != widget.conduct) _arm();
  }

  void _arm() {
    _timer?.cancel();
    if (!widget.conduct.strict) {
      _timer = Timer(const Duration(seconds: 9), widget.onClose);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strict = widget.conduct.strict;
    final tone = strict ? const Color(0xFFB42318) : const Color(0xFF8A5A00);
    final fill = strict ? const Color(0xFFFEECEA) : const Color(0xFFFFF4D6);
    return Semantics(
      liveRegion: true,
      child: Container(
        key: Key(strict ? 'chat-conduct-strict' : 'chat-conduct-warning'),
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 6),
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tone.withValues(alpha: 0.35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              strict ? Icons.gpp_maybe_rounded : Icons.error_outline_rounded,
              size: 20,
              color: tone,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strict ? 'Strict warning' : 'Please keep it respectful',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: tone,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.conduct.text,
                    style: TextStyle(fontSize: 12.5, height: 1.35, color: tone),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Close',
              visualDensity: VisualDensity.compact,
              onPressed: widget.onClose,
              icon: Icon(Icons.close_rounded, size: 18, color: tone),
            ),
          ],
        ),
      ),
    );
  }
}
