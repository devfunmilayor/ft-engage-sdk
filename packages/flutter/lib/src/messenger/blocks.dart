import 'package:flutter/material.dart';

import 'colors.dart';

class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.colors,
    required this.title,
    this.actions = const [],
  });

  final MessengerColors colors;
  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: colors.ink,
              ),
            ),
          ),
        ),
        ...actions,
      ],
    ),
  );
}

class DetailHeader extends StatelessWidget {
  const DetailHeader({
    super.key,
    required this.colors,
    required this.title,
    this.subtitle,
    this.leading,
    this.onBack,
    this.actions = const [],
  });

  final MessengerColors colors;
  final String title;
  final String? subtitle;
  final Widget? leading;
  final VoidCallback? onBack;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 56),
    padding: EdgeInsets.fromLTRB(onBack == null ? 16 : 4, 6, 6, 6),
    decoration: BoxDecoration(
      color: colors.bg,
      border: Border(bottom: BorderSide(color: colors.line)),
    ),
    child: Row(
      children: [
        if (onBack != null)
          IconButton(
            tooltip: 'Back',
            onPressed: onBack,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
        if (leading != null) ...[leading!, const SizedBox(width: 10)],
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: colors.ink,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: colors.muted),
                ),
            ],
          ),
        ),
        ...actions,
      ],
    ),
  );
}

class Blank extends StatelessWidget {
  const Blank({
    super.key,
    required this.colors,
    required this.title,
    required this.text,
    this.action,
    this.onAction,
  });

  final MessengerColors colors;
  final String title;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.forum_rounded, size: 72, color: colors.accent),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.w700, color: colors.ink),
          ),
          const SizedBox(height: 6),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.muted),
          ),
          if (action != null) ...[
            const SizedBox(height: 14),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.accent,
                foregroundColor: colors.onAccent,
              ),
              onPressed: onAction,
              child: Text(action!),
            ),
          ],
        ],
      ),
    ),
  );
}
