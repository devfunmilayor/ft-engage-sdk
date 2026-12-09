import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'chat_bits.dart';
import 'chat_text.dart';

/// Five animated emoji (Google Noto Animated Emoji, CC BY 4.0, animated WebP); a static emoji shows until they load,
/// offline, or with reduced motion.
class RatingSheet extends StatefulWidget {
  const RatingSheet({
    super.key,
    required this.colors,
    required this.onRate,
    this.emojiBase = 'https://fonts.gstatic.com/s/e/notoemoji/latest',
  });

  final ChatColors colors;
  final void Function(int rating, String comment) onRate;
  final String emojiBase;

  @override
  State<RatingSheet> createState() => _RatingSheetState();
}

class _RatingSheetState extends State<RatingSheet> {
  int _chosen = 0;
  bool _sent = false;
  final _comment = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Widget _face(int i) {
    final still = Text(ratingFaces[i], style: const TextStyle(fontSize: 40));
    if (MediaQuery.of(context).disableAnimations) return still;
    return Image.network(
      '${widget.emojiBase}/${notoCodes[i]}/512.webp',
      width: 50,
      height: 50,
      errorBuilder: (_, _, _) => still,
      frameBuilder: (_, child, frame, sync) =>
          frame == null && !sync ? still : child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    if (_sent) {
      return Padding(
        padding: const EdgeInsets.all(28),
        child: Text(
          '${ratingFaces[_chosen - 1]}  Thank you!',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: c.ink,
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'How was this chat?',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: c.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text('Your rating helps the team.', style: TextStyle(color: c.muted)),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < 5; i++)
                Semantics(
                  button: true,
                  selected: _chosen == i + 1,
                  label: ratingWords[i],
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _chosen = i + 1);
                    },
                    child: AnimatedScale(
                      scale: _chosen == i + 1 ? 1.3 : 1,
                      duration: const Duration(milliseconds: 420),
                      curve: Curves.elasticOut,
                      child: AnimatedOpacity(
                        opacity: _chosen == 0 || _chosen == i + 1 ? 1 : 0.35,
                        duration: const Duration(milliseconds: 200),
                        child: _face(i),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Padding(
              key: ValueKey(_chosen),
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                _chosen == 0 ? ' ' : ratingWords[_chosen - 1],
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w600, color: c.ink),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            child: _chosen == 0
                ? const SizedBox(width: double.infinity)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _comment,
                        maxLines: 3,
                        maxLength: 1000,
                        decoration: const InputDecoration(
                          hintText: 'Anything to add? (optional)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: c.accent,
                          minimumSize: const Size.fromHeight(48),
                        ),
                        onPressed: () {
                          widget.onRate(_chosen, _comment.text.trim());
                          setState(() => _sent = true);
                          Future<void>.delayed(
                            const Duration(milliseconds: 1300),
                            () {
                              if (mounted) Navigator.maybePop(this.context);
                            },
                          );
                        },
                        child: const Text('Send'),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
