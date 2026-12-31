import 'package:flutter/material.dart';

import 'colors.dart';
import 'tour_steps.dart';

IconData _art(String step) => switch (step) {
  'history' => Icons.manage_search_rounded,
  'newChat' => Icons.edit_square,
  'composer' => Icons.mic_none_rounded,
  'callButton' || 'calls' => Icons.call_rounded,
  'share' => Icons.screen_share_outlined,
  'updates' => Icons.notifications_none_rounded,
  'help' => Icons.menu_book_outlined,
  'done' => Icons.check_circle_rounded,
  _ => Icons.forum_rounded,
};

class TourCard extends StatelessWidget {
  const TourCard({
    super.key,
    required this.colors,
    required this.step,
    required this.index,
    required this.count,
    required this.paused,
    required this.onPause,
    required this.onBack,
    required this.onNext,
    required this.onSkip,
  });

  final MessengerColors colors;
  final TourStep step;
  final int index;
  final int count;
  final bool paused;
  final VoidCallback? onPause;
  final VoidCallback? onBack;
  final VoidCallback onNext;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Material(
        color: c.bg,
        elevation: 12,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 96,
                color: c.soft,
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(step.name),
                  tween: Tween(
                    begin: MediaQuery.of(context).disableAnimations ? 1 : 0.5,
                    end: 1,
                  ),
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeOutBack,
                  builder: (_, t, child) =>
                      Transform.scale(scale: t, child: child),
                  child: Icon(_art(step.name), size: 44, color: c.accentText),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      label: 'Step ${index + 1} of $count',
                      child: Row(
                        children: [
                          for (var i = 0; i < count; i++)
                            Expanded(
                              child: Container(
                                height: 3,
                                margin: const EdgeInsets.only(right: 3),
                                color: i <= index ? c.accent : c.line,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      step.title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(step.body, style: TextStyle(color: c.muted)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: c.accentText,
                          ),
                          onPressed: onSkip,
                          child: const Text('Skip'),
                        ),
                        const Spacer(),
                        if (onPause != null)
                          IconButton(
                            tooltip: paused ? 'Play' : 'Pause',
                            onPressed: onPause,
                            icon: Icon(
                              paused
                                  ? Icons.play_arrow_rounded
                                  : Icons.pause_rounded,
                              color: c.ink,
                            ),
                          ),
                        if (onBack != null)
                          IconButton(
                            tooltip: 'Back',
                            onPressed: onBack,
                            icon: Icon(
                              Icons.chevron_left_rounded,
                              color: c.ink,
                            ),
                          ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: c.accent,
                            foregroundColor: c.onAccent,
                          ),
                          onPressed: onNext,
                          child: Text(
                            index == 0
                                ? 'Show me'
                                : index == count - 1
                                ? 'Done'
                                : 'Next',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
