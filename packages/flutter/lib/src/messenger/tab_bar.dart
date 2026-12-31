import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'common.dart';
import 'host.dart';
import 'views.dart';

IconData _icon(MessengerTab t) => switch (t) {
  MessengerTab.chats => Icons.chat_bubble_outline_rounded,
  MessengerTab.calls => Icons.call_outlined,
  MessengerTab.updates => Icons.notifications_none_rounded,
  MessengerTab.help => Icons.help_outline_rounded,
};

class TabStrip extends StatelessWidget {
  const TabStrip({
    super.key,
    required this.host,
    required this.tabs,
    required this.selected,
    this.rail = false,
  });

  final MessengerHost host;
  final List<MessengerTab> tabs;
  final MessengerTab selected;
  final bool rail;

  int? _count(MessengerTab t) => switch (t) {
    MessengerTab.chats => host.snapshot.badges.chats,
    MessengerTab.calls => host.snapshot.badges.missedCalls,
    MessengerTab.updates => host.snapshot.badges.inbox,
    MessengerTab.help => null,
  };

  Widget _button(MessengerTab t) {
    final c = host.colors;
    final on = t == selected;
    final color = on ? c.accentText : c.muted;
    final count = _count(t) ?? 0;
    return Semantics(
      key: host.anchor('tab-${t.name}'),
      button: true,
      selected: on,
      label: count > 0 ? '${tabTitle(t)}, $count new' : tabTitle(t),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => host.showTab(t),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52, minWidth: 66),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 46,
                    height: 28,
                    decoration: BoxDecoration(
                      color: on ? c.soft : null,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(_icon(t), size: 20, color: color),
                  ),
                  if (count > 0)
                    Positioned(
                      top: -5,
                      right: -2,
                      child: CountBadge(
                        count: count,
                        color: c.red,
                        on: c.dark ? const Color(0xFF2A0605) : Colors.white,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                tabTitle(t),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11.5,
                  color: color,
                  fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    if (rail) {
      final name = host.snapshot.theme.teamName ?? 'Support';
      return Container(
        width: 74,
        decoration: BoxDecoration(
          color: c.alt,
          border: Border(right: BorderSide(color: c.line)),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
          child: Column(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: c.accent,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Text(
                  name.characters.first.toUpperCase(),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: c.onAccent,
                  ),
                ),
              ),
              for (final t in tabs) _button(t),
            ],
          ),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Row(children: [for (final t in tabs) Expanded(child: _button(t))]),
    );
  }
}
