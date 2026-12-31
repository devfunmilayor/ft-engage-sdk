import 'package:flutter/material.dart';

import 'colors.dart';

class Avatar extends StatelessWidget {
  const Avatar({
    super.key,
    required this.colors,
    this.name,
    this.url,
    this.size = 44,
    this.online,
    this.assistant = false,
  });

  final MessengerColors colors;
  final String? name;
  final String? url;
  final double size;
  final bool? online;
  final bool assistant;

  @override
  Widget build(BuildContext context) {
    final initial = (name ?? '').trim();
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          CircleAvatar(
            radius: size / 2,
            backgroundColor: assistant ? colors.accent : colors.soft,
            foregroundImage: url == null ? null : NetworkImage(url!),
            child: assistant || initial.isEmpty
                ? Icon(
                    assistant ? Icons.auto_awesome : Icons.support_agent,
                    size: size * 0.45,
                    color: assistant ? colors.onAccent : colors.accentText,
                  )
                : Text(
                    initial.characters.first.toUpperCase(),
                    style: TextStyle(
                      fontSize: size * 0.38,
                      fontWeight: FontWeight.w600,
                      color: colors.accentText,
                    ),
                  ),
          ),
          if (online == true)
            Positioned(
              right: -1,
              bottom: -1,
              child: Semantics(
                label: 'Online',
                child: Container(
                  width: size * 0.3,
                  height: size * 0.3,
                  decoration: BoxDecoration(
                    color: colors.online,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.bg, width: 2),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class CountBadge extends StatelessWidget {
  const CountBadge({
    super.key,
    required this.count,
    required this.color,
    this.on,
  });

  final int count;
  final Color color;
  final Color? on;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 19, minHeight: 19),
    padding: const EdgeInsets.symmetric(horizontal: 6),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      count > 99 ? '99+' : '$count',
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        color: on ?? Colors.white,
      ),
    ),
  );
}

class Tag extends StatelessWidget {
  const Tag({super.key, required this.label, required this.color, this.fill});

  final String label;
  final Color color;
  final Color? fill;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
    decoration: BoxDecoration(
      color: fill ?? color.withValues(alpha: 0.13),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w500,
        color: color,
      ),
    ),
  );
}

class Chips<T> extends StatelessWidget {
  const Chips({
    super.key,
    required this.colors,
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelected,
  });

  final MessengerColors colors;
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) =>
      Align(alignment: AlignmentDirectional.centerStart, child: _row());

  Widget _row() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
    child: Row(
      children: [
        for (final v in values)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Semantics(
              button: true,
              selected: v == selected,
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => onSelected(v),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 36),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: v == selected ? colors.ink : null,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: v == selected ? colors.ink : colors.line,
                    ),
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      label(v),
                      style: TextStyle(
                        fontSize: 13.5,
                        color: v == selected ? colors.bg : colors.ink,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
