import 'package:flutter/material.dart';

const _emoji = [
  '😀',
  '😂',
  '😊',
  '😍',
  '🙂',
  '😉',
  '😎',
  '🤔',
  '😐',
  '😕',
  '😢',
  '😭',
  '😠',
  '😮',
  '🙏',
  '👍',
  '👎',
  '👏',
  '🙌',
  '👋',
  '🤝',
  '💪',
  '❤️',
  '🔥',
  '🎉',
  '✅',
  '❌',
  '⏳',
  '📌',
  '💳',
  '💰',
  '📷',
  '📄',
  '📞',
  '🔒',
  '🙈',
];

class EmojiPanel extends StatelessWidget {
  const EmojiPanel({super.key, required this.onPick});

  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 180,
    child: GridView.extent(
      maxCrossAxisExtent: 46,
      padding: const EdgeInsets.only(top: 6),
      children: [
        for (final e in _emoji)
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => onPick(e),
            child: Center(child: Text(e, style: const TextStyle(fontSize: 22))),
          ),
      ],
    ),
  );
}
